# FleetOps

A .NET backend for equipment maintenance: manage assets, coordinate technician work orders, retain maintenance history, and turn simulated equipment health readings into alerts.

Maintenance teams need to know which assets are operational, who owns a repair, and whether competing updates are safe. FleetOps models those workflows with explicit state transitions, role and assignment authorization, SQL constraints, optimistic concurrency, and transactional audit records.

**Status:** backend Phases 1–8 are implemented and locally verified. The latest full run passed **165 tests** on November 20, 2026. CI is configured and linted; a hosted GitHub run and Azure deployment have **not** been performed. The health-reading queue is in memory. This repository does not include a frontend, real sensor integration, or a production deployment claim. See the [verification evidence](docs/phases-6-8-verification.md).

## Stack

| Area | Implementation |
| --- | --- |
| API | C#, .NET 10, ASP.NET Core controllers, OpenAPI and Scalar in Development |
| Persistence | EF Core 10.0.15, Microsoft.Data.SqlClient, SQL Server 2022 |
| Security | ASP.NET Core Identity, opaque protected bearer/refresh tickets, three roles, security-stamp revocation |
| Background work | BackgroundService, bounded Channel, scoped persistence and bounded retries |
| Tests | xUnit, WebApplicationFactory, SQL Server Testcontainers, Coverlet |
| Operations | JSON logs, liveness/readiness, rate limits, Docker/Compose, GitHub Actions configuration |
| Deployment preparation | Non-root runtime image and review-only Azure Container Apps template |

## Functionality and permissions

- **Assets:** create, read, update, delete where relationships permit; move between Operational/Maintenance/Retired. Serial numbers are unique; retired assets cannot return to service or be edited.
- **Technicians:** administrator-managed records, availability and specialization; supervisors can read them. Availability is an explicit flag, not automatic capacity scheduling.
- **Work orders:** Open → Assigned → InProgress → Completed, or cancellation from a nonterminal state. Completion creates one maintenance record and audit entries atomically. Administrators/supervisors assign; technicians can view and start/complete only their own assigned work. There is no self-claim endpoint.
- **Accounts:** administrator provisioning, roles, technician mapping, disable/access changes, password changes/resets and account-wide logout revocation. No public registration or default password.
- **Dashboard:** operations-only asset, technician, order and overdue counts.
- **Health:** administrators/supervisors submit readings; a worker persists readings and alerts for exceeded thresholds. Staff can read persisted readings and paginated alerts. Accepted work may be lost before persistence.

Business audits store entity ID/type, action, actor and timestamp. They are not complete before/after snapshots or a public audit-query API.

## Architecture

One API process and one SQL database form a layered monolith. The following arrows show assembly dependencies, not network calls:

```mermaid
flowchart LR
    API["FleetOps.Api"] --> APP["FleetOps.Application"]
    API --> INFRA["FleetOps.Infrastructure"]
    API --> DOMAIN["FleetOps.Domain"]
    INFRA --> APP
    APP --> DOMAIN
```

Domain contains business rules without EF/HTTP dependencies. Application orchestrates use cases and defines persistence/security contracts. Infrastructure supplies SQL Server and Identity implementations. API binds requests, selects HTTP responses, and connects implementations in Program.cs. It references Infrastructure at the composition root; this is a pragmatic dependency-inverted layered design, not a claim of strict module isolation.

```mermaid
flowchart TD
    CLIENT["Authenticated client"] --> PIPE["HTTP pipeline: logging, authentication, limits, session validation, authorization"]
    PIPE --> CTRL["Controllers and application services"]
    CTRL --> RULES["Domain validation and transitions"]
    CTRL --> STORE["EF repositories / stores"]
    STORE --> SQL[("SQL Server: business data, Identity, audits")]
    CTRL --> QUEUE["Bounded Channel: health readings"]
    QUEUE --> WORKER["BackgroundService: fresh scope per save attempt"]
    WORKER --> STORE
```

The worker runs in the API process. A 202 response acknowledges memory acceptance, not a committed SQL write. See [ADR 0004](docs/decisions/0004-bounded-health-queue.md).

## Database design

The ERD shows selected columns and actual FK relationships; ASP.NET Identity's auxiliary claims/logins/tokens tables are omitted for readability.

```mermaid
erDiagram
    Assets ||--o{ WorkOrders : has
    Technicians o|--o{ WorkOrders : assigned_to
    WorkOrders ||--o| MaintenanceRecords : completed_with
    Technicians o|--o| AspNetUsers : mapped_account
    AspNetUsers ||--o{ AspNetUserRoles : memberships
    AspNetRoles ||--o{ AspNetUserRoles : memberships
    Assets ||--o{ EquipmentReadings : receives
    EquipmentReadings ||--o{ EquipmentAlerts : produces
    Assets ||--o{ EquipmentAlerts : concerns
    Assets {
        guid Id PK
        string SerialNumber UK
        string Name
        int Status
        bytes RowVersion
    }
    Technicians {
        guid Id PK
        string Email UK
        int Availability
        bytes RowVersion
    }
    WorkOrders {
        guid Id PK
        guid AssetId FK
        guid AssignedTechnicianId FK
        int Status
        int Priority
        datetimeoffset DueDate
        bytes RowVersion
    }
    MaintenanceRecords {
        guid Id PK
        guid WorkOrderId FK, UK
        string Notes
        datetimeoffset CompletedAt
    }
    AspNetUsers {
        guid Id PK
        guid TechnicianId FK, UK
        string NormalizedEmail UK
        bool IsEnabled
    }
    AspNetRoles {
        guid Id PK
        string NormalizedName UK
    }
    AspNetUserRoles {
        guid UserId PK, FK
        guid RoleId PK, FK
    }
    EquipmentReadings {
        guid Id PK
        guid AssetId FK
        double Temperature
        double Vibration
        datetimeoffset RecordedAt
        string SubmittedBy
    }
    EquipmentAlerts {
        guid Id PK
        guid ReadingId FK
        guid AssetId FK
        int Metric
        double ObservedValue
        double Threshold
    }
    AuditLogs {
        guid Id PK
        guid EntityId
        string EntityType
        string Action
        string ActorId
        datetimeoffset Timestamp
    }
```

AssignedTechnicianId, DueDate and the user-to-technician link are nullable. The user link and normalized email use filtered unique indexes. (ReadingId, Metric) is unique for alerts. Audit EntityId/ActorId and reading SubmittedBy are logical identifiers, not SQL foreign keys. Restrictive relationships prevent deleting referenced business data. Domain checks are reinforced by SQL check/unique/FK constraints. Three additive migrations define the current schema; the health migration may still be pending in an existing local database.

## API surface

All business endpoints require a current authenticated account. **Staff** means Administrator, Supervisor or Technician; **Operations** means Administrator or Supervisor. Technician work-order access is additionally assignment-scoped. JSON enums are numeric.

| Routes | Methods and access |
| --- | --- |
| `/api/assets`, `/api/assets/{id}` | GET staff; POST/PUT/DELETE administrator |
| `/api/assets/{id}/maintenance`, `/return-to-service`, `/retire` | POST; first two operations, retire administrator; suffixes share the asset ID prefix |
| `/api/technicians`, `/api/technicians/{id}` | GET operations; POST/PUT administrator |
| `/api/work-orders`, `/api/work-orders/{id}` | GET scoped staff; POST/PUT operations |
| `/api/work-orders/{id}/assign`, `/cancel` | POST operations; both share the order ID prefix |
| `/api/work-orders/{id}/start`, `/complete` | POST scoped staff; both share the order ID prefix |
| `/api/dashboard/summary` | GET operations |
| `/api/health-readings`, `/api/health-readings/{id}` | POST operations; GET persisted reading staff |
| `/api/equipment-alerts` | GET staff; optional asset filter and capped paging |
| `/api/auth/login`, `/api/auth/refresh` | POST anonymous credential/ticket validation and rate limits |
| `/api/auth/me`, `/api/auth/logout`, `/api/auth/change-password` | GET me; POST logout/password change; authenticated staff |
| `/api/users`, `/api/users/{id}`, `/api/users/{id}/access`, `/api/users/{id}/reset-password` | Administrator: GET list/item, POST create, PUT access, POST reset |
| `/health/live`, `/health/ready` | GET anonymous minimal health status |
| `/openapi/v1.json`, `/scalar/v1` | Development-only documentation |

List responses use `{ items, page, pageSize, totalCount }`, normally capped at 100 items. Assets, technicians and work orders support documented filtering/sorting. Versioned mutations require **one quoted ETag** in If-Match: missing 428, malformed 400, stale 412. Business/unique/relationship conflicts return 409; validation/authentication/authorization/missing resource responses use 400/401/403/404. Rate limits return 429; queue saturation returns 503 with Retry-After. Errors use ProblemDetails. Account-management and health endpoints do not use the resource ETag contract.

See [API examples](docs/api-usage.md) for a complete authenticated work-order lifecycle, exact request fields, enum values, error handling and health ingestion.

## Run locally (PowerShell)

Prerequisites: .NET 10 SDK, Docker Desktop with Linux containers and sufficient SQL Server resources, and PowerShell. Run from the repository root. Commands below intentionally initialize a local database; do not substitute a shared/production connection.

```powershell
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
# Privately edit .env: choose a strong local password and update both settings.
. ./scripts/Use-LocalDatabase.ps1
docker compose up -d --wait sqlserver
dotnet restore FleetOps.slnx
dotnet tool restore
dotnet build FleetOps.slnx -m:1 -p:UseSharedCompilation=false
dotnet ef database update --project src/FleetOps.Infrastructure --startup-project src/FleetOps.Api
./scripts/Initialize-Administrator.ps1
$env:DataProtection__KeysPath = Join-Path $PWD '.local/DataProtection-Keys'
dotnet run --project src/FleetOps.Api --no-launch-profile -- --environment Development --urls http://localhost:5253
```

Keep `.env` and key material private; never paste them into issues. The loader expects only MSSQL_SA_PASSWORD and ConnectionStrings__FleetOps. Host SQL uses `tcp:127.0.0.1,14333`. Starting the API does not automatically migrate, seed or create accounts. Bootstrap prompts for credentials and preserves an existing administrator. Port 5253 avoids the earlier local API on 5252; override it if occupied. The launch profile otherwise defaults to 5252.

Open `/scalar/v1` and `/health/ready` on the running API. Authenticate from a second PowerShell session:

```powershell
./scripts/Connect-FleetOps.ps1 -BaseUri http://localhost:5253
Invoke-RestMethod http://localhost:5253/api/assets -Headers $FleetOpsHeaders
```

Tokens remain in the current process rather than being printed. Remote authentication requires HTTPS. For the optional runtime Compose overlay, Docker fallback under Windows Application Control, persistent keys and reviewed schema application, follow [deployment preparation](docs/phase-8-deployment.md). The older `Initialize-Administrator.ps1 -InDocker` branch targets the Phase 4 verification image/network; it is not a fresh-clone Phase 8 runtime command. Never use `docker compose down -v` as a troubleshooting shortcut for this persistent database.

## Test and measure

```powershell
./scripts/Test-InDocker.ps1 -Coverage
./scripts/Measure-Queries.ps1
```

The test runner uses a pinned SDK image and SQL Server Testcontainers, with a generated per-test database and cleanup guard. It does not load `.env` into the test container or use the development database. Reports are retained under ignored `artifacts/test-results/<run-id>/`; benchmarks use a separate disposable container/database and save `artifacts/benchmarks/queries.json`. Native testing is also available with `dotnet test FleetOps.slnx -m:1 --settings tests.runsettings --collect:"XPlat Code Coverage"` where workstation policy permits.

Latest verified suite: **60 API + 15 Application + 67 Domain + 23 Infrastructure = 165 passing cases**, zero failures/skips. Coverage files exist per project; no combined coverage percentage is claimed. The [CI workflow](.github/workflows/ci.yml) configures Release build/tests, snapshot validation, SQL artifact generation and runtime image build, with no deployment credentials or push/deploy step.

## Engineering decisions, performance and reliability

- Narrow repositories/stores isolate SQL details; EF DbContext provides the change-tracking/unit-of-work boundary. There is no generic repository framework.
- Domain transitions, application permissions and database constraints address different failure paths. Controllers are not the only authorization boundary.
- SQL rowversion backs HTTP ETags. Tests synchronize two actual writers before saving and verify one winner with no losing audit/record side effects.
- Async no-tracking projections, server-side filtering/paging, deterministic tie-breakers and query-oriented indexes bound read work. Count and page reads are not a shared snapshot.
- Liveness avoids SQL; readiness checks the worker and health schema. JSON request logs use route templates, statuses, durations and traces without recording bodies/tokens.
- Queue capacity, bounded retries, cancellation and rate limits constrain load. Production needs a trusted TLS ingress, persistent protected key storage and restricted SQL credentials.

In the November 20 local benchmark (10,000 assets; five warmups; 30 samples), the **same filtered page** measured median **4.29 ms with (Status, Name, Id)** versus **12.37 ms without that index**. P95 was 8.81/18.11 ms. These warm-cache local measurements are not an SLA or a production capacity claim. The separate paginated/unbounded comparison returns different payload sizes and is not an equivalent-work speedup. See [measurement method and results](docs/phases-6-8-verification.md#actual-query-measurements).

Decision records: [layered monolith](docs/decisions/0001-layered-monolith.md), [SQL persistence](docs/decisions/0002-sqlserver-persistence.md), [Identity/authorization](docs/decisions/0003-identity-authorization.md), [in-memory queue](docs/decisions/0004-bounded-health-queue.md), [deployment/verification](docs/decisions/0005-verification-and-deployment.md).

## Limits and planned improvements

Implemented code is not an assertion of production readiness. Accepted queue items can be lost on crash/restart/shutdown or exhausted retry; each replica has its own queue and limits. No durable broker, outbox/inbox acknowledgement protocol, client idempotency key, dead-letter store, or reading-retention job exists. Identity tickets are not JWT/OIDC tokens; refresh is reusable until expiry/revocation, with no MFA, recovery, per-device sessions or external SSO. Session validation adds database work per protected request.

There is no frontend, telemetry hardware connection, distributed cache, load/capacity certification, hosted CI success claim, or executed Azure rollout. The deployment YAML contains topology/secret placeholders. Older phase notes are historical checkpoints; the current source, this README and latest verification report take precedence.

Future work: durable delivery and failure/status tracking; explicit retention; equipment-specific threshold profiles; measured keyset paging/cache needs; external identity where required; a UI with a reviewed browser-authentication/CORS strategy; and an explicitly authorized deployment with concrete networking, key storage, backups and smoke checks. These are plans, not shipped features.

## Portfolio and learning

- [Portfolio notes](docs/portfolio.md): three evidence-based resume bullet candidates, demo/interview narrative and reviewable commit suggestions.
- [Implementation learning path](docs/learning/README.md): concept-by-concept code walks, TypeScript comparisons, recall questions, challenges and review protocol.
- [First lesson](docs/learning/lesson-01-assets-and-contracts.md): trace and recreate a real use case, then submit your attempt for review.
- [Phase 9–10 delivery notes](docs/phases-9-10.md): files, checks, decisions and remaining interactive work.

Existing local administrator password recovery: see [secure Development-only CLI](docs/local-administrator-recovery.md). Bootstrap never overwrites an existing administrator.

CI security gates, exact regression results, and Linux artifacts for the existing EC2 systemd/Kestrel service: see [CI security and release handoff](docs/ci-security-release.md). The workflow builds artifacts without deploying or applying migrations.

Manual verified-artifact SSH/SCP deployment for `/opt/fleetops-hardened`, including first-use prerequisites, health checks and application rollback: see [SSH deployment handoff](docs/ssh-deployment.md). OIDC/SSM and automatic database migrations are not used.

Import-first AWS infrastructure definitions, required console inventory and credential-free Terraform validation: see [Terraform adoption guide](infrastructure/terraform/README.md). No infrastructure has been imported or changed.
