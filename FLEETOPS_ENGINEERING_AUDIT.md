# FleetOps engineering and architecture audit

**Audit date:** December 1, 2026 (America/Chicago). **Scope:** the current working tree, including existing uncommitted/untracked Phases 6–10 work, not merely the last commit. **Mode:** inspection and existing verification commands only; no application edits, feature implementation, database migration application, dependency installation, service startup, or cloud provisioning.

## 1. Executive assessment

FleetOps is a functional, layered .NET 10 maintenance-management backend with a stronger correctness/security test foundation than a basic CRUD demonstration. It has real SQL Server mappings and constraints, domain lifecycle rules, application-level authorization, protected Identity bearer tickets, conditional HTTP writes, transactional records/audits, bounded background processing, Docker packaging and CI configuration.

It is **not yet an enterprise production platform**. Important operational guarantees remain absent or unvalidated: durable reading acceptance and failure tracking, a deployed and recoverable environment, production key/secret/network settings, operational telemetry/alerts, organization isolation if multiple customers share the system, and production-like capacity/recovery testing. The current queue advertises `durable=false`; its loss behavior is an explicit limitation, not a discovered promise of durable processing.

**No confirmed P0 vulnerability/correctness defect was established by this audit.** That is a scoped finding, not a penetration-test certification. P1 findings below are release gates for the proposed enterprise service; several depend on the business deciding its tenancy and delivery guarantees. Do not label missing Redis, microservices or Kubernetes as critical defects.

**Recommendation:** retain a single deployable application, stabilize the operational contract, and create one reproducible staging deployment before expanding the technology stack. AWS is the requested future direction; the repository currently contains only an Azure review template. Decide whether to retain SQL Server or deliberately migrate to PostgreSQL. Add durable processing when accepted readings must survive failures. Add Redis only after an identified, measured caching need.

### Evidence labels

- **V — verified:** source inspected, or command/result observed during this audit. A static observation is not automatically a reproduced runtime defect.
- **H — historical:** an existing report/artifact was inspected; its earlier execution was not repeated today.
- **R — recommendation:** proposed future work, not implemented behavior.
- **C — conditional:** priority depends on a product/deployment requirement explicitly stated here.
- **U — unverified:** unavailable environment, missing evidence, or a scenario not exercised.

Paths and line numbers refer to the working-tree versions inspected. References such as `path:20–30` identify the evidence span; line numbers will move after subsequent edits. No passwords, bearer/refresh tickets, connection-string values, private keys, or cloud credentials are reproduced here.

## 2. Verification performed and limits

### Current results

| Check | Observed result on audit date | Qualification |
| --- | --- | --- |
| `dotnet --version` | SDK **10.0.404** | Host SDK, not proof of the runtime inside a Docker image. |
| `dotnet build FleetOps.slnx --no-restore -m:1 -p:UseSharedCompilation=false` | **Passed: 0 warnings, 0 errors** | Uses existing restored assets; not a clean-clone restore verification. |
| Domain tests, no build/restore | **67 passed**, 0 failed/skipped | Actual native execution. |
| Application tests, no build/restore | **15 passed**, 0 failed/skipped | Actual native execution. |
| API filter `ApiExceptionHandlerTests OR HealthQueueTests` | **9 passed**, 0 failed/skipped | Docker-independent error/queue/worker checks only. |
| Infrastructure filter `TestDatabaseSafetyTests` | **7 passed**, 0 failed/skipped | Cleanup guard tests, not SQL persistence tests. |
| **Current executable subset total** | **98 passed**, 0 failed/skipped | Do not call this a complete 165-test rerun. |
| `./scripts/Test-InDocker.ps1 -Coverage` | **Blocked/exit 1 before tests** | Configured Docker Desktop Linux engine pipe unavailable. Did not start/reconfigure Docker or use the development database as a substitute. |
| EF `migrations has-pending-model-changes`, Infrastructure + API, no build | **Passed: no model changes since last migration** | Dummy design-only environment setting, restored afterward; no SQL connection or migration application. |
| Solution NuGet vulnerability listing, transitive, no restore, JSON | **Exit 0; no vulnerable packages reported** | Eight solution projects and existing restored dependency graph; not an OS/container/runtime-image security scan. |
| SqlDiagnostics tool vulnerability listing | **Exit 0; no vulnerable packages reported** | Tool is outside the solution; scanned separately. |
| Benchmarks tool vulnerability listing | **Could not complete: no host assets file** | Outside solution; did not restore/install dependencies merely to extend audit coverage. No clean bill of health is claimed for this graph. |

Native commands used `--no-build --no-restore`, TRX logging and `--results-directory artifacts/audit-2026-12-01`. Four TRX reports are retained there. API and infrastructure filters intentionally excluded SQL-container fixtures. Test execution emitted a `VSTEST_ARTIFACTS_DIRECTORY` fallback warning suggesting test-tooling modernization; the 98 selected tests still passed.

### Historical evidence, separately identified

**H:** `docs/phases-9-10.md` and four retained TRX files under `artifacts/test-results/12bca83a613b46b1b451e4023ce770d8/` record **165 passing cases**: 60 API, 15 Application, 67 Domain, 23 Infrastructure. The **67 Docker-dependent cases** outside today's 98-case selection were not rerun. This is an environment limitation, not 67 newly observed test failures and not 67 xUnit-reported skips.

**H:** `artifacts/benchmarks/queries.json` records a November 20, 2026 SQL benchmark with 10,000 assets, five warmups and 30 samples per scenario:

| Scenario | Rows returned | Median ms | P95 ms |
| --- | ---: | ---: | ---: |
| Unbounded tracked entity load | 10,000 | 170.19 | 222.73 |
| Actual paginated projected repository, including total count | 20 | 7.67 | 10.71 |
| Same filtered page with `(Status, Name, Id)` index | 20 | 4.29 | 8.81 |
| Same filtered page without that index | 20 | 12.37 | 18.11 |

The first two workloads return different data volumes. Their ratio is not an equal-work optimization result. The last pair is a controlled local index comparison, not a production SLA, throughput estimate, or general PostgreSQL finding. Timings were not rerun because Docker was unavailable. Coverage collectors exist, but no defensible combined percentage was calculated.

**U:** live API/SQL state, applied migrations in the development database, Docker image execution/scanning, Linux host configuration, GitHub workflow executions/branch protections, cloud accounts/resources, target networking, backups/restores, adversarial security tests, and sustained load were not verified in this audit. No remote repository or cloud credentials were accessed. Current tracked sensitive-file-name checks found the example environment file, not a tracked live environment/key file; this does not replace full history/secret scanning.

## 3. Repository inventory

Generated `bin`, `obj`, TestResults, artifacts, dependency caches, `.git` internals and private local configuration are excluded below. Migrations are source and are intentionally included.

```text
FleetOps/
  FleetOps.slnx
  README.md
  dotnet-tools.json
  tests.runsettings
  Dockerfile / Dockerfile.verify / Dockerfile.benchmarks
  compose.yaml / compose.api.yaml
  .github/workflows/ci.yml
  deployment/containerapp.template.yaml
  scripts/
    Use-LocalDatabase.ps1 / Get-MigrationStatus.ps1
    Initialize-Administrator.ps1 / Connect-FleetOps.ps1
    Test-InDocker.ps1 / Test-Assets.ps1
    Send-SimulatedReadings.ps1 / Measure-Queries.ps1
  src/
    FleetOps.Domain/
      Entities/ (Asset, Technician, WorkOrder, MaintenanceRecord,
                 AuditLog, EquipmentReading, EquipmentAlert)
      Enums/ / Validation/ / Exceptions/
    FleetOps.Application/
      Interfaces/ / Models/ / Security/ / Exceptions/ / Services/
    FleetOps.Infrastructure/
      Identity/
      Persistence/
        repositories, stores, context, factory, seeder, write mapping
        Migrations/ (three migrations, designers, model snapshot)
    FleetOps.Api/
      Controllers/ / Contracts/ / Errors/ / Http/ / Security/ / Health/
      Program.cs / appsettings*.json / Properties/launchSettings.json
      FleetOps.Api.http / FleetOps.Maintenance.http
  tests/
    FleetOps.Domain.Tests/
    FleetOps.Application.Tests/
    FleetOps.Infrastructure.Tests/
    FleetOps.Api.Tests/
    Shared/SqlTestDatabase.cs
  tools/
    FleetOps.SqlDiagnostics/ (Program, factory comparison)
    FleetOps.Benchmarks/ (isolated SQL query measurements)
  docs/
    phase-1-architecture.md through phase-8-deployment.md
    phases-6-8-verification.md / phases-9-10.md
    api-usage.md / portfolio.md / sql-server-connection-diagnosis.md
    decisions/ (ADRs 0001–0005)
    learning/ (five concept chapters, entry point, initial exercise)
```

### All projects and responsibilities

| Project | Responsibility | Dependency/lifetime observations |
| --- | --- | --- |
| `src/FleetOps.Domain` | Business state, validation, transitions, readings/alert evaluation | No EF, HTTP or external package dependency. Mostly private setters; domain methods preserve invariants. |
| `src/FleetOps.Application` | Use cases, permission checks, query/DTO models and persistence/actor contracts | References Domain. No DbContext/SQL provider dependency. |
| `src/FleetOps.Infrastructure` | EF SQL Server implementation, Identity user/admin/claims, schema and design-time context | References Application and uses Domain through it. Context shared across workflows; provider-specific details intentionally here. |
| `src/FleetOps.Api` | HTTP adaptation, composition, policies, logs, transport security, health worker/probes | References all three projects. Infrastructure access at composition is appropriate; AuthController also directly uses Identity infrastructure/framework types. |
| Four `tests/FleetOps.*.Tests` | Domain rules, query validation, actual HTTP/Identity and SQL persistence checks | API/Infrastructure link the shared test database source. xUnit; fixtures do not use development configuration. |
| `tools/FleetOps.SqlDiagnostics` | Non-mutating SqlClient/factory diagnostics with secret suppression | Outside the solution and normal CI build list; separately scanned for dependency advisories. SQL stages are inferred, not exposed as separate SqlClient handshake APIs. |
| `tools/FleetOps.Benchmarks` | Disposable real-SQL measurements and one-index comparison | Outside solution; CI explicitly compiles it. Shares test-database helper. Drops an index only in its generated owned database. |

All ten projects target net10.0. The solution includes four application and four test projects, not the two tools. Dependencies include EF/ASP.NET packages 10.0.15, Testcontainers.MsSql 4.17.0, xUnit 2.9.3, Microsoft.NET.Test.Sdk 17.14.1 and Coverlet 6.0.4. Package versions alone establish neither vulnerability nor production compatibility; see scan scope above.

## 4. Architecture and separation of concerns

### Implemented patterns and strengths

- **V:** layered monolith with dependency inversion. Application owns interfaces; Infrastructure supplies implementations. Domain is framework-independent. API composition references Infrastructure rather than forcing controllers to construct stores (`src/FleetOps.Api/Program.cs:18–69`; project reference sections).
- **V:** focused repository/workflow stores, not a generic CRUD framework. `IAssetRepository` encapsulates asset reads/writes/transitions; `IMaintenanceStore` stages order/record changes; `IHealthReadingStore` persists readings/alerts.
- **V:** EF DbContext acts as a unit of work. No redundant custom unit-of-work service exists. Completion adds order/record/audits before one save.
- **V:** constructor injection and scoped SQL/application services. Queue, clock and worker state are singleton; worker uses `CreateAsyncScope()` for each attempt, avoiding a captured request context (`src/FleetOps.Api/Health/HealthReadingWorker.cs:13–29`).
- **V:** policy checks at HTTP **and** application boundaries. Ownership-filtered queries are composed before count/paging. Business state transitions live in entities.
- **V:** DTO projections on primary business reads, strict ETag parsing, centralized ProblemDetails mapping, test-only synchronization for real database races.

### Coupling and debt

This is suitable as the foundation for a **modular monolith**, but currently better described as a layered monolith with recognizable capabilities, not enforced autonomous modules. One context, schema, deployment and composition root couple accounts, assets, maintenance and health. There are no module-owned schemas/contracts or dependency tests preventing cross-module table access. Improve boundaries incrementally; do not split into microservices simply because there are four assemblies.

Specific debt: health API responses expose domain entities (`src/FleetOps.Api/Controllers/HealthReadingsController.cs:28,35–37`); AuthController depends directly on FleetOpsUser/Identity; `IMaintenanceStore.ExpectVersion(object)` plus string property names is type-fragile (`src/FleetOps.Application/Interfaces/IMaintenanceStore.cs:16`; `src/FleetOps.Infrastructure/Persistence/EfMaintenanceStore.cs:80–88`); Asset/Technician/WorkOrder APIs use interfaces while HealthReadingService is injected concretely (a consistency tradeoff, not inherently a defect); `MaintenanceQuery` combines technician/order fields and a boolean validation mode (`src/FleetOps.Application/Models/MaintenanceModels.cs:16–29`); asset persistence duplicates conflict mapping already available in PersistenceWrites (`src/FleetOps.Infrastructure/Persistence/EfAssetRepository.cs:94–105`).

No blanket abstraction rewrite is justified. Prefer typed concurrency contracts, dedicated response models and clearer capability boundaries when those areas change. Domain clock usage is mixed: health service receives TimeProvider, but entity/audit timestamps and dashboard overdue checks call UtcNow directly. That complicates deterministic temporal tests and clock-skew policy; it is not proof of a current failure.

## 5. Backend implementation

### Endpoint inventory and access

**Staff:** Administrator, Supervisor, Technician. **Operations:** Administrator or Supervisor. For work orders, a Technician is additionally restricted to their explicit assignment. All paths below are current source routes, not future plans.

| Controller / evidence | Routes and behavior |
| --- | --- |
| `src/FleetOps.Api/Controllers/AssetsController.cs:21–64` | GET list/item (Staff); POST create, PUT details, DELETE (Admin); POST `/{id}/maintenance`, `/return-to-service` (Operations), `/retire` (Admin). Create 201 + Location/ETag; updates/transitions/deletion 204; resource mutations require If-Match. |
| `src/FleetOps.Api/Controllers/TechniciansController.cs:20–47` | GET list/item (Operations); POST create, PUT update (Admin). Create 201; edit 200 + ETag. No delete/capacity planner endpoint. |
| `src/FleetOps.Api/Controllers/WorkOrdersController.cs:20–58` | GET list/item (scoped Staff), POST create/PUT details (Operations), POST `/{id}/assign` and `/cancel` (Operations), `/start` and `/complete` (scoped Staff). Create 201; other successful changes 200 + updated ETag. No self-claim endpoint. |
| `src/FleetOps.Api/Controllers/DashboardController.cs:8–15` | GET `/api/dashboard/summary`, Operations only. Aggregate status and overdue counts. |
| `src/FleetOps.Api/Controllers/AuthController.cs:18–70` | POST login/refresh (anonymous validation/rate limits), GET me, POST logout/change-password (authenticated). Opaque tickets; no public registration. Logout revokes the account's sessions through stamp change. |
| `src/FleetOps.Api/Controllers/UsersController.cs:9–38` | Admin GET list/item, POST create, PUT `/{id}/access`, POST `/{id}/reset-password`. No public account-management access. |
| `src/FleetOps.Api/Controllers/HealthReadingsController.cs:17–37` | POST `/api/health-readings` (Operations, limited), GET `/{id}` persisted reading (Staff); GET `/api/equipment-alerts` (Staff, optional asset filter/paging). POST 202 with durable=false, or 503 on rejection. |
| `src/FleetOps.Api/Program.cs:109–139` | Anonymous `/health/live` and `/health/ready`; OpenAPI/Scalar only in Development. Production HTTP exception is restricted to the probe paths. |

### Services and domain rules

AssetService authorizes role and delegates reads/conditional writes. Asset enforces required trimmed name/serial, maximum lengths, Operational/Maintenance/Retired transitions and retirement immutability. `src/FleetOps.Domain/Entities/Assets.cs:19–60` validates all proposed edit fields before assignment, preserving failure atomicity.

MaintenanceService validates operations roles, checks active asset existence for creation/assignment/start, applies current-row expectations, and verifies technician ownership (`src/FleetOps.Application/Services/MaintenanceService.cs:42–130`). WorkOrder supports Open → Assigned → InProgress → Completed and nonterminal cancellation. Assignment requires Available technician; completed/cancelled orders reject edits/transitions (`src/FleetOps.Domain/Entities/WorkOrder.cs:34–81`). Availability is manually managed, not automatic scheduling or an exclusive one-order limit. Completion creates one record; it does not make a technician Available or automatically change asset status. These are current semantics, not missing behavior unless product requirements demand them.

HealthReadingService authorizes ingestion, validates a reading and asset, then uses TryEnqueue. Measurement bounds: finite temperature −100..250, vibration 0..1000; recorded time within previous 24h/next 5min relative to submission (`src/FleetOps.Domain/Entities/EquipmentReading.cs:17–29`). Worker evaluates strict exceeded thresholds and stores both normal/abnormal readings, zero to two alerts and audits. Alerts capture the applied threshold; limits are global options, not per-equipment profiles. Reading GET 404 cannot distinguish unknown, pending, failed or lost acceptance.

UserAdministration handles validated role/mapping changes and explicit account audits. Admin creation/reset/access operations use transactions; access changes use Serializable and protect the last enabled administrator. Conflicts/deadlocks become 409 for caller-controlled reconciliation. It rejects changing one's own access/resetting one's own password through management endpoints. IdentityBootstrap is an explicit CLI-only operation, requires external credentials, checks for an existing administrator and does not apply migrations.

### DTOs, validation, query and error behavior

- **V:** ApiController/DataAnnotations handle required/length/enum/range/email validation; nonempty-GUID attributes cover IDs. Health JSON properties use JsonRequired, preventing an omitted numeric field silently becoming zero (`src/FleetOps.Api/Contracts/MaintenanceContracts.cs:6–65`; `src/FleetOps.Api/Controllers/HealthReadingsController.cs:11–15`). Domain validation and SQL constraints are additional boundaries.
- **V:** numeric enum JSON and Base64 rowversion fields. Assets, technicians, orders/users use response records. Health returns persisted domain objects and includes SubmittedBy; Staff can read all readings/alerts in the current single-organization model.
- **V:** asset/technician/order search and enum filters, sort-field allowlists, stable ID tie-breakers, pageSize 1–100 and page 1–1,000,000. User lists are paged; alerts have optional asset filter and fixed recordedAt-descending/ID order.
- **V:** no-tracking projections and async materialization. List count/page queries are separate and not snapshot-consistent; concurrent writes can make metadata/page temporarily disagree. Contains search and deep offsets are scalability limits, not SQL injection: values are composed through EF expression parameters and sort choices are allowlisted.
- **V:** ArgumentException→400, AccessDenied→403, missing→404, domain/unique/FK conflict→409, stale→412, missing version→428, queue unavailable→503; auth/rate endpoints provide 401/429; unsupported media type is framework 415. Unknown failures use generic 500 detail (`src/FleetOps.Api/Errors/ApiExceptionHandler.cs:13–36`). Some expected exceptions deliberately carry safe client messages.
- **V:** main stores propagate CancellationToken to EF; worker passes shutdown cancellation and delay tokens. Identity UserManager/SignInManager calls generally lack token overloads, so account paths do not have end-to-end request cancellation. Bootstrap also omits cancellation. Do not claim every async path is fully cancellable.
- **V:** RequiredConnection rejects missing values but does not centrally validate all production settings; runtime reads IConfiguration whereas the design factory reads a single process variable (`src/FleetOps.Api/Program.cs:67–72,143–144`; `src/FleetOps.Infrastructure/Persistence/FleetOpsDbContextFactory.cs:9–22`). No .env auto-loader exists inside the API/factory; the PowerShell helper populates the environment.

### Capability status

| Capability | State | Evidence / boundary |
| --- | --- | --- |
| Asset CRUD/lifecycle, technician maintenance | Implemented | Controllers, services, entities, real SQL stores. |
| Work-order assignment/start/completion/cancellation/history | Implemented | State machine, maintenance record and atomic audits. |
| Authentication, roles, assignment ownership, revocation | Implemented | Identity + application and HTTP checks; enhanced enterprise identity remains partial. |
| Paging/filtering/sorting/conditional HTTP updates | Implemented | Bounded queries and ETags; not cursor paging. |
| Dashboard counts | Implemented | SQL aggregates; no cache or streaming UI. |
| Health readings/alerts | Partially production-ready | Implemented async feature; volatile acceptance, no durable status/DLQ/client idempotency. |
| Organization isolation / tenancy | Missing | No organization entity/key/claims/query boundary. Single shared organization model. |
| Inventory hierarchy/sites, parts/costs, scheduling, attachments, notifications, approvals | Missing | Product extensions, not assumed existing requirements or mandatory for initial deployment. |
| API versioning/contract evolution | Partial | OpenAPI + examples; no explicit public version/evolution policy, health domain leakage. |
| Audit/compliance trail | Partial | Transactional action metadata and user-management logs; not full security event history/immutable archive. |
| Production hosting/recovery/observability | Partial/missing | Packaging and probes exist; infrastructure, operational policies and drills do not. |

## 6. Database engineering

### Provider, schema and constraints

**V:** SQL Server via UseSqlServer and SqlClient; not PostgreSQL. Scoped DbContext/pooled SqlClient connections use normal EF open/close/disposal, not a manually retained singleton connection. No lazy-loading proxies or navigation-driven loops suggesting an obvious classic N+1 were found. Exact SQL plans/query counts under load were not captured today.

| Table/group | Keys, relationships and integrity |
| --- | --- |
| Assets | GUID PK; unique SerialNumber; required bounded text, enum/timestamp checks; SQL rowversion. |
| Technicians | GUID PK; unique Email; required bounded text, availability check; rowversion. |
| WorkOrders | GUID PK; required Asset FK, optional AssignedTechnician FK, restricted deletion; status/priority/text/due/completion/assignment checks; rowversion. |
| MaintenanceRecords | GUID PK; unique WorkOrder FK creates at most one record; nonempty bounded notes; restricted deletion. |
| EquipmentReadings | GUID PK; Asset FK restricted; bounded temperature/vibration SQL checks; bounded required SubmittedBy. Domain supplies stronger timestamp/text validation. |
| EquipmentAlerts | GUID PK; Reading and Asset FKs restricted; unique `(ReadingId, Metric)`; metric and observed>threshold checks. No composite FK enforces that Alert.AssetId matches its Reading.AssetId. Normal constructor does maintain that relationship. |
| AuditLogs | GUID PK; entity ID/type, actor, action/time; action/text checks. Polymorphic entity ID and actor identifiers are not enforced FKs; audits can survive entity deletion. |
| ASP.NET Identity | Users/roles/join/claims/login/token tables; optional Technician mapping restricted and unique when nonnull; normalized email unique when nonnull. API enforces exactly one known business role; arbitrary out-of-band SQL can violate application assumptions. |

`src/FleetOps.Infrastructure/Persistence/FleetOpsDbContext.cs:24–129` centralizes mapping. SQL collation is case-insensitive Latin1_General_100_CI_AS_SC. Migration sources: `20261119155841_InitialPersistence`, `20261119191404_AddIdentityAccounts`, `20261120165658_AddEquipmentHealth`. Snapshot matches current model according to the offline check. This says nothing about which migrations are applied to a live database; that was not queried.

### Index coverage and query costs

Assets: unique serial; `(Name,Id)`, `(Status,Name,Id)`, `(CreatedAt,Id)`. Technicians: unique email and `(Availability,Name)`. Orders: `(AssetId,Status)`, `(AssignedTechnicianId,Status)`, `(Status,DueDate)`, `(Priority,CreatedAt)`. Records: unique WorkOrderId. Readings: `(AssetId,RecordedAt,Id)`. Alerts: unique `(ReadingId,Metric)`, and asset/time/ID plus global time/ID indexes with descending recordedAt ordering. Audits: entity/type/time and global time.

These are meaningful initial indexes, not evidence every filter/sort is covered. Some order/technician sorts may still require a sort because their ID tie-breaker/order differs from available indexes. Substring OR searches may scan; deep OFFSET and total COUNT become expensive. The dashboard issues three grouped aggregate queries plus overdue count (`src/FleetOps.Infrastructure/Persistence/EfMaintenanceStore.cs:92–104`). Session validation adds account reads on protected requests, and `/auth/me` performs additional account/role reads. A correlated record/role projection is not automatically an N+1 client loop; inspect generated SQL and plans before replacing it.

### Transactions, concurrency and consistency

**V:** Work-order save stages the order, completion record and audits in one DbContext.SaveChanges transaction; SQL failure rolls back the batch. User management uses explicit transactions because Identity calls can save independently; Serializable protects concurrent admin demotion. Persistence writes map SQL unique/FK/check errors and optimistic concurrency to safe conflicts. Health saves are also atomic.

**V:** versioned asset/technician/order mutations require an 8-byte canonical strong ETag and compare/set the original SQL rowversion. The database predicate protects races after a successful precheck. This protection is per updated row, not automatically across every related entity. Changing asset retirement or technician availability between the eligibility read and the order save is not guarded by a cross-entity transaction/version predicate. This is an identified race risk requiring a product rule and concurrency test, not a reproduced exploit today.

**V:** internal reading retries check existing Id before insert, which supports a repeated attempt after an ambiguous commit. There is no durable inbox, payload comparison, producer idempotency key or concurrent multi-consumer dedupe protocol. One current in-process reader limits concurrency, but it does not create a broker-ready exactly-once guarantee.

No EF EnableRetryOnFailure is configured. A global retry toggle must not be added blindly: explicit Identity transactions and ambiguous commits need execution-strategy/idempotency design. SQL connection establishment retry settings supplied by a connection configuration are not equivalent to retrying complete business transactions.

### PostgreSQL implications

The requested PostgreSQL roadmap is **R**, not an audit finding that PostgreSQL already exists or is necessarily faster. Migration must address UseSqlServer/SqlClient, SQL-specific check syntax/functions/identifiers, collation/case-insensitive uniqueness, filtered indexes, provider exceptions, migrations, tests and concurrency encoding. Current HTTP/application checks hardcode eight-byte versions (`src/FleetOps.Api/Http/EntityTags.cs:15–16`; `src/FleetOps.Infrastructure/Persistence/EfMaintenanceStore.cs:82`; AssetService version validation). Npgsql supports PostgreSQL xmin concurrency via a uint mapping; it is not a drop-in replacement for the current byte-array contract. Preserve/explicitly evolve opaque ETag semantics and test actual provider behavior. See [Npgsql concurrency guidance](https://www.npgsql.org/efcore/modeling/concurrency.html).

Retain SQL Server for the fastest safe deployment unless a separate cost/licensing/platform/data-ownership decision justifies migration. If PostgreSQL is selected, create provider-specific migrations and compare equivalent workloads using EXPLAIN (ANALYZE, BUFFERS), query statistics, representative data and actual restore tests. Do not point SQL Server migration history at PostgreSQL or maintain two production providers without a demonstrated need.

## 7. Security assessment

### Verified controls

Identity performs password hashing/validation, role membership, lockout and protected-ticket handling. Access and refresh lifetimes are 15 minutes/24 hours. Five failed passwords trigger five-minute lockout; credential endpoints limit 20 requests per IP per minute (`src/FleetOps.Api/Security/SecurityConfiguration.cs:21–36,66–68`). Refresh unprotects/validates expiry and current account stamp/state; protected requests revalidate enabled/lockout/stamp before authorization (`src/FleetOps.Api/Controllers/AuthController.cs:33–45`; `src/FleetOps.Api/Security/ValidateSessionMiddleware.cs:10–23`). Role/mapping/password/logout changes revoke subsequent use of old tickets; in-flight requests are not cancelled. No bespoke JWT signing/password hashing implementation or public registration exists.

HTTP policies are backed by application checks. Technician linkage comes from trusted server claims and a unique database mapping, not arbitrary body/header values. Work-order ownership is checked before returning/updating an item; query scope is applied before counts/paging. Admin changes protect the last enabled administrator and reject self-access management. These are important strengths, not proof against every race/out-of-band database change.

Production enforces HTTPS for business requests and processes only one trusted forwarded hop, using explicit proxy/network allowlists plus framework loopback defaults. It does not clear trust lists to accept every proxy. TLS is expected at ingress, not inside the image. Wrong ingress configuration can still prevent access or undermine intended controls; actual deployed topology was not tested today.

Input binding/length/range/enum/domain validation is substantive. EF query parameterization and sort allowlists reduce SQL injection exposure. No application path was found interpolating untrusted values into raw SQL; raw SQL in persistence tests/benchmarks is controlled diagnostic code. Fixed bounds are not a substitute for ingress body/time/concurrency budgets under adversarial load.

### Risks and priorities

| Risk | Severity / priority | Assessment |
| --- | --- | --- |
| Multiple organizations sharing global tables/roles | **High, conditional P1** | No tenant boundary exists. Not a current single-organization authorization bypass; unsafe to market as isolated multi-tenant service. F01. |
| Nonpersistent/unprotected production keyring or excessive runtime DB privileges | **High deployment risk, P1** | Source allows filesystem persistence, but deployment-specific storage protection, least privilege and recovery are not verified. F03/F04. |
| Loss of accepted readings | **High correctness/business risk, P1 if durable acceptance required** | 202 explicitly advertises nondurability. No concealed guarantee was found; enterprise SLA still needs a decision/upgrade. F02. |
| Incomplete operator/security event history | **Medium, P2** | Business audits and account-management changes exist, but login failures, logout/password changes and bootstrap lack an equivalent structured security-event trail. F09. |
| Authentication/anti-abuse scope | **Medium, P2** | No MFA/federation/recovery/per-device revocation; refresh tickets reusable until expiry/stamp invalidation. Rate limits are per-process and cover only selected endpoints. F10. |
| API and probe resource exhaustion | **Medium, P2** | No explicit global/edge concurrency/query budget; anonymous readiness performs SQL; list offsets can be deep. No attack was run. F10/F11. |
| Dependency/supply-chain maintenance | **Medium process risk, P1/P2** | No known NuGet vulnerabilities reported for scanned restored projects, but benchmark graph/image OS packages not scanned; action refs are mutable major tags; no automated audit/secret/image gates. F05/F14. |
| CORS | **Not a confirmed vulnerability** | No AddCors/UseCors. Cross-origin browser access is not enabled; this is not equivalent to authentication or network isolation. An explicitly allowed-origin policy is needed if a separate browser frontend is introduced; do not add wildcard credentialed CORS. F13. |
| Default host/configuration acceptance | **Medium deployment risk, P1** | AllowedHosts remains permissive in base settings; the Azure placeholder expects an override. Validate production settings rather than assuming local defaults are safe. F03. |

Secrets are externally configured; live environment values were intentionally not inspected or copied. `.env`/key directories are ignored and Docker context excludes common local secrets. Those are prevention controls, not evidence every secret in Git history is clean. No history-wide secret scanner or container-vulnerability scanner was installed/run. Diagnostics deliberately suppress secret/raw provider messages. Request logs use route templates rather than raw URLs/bodies, but unexpected-error logs retain exceptions; production log access, retention and redaction policy must be verified.

Audit rows participate in normal EF writes, including reading/alert saves; explicit user-management audit rows supplement them. They contain action metadata, not property-level before/after values or a cryptographically protected immutable ledger. Raw SQL/bulk operations bypass the hook. Background ActorId is system while SubmittedBy retains the submitter ID. There is no organization ID, public audit endpoint, audit retention/export or tamper-resistant archive.

## 8. Tests, maintainability and missing verification

### Existing behavioral coverage (source inspected; SQL execution historical)

| Area | Existing tests / evidence |
| --- | --- |
| Asset rules | AssetTests/AssetRulesTests: construction/normalization/limits, transitions, retirement and failed edits. |
| Work-order rules | WorkOrderTests/WorkOrderTransitionTests: assignment availability, all state/operation combinations, notes/due dates and nonmutation on failure. |
| Technician/reading validation | TechnicianTests/EquipmentReadingTests: fields/email/availability, normalization, finite bounds, timestamp windows and strict thresholds. |
| Application query contracts | AssetQueryTests/MaintenanceQueryTests: filters, sorts, enum/ID/search and paging bounds. Direct SQL application-scope test also exercises authorization without controller policies. |
| HTTP assets/maintenance | MaintenanceApiTests and Assets partial: CRUD, Location/ETags, malformed requests, statuses, uniqueness, lifecycle, pagination/filter/sort/dashboard and terminal-state effects. |
| Identity/authorization | SecurityApiTests: anonymous/forged/expired tokens, lockout/limits, role boundaries, technician ownership/spoofing, account/mapping validation, disable/role/password/reset/logout revocation, relinking and concurrent admin demotions. |
| Concurrent commits | ConcurrentWriteGate plus HTTP assignment/completion races; fresh-context persisted winner and audit/record checks. SQL contexts also test stale updates/deletes and competing assignments. |
| SQL integrity/atomicity | SqlPersistenceTests: migrations/seed repeatability, uniqueness/collation/FKs/checks, cross-context persistence, audits, explicit rollback, failed completion, query/write cancellation. |
| Health and operation | HealthQueueTests and Health partials: bound/rejection/cancellation, retry/continuation, real worker persistence, alert paging, 503/429, roles, schema-aware readiness and trusted/untrusted forwarded HTTPS. |
| Internal deduplication | SQL health tests: repeated committed reading does not duplicate alerts/audits; forced alert-constraint failure rolls back reading and audits. |
| Cleanup safety | TestDatabaseSafetyTests deny unrelated/malformed database names; SqlTestDatabase generates per-test names and deletes only owned databases. |

The suite avoids an in-memory EF substitute for SQL behavior. Narrow doubles are used to schedule worker failures or queue refusal; they are not presented as transaction/provider verification. Test accounts use real Identity login/tickets. Readability is generally good, but larger partial fixture classes, source-linked helper coupling, inconsistent constructor/style organization, mixed clock sources and string-based concurrency reflection are maintainability debt, not reasons for a rewrite.

### Critical tests to add before stronger claims

1. **Tenancy if selected:** organization A/B list/detail/write/relationship/role/queue/cache isolation, including forged tenant selectors; no tests can establish this now because the model lacks tenants.
2. **Durable acceptance:** process kill after acceptance, restart/replay, ambiguous response/commit, duplicate IDs/payload mismatch, poison messages, broker outage and recovery; no acknowledgement before durable storage.
3. **Cross-entity concurrency:** asset retirement versus order create/assign/start, availability edit versus assignment, relevant user access versioning; define the desired commit-time semantics first.
4. **Deployment/security:** persistent keyring across replacement/revision, retained decryption keys, real ingress chain/Host filtering, least-privilege SQL login with separate migrator, malicious forwarded headers from external topology, invalid Production configuration fails closed.
5. **Recovery/migrations:** restore database and keyring to a separate environment, migration from representative previous-release data, forward/backward application compatibility and failed rollout recovery. Existing fresh test migrations do not establish these.
6. **Capacity/operability:** sustained mixed authenticated load, DB/session lookup cost, connection saturation, worker backlog/poison handling, memory limits, cancellation/disconnects, readiness under outage and alert triggering. Local query medians do not cover this.
7. **Contract/edge cases:** health response/schema versioning, current-options startup failures, security event/redaction checks, alert/reading asset consistency through future imports, and provider-specific SQL/ETag tests if migrating.

Docker unavailability prevents rerunning existing integration tests now. Do not remove/skip them permanently or replace SQL Server with SQLite to make the audit appear green. The native tooling warning should be addressed as maintenance with a verified supported test-SDK update, not suppressed without understanding it.

## 9. Production readiness checklist

States below mean repository capability, not that a live environment has been validated. **Necessary** means required for the stated production contract; optional/premature items should not block an honest single-organization local demonstration.

| Capability | Current state / evidence | Need and next action |
| --- | --- | --- |
| Docker runtime | Implemented, non-root multistage pinned images (`Dockerfile:1–13`) | Necessary for chosen container route; rebuild/scan/smoke-test in a reachable Docker/staging environment. |
| Compose | SQL Developer/loopback volume and optional Development API overlay | Necessary for repeatable local dependencies, not a production topology. Developer edition is not a production database plan. |
| Environment configuration | Implemented; validated health options and required DB setting | Necessary; add validated Production topology/security settings and secure secret delivery. |
| Health checks | Liveness/readiness implemented (`src/FleetOps.Api/Program.cs:138–139`; ReadinessCheck) | Necessary. Add deployed checks/alerts; readiness checks one health table, not complete schema/Identity permissions or migration version. |
| Structured logs | JSON route/status/duration/trace plus worker IDs | Necessary foundation; collection, retention, access control, useful failure classification and alerts remain missing. |
| Metrics / distributed tracing | No OTel registration, custom Meter/ActivitySource/export pipeline | Metrics/error/backlog alerting necessary for operation; richer distributed tracing P2 as component boundaries expand. A trace string in a log is not a tracing backend. |
| Redis | Missing | Optional/P3 until measured repeated-query need and invalidation/security design exist. |
| Background workers | Hosted health worker implemented | Existing functionality; lifecycle/cancellation tested, no independent worker deployment required yet. |
| Message queue | Bounded in-memory Channel only | Adequate for explicitly lossy simulation; durable store/broker necessary for durable enterprise intake. |
| Retries / idempotency | Bounded fresh-scope worker retries; existing-ID check | Partial. Missing transient taxonomy/jitter, public idempotency, durable acknowledgement/replay/DLQ. |
| Graceful shutdown | Closes writer/cancels worker; Compose 30s grace | Partial. Not a guaranteed drain; durable work recovery is required before relying on rollout continuity. |
| CI | GitHub build/test/schema/image/artifact workflow configured | Necessary; run on GitHub and require successful checks. No observed hosted-run evidence in this audit. |
| CD | Missing | Controlled staged deployment, approval, smoke/rollback necessary before operating a service; fully autonomous production CD optional. |
| Linux | Linux runtime image and historical Linux test artifacts | Partially supported. No hardened host/service, resource/patch policy, Linux operator scripts or current deployment proof. |
| AWS | No AWS SDK/hosting configuration/infra code found | Future target, not currently implemented. Requires explicit approval and a scoped environment design. |
| Infrastructure as code | Azure YAML placeholder, no Terraform | Placeholder is not provisioned infrastructure. Terraform useful/necessary for repeatable approved AWS resources; unnecessary to provision now for an audit. |
| Backups/recovery | Narrative advice; no implemented schedule/restore drill | Necessary for production business data and ticket-key continuity; define RPO/RTO and prove restoration. |
| Query benchmarks | Isolated local tool/results | Useful evidence; not load/capacity certification. |
| Load/failure testing | No k6 suite/recorded mixed-load or recovery drills | Needed before traffic/reliability promises; start small and measured. |
| Tenancy | No organization isolation | Necessary only for shared multi-customer deployment; isolate one organization per environment until implemented. |
| Operational resilience/HA | No demonstrated failover or multi-instance strategy | Recovery necessary; multi-AZ/replicas/advanced HA conditional on SLO/cost, not day-one checkbox features. |

## 10. Architecture diagrams

The first four diagrams describe **current source**, not proof that the processes are presently running. The fifth is explicitly proposed future AWS architecture and is not deployed.

### 10.1 Current system context

```mermaid
flowchart LR
    OPS["Administrator / supervisor clients"] --> API["FleetOps API and hosted worker"]
    TECH["Technician clients: own work orders"] --> API
    SIM["Explicit PowerShell reading simulator"] --> API
    API --> SQL[("SQL Server: business data, Identity, audits")]
    API --> KEYS["Data Protection key files: persistence depends on deployment"]
    TEST["xUnit / WebApplicationFactory"] --> TESTSQL[("Disposable SQL Server Testcontainers")]
    CI["Configured GitHub verification workflow"] -.-> TEST
```

### 10.2 Current components and dependency direction

```mermaid
flowchart TB
    subgraph DEP["Compile-time project references"]
      API["Api: controllers, composition, hosted worker"] --> APP["Application: services and contracts"]
      API --> INFRA["Infrastructure: EF and Identity"]
      API --> DOMAIN["Domain: invariants and entities"]
      INFRA --> APP
      APP --> DOMAIN
    end
    subgraph RUN["Runtime health processing in the same API process"]
      HTTP["Health POST"] --> SERVICE["Authorized health service"]
      SERVICE --> CH["Bounded Channel"]
      CH --> BG["BackgroundService"]
      BG --> SCOPE["Fresh scope and EF store per attempt"]
      SCOPE --> DB[("SQL Server")]
    end
```

Infrastructure uses domain types through its Application reference. Assembly arrows do not imply that SQL/HTTP concerns exist in Domain, or that business modules are independently deployable.

### 10.3 Current database ERD

```mermaid
erDiagram
    Assets ||--o{ WorkOrders : contains
    Technicians o|--o{ WorkOrders : assigned_to
    WorkOrders ||--o| MaintenanceRecords : completion
    Technicians o|--o| AspNetUsers : optional_account_mapping
    AspNetUsers ||--o{ AspNetUserRoles : memberships
    AspNetRoles ||--o{ AspNetUserRoles : memberships
    Assets ||--o{ EquipmentReadings : receives
    EquipmentReadings ||--o{ EquipmentAlerts : produces
    Assets ||--o{ EquipmentAlerts : concerns
    Assets {
      guid Id PK
      string SerialNumber UK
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
      bytes RowVersion
    }
    MaintenanceRecords {
      guid Id PK
      guid WorkOrderId FK, UK
      string Notes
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
      double Threshold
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
    AuditLogs {
      guid Id PK
      guid EntityId
      string EntityType
      string Action
      string ActorId
      datetimeoffset Timestamp
    }
```

Selected columns only; Identity auxiliary claims/logins/tokens and migration-history table omitted. Optional mapping/assignment values are nullable; nonnull user technician/email uniqueness is filtered. Alert `(ReadingId, Metric)` uniqueness is composite, not depicted as independent field uniqueness. Audit and submitter IDs are not enforced relational links.

### 10.4 Current conditional mutation lifecycle

```mermaid
sequenceDiagram
    participant C as Client
    participant M as API middleware
    participant H as Controller
    participant A as Application service
    participant S as EF store / DbContext
    participant D as SQL Server
    C->>M: HTTPS request, bearer ticket, If-Match
    M->>M: Trusted proxy / authentication / selected limits
    M->>D: Validate current account stamp and state
    D-->>M: Account state
    M->>H: Authorized route, bound and validated request
    H->>H: Parse canonical ETag
    H->>A: Use case with actor, expected version, cancellation
    A->>S: Load row and scope/eligibility checks
    S->>D: Read current state
    D-->>S: Row and current version
    A->>A: Domain transition / record staging
    A->>S: Save staged changes
    S->>D: Transactional conditional update, records and audits
    alt Expected rowversion still matches
      D-->>S: Commit and fresh rowversion
      S-->>A: Persisted result
      A-->>H: Application response
      H-->>C: 200 or 204, appropriate ETag contract
    else Concurrent change or constraint conflict
      D-->>S: Conflict and rollback
      S-->>M: Mapped application exception
      M-->>C: ProblemDetails 412 or 409
    end
```

This is a representative protected business mutation, not the anonymous login or queued-reading lifecycle. Controller actions may short-circuit earlier on authentication, authorization, binding, missing version or missing row.

### 10.5 Proposed future AWS production architecture — NOT IMPLEMENTED

```mermaid
flowchart TB
    CLIENT["Clients"] --> DNS["Public DNS and certificate configuration"]
    DNS --> EDGE
    subgraph VPC["Proposed AWS VPC"]
      subgraph INGRESS["Public ingress subnets"]
        EDGE["TLS application load balancer"]
      end
      EDGE --> PROXY["Restricted reverse proxy when needed"]
      subgraph APPNET["Private application subnet"]
        PROXY --> API["EC2: non-root FleetOps container, instance role"]
        API --> OUTBOX["Durable acceptance / outbox dispatcher"]
        WORKER["Health consumer: same codebase, separate lifecycle if justified"]
      end
      subgraph DATANET["Private database subnet group"]
        DB[("RDS: selected SQL Server or deliberately migrated PostgreSQL")]
      end
      API --> DB
      OUTBOX --> DB
      WORKER --> DB
      CACHE["Optional Redis after measured benefit"]
      API -.-> CACHE
    end
    OUTBOX --> SQS["SQS and dead-letter queue"]
    SQS --> WORKER
    API --> SECRETS["Secrets Manager / protected shared key storage"]
    WORKER --> SECRETS
    API --> OTEL["OpenTelemetry collector / monitoring and alerts"]
    WORKER --> OTEL
    DB --> RECOVERY["Configured backups and tested restore"]
    PIPE["OIDC CI/CD, approval, immutable image"] -.-> API
    TF["Reviewed Terraform plan: VPC, IAM, EC2, RDS, SQS"] -.-> VPC
```

ALB and a reverse proxy are not both mandatory: retain a proxy only for an explicit routing/header/operational need. A same-process dispatcher/consumer is acceptable initially; this diagram does not mandate microservices. VPC endpoints or controlled egress must allow access to SQS/secrets/telemetry services. Security groups should allow application-to-database traffic only; do not expose RDS or management SSH publicly. Cloud resources, cost and exact topology require approval and testing.

## 11. Prioritized engineering backlog

P0 = confirmed critical correctness/security issue requiring immediate action; **none confirmed within this audit's scope**. P1 = gate for the stated deployable production MVP, including explicitly conditional contract gates. P2 = production-quality improvement after/alongside the safe MVP. P3 = advanced/conditional platform/scaling work. These priority labels are not CVSS scores.

Complexity estimates assume one engineer familiar with the repository and an accessible test environment: **S** roughly 1–2 engineering days, **M** 3–5, **L** 1–2 weeks, **XL** multiple weeks/cross-system work. They exclude external approvals, cloud lead time and unknown data-migration effort; they are planning ranges, not commitments.

### P1 release gates

#### F01 — Decide and enforce the organization boundary

**Evidence/state:** V/C, `src/FleetOps.Infrastructure/Persistence/FleetOpsDbContext.cs:13–28`, `src/FleetOps.Application/Services/MaintenanceService.cs:42–59,110–130`, `src/FleetOps.Application/Services/HealthReadingService.cs:23–34`, `src/FleetOps.Infrastructure/Identity/UserAdministration.cs:14–26`. No organization model/key/filter exists; roles and administrator account lists are global. Technician ownership isolates assignments, not customers.

**Issue/impact:** high confidentiality/integrity risk **if** unrelated organizations share this database/API. No verified cross-tenant exploit is claimed because no tenants currently exist. A single-organization installation can legitimately defer multi-tenancy, but must not promise tenant isolation.

**Recommendation:** R, first document single-tenant versus shared SaaS. For single-tenant MVP, isolate deployments/databases and operator access per organization. For shared SaaS, add tenant membership/claims, tenant-aware authorization and query/write boundaries, composite relationship/uniqueness safeguards and background-message scope. Query filters alone are not a complete boundary.

**Concepts / complexity:** identity versus tenancy, defense in depth, relational isolation; S decision/documentation, XL shared-tenant implementation. **Acceptance:** approved scope; either demonstrable per-organization environment isolation or A/B negative tests on list/detail/write/relationship/admin/queue paths. No client-supplied tenant ID may broaden access.

#### F02 — Make acceptance durable before promising delivery

**Evidence/state:** V/C, `src/FleetOps.Api/Controllers/HealthReadingsController.cs:20–28`, `src/FleetOps.Api/Health/HealthReadingQueue.cs:10–14`, `src/FleetOps.Api/Health/HealthReadingWorker.cs:21–55`, `src/FleetOps.Infrastructure/Persistence/EfHealthReadingStore.cs:11–17`. Queue acceptance is volatile; retries can discard; shutdown cancels rather than drains; producer IDs are regenerated for repeated POSTs.

**Issue/impact:** high data-loss/operational risk when enterprise readings must survive restarts. Current durable=false behavior is candid and valid for a lossy simulator; it is insufficient for a durable-intake contract. Missing/pending/failed cannot be distinguished by GET 404.

**Recommendation:** R, define acceptance/status/idempotency semantics, persist a stable accepted reading/job and outbox transaction before durable acknowledgement, then process/replay with persisted status and bounded poison handling. Add SQS only when a real broker boundary is selected; SQL-backed durable intake is a valid first increment. Broker consumers must acknowledge after commit and tolerate duplicate delivery, as [AWS documents for standard SQS](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/standard-queues-at-least-once-delivery.html).

**Concepts / complexity:** outbox/inbox, at-least-once delivery, idempotency keys, cancellation versus durability; L for SQL intake/status, XL including broker/operations. **Acceptance:** kill/restart after acceptance loses no acknowledged durable work; same idempotency key/payload has one outcome, mismatched payload is rejected; poison work is queryable/recoverable; backlog age and failed jobs are observable; duplicate/ambiguous-commit tests pass.

#### F03 — Validate a hardened Production configuration

**Evidence/state:** V/U, `src/FleetOps.Api/Program.cs:33–40,67–72,115–139,143–144`; `src/FleetOps.Api/Security/SecurityConfiguration.cs:38–40`; `src/FleetOps.Api/appsettings.json:8`; `Dockerfile:8–13`; `compose.api.yaml:9–16`; `deployment/containerapp.template.yaml:29–42,75–85`. Loopback Development Compose and a placeholder Azure mount/secret/ingress are not an operational Production environment.

**Issue/impact:** high deployment security/availability risk from an ephemeral/unprotected keyring, wrong proxy trust, permissive host defaults, certificate bypass or excessive DB permissions. None of these misconfigurations was observed in an actual cloud deployment; that environment is unverified.

**Recommendation:** R, create validated Production options and a concrete hosting profile: HTTPS ingress, exact trusted hops/CIDRs, hostnames, workload identity for secret access, persistent protected key storage, validated SQL TLS, distinct least-privilege runtime/migrator identities, non-root ownership and resource limits. Fail on unsafe required settings; avoid treating local Developer SQL/default administrator access as production credentials.

**Concepts / complexity:** trust boundaries, least privilege, secret lifecycle, key encryption/persistence, network identity; M–L. **Acceptance:** staging tests verify genuine HTTPS and reject untrusted forwarding/hosts, key continuity across replacement, invalid config startup failure, and business operation with restricted runtime DB rights while DDL is denied. No secret appears in logs or built layers.

#### F04 — Prove database and key recovery

**Evidence/state:** V missing repository automation/U external operations, `compose.yaml:10–19`; `src/FleetOps.Api/Security/SecurityConfiguration.cs:38–40`; `deployment/containerapp.template.yaml:75–81`; narrative only in `docs/phase-8-deployment.md`. A named volume is storage, not a backup/restore strategy.

**Issue/impact:** high business continuity risk: no demonstrated RPO/RTO, retention, off-host backup or restore drill. Restoring rows without required decryption keys can break outstanding sessions; key loss/compromise needs an explicit recovery/revocation decision.

**Recommendation:** R, choose database/key backup policies and budgets; automate backups or configure managed RDS retention, encryption and monitoring; restore to a separate environment and validate data/identity/key handling. An RDS point-in-time restore creates a new instance; recovery must include application reconnection and security-group/config validation, not just a console success message ([AWS restoration guidance](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_PIT.html)).

**Concepts / complexity:** disaster recovery, RPO/RTO, encryption/key custody, recovery verification; M–L. **Acceptance:** agreed measurable RPO/RTO; protected off-host backups; dated successful restore drill of representative data to an isolated target with duration/integrity checks; documented rollback/reconnection/key-loss response and an owner for failed-backup alerts.

#### F05 — Execute reproducible CI and a controlled release path

**Evidence/state:** V configured/U hosted execution, `.github/workflows/ci.yml:13–42`; `Dockerfile:1–13`; `FleetOps.slnx:1–15`; `tools/FleetOps.SqlDiagnostics/FleetOps.SqlDiagnostics.csproj:1–15`. CI builds/tests/schema-checks/image-builds but has no publishing/deployment/smoke/rollback path; SqlDiagnostics is omitted; current changes include untracked files that are not in a remote workflow until committed.

**Issue/impact:** release evidence and reproducibility gap, not proof CI is broken. Missing Docker today prevents fresh SQL integration verification. Mutable action tags, floating host SDK and absent lockfile policy reduce reproducibility; branch protection and hosted run status were not inspected.

**Recommendation:** R, commit reviewed cohesive changes, run CI on Linux, require successful checks, cover both tools, establish SDK/dependency/patch policies and vulnerability/secret/image checks. Build an immutable image once, publish only through an approved identity, deploy to staging with smoke/health checks, gate production and document application/schema rollback. Prefer short-lived OIDC rather than stored long-lived cloud keys when adding AWS CD.

**Concepts / complexity:** CI versus CD, immutable artifacts, software supply chain, separation of duties; L. **Acceptance:** observed hosted pass including all SQL tests; deterministic restore policy; image digest/provenance and scan record; approved staging rollout and failing-smoke rollback rehearsal; production remains approval-gated. No new resource is provisioned merely to satisfy an audit checkbox.

#### F06 — Add minimum operational metrics, collection and alerts

**Evidence/state:** V, `src/FleetOps.Api/Program.cs:19,27–32,104–107`; `src/FleetOps.Api/Http/RequestLoggingMiddleware.cs:9–17`; `src/FleetOps.Api/Health/HealthReadingWorker.cs:30–43`; `src/FleetOps.Api/Health/ReadinessCheck.cs:11–24`. Logs and probes exist, but no configured metrics exporter, distributed tracing, queue depth/age or centralized alerting.

**Issue/impact:** failures can be logged without an operator noticing; retries/discards and SQL dependency outages have no demonstrated alert. A request trace identifier alone is not cross-component tracing. This is an operational release gap, not evidence a current outage went undetected.

**Recommendation:** R, define a small SLI/SLO set, collect restricted structured logs, instrument request errors/latency, database failures, queue age/depth, retries/discards and readiness transitions. Add low-cardinality metrics and alerts with owners/runbooks. Extend to OpenTelemetry spans across HTTP/SQL/background message IDs without putting sensitive/user-provided fields into metric labels ([.NET instrumentation guidance](https://opentelemetry.io/docs/languages/dotnet/instrumentation/)).

**Concepts / complexity:** SLIs/SLOs, metrics versus logs/traces, cardinality and alert quality; M. **Acceptance:** staged failure triggers actionable alert; one trace/log correlation follows ingestion to processing; metric labels contain no credentials/PII/unbounded IDs; dashboards/retention and alert ownership are documented.

#### F07 — Make migration/bootstrap/readiness a current release workflow

**Evidence/state:** V, `src/FleetOps.Api/Program.cs:73–102,138–144`; `src/FleetOps.Api/Health/ReadinessCheck.cs:17–24`; `scripts/Initialize-Administrator.ps1:20–25`; `scripts/Get-MigrationStatus.ps1:7–17`. Automatic migration is correctly absent, but Docker bootstrap is hardcoded to a Phase 4 image/network/key volume. Readiness checks only a reading-table query; successful readiness does not certify every schema version or Identity/runtime permission.

**Issue/impact:** onboarding/release drift can start code against the wrong schema or leave an operator using a stale helper. Existing native bootstrap is usable; this is not a claim that no setup path exists.

**Recommendation:** R, parameterize current runtime/bootstrap/migrator tooling, document a Linux-compatible secure operator path, separate destructive seed/init from migration, and validate supported schema versions plus appropriate read-only dependency checks. Keep health probes non-mutating; use authenticated staging smoke tests for write permissions.

**Concepts / complexity:** schema evolution, expand/contract releases, readiness versus correctness, secure operations; M. **Acceptance:** fresh and upgrade-path environments can be prepared with current documented commands and external secrets; no legacy image is required; mismatched schema fails readiness clearly; bootstrap is idempotent and never overwrites an administrator; rollback compatibility tested on representative prior data.

### P2 production engineering improvements

#### F08 — Specify and protect cross-entity eligibility races

**Evidence/state:** V static risk/C semantics/U reproduction, `src/FleetOps.Application/Services/MaintenanceService.cs:61–90,127–130`; `src/FleetOps.Domain/Entities/WorkOrder.cs:34–42`; `src/FleetOps.Infrastructure/Persistence/EfAssetRepository.cs:10–25`; `src/FleetOps.Infrastructure/Persistence/EfMaintenanceStore.cs:80–90`. Asset/technician eligibility reads occur before the order save without a shared commit-time guard; rowversion protects the order row only.

**Issue:** retirement/availability can change after the check and before assignment/start commits. Whether this violates policy depends on whether eligibility is required at check time or commit time. Existing same-order races do not cover this.

**Recommendation/concepts:** R, define the invariant, then use ordered locks/appropriate transaction isolation or explicit related-row predicates/versions, with conflict/deadlock handling. Do not silently lock every request or blanket-retry non-idempotent commands. **Complexity:** M. **Acceptance:** deterministic competing-retirement/availability tests establish an allowed single outcome under the approved rule, with no partial effects and no uncontrolled deadlocks.

#### F09 — Separate security events from business audit and add retention controls

**Evidence/state:** V, `src/FleetOps.Infrastructure/Persistence/FleetOpsDbContext.cs:117–172`; `src/FleetOps.Infrastructure/Identity/UserAdministration.cs:39,65,80`; `src/FleetOps.Api/Controllers/AuthController.cs:22–70`; `src/FleetOps.Infrastructure/Identity/IdentityBootstrap.cs:16–26`. Business/action metadata is transactional; login/lockout/logout/password/bootstrap security events lack an equivalent structured audit stream. Current runtime can write audit tables; no immutable archive/retention mechanism exists in the repository.

**Issue:** forensic/compliance questions cannot be answered with the current action-only rows alone; no particular legal compliance obligation is assumed.

**Recommendation/concepts:** R, define event types/actor/correlation/outcome, redaction, authorization for viewing/export, retention and tamper-resistance requirements. Enforce append-oriented permissions/controlled exports where justified; preserve transaction semantics for business changes. **Complexity:** M–L. **Acceptance:** representative account attacks/admin changes produce safe correlated events; retention/export access is tested; raw secrets are absent and bulk-write bypass limitations are explicit.

#### F10 — Harden abuse controls and choose the enterprise identity/browser strategy

**Evidence/state:** V, `src/FleetOps.Api/Security/SecurityConfiguration.cs:21–68`; `src/FleetOps.Api/Controllers/AuthController.cs:33–70`; `src/FleetOps.Api/Program.cs:133–139`; `src/FleetOps.Api/Health/ReadinessCheck.cs:14–20`. Limits are local and selective; refresh tickets are reusable, logout revokes all sessions, and no MFA/recovery/SSO/session inventory exists. Readiness is anonymous and can issue database work.

**Issue:** enterprise identity requirements and internet-facing request budgets exceed current controls. These omissions are not confirmed token-forgery or CSRF vulnerabilities; current APIs use bearer headers rather than an introduced cookie flow.

**Recommendation/concepts:** R, decide standard Identity versus external OIDC based on actual SSO/MFA needs; add safe credential/account throttling and edge/concurrency/body/query budgets; protect probe exposure without breaking orchestrator access. Add per-device refresh rotation/reuse detection only with a complete server-side session model. **Complexity:** M for budgets, L–XL for identity changes. **Acceptance:** scoped abuse tests, documented remote auth/browser storage/CSRF strategy where applicable, revocation/recovery tests and no wildcard credentialed CORS. Multi-replica enforcement is designed before scaling limits.

#### F11 — Establish query, growth and retention budgets

**Evidence/state:** V, `src/FleetOps.Infrastructure/Persistence/EfAssetRepository.cs:32–55`; `src/FleetOps.Infrastructure/Persistence/EfMaintenanceStore.cs:21–67,92–104`; `src/FleetOps.Infrastructure/Persistence/EfHealthReadingStore.cs:21–28`; `src/FleetOps.Infrastructure/Identity/UserAdministration.cs:14–20`; `src/FleetOps.Infrastructure/Persistence/FleetOpsDbContext.cs:34,45–47,128–129`. Deep offset/count/substring queries and unbounded table growth can become expensive; existing indexes do not cover every ordering. No retention job exists.

**Recommendation/concepts:** R, measure representative cardinalities/plans/query counts, define budgets, add cursor pagination where deep navigation matters, tune demonstrated indexes and choose reading/audit retention/archive policy. Account for count/page snapshot semantics and authenticated session lookup costs. **Complexity:** M. **Acceptance:** comparable query plans/timings at expected scale, bounded response sizes and query budgets, stable paging tests, no introduced N+1, and approved retention verified on disposable data.

#### F12 — Classify retries, cancellation and failure outcomes

**Evidence/state:** V, `src/FleetOps.Api/Health/HealthReadingWorker.cs:24–55`; `src/FleetOps.Infrastructure/Persistence/PersistenceWrites.cs:8–15`; `src/FleetOps.Infrastructure/Identity/UserAdministration.cs:102–113`; `src/FleetOps.Api/Program.cs:67–68`. Worker catches all persistence exceptions and retries with small deterministic delays; most ordinary SQL use cases have no execution retry; explicit Identity transactions require careful coordination.

**Recommendation/concepts:** R, separate transient dependencies from permanent validation/FK/poison failures, define cancellation and ambiguous-commit behavior, apply bounded exponential backoff/jitter where useful and make failures observable. Adopt EF execution strategies only with explicit transaction replay/idempotence analysis. **Complexity:** M. **Acceptance:** fault-injection tests cover transient recovery, permanent failure without wasteful retries, cancellation, uncertain commits and transaction rollback; no non-idempotent operation is duplicated.

#### F13 — Stabilize API contracts before browser/external-client expansion

**Evidence/state:** V, `src/FleetOps.Api/Controllers/HealthReadingsController.cs:28,35–37`; `src/FleetOps.Api/Contracts/MaintenanceContracts.cs:67–87`; `src/FleetOps.Api/Program.cs:43–61`; `src/FleetOps.Api/Controllers/AuthController.cs:48–52`. Dedicated DTOs are inconsistent across capabilities, no formal API evolution policy exists, and no CORS policy is configured.

**Recommendation/concepts:** R, add response projections for health, define version/compatibility/error examples and validate OpenAPI against real responses. For a separately hosted frontend, deliberately choose origins, authentication/token handling and ETag/Location exposure. Do not enable CORS solely because a tool can call the API. **Complexity:** M. **Acceptance:** contract tests protect fields/enums/status/ETags; clients do not depend on persistence internals; authorized cross-origin conditional writes work only from approved origins if that deployment is selected.

#### F14 — Close dependency/test-tooling/security-scan coverage gaps

**Evidence/state:** V, `tests/FleetOps.Api.Tests/FleetOps.Api.Tests.csproj:13` (Test SDK 17.14.1; other test projects also pin it), `.github/workflows/ci.yml:18–37`, `Dockerfile:1,6`, `compose.yaml:3`; today's native warning and missing benchmark assets. Tests pin SQL image digests; local Compose floats its SQL tag. No global.json/package-lock policy, automated package/image/secret gate or SBOM was found in the inventory.

**Recommendation/concepts:** R, pick supported versions through controlled updates, cover all projects, add consistent restore/lock policy and CI advisory/image/secret scans, pin reviewed action references, and refresh digests deliberately. Do not equate a pinned old image with a patched image. **Complexity:** S–M. **Acceptance:** all restored graphs and deployed image are scanned with scope/date, test-tool warning is resolved or explained, clean restore/build is reproducible, and patch ownership/exception policy exists.

#### F15 — Tighten types, time handling and module boundaries incrementally

**Evidence/state:** V, `src/FleetOps.Application/Interfaces/IMaintenanceStore.cs:16`; `src/FleetOps.Infrastructure/Persistence/EfMaintenanceStore.cs:80–88,97`; `src/FleetOps.Application/Models/MaintenanceModels.cs:16–29`; `src/FleetOps.Domain/Entities/WorkOrder.cs:16,70`; `src/FleetOps.Domain/Entities/Assets.cs:25,33,41,49,60`; `src/FleetOps.Infrastructure/Persistence/FleetOpsDbContext.cs:148`; `src/FleetOps.Api/Controllers/AuthController.cs:15–16`. Object/string-based version handling, mixed clock sources and broad capability coupling make changes harder to verify.

**Recommendation/concepts:** R, replace brittle reflection with a focused typed concurrency contract when editing that area, adopt a coherent clock policy for domain/application/audit tests, separate query models if their divergence grows and add lightweight dependency checks/module ownership guidance. Keep the existing monolith; no generic framework rewrite is justified. **Complexity:** M. **Acceptance:** compile-time-supported version operations, deterministic time/clock-boundary tests, explicit allowed dependencies and unchanged public behavior/full regressions passing.

#### F16 — Reinforce import/broker data integrity where domain construction can be bypassed

**Evidence/state:** V static gap/U external path, `src/FleetOps.Infrastructure/Persistence/FleetOpsDbContext.cs:29–51`; `src/FleetOps.Domain/Entities/EquipmentReading.cs:17–29,49–52`; `src/FleetOps.Infrastructure/Persistence/EfHealthReadingStore.cs:11–17`. Independent reading/asset FKs permit a mismatched alert asset at SQL level, although normal domain construction sets them consistently. Timestamp/text rules are not all mirrored in SQL; there is currently no external import endpoint.

**Recommendation/concepts:** R, before adding new writers, choose composite relationships or eliminate redundant alert asset storage, validate message payload/version/tenant invariants and define which constraints belong in SQL. **Complexity:** M. **Acceptance:** direct/bulk/message malformed-data tests cannot persist cross-asset/tenant alerts or invalid required identity/timestamps under the approved model; existing data migration is reviewed and query performance retained.

### P3 conditional platform and scalability work

#### F17 — PostgreSQL migration and optimization, only after provider decision

**Evidence/state:** V current SQL Server/R proposed migration, `src/FleetOps.Api/Program.cs:67–68`; `src/FleetOps.Infrastructure/Persistence/FleetOpsDbContext.cs:26–100`; `src/FleetOps.Infrastructure/Persistence/PersistenceWrites.cs:2,12–15`; `src/FleetOps.Api/Http/EntityTags.cs:15–16`; the three existing SQL Server migrations.

**Recommendation/concepts:** R, establish the business/platform reason, then create compatible Npgsql mapping/migrations, case-insensitive uniqueness policy, portable conflict handling and evolved concurrency encoding. Compare realistic SQL/HTTP workloads and read plans/statistics before optimizing. **Complexity:** XL, especially with retained production data. **Acceptance:** migration rehearsal/data reconciliation/rollback plan; complete PostgreSQL integration suite; stable or explicitly versioned ETag contract; indexes/EXPLAIN/ANALYZE evidence; no unsupported claim that EF makes providers interchangeable.

#### F18 — Redis dashboard cache only for a measured bottleneck

**Evidence/state:** V absent/R optional, `src/FleetOps.Infrastructure/Persistence/EfMaintenanceStore.cs:92–104`; `src/FleetOps.Api/Controllers/DashboardController.cs:8–15`; project package inventory. No cache implementation or invalidation contract exists.

**Recommendation/concepts:** R, first measure repeated aggregate load. If justified, use organization/authorization-aware keys, bounded TTL and post-commit invalidation/versioning for asset/technician/order changes; define cache outage behavior and stale tolerance. Avoid caching authorization decisions or sensitive user tickets casually. **Complexity:** M after tenancy/query decisions. **Acceptance:** before/after equivalent-work measurements, invalidation on every relevant committed mutation, no stale unauthorized cross-tenant results, bounded memory/TTL and healthy operation with cache unavailable. Defer if benefit is negligible.

#### F19 — AWS/IaC and advanced resilience as a deliberate platform increment

**Evidence/state:** V missing/R requested future target, `deployment/containerapp.template.yaml:1–85`; `.github/workflows/ci.yml:35–42`; repository inventory contains no Terraform, EC2/VPC/IAM/RDS/SQS implementation or Linux host configuration.

**Recommendation/concepts:** R, replace—not blindly duplicate—the unexecuted Azure deployment direction with an approved AWS design. Build reviewed Terraform for VPC/subnets/security groups, minimal IAM/instance role, EC2, chosen RDS engine and SQS/DLQ as needed; protect remote state. Establish Linux service/resource/patch controls, restricted management, verified proxy trust, controlled egress, backups and rollout. Add multi-AZ/replicas/blue-green/cross-region recovery only for a defined SLO/budget, after durable processing and instance-safe key/limit handling.

**Complexity:** L for minimal staging IaC/host path; XL for highly available/recovery scenarios. **Acceptance:** approved plan/cost boundary before apply, no public database/SSH exposure, least-privilege identities, drift/state controls, end-to-end staging smoke and failure/recovery evidence. No cloud change is authorized by this audit itself.

## 12. Implementation roadmap with evidence gates

Keep one codebase/deployment unit initially. Sequence work by contract and failure cost, not by a list of technologies to display. Estimates depend on the tenancy/provider/delivery decisions and available infrastructure.

| Increment | Scope and prerequisites | Exit evidence |
| --- | --- | --- |
| 0 — Establish target and reproducible baseline | F01/F05: decide single organization versus SaaS, delivery guarantees, initial SLO/RPO/RTO, SQL Server versus PostgreSQL, and AWS rather than parallel unvalidated cloud targets. Restore Docker availability through normal operator action; run full suite and hosted CI. | Approved ADR/release scope; complete passing SQL tests; evidence inventory and prioritized contracts. |
| 1 — Backend/security fundamentals | F03/F07/F10/F13: validated config, least-privilege SQL/TLS, current operator migration/bootstrap workflow, explicit public contract, production host/proxy settings and key persistence. Add organization isolation **before** shared-customer data if selected. | Fresh/upgrade staging setup, negative access tests, schema compatibility and real HTTPS/header/key-continuity smoke checks. |
| 2 — Durable processing and recovery | F02/F04/F12: persisted intake/status/outbox/idempotency and replay tests; classify retries; prove database/key backup/restore. Do not promise delivery based on the existing Channel. | Kill-after-acceptance/restart tests, duplicate/poison recovery, measured restore within approved targets. |
| 3 — Linux and networking foundation | F19/F03: minimal non-root image on a controlled Linux host/container; choose systemd-managed service or container lifecycle, resource limits, log rotation/collection, patching, TLS/DNS/proxy trust and restricted management. Use a local/staging VM before claiming Linux administration mastery. | Reboot/replacement/restart exercises, correct ownership/ports/limits, untrusted-header rejection and logs retained without secrets. |
| 4 — Approved AWS infrastructure as code | F19: Terraform VPC/subnets/routes/security groups, EC2 role/management, chosen RDS, secret/key access, networking/egress and protected remote state. Explicit approval precedes resource creation/cost. | Reviewed plan, least-privilege evidence, isolated RDS access, drift checks, working staged environment and recovery documentation. |
| 5 — SQS integration and controlled CD | F02/F05/F19: map durable outbox to SQS, process with visibility timeout/ack-after-commit/DLQ and dedupe. Add OIDC CI image publishing and staging rollout, migration identity, required checks, approval and rollback. | Duplicate/outage/DLQ tests, immutable image promotion, successful and failed rollout rehearsals. Consumer can remain same application code; microservices are not required. |
| 6 — PostgreSQL track if selected | F17/F11: replace provider intentionally; translate migrations/constraints/collation/versions; use PostgreSQL integration tests and `EXPLAIN (ANALYZE, BUFFERS)`, relevant query statistics and representative data to tune indexes/paging. This track must precede RDS engine provisioning if PostgreSQL is the first production engine. | Reconciled migration rehearsal/backup restore, correct conditional writes/uniqueness, equivalent-work measurements. If SQL Server remains selected, optimize it and defer this track. |
| 7 — Operational telemetry and load/failure gates | F06/F08/F11/F14: minimal metrics/alerts must accompany the first deployed MVP; then expand OTel HTTP/SQL/worker traces, low-cardinality business/queue metrics, safe collection and dashboards. Add k6 smoke/load/soak scenarios for authenticated reads, writes/conflicts and ingestion, with stakeholder-approved thresholds. | Staged dependency outage causes alert, representative P95/error/backlog/memory data, capacity budget and recovery drills. k6 thresholds are executable pass/fail criteria, not numbers borrowed from an example ([official guidance](https://grafana.com/docs/k6/latest/using-k6/thresholds/)). |
| 8 — Optional optimization and resilience | F18/F19: Redis only if measured aggregate pressure warrants invalidation complexity; then independently justify multi-AZ, multiple workers/replicas or advanced failover by SLO and observed bottlenecks. | Cache correctness/outage tests and measured benefit; controlled instance/database/broker failure and demonstrated recovery. No speculative microservice/Kafka/Kubernetes mandate. |

The table is dependency-oriented, not a claim that operational alerts can wait until after public release: minimum F06 metrics/alerts are a release gate, and increment 7 expands their depth. Likewise, selecting PostgreSQL moves increment 6 before first RDS/database migration rather than creating and migrating two production databases unnecessarily.

### Recommended next five implementation tickets

**Ticket 1 — Approve the production contract and restore complete verification (F01, F05).** Write the tenancy/durability/provider/hosting ADR, identify single-organization safe scope, and establish a reachable Docker/hosted CI baseline. Acceptance: explicit decisions, reviewed source commits including currently untracked features, all 165 existing tests rerun plus any decision-specific negative tests. Add no cloud resources merely to make the baseline green. Complexity M excluding a full SaaS implementation.

**Ticket 2 — Harden configuration and current release tooling (F03, F07).** Validate Production hosts/proxies/TLS/key storage/runtime permissions; replace legacy-image operator assumptions with a current migration/bootstrap path. Acceptance: non-root staging startup, unsafe configuration rejection, upgrade compatibility, trusted/untrusted ingress checks and ticket continuity across image replacement. Complexity M–L; an approved isolated staging target is required for deployment claims.

**Ticket 3 — Persist accepted readings and track their outcomes (F02, F12).** Start with a SQL transaction for intake/status/outbox and a specified public idempotency contract; broker integration can follow. Acceptance: no loss of acknowledged durable reading after process kill; duplicate and mismatched-payload behavior tested; permanent failures visible/recoverable; transaction/clock/cancellation tests. Complexity L. Define endpoint compatibility before changing durable=false semantics.

**Ticket 4 — Implement backup/restore evidence and minimum operational signals (F04, F06).** Choose measurable recovery targets, protect database/key backups, add queue/error/dependency metrics and actionable alerts, and restore into an isolated target. Acceptance: dated restore report with integrity/timing and key/session policy, verified alert on induced dependency/processing failure, no secret-rich telemetry. Complexity L, with platform-specific operations subject to approval.

**Ticket 5 — Deliver one reproducible AWS staging release (F05, F19).** Prepare reviewed Terraform, minimal Linux/network/IAM/RDS topology for the selected provider, protected state, immutable image/OIDC pipeline, controlled migrator, smoke tests and rollback. Add SQS/DLQ only to satisfy the approved durable-processing boundary. Acceptance: reviewed plan and budget **before** apply; restricted management/private DB; observed staging deployment/failure recovery; no public production claim until the real environment passes. Complexity L–XL. If cloud approval is absent, deliver a validated plan/runbook and record deployment as pending, not completed.

## 13. Engineering concepts to defend in interviews

| Concept | FleetOps evidence / question to explain |
| --- | --- |
| Dependency inversion versus DI | Application owns contracts, Program constructs implementations. Why isn't an API composition reference to Infrastructure automatically a violation? |
| Layered versus modular monolith | Four assemblies share one context/schema/deployment. What additional boundaries would prevent accidental module coupling? |
| Unit of work and transactions | Why must completion's order, maintenance record and audits commit together? Why are Identity operations explicitly transactional? |
| Optimistic concurrency | Why can two prechecks pass while only one rowversion update commits? Why is a 412 not solved by blindly replaying with a new ETag? |
| Multi-row invariants | Why does a work-order rowversion not protect a technician availability or asset retirement read? |
| Authentication versus authorization versus tenancy | Opaque ticket/stamp, role and assignment checks, and the currently absent organization boundary solve different problems. |
| Durable acceptance and idempotency | 202/durable=false versus commit acknowledgement; ambiguous commits, producer keys, outbox/inbox, ack ordering and DLQ. |
| Lifetimes and cancellation | Why must a hosted singleton create a scope per attempt? Why doesn't a shutdown token guarantee queue draining? |
| Query design and measurement | Provider-side filtering/projection, no-tracking, count/page consistency, deep offsets, composite index order and genuine equal-work benchmarks. |
| Provider portability | SQL Server rowversion/collation/error codes cannot simply become PostgreSQL xmin/SQLSTATE through a config change. |
| Health and observability | Liveness versus readiness; logs versus metric/trace pipelines; actionable alerts and cardinality limits. |
| Production security boundaries | Trusted forwarded scheme, restricted management, runtime versus migration IAM/SQL permissions, ticket key storage and redaction. |
| Recovery and release safety | RPO/RTO, backup versus restore proof, data/key continuity, schema compatibility, immutable image promotion and rollback. |
| Test evidence | Unit versus real-SQL tests, narrowly justified doubles, synchronized race tests, historical results versus today's blocked integration execution. |

Suggested diagnostic exercise: two technicians attempt self-assignment. Start with the authorization result (both denied), then change the actors to two authorized supervisors sharing an ETag. Next race retirement against assignment. These are three different questions: permission, same-row concurrency and cross-entity consistency.

## 14. Audit boundaries and evidence integrity

Only this root audit document is a new deliverable. Existing uncommitted implementation/documentation was preserved. Build/test operations generated normal ignored output and four new native TRX reports, not new application features. No migrations were applied, existing databases queried/mutated, containers recreated, volumes deleted, dependencies installed, Git changes staged/committed/pushed, or cloud infrastructure provisioned.

A content fingerprint over the pre-existing non-generated repository files was captured and compared after the audit (excluding private environment/agent directories, generated outputs and this report). This check is supplemented by working-tree status inspection; it is not a Git history or secret scan. The configured Docker engine remained unavailable, so current image/container/deployment claims cannot be upgraded from historical evidence.

Official sources consulted for recommendations: [Npgsql concurrency mapping](https://www.npgsql.org/efcore/modeling/concurrency.html), [SQS duplicate-delivery semantics](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/standard-queues-at-least-once-delivery.html), [RDS point-in-time restoration](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_PIT.html), [OpenTelemetry .NET instrumentation](https://opentelemetry.io/docs/languages/dotnet/instrumentation/), and [k6 thresholds](https://grafana.com/docs/k6/latest/using-k6/thresholds/). They inform future designs; none establishes that those technologies have been implemented in FleetOps.
