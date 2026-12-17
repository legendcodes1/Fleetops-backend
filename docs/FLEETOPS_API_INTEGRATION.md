# FleetOps frontend integration reference

**Source review:** December 12, 2026. **Audience:** the separate React/TypeScript frontend replacing mock data. **Deliverable scope:** documentation only; backend code/configuration, databases and deployment were not modified.

You report that the backend is deployed to AWS EC2 with private Amazon RDS SQL Server. This document accepts that as deployment context, but does not independently inspect AWS, identify the public hostname, verify the deployed commit or inspect the live Nginx configuration. Older repository notes mention an Azure template; they do not override your deployment information. The **current working-tree source** defines the contracts below; verify the EC2 release matches it before rollout. The frontend repository/package versions were not supplied or inspected.

All IDs, dates, emails, versions and token/password placeholders in examples are **synthetic**, not captured production data. Replace placeholders privately. An illustrative rowVersion/ETag cannot update a real row. Dates in reading requests must be generated at submission time. No database host, credential, production origin, authentication key or private configuration value is reproduced here.

Navigation: [overview/local setup](#1-backend-overview-and-local-startup) · [endpoint catalog/examples](#2-shared-wire-rules-examples-and-complete-endpoint-catalog) · [authentication](#3-authentication-authorization-and-frontend-session-management) · [TypeScript contracts](#4-typescript-wire-contracts) · [business rules/ETags](#5-business-rules-and-optimistic-concurrency-for-ui-behavior) · [React/proxies](#6-recommended-reacttypescript-integration) · [integration checklist](#7-integration-evidence-and-frontend-acceptance-checklist) · [gaps](#8-integration-gaps-and-unsupported-functionality).

## 1. Backend overview and local startup

### 1.1 Architecture, stack and relationships

FleetOps is one layered ASP.NET Core .NET 10 application with an in-process health worker and SQL Server persistence:

| Layer | Responsibility and integration consequence |
| --- | --- |
| `FleetOps.Api` | Controllers, request/response contracts, authentication/policies, ProblemDetails, ETags, OpenAPI, health probes, queue/worker. |
| `FleetOps.Application` | Authorized use cases, filtering/scoping rules and store contracts; controller visibility alone is not the permission boundary. |
| `FleetOps.Domain` | Asset/order lifecycle, field validation and reading-to-alert evaluation. |
| `FleetOps.Infrastructure` | EF Core/SqlClient, Identity user stores, SQL constraints, transactions and business audits. |

Projects target net10.0. Most EF/ASP.NET package references are 10.0.15; the current uncommitted Infrastructure Identity EF reference is 10.0.16. This is not proof of the exact deployed binaries. HTTP JSON uses the ASP.NET web defaults: **camelCase properties, numeric enums, Base64 byte arrays, ISO 8601 DateTimeOffset strings, and explicit null response properties**. No enum-as-string or null-omission customization is registered in Program.cs.

- Asset has many WorkOrders and EquipmentReadings. EquipmentAlerts refer to both reading and asset.
- WorkOrder has one required Asset, an optional assigned Technician, and zero or one MaintenanceRecord.
- A Technician may map to zero or one Identity account; an enabled Technician-role account requires an explicit existing technician mapping. Matching emails does not establish ownership.
- Identity accounts have one application-managed role. Creating a Technician record does **not** create a login.
- AuditLog stores action metadata with logical entity/actor IDs. It is persisted but **not exposed by an HTTP endpoint**.

Supported workflows: asset CRUD/lifecycle; technician creation/editing/availability; order create/edit/assign/start/complete/cancel; nested completion history; operations dashboard counts; administrator-managed accounts; login/refresh/logout/password changes; simulated health ingestion and paginated alerts. There is no public registration, self-claim assignment, standalone maintenance-record API, alert resolution, inventory hierarchy or organization boundary.

### 1.2 URL configuration

| Environment | Source-backed address or configuration |
| --- | --- |
| Native `http` launch profile | `http://localhost:5252`, Development. |
| Native `https` launch profile | `https://localhost:7077` and HTTP 5252, Development; trust the local certificate if using it. |
| Optional Compose API overlay | `http://localhost:5253`, mapped to container port 8080, Development. |
| Explicit native example below | HTTP 5253 to avoid an older process on 5252; select one backend port consistently. |
| Production | Use your public HTTPS Nginx origin, preferably the same origin as the SPA with API prefix `/api`. No production hostname is hardcoded in source or inferred here. |

The browser never connects to RDS, uses its private DNS or receives a database credential. Backend `ConnectionStrings__FleetOps` and Data Protection settings belong only to the server environment. Frontend build-time variables are public configuration, never a secret store. See section 6 for Vite/Nginx examples and the distinction between an API prefix and an origin.

### 1.3 Initialize/run a local backend

Prerequisites: .NET 10 SDK, PowerShell and Docker Desktop Linux containers for local SQL Server. From the backend root, on an **intentional local database only**:

```powershell
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
# Privately fill the two existing .env settings; never paste their values into frontend config.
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

Migration application changes the selected database; do not run these commands with production settings. Startup normally does **not** migrate, seed or create an administrator. There are three source migrations, including AddEquipmentHealth; older local databases need that migration before reading/alert endpoints are usable. `--initialize-database` is an explicit Development-only migrate/seed CLI branch, not a network endpoint or a login/account seed. Sample technician data does not create technician credentials.

Bootstrap privately prompts for an administrator email/password, creates roles when needed, and refuses to overwrite an existing administrator. Password helper checks 12–128 characters with upper/lower/digit/symbol; Identity also requires four unique characters. `Initialize-Administrator.ps1 -InDocker` still targets a legacy Phase 4 image/network; it is not a generic EC2/current-runtime command. Current runtime `--bootstrap-admin` requires operator-supplied secret environment settings and an already migrated database. No bootstrap HTTP endpoint exists, and the frontend must not implement one.

For Compose runtime setup or host execution-policy restrictions, consult [deployment preparation](phase-8-deployment.md) and the current scripts rather than exposing or copying private server configuration. This documentation task did not run setup/migrations or contact EC2/RDS.

Local Development documentation: `/openapi/v1.json` and `/scalar/v1`. They are **not mapped in Production**. Anonymous probes are `/health/live` and `/health/ready`.

## 2. Shared wire rules, examples and complete endpoint catalog

### 2.1 Conventions applying to every catalog row

- Routes are rooted at `/api`; client examples in section 6 use a base of `/api` plus resource paths such as `/assets` to avoid `/api/api/assets`.
- `S` = any authenticated Administrator/Supervisor/Technician. `O` = Administrator or Supervisor. `A` = Administrator. `S-own` = O may access any order; Technician only their explicitly assigned orders. `Public` means no bearer required, not unrestricted validation/rate limits.
- All business routes require `Authorization: Bearer <accessToken>`. Public login/refresh do not need it. Do not send a refresh token as a bearer token.
- Every `{id}` path parameter is a GUID constrained route segment. A syntactically invalid segment may fail route matching with 404, rather than reaching validation. An absent existing resource generally returns 404; an existing foreign work order can return 403. No organization parameter exists.
- JSON bodies use `Content-Type: application/json`; request `Accept: application/json, application/problem+json`. `—` in the body column means **no request body**. An empty 204 response is **not JSON null** and must not be parsed as JSON.
- Unless a query set is specified, there are **no supported query parameters**. Do not invent `include`, `expand`, `limit`, `offset`, date ranges, arbitrary sorting, or relation endpoints. Unknown extra request fields are not authorization controls and may simply be ignored by default binding.
- Catalog errors are source-backed expected application/framework outcomes, **in addition** to common transport/platform failures: 400 on invalid binding/validation; 401 on missing/expired/revoked identity; 403 on policy/resource denial; 500 on unhandled dependency/server failures. Protected routes all inherit 401/403 possibilities. Body actions can return 415 for unsupported content type. Proxies can also emit 413/502/503/504, redirects, HTML or empty bodies; the client must not assume every failure is backend ProblemDetails.
- `V` in the ETag column means one current quoted `If-Match` is mandatory; add 400/412/428 to that row's failure handling. Successful asset changes return 204 **without a replacement ETag**; GET again before another write. Technician/order 200 changes return updated body **and** ETag. POST creates and GET item also return ETag for assets/technicians/orders. No ETag contract on account, dashboard, health or alert endpoints.
- The samples below are reusable full shapes: each endpoint explicitly names its request/success sample or says empty. For response snapshots the names/values may vary; the shape remains the listed contract. Collection examples have one item or an empty `items` array; never treat them as an unwrapped array.

### 2.2 Error format and status handling

Application errors normally use `application/problem+json`:

```json
{
  "title": "Precondition failed",
  "status": 412,
  "detail": "The resource was changed by another request. Reload it and retry."
}
```

This is an illustrative message, not a string to match in logic. Standard fields `type`, `instance`, `traceId` and other extensions can appear; some fields can be absent/null depending on framework writer, action and request. Automatic model validation adds `errors`; its keys may be C# property names (`Name`) or JSON/path names (`$.temperature`), not guaranteed lowercase field names:

```json
{
  "title": "One or more validation errors occurred.",
  "status": 400,
  "errors": {
    "Name": ["The Name field is required."]
  },
  "traceId": "<request-trace-identifier>"
}
```

Domain/application argument failures can be 400 **without** `errors`. Validation and domain conflict checks may run after authorization/version checks; when several things are wrong, do not assume one fixed error ordering. Main mappings: 400 Invalid request; 403 Forbidden; 404 Resource not found; 409 Resource conflict; 412 Precondition failed; 428 Precondition required; 503 Service temporarily unavailable. Unexpected 500 details are suppressed by the application mapper.

Login failures use generic 401 "Invalid credentials"; expired/invalid refresh uses generic 401 "Invalid session". Do not disclose account existence/disabled/lockout state in the UI based on guessed causes. The rate limiter returns 429 ProblemDetails and `Retry-After: 60`. Full/stopping reading queue returns 503 ProblemDetails and `Retry-After: 5`. Never treat 409/412 as a successful write or silently overwrite with a freshly fetched version.

### 2.3 Query sets and collection examples

All paged endpoints default `page=1&pageSize=20`. Page is 1–1,000,000, pageSize 1–100. Search max 200 characters, trimmed by the store; blank search means no search. Enum filters use the numeric values in section 4; send booleans as `true`/`false`. Sort names below are **case-sensitive** allowlisted values. Server appends an ascending ID tie-breaker regardless of the primary direction. Count and item reads are separate, so they can briefly differ under concurrent writes.

| Query set | Accepted parameters / defaults | Search and scoping |
| --- | --- | --- |
| `Q-assets` | page, pageSize, search, status, sortBy=`name` (`name`, `serialNumber`, `createdAt`, `status`), descending=`false` | Contains in name OR serialNumber; all S can see assets. |
| `Q-technicians` | page, pageSize, search, availability, sortBy=`name` (`name`, `email`, `specialization`, `availability`), descending=`false` | Contains in name/email/specialization; O only. |
| `Q-orders` | page, pageSize, search, status, priority, assetId, technicianId, sortBy=`createdAt` (`title`, `createdAt`, `dueDate`, `priority`, `status`), descending=`false` | Contains in title/description. Technician gets own assignment scope before count/page; another technicianId is 403. O can filter all orders. |
| `Q-users` | page, pageSize only | Fixed email then ID ordering; no search/role/enabled filter or sortBy. A only. |
| `Q-alerts` | page, pageSize, assetId only | Fixed recordedAt descending then ID ascending. No severity, resolved, metric or date filter. All S can read alerts. |

Optional GUID filters cannot be the all-zero GUID. Requests to unsupported/malformed filters/sorts can return 400; do not rely on unknown keys being interpreted. Example:

```http
GET /api/work-orders?page=1&pageSize=20&status=1&priority=2&sortBy=dueDate&descending=false
Authorization: Bearer <accessToken>
```

**Sample P (paged collection)** — replace the item with the endpoint's response shape:

```json
{
  "items": [],
  "page": 1,
  "pageSize": 20,
  "totalCount": 0
}
```

A populated response is `{ "items": [the full sample object], "page": 1, "pageSize": 20, "totalCount": 1 }`. `totalPages`, `hasNextPage` and counts by filter are not additional response fields. Compute page navigation from totalCount/pageSize and keep selected filters in the cache key.

### 2.4 Authentication and account JSON samples

**J01 LoginRequest:**

```json
{ "email": "admin@example.test", "password": "<privately-entered-password>" }
```

**J02 TokenResponse** (issued by the Identity bearer handler, not by serializing an empty login action result):

```json
{
  "tokenType": "Bearer",
  "accessToken": "<opaque-access-token>",
  "expiresIn": 900,
  "refreshToken": "<opaque-refresh-token>"
}
```

**J03 RefreshRequest:**

```json
{ "refreshToken": "<opaque-refresh-token>" }
```

**J04 ChangePasswordRequest:**

```json
{
  "currentPassword": "<current-private-password>",
  "newPassword": "<new-private-password-meeting-policy>"
}
```

**J05 AccountResponse** (also `/auth/me`; users GET/create/access return this same shape):

```json
{
  "id": "55555555-5555-4555-8555-555555555555",
  "email": "tech-login@example.test",
  "role": "Technician",
  "technicianId": "22222222-2222-4222-8222-222222222222",
  "isEnabled": true
}
```

For Administrator/Supervisor, technicianId is null. A disabled Technician account can also have a null mapping; enabled ones cannot. No password/hash/security stamp, display name, avatar, phone, token or nested technician record is included.

**J06 CreateUserRequest:**

```json
{
  "email": "tech-login@example.test",
  "password": "<private-password-meeting-policy>",
  "role": "Technician",
  "technicianId": "22222222-2222-4222-8222-222222222222"
}
```

**J07 UserAccessRequest** (PUT access; always send the desired full state):

```json
{
  "role": "Technician",
  "technicianId": "22222222-2222-4222-8222-222222222222",
  "isEnabled": false
}
```

Omitting isEnabled defaults it to true; omitting technicianId defaults it to null. Do not accidentally re-enable or unlink accounts by sending a partial form as though this were PATCH. For a role change to Administrator/Supervisor, send technicianId=null.

**J08 ResetUserPasswordRequest:**

```json
{ "newPassword": "<new-private-password-meeting-policy>" }
```

### 2.5 Authentication/account endpoint catalog

Path/query/body are none unless explicitly shown. All JSON-body rows also inherit binding/415 possibilities from section 2.1.

| Method and exact route | Auth / parameters / request | Success body and headers | Additional expected failures / rules |
| --- | --- | --- | --- |
| `POST /api/auth/login` | Public; no path/query; J01 | **200 J02**, Cache-Control no-store | 400 invalid email/lengths, 401 invalid/disabled/locked credentials, 429. Email required/valid/max254; password required/max128. Roles/mapping in a login body do not grant access. |
| `POST /api/auth/refresh` | Public; no path/query; J03 | **200 J02**, fresh access/refresh pair, no-store | 400 required/max16384 refreshToken; 401 invalid/expired/revoked/disabled/locked session; 429. |
| `GET /api/auth/me` | S; no path/query/body | **200 J05** | 401/403 from security pipeline. No writable profile action is paired with it. |
| `POST /api/auth/logout` | S; no path/query/body | **204 empty** | 400 if Identity update fails; account-wide stamp invalidation. No token body/cookie logout mode. |
| `POST /api/auth/change-password` | S; no path/query; J04 | **204 empty** | 400 invalid old password/new policy or validation; max128 on each, new min12. Stamp changes invalidate old sessions; reauthenticate. |
| `GET /api/users` | A; Q-users; no body | **200 P of J05** | 400 invalid paging. No credentials returned. |
| `GET /api/users/{id}` | A; id GUID; no query/body | **200 J05** | 404 missing account. |
| `POST /api/users` | A; no path/query; J06 | **201 J05**, Location `/api/users/{id}` | 400 email/password/role/mapping invalid; 404 mapped technician missing; 409 duplicate email/mapping or concurrent conflict. New user is enabled. No If-Match. |
| `PUT /api/users/{id}/access` | A; id GUID; no query; J07 | **200 J05** with requested accepted state | 400 self-access change, invalid role/mapping or last-enabled-admin removal; 404 target/mapped technician missing; 409 mapping/concurrency/deadlock conflict. Revokes target's old tickets. No If-Match. |
| `POST /api/users/{id}/reset-password` | A; id GUID; no query; J08 | **204 empty** | 400 own-account reset (use change-password), weak password/validation; 404 missing account; 409 concurrency conflict. Revokes target's prior tickets. No reset token is sent to the frontend. |

Role must be exactly Administrator/Supervisor/Technician and max30. Email on create is valid/required/max254 and unique. Enabled Technician requires a unique existing technician mapping; non-Technician roles must have no mapping. Password creation/change/reset: 12–128 at HTTP boundary, upper/lower/digit/non-alphanumeric, at least four unique characters. The administrative access path rejects changes to your own access and protects the last enabled administrator. Disable is access-state editing, not DELETE; there is no user delete route.

### 2.6 Asset JSON samples and endpoints

**J09 CreateAssetRequest / UpdateAssetRequest:**

```json
{ "name": "Hydraulic Pump", "serialNumber": "DEMO-HP-001" }
```

**J10 AssetResponse:**

```json
{
  "id": "11111111-1111-4111-8111-111111111111",
  "name": "Hydraulic Pump",
  "serialNumber": "DEMO-HP-001",
  "status": 0,
  "createdAt": "2026-12-12T15:00:00+00:00",
  "updatedAt": "2026-12-12T15:00:00+00:00",
  "rowVersion": "AAAAAAAAAAE="
}
```

Name/serial are required, trimmed, maximum200/100; uniqueness of serial is case-insensitive under the configured SQL collation. IDs, status and timestamps are server-owned; extra body fields do not implement state changes. PUT replaces editable details, not a PATCH. Read the latest ETag before a conditional write.

HTTP StringLength checks the supplied text before domain trimming; overlength padding can therefore fail even when trimmed text would fit. Trim ordinary business text in forms where appropriate, but **do not trim passwords**. Date inputs must represent an actual offset-qualified instant; a date picker's start-of-today value can already precede order creation and fail dueDate validation.

| Method and exact route | Auth / query / request | Success | Additional failures / transition |
| --- | --- | --- | --- |
| `GET /api/assets` | S; Q-assets; body — | **200 P of J10**; no collection ETag contract | 400 invalid filters/sort/paging. |
| `GET /api/assets/{id}` | S; id GUID; query/body — | **200 J10**, ETag | 404 missing. |
| `POST /api/assets` | A; query —; J09 | **201 J10**, initial status0, Location and ETag | 400 fields; 409 duplicate serial. |
| `PUT /api/assets/{id}` | A; id GUID; query —; J09; **V** | **204 empty**, no new ETag | 404 missing; 409 retired edit/duplicate serial. |
| `DELETE /api/assets/{id}` | A; id GUID; query/body —; **V** | **204 empty** | 404 missing; 409 referenced by restricted SQL relationships. Retirement does not remove those relationships. |
| `POST /api/assets/{id}/maintenance` | O; id GUID; query/body —; **V** | **204 empty**, GET J10 with status1/new version | 404 missing; 409 unless currently Operational0. |
| `POST /api/assets/{id}/return-to-service` | O; id GUID; query/body —; **V** | **204 empty**, GET J10 with status0/new version | 404 missing; 409 unless currently Maintenance1. |
| `POST /api/assets/{id}/retire` | A; id GUID; query/body —; **V** | **204 empty**, GET J10 with status2/new version | 404 missing; 409 if already retired. Operational or Maintenance may retire. |

### 2.7 Technician JSON samples and endpoints

**J11 TechnicianRequest** (create and PUT):

```json
{
  "name": "Alex Technician",
  "email": "technician@example.test",
  "specialization": "Hydraulics",
  "availability": 0
}
```

**J12 TechnicianResponse:**

```json
{
  "id": "22222222-2222-4222-8222-222222222222",
  "name": "Alex Technician",
  "email": "technician@example.test",
  "specialization": "Hydraulics",
  "availability": 0,
  "rowVersion": "AAAAAAAAAAE="
}
```

Name/specialization required/trimmed/max200; valid required email/max254, trimmed/lowercased and unique. Domain rejects display-name email strings. availability is 0 or1; if omitted it defaults to0, including PUT. There is **no createdAt/updatedAt** in this response. This record is not the Identity user account.

| Method and exact route | Auth / query / request | Success | Additional failures |
| --- | --- | --- | --- |
| `GET /api/technicians` | O; Q-technicians; body — | **200 P of J12** | 400 invalid filters/sort/paging; Technician role is 403. |
| `GET /api/technicians/{id}` | O; id GUID; query/body — | **200 J12**, ETag | 404 missing. |
| `POST /api/technicians` | A; query —; J11 | **201 J12**, Location and ETag | 400 fields/enum/email; 409 duplicate email. |
| `PUT /api/technicians/{id}` | A; id GUID; query —; J11; **V** | **200 J12** updated, new ETag | 404 missing; 400 fields; 409 duplicate email. Send all desired fields. |

No technician DELETE, self-profile update, automatic capacity, one-order-at-a-time enforcement, reassignment or account creation is implied by these routes.

### 2.8 Work-order and maintenance samples/endpoints

**J13 CreateWorkOrderRequest:**

```json
{
  "assetId": "11111111-1111-4111-8111-111111111111",
  "title": "Inspect hydraulic seals",
  "description": "Inspect for leaks and document the repair.",
  "priority": 2,
  "dueDate": "2027-01-01T12:00:00+00:00"
}
```

**J14 WorkOrderRequest** (PUT; assetId/assignee/status are not editable here):

```json
{
  "title": "Updated seal inspection",
  "description": "Inspect seals and test pressure.",
  "priority": 3,
  "dueDate": null
}
```

**J15 AssignWorkOrderRequest:**

```json
{ "technicianId": "22222222-2222-4222-8222-222222222222" }
```

**J16 CompleteWorkOrderRequest:**

```json
{ "notes": "Replaced the worn seal and tested pressure." }
```

**J17 WorkOrderResponse — newly created/open:**

```json
{
  "id": "33333333-3333-4333-8333-333333333333",
  "assetId": "11111111-1111-4111-8111-111111111111",
  "assignedTechnicianId": null,
  "title": "Inspect hydraulic seals",
  "description": "Inspect for leaks and document the repair.",
  "priority": 2,
  "status": 0,
  "createdAt": "2026-12-12T15:00:00+00:00",
  "dueDate": "2027-01-01T12:00:00+00:00",
  "completedAt": null,
  "rowVersion": "AAAAAAAAAAE=",
  "maintenanceRecord": null
}
```

**J18 WorkOrderResponse — assigned:**

```json
{
  "id": "33333333-3333-4333-8333-333333333333",
  "assetId": "11111111-1111-4111-8111-111111111111",
  "assignedTechnicianId": "22222222-2222-4222-8222-222222222222",
  "title": "Inspect hydraulic seals",
  "description": "Inspect for leaks and document the repair.",
  "priority": 2,
  "status": 1,
  "createdAt": "2026-12-12T15:00:00+00:00",
  "dueDate": "2027-01-01T12:00:00+00:00",
  "completedAt": null,
  "rowVersion": "AAAAAAAAAAI=",
  "maintenanceRecord": null
}
```

**J19 WorkOrderResponse — started:**

```json
{
  "id": "33333333-3333-4333-8333-333333333333",
  "assetId": "11111111-1111-4111-8111-111111111111",
  "assignedTechnicianId": "22222222-2222-4222-8222-222222222222",
  "title": "Inspect hydraulic seals",
  "description": "Inspect for leaks and document the repair.",
  "priority": 2,
  "status": 2,
  "createdAt": "2026-12-12T15:00:00+00:00",
  "dueDate": "2027-01-01T12:00:00+00:00",
  "completedAt": null,
  "rowVersion": "AAAAAAAAAAM=",
  "maintenanceRecord": null
}
```

**J20 WorkOrderResponse — completed, with the only exposed maintenance-record shape:**

```json
{
  "id": "33333333-3333-4333-8333-333333333333",
  "assetId": "11111111-1111-4111-8111-111111111111",
  "assignedTechnicianId": "22222222-2222-4222-8222-222222222222",
  "title": "Inspect hydraulic seals",
  "description": "Inspect for leaks and document the repair.",
  "priority": 2,
  "status": 3,
  "createdAt": "2026-12-12T15:00:00+00:00",
  "dueDate": "2027-01-01T12:00:00+00:00",
  "completedAt": "2026-12-12T16:00:00+00:00",
  "rowVersion": "AAAAAAAAAAQ=",
  "maintenanceRecord": {
    "id": "44444444-4444-4444-8444-444444444444",
    "notes": "Replaced the worn seal and tested pressure.",
    "completedAt": "2026-12-12T16:00:00+00:00"
  }
}
```

**J21 WorkOrderResponse — cancelled from Assigned:**

```json
{
  "id": "33333333-3333-4333-8333-333333333333",
  "assetId": "11111111-1111-4111-8111-111111111111",
  "assignedTechnicianId": "22222222-2222-4222-8222-222222222222",
  "title": "Inspect hydraulic seals",
  "description": "Inspect for leaks and document the repair.",
  "priority": 2,
  "status": 4,
  "createdAt": "2026-12-12T15:00:00+00:00",
  "dueDate": "2027-01-01T12:00:00+00:00",
  "completedAt": null,
  "rowVersion": "AAAAAAAAAAU=",
  "maintenanceRecord": null
}
```

These are independent illustrative snapshots, not a permissible Completed→Cancelled sequence. GET/PUT/list return the same WorkOrderResponse shape with actual current fields. Cancelling Open retains assignedTechnicianId=null; cancelling Assigned/InProgress preserves its assignee. Records do not expose workOrderId separately in their nested HTTP response. No assetName, technicianName, updatedAt, startedAt, cancelledAt, cancellation reason, attachments, parts or costs are present.

Title/description are required/trimmed/max200/4000; priority accepts0..3 and defaults0 if omitted. Optional dueDate defaults null; on PUT an omitted dueDate clears it, and omitted priority resets to0. AssetId on create and technicianId on assign must be nonempty GUIDs. Due date cannot precede original order creation. Completion notes required/trimmed/max4000. PUT changes only title, description, priority and dueDate; it does not move the order to another asset or change status/assignment.

| Method and exact route | Auth / query / request | Success | Additional failures / rules |
| --- | --- | --- | --- |
| `GET /api/work-orders` | S-own; Q-orders; body — | **200 P of WorkOrderResponse** (J17–J21) | 400 filters/sort/paging; 403 another technician filter. Unassigned Open orders are absent for Technician. |
| `GET /api/work-orders/{id}` | S-own; id GUID; query/body — | **200 WorkOrderResponse**, ETag | 404 missing; 403 existing order not assigned to this Technician. |
| `POST /api/work-orders` | O; query —; J13 | **201 J17**, Location and ETag | 400 fields/date; 404 missing asset; 409 retired asset. |
| `PUT /api/work-orders/{id}` | O; id GUID; query —; J14; **V** | **200 WorkOrderResponse** with changed details/new ETag | 404 missing; 400 fields/date; 409 Completed/Cancelled details edit. |
| `POST /api/work-orders/{id}/assign` | O; id GUID; query —; J15; **V** | **200 J18**, new ETag | 404 order/asset/technician missing; 409 non-Open order, retired asset or unavailable technician. No self-claim/reassignment. |
| `POST /api/work-orders/{id}/start` | S-own; id GUID; query/body —; **V** | **200 J19**, new ETag | 404 order/asset missing; 403 foreign assignment; 409 not Assigned or retired asset. |
| `POST /api/work-orders/{id}/complete` | S-own; id GUID; query —; J16; **V** | **200 J20**, new ETag | 404 order missing; 403 foreign assignment; 400 notes; 409 not InProgress or unique-record conflict. Completion does not check active asset again. |
| `POST /api/work-orders/{id}/cancel` | O; id GUID; query/body —; **V** | **200 J21**, new ETag | 404 missing; 409 Completed/Cancelled. No cancellation body/reason contract. |

There is no work-order DELETE/PATCH/reopen/reassign endpoint and no `/api/maintenance-records`. A maintenance-history screen can derive records from authorized work-order results, but no independent paged history/date-search API exists. Technicians cannot call the full technician directory to resolve names; use their `/auth/me` mapping and supported asset/order data instead of unauthorized directory calls.

### 2.9 Dashboard sample and endpoint

**J22 DashboardResponse:**

```json
{
  "totalAssets": 12,
  "operationalAssets": 8,
  "assetsInMaintenance": 3,
  "retiredAssets": 1,
  "totalTechnicians": 4,
  "availableTechnicians": 3,
  "openWorkOrders": 2,
  "assignedWorkOrders": 2,
  "inProgressWorkOrders": 1,
  "completedWorkOrders": 5,
  "cancelledWorkOrders": 1,
  "overdueWorkOrders": 1
}
```

| Method and exact route | Auth / parameters | Success | Errors and semantics |
| --- | --- | --- | --- |
| `GET /api/dashboard/summary` | O; no path/query/body | **200 J22** | Common 401/403/500. Technician receives403. Counts are global to this installation, no date/site/user filter. |

Overdue means dueDate < server UTC now and status not Completed/Cancelled. Null due dates do not count. Counts are independent SQL aggregates, not an atomic multi-table snapshot. No totalWorkOrders property, monthly series, completion rate, health score, alert count, revenue or costs are returned; any local derivation must be labelled and based on sufficient authorized data.

### 2.10 Equipment health samples/endpoints

**J23 SubmitHealthReadingRequest:**

```json
{
  "assetId": "11111111-1111-4111-8111-111111111111",
  "temperature": 95.5,
  "vibration": 8.2,
  "recordedAt": "2026-12-12T15:00:00+00:00"
}
```

All four properties are mandatory even when a numeric value is zero. Use `new Date().toISOString()` for a current simulated reading. Values must be finite; temperature −100..250 inclusive, vibration0..1000 inclusive. recordedAt must be within previous24h or next5min of the server's submission instant; asset must exist. The service checks existence, **not** operational/retired status here. The simulation documentation uses Celsius and mm/s; those units are not separate JSON properties or configurable metadata.

**J24 acceptance receipt:**

```json
{
  "id": "66666666-6666-4666-8666-666666666666",
  "status": "Queued",
  "durable": false
}
```

**J25 persisted EquipmentReading:**

```json
{
  "id": "66666666-6666-4666-8666-666666666666",
  "assetId": "11111111-1111-4111-8111-111111111111",
  "temperature": 95.5,
  "vibration": 8.2,
  "recordedAt": "2026-12-12T15:00:00+00:00",
  "submittedAt": "2026-12-12T15:00:01+00:00",
  "submittedBy": "55555555-5555-4555-8555-555555555555"
}
```

**J26 EquipmentAlert** (item in paged response):

```json
{
  "id": "77777777-7777-4777-8777-777777777777",
  "readingId": "66666666-6666-4666-8666-666666666666",
  "assetId": "11111111-1111-4111-8111-111111111111",
  "metric": 0,
  "observedValue": 95.5,
  "threshold": 90,
  "recordedAt": "2026-12-12T15:00:00+00:00"
}
```

| Method and exact route | Auth / query / request | Success | Additional failures and semantics |
| --- | --- | --- | --- |
| `POST /api/health-readings` | O; query —; J23 | **202 J24**, Location `/api/health-readings/{id}` | 400 required/range/time validation, 404 asset missing, 429 per-user limiter, 503 full/stopping queue. No If-Match or client idempotency key. |
| `GET /api/health-readings/{id}` | S; id GUID; query/body — | **200 J25** | 404 unknown, not persisted yet, failed or lost; no distinct processing-status response. |
| `GET /api/equipment-alerts` | S; Q-alerts; body — | **200 P of J26** | 400 invalid page/filter. An asset filter with no alerts returns an empty page, not necessarily404. |

Default thresholds are temperature **>90** and vibration **>7.1**; equality does not alert. A reading may create zero, one or two alerts. Normal readings also persist. Production server options can override thresholds; the frontend cannot query those options, so use an alert's returned threshold for its display and do not present defaults as verified production configuration.

The bounded in-process queue defaults to500; the worker defaults to two retries after the initial attempt, with cancellable delays. Accepted work may disappear on crash/restart/shutdown/exhausted failure. `202` is **not** durable SQL acknowledgement. GET does not expose a status ledger; there is no all-readings list, per-asset trend/history endpoint, latest-reading endpoint, bulk ingestion, severity/acknowledge/resolve action, subscriptions or WebSocket/SSE feed. Use bounded polling only for the just-returned ID; after a deadline show unknown/not-confirmed rather than asserting success/failure or resubmitting automatically.

### 2.11 Platform endpoints (not business JSON)

| Method and exact route | Auth / request | Success | Other statuses / frontend use |
| --- | --- | --- | --- |
| `GET /health/live` | Public; no path/query/body | **200 plain text `Healthy`** | Liveness only; does not query SQL. Do not pass through a JSON-only parser. |
| `GET /health/ready` | Public; no path/query/body | **200 plain text `Healthy`** | **503 plain text `Unhealthy`** if worker/schema query fails. Not a full business write/Identity permission check. |
| `GET /openapi/v1.json` | Public **Development only**; no request body | **200 OpenAPI JSON document**, not an application DTO | Production route absent; do not make the SPA depend on downloading it at runtime. Wrong environment/routes may produce404/auth pipeline outcomes. |
| `GET /scalar/v1` | Public **Development only**; no request body | **200 HTML documentation UI**, no JSON response DTO | Production route absent. Nginx SPA fallback must not be mistaken for backend docs. |

Health checks are mapped explicitly outside controllers; OpenAPI/Scalar are Development mappings. This catalog covers **34 controller actions plus these four platform routes**. OpenAPI metadata is helpful but not exhaustive: action/service behavior and tests determine actual bodies, permissions and error paths, and an inherited response annotation does not imply a GET can produce every annotated write conflict.

## 3. Authentication, authorization and frontend session management

### 3.1 Actual token implementation

`SecurityConfiguration.AddFleetOpsSecurity` registers ASP.NET Core Identity and `AddBearerToken(IdentityConstants.BearerScheme)`. Tokens are **opaque Data Protection-protected tickets**, not JWTs, not an OAuth/OIDC authority and not cookies. The OpenAPI bearer description explicitly says this. Do not decode tokens, derive roles from token payloads or invent `/connect/token`, `/register`, `/account/profile` or cookie-session endpoints.

Login J01 → J02. Use `Authorization: Bearer <accessToken>` on protected calls. expiresIn is seconds (configured access lifetime15min, ordinarily900). Track a client expiration instant at receipt with a small clock/network margin; server validation remains authoritative. Refresh ticket lifetime is24h **from issuance** and is not included as a separate expiresIn field. Successful refresh issues a new pair; save both. The previous refresh ticket is not single-use rotated: it remains usable until its own expiry or account-stamp revocation. Repeated refresh can extend the session through new tickets; there is no absolute multi-day session lifetime endpoint/contract.

### 3.2 Permission matrix for screen design

| Capability | Administrator | Supervisor | Technician |
| --- | --- | --- | --- |
| Assets list/detail | Yes | Yes | Yes |
| Asset create/edit/delete/retire | Yes | No | No |
| Asset maintenance/return to service | Yes | Yes | No |
| Technician directory/detail | Yes | Yes | No |
| Technician create/edit | Yes | No | No |
| Orders list/detail | All | All | Own assigned only |
| Order create/edit/assign/cancel | Yes | Yes | No |
| Order start/complete | Any eligible order | Any eligible order | Own eligible order |
| Dashboard summary | Yes | Yes | No |
| Submit health reading | Yes | Yes | No |
| Read persisted readings/alerts | Yes | Yes | Yes |
| Users/create/access/reset others | Yes | No | No |
| Own me/logout/change-password | Yes | Yes | Yes |

Client hiding is UX, not enforcement. Server repeats role/assignment checks in application services. Do not fetch forbidden dashboard/user/technician resources just to render a Technician shell. There is no role-discovery or organization endpoint; the role union is known, and `/auth/me` is the current account source.

### 3.3 Session behavior and recommended flow

1. **Anonymous startup:** with the simplest compatible approach, keep tokens in memory and require login again after a page reload. No automatic server cookie rehydration exists. If persistent login is required, explicitly review its XSS/storage tradeoffs; this backend has no HttpOnly refresh-cookie/BFF endpoint. Browser localStorage/sessionStorage both expose tokens to script. Do not pretend `credentials: include` makes opaque tokens into a secure cookie flow.
2. **Login:** send to `/api/auth/login` without an obsolete Authorization header; save the pair privately, compute access expiry, then GET `/api/auth/me`. Do not put tokens/passwords in query keys, URLs, logs, telemetry, persisted query cache or error toasts. If login succeeds but profile loading fails, report a session/bootstrap failure rather than assuming a role from form input.
3. **Protected calls:** inject bearer centrally. Use a single-flight refresh coordinator so many simultaneous401s do not all call refresh. If another request already replaced the failed access token, retry once with the newer access token instead of refreshing again. Allow only one reauthentication retry per request. Never recursively intercept login/refresh as protected requests.
4. **Refresh:** use POST J03 without bearer, update both tickets, and keep profile/permission data coherent by reloading me when establishing a refreshed session. A definitive refresh401 means clear local tokens, abort/discard old session requests, clear account-scoped caches and show login. Network/5xx/429 refresh failures are not proof of revocation: surface temporary failure, honor Retry-After and avoid a rapid loop. Do not resend business mutations after arbitrary network failures.
5. **Session generation:** increment a local generation on logout/new login; discard late refresh/profile/query/mutation results from an older generation. Shared refresh must not be cancelled because one list component unmounted, but that component's own request should use its AbortSignal. A server logout/password change can occur while requests are in flight; no code promises cancellation of already executing requests.
6. **Logout:** call protected POST `/api/auth/logout`, then clear local session/cache regardless of success for local safety. If it failed due to network, say server-wide revocation could not be confirmed. A successful call changes the security stamp, invalidating **all** that account's access/refresh tickets on subsequent requests. It is not a per-device logout.
7. **Password/access changes:** own change-password requires current password and should return the user to login; administrator resets/access changes invalidate the target's old tickets. A disabled/locked account cannot refresh/login successfully. Security stamps and current state are revalidated on protected requests; keyring replacement or configuration mismatch can also invalidate tickets.

Protected **401** means authenticate/refresh, not necessarily "password is wrong". **403** means the authenticated identity lacks role/resource permission: show a permission state and **do not refresh-loop or automatically log out**. On role/mapping changes by another admin, the old ticket typically yields401, then refresh also fails due to stamp revocation; a fresh login is required. There is no frontend-accessible session list, per-device revoke, MFA, forgot-password/email recovery or public account creation route.

## 4. TypeScript wire contracts

The following definitions can be placed in the frontend's `src/api/contracts.ts`. They describe JSON, not C# object instances. `Guid`, `DateTimeOffsetString` and `Base64RowVersion` are strings; aliases do not validate at runtime. Keep date strings in the API/cache layer and format for display; don't append `Z` to an already offset-qualified value. TS generics/casts are not runtime response validation. Add validators in the frontend if desired, using its existing tooling.

Optional request fields reflect actual server defaults; explicit null response fields are **required properties with nullable values**, not merely optional. Always submit the complete desired editable state on PUT. Enums serialize as numbers; role and receipt status are strings. `AssetTransition` is an internal application enum, **not** a body field/API command enum.

```typescript
export type Guid = string;
export type DateTimeOffsetString = string; // ISO 8601: offset or Z; potentially 7 fractional digits.
export type Base64RowVersion = string; // JSON byte[] representation, not a timestamp.
export type StrongETag = string; // Includes the double quotes exactly as received.
export type Role = 'Administrator' | 'Supervisor' | 'Technician';

export enum AssetStatus { Operational = 0, Maintenance = 1, Retired = 2 }
export enum TechnicianAvailability { Available = 0, Unavailable = 1 }
export enum WorkOrderPriority { Low = 0, Medium = 1, High = 2, Critical = 3 }
export enum WorkOrderStatus { Open = 0, Assigned = 1, InProgress = 2, Completed = 3, Cancelled = 4 }
export enum HealthMetric { Temperature = 0, Vibration = 1 }

export interface PagedResult<T> {
  items: T[];
  page: number;
  pageSize: number;
  totalCount: number;
}
export interface PageQuery { page?: number; pageSize?: number }
export interface AssetListRequest extends PageQuery {
  search?: string | null;
  status?: AssetStatus | null;
  sortBy?: 'name' | 'serialNumber' | 'createdAt' | 'status';
  descending?: boolean;
}
export interface TechnicianListRequest extends PageQuery {
  search?: string | null;
  availability?: TechnicianAvailability | null;
  sortBy?: 'name' | 'email' | 'specialization' | 'availability';
  descending?: boolean;
}
export interface WorkOrderListRequest extends PageQuery {
  search?: string | null;
  status?: WorkOrderStatus | null;
  priority?: WorkOrderPriority | null;
  assetId?: Guid | null;
  technicianId?: Guid | null;
  sortBy?: 'title' | 'createdAt' | 'dueDate' | 'priority' | 'status';
  descending?: boolean;
}
export interface UserListRequest extends PageQuery {}
export interface EquipmentAlertListRequest extends PageQuery { assetId?: Guid | null }

export interface CreateAssetRequest { name: string; serialNumber: string }
export interface UpdateAssetRequest { name: string; serialNumber: string }
export interface AssetResponse {
  id: Guid;
  name: string;
  serialNumber: string;
  status: AssetStatus;
  createdAt: DateTimeOffsetString;
  updatedAt: DateTimeOffsetString;
  rowVersion: Base64RowVersion;
}
export interface TechnicianRequest {
  name: string;
  email: string;
  specialization: string;
  availability?: TechnicianAvailability; // Omitted defaults Available, including PUT.
}
export interface TechnicianResponse {
  id: Guid;
  name: string;
  email: string;
  specialization: string;
  availability: TechnicianAvailability;
  rowVersion: Base64RowVersion;
}
export interface WorkOrderRequest {
  title: string;
  description: string;
  priority?: WorkOrderPriority; // Omitted defaults Low, including PUT.
  dueDate?: DateTimeOffsetString | null; // Omission on PUT clears it.
}
export interface CreateWorkOrderRequest extends WorkOrderRequest { assetId: Guid }
export interface AssignWorkOrderRequest { technicianId: Guid }
export interface CompleteWorkOrderRequest { notes: string }
export interface MaintenanceRecordResponse {
  id: Guid;
  notes: string;
  completedAt: DateTimeOffsetString;
}
export interface WorkOrderResponse {
  id: Guid;
  assetId: Guid;
  assignedTechnicianId: Guid | null;
  title: string;
  description: string;
  priority: WorkOrderPriority;
  status: WorkOrderStatus;
  createdAt: DateTimeOffsetString;
  dueDate: DateTimeOffsetString | null;
  completedAt: DateTimeOffsetString | null;
  rowVersion: Base64RowVersion;
  maintenanceRecord: MaintenanceRecordResponse | null;
}
export interface SubmitHealthReadingRequest {
  assetId: Guid;
  temperature: number;
  vibration: number;
  recordedAt: DateTimeOffsetString;
}
export interface HealthReadingReceipt {
  id: Guid;
  status: 'Queued'; // String literal, not WorkOrderStatus.
  durable: false;
}
export interface EquipmentReadingResponse {
  id: Guid;
  assetId: Guid;
  temperature: number;
  vibration: number;
  recordedAt: DateTimeOffsetString;
  submittedAt: DateTimeOffsetString;
  submittedBy: string;
}
export interface EquipmentAlertResponse {
  id: Guid;
  readingId: Guid;
  assetId: Guid;
  metric: HealthMetric;
  observedValue: number;
  threshold: number;
  recordedAt: DateTimeOffsetString;
}
export interface DashboardResponse {
  totalAssets: number;
  operationalAssets: number;
  assetsInMaintenance: number;
  retiredAssets: number;
  totalTechnicians: number;
  availableTechnicians: number;
  openWorkOrders: number;
  assignedWorkOrders: number;
  inProgressWorkOrders: number;
  completedWorkOrders: number;
  cancelledWorkOrders: number;
  overdueWorkOrders: number;
}
export interface LoginRequest { email: string; password: string }
export interface RefreshRequest { refreshToken: string }
export interface TokenResponse {
  tokenType: 'Bearer';
  accessToken: string;
  expiresIn: number; // Seconds for the access token only.
  refreshToken: string;
}
export interface ChangePasswordRequest { currentPassword: string; newPassword: string }
export interface CreateUserRequest {
  email: string;
  password: string;
  role: Role;
  technicianId?: Guid | null;
}
export interface UserAccessRequest {
  role: Role;
  technicianId?: Guid | null;
  isEnabled?: boolean; // Omitted defaults true; send the intended value explicitly.
}
export interface ResetUserPasswordRequest { newPassword: string }
export interface AccountResponse {
  id: Guid;
  email: string;
  role: Role;
  technicianId: Guid | null;
  isEnabled: boolean;
}
export interface ProblemDetails {
  type?: string | null;
  title?: string | null;
  status?: number | null;
  detail?: string | null;
  instance?: string | null;
  traceId?: string;
  errors?: Record<string, string[]>;
  [extension: string]: unknown;
}
export interface ValidationProblemDetails extends ProblemDetails {
  errors: Record<string, string[]>;
}

// Internal persistence schema reference ONLY: no audit HTTP endpoint exists.
// Do not wire an audit screen to a fabricated /api/audit-logs route.
export interface StoredAuditLog {
  id: Guid;
  entityId: Guid;
  entityType: string;
  action: 'Created' | 'Updated' | 'Deleted';
  actorId: string; // Can be an account ID or 'system', not always a GUID.
  timestamp: DateTimeOffsetString;
}

// Frontend transport envelopes, NOT additional backend JSON fields.
export interface ApiResult<T> {
  data: T;
  status: number;
  etag: StrongETag | null;
  location: string | null;
}
export interface Versioned<T> { value: T; etag: StrongETag }
```

Use `void` for 204 data. Domain EquipmentReading/EquipmentAlert do not have separate C# response DTOs; the TypeScript names above describe their serialized public properties. Internal AssetDto/TechnicianDto/WorkOrderDto map to HTTP response records; they are not extra endpoints. Internal MaintenanceRecord's WorkOrderId is omitted from MaintenanceRecordResponse. Status/role display components should have an unknown-value fallback in case future server versions expand an enum, rather than crash or invent a meaning.

## 5. Business rules and optimistic concurrency for UI behavior

### 5.1 Asset/order action rules

| Current asset status | Allowed lifecycle action | Permission | Other restrictions |
| --- | --- | --- | --- |
| Operational0 | maintenance → Maintenance1; retire → Retired2 | O; A for retire | Details editable by A; referenced deletion may conflict. |
| Maintenance1 | return-to-service → Operational0; retire → Retired2 | O; A for retire | Details editable by A; maintenance again is409. |
| Retired2 | No lifecycle transition or details edit | None | No restore/reopen action. Creation/assignment/start of orders for retired assets is409. DELETE is still an A conditional operation if relationships permit; retirement alone is not a delete ban. |

| Current order status | Allowed operation | Result / restriction |
| --- | --- | --- |
| Open0 | Edit (O); assign (O); cancel (O) | Assign needs existing Available technician and nonretired asset. No start/complete/self-claim. |
| Assigned1 | Edit (O); start (S-own); cancel (O) | Start needs active/nonretired asset. No reassign. |
| InProgress2 | Edit (O); complete (S-own); cancel (O) | Complete needs valid notes; saves order + one record + audits atomically. |
| Completed3 | Read | No edit/start/complete/cancel/reopen. |
| Cancelled4 | Read | No edit/reassign/start/complete/reopen. |

Availability is a manually managed eligibility flag checked at assignment; assignment/start/completion does not automatically toggle it or restrict a technician to one order. Asset status does not automatically change during order lifecycle. Cancelling retains any existing assignment; it creates no completion record. Overdue is derived server-side, not a stored order status enum. Eligibility reads across different entities are not a guarantee of atomic cross-entity scheduling; handle server conflicts even when a button looked enabled.

User-management forms must preserve full desired role/mapping/enabled state. You cannot edit your own access using `/users/{id}/access`, remove the last enabled administrator, or reset your own password through the admin reset route. Do not create the UI's own delete/unlink/self-edit API conventions.

### 5.2 ETag handling

1. Read/create the asset, technician or order and store `response.headers.get('ETag')` with that exact resource snapshot. Header example: `ETag: "AAAAAAAAAAE="` (the quotes are part of its value).
2. Submit the current ETag in `If-Match` on that resource's PUT/DELETE/action POST. Do not put rowVersion in the JSON as a replacement for the header. Reject a missing local version before opening a destructive action if appropriate, but still handle server428.
3. For JSON 200 technician/order mutations, replace both body and version with the returned pair. For asset 204, invalidate/refetch detail before another write; no new ETag is returned.
4. On412 reload and show a reconciliation state while preserving the user's unsaved edit. Never silently acquire a newer version and overwrite another user's changes. On409 show lifecycle/relationship/unique conflict and refresh relevant state.
5. Do not store a version separately from the body or use a refetched ETag with a stale edit snapshot. List items contain rowVersion, but detail-first editing is safer. A synthetic fallback can quote the Base64 version only if it is from the same server snapshot; header retrieval is preferred.

Only **one strong quoted canonical Base64 encoding of eight bytes** is accepted. Weak `W/`, `*`, comma-separated tags, unquoted data, invalid length and embedded whitespace are rejected. An ETag is not a date, integer, client checksum or authorization proof. GET endpoints emit ETags but do not implement an explicit If-None-Match/304 conditional-read contract.

Two O assignments sharing an ETag produce one successful winner; the losing SQL update can return412. Two completions can yield one200 and a409 or412 loser because of maintenance-record uniqueness versus version ordering. Neither losing write should leave a second record/audit effect; tests assert persisted outcomes. A Technician trying to assign themselves is403 before this race is relevant.

### 5.3 Health UI semantics

Treat the receipt as a local transient submission state, not an EquipmentReadingResponse or an alert. Normal values produce no alert and still persist a reading. Two exceeded metrics produce two independent immutable alert rows. No resolution/severity/health-score field can be inferred from their presence.

After accepting a reading, poll its Location or known reading-ID route with a finite deadline. A just-accepted404 can be treated as "not confirmed yet" only in this narrow flow; a normal detail404 should be a missing-resource UI. Successful reading retrieval can trigger alert invalidation. The server can lose work permanently, so a timeout is **unknown/not confirmed**, not a promise to finish later. No automatic resubmission on timeout/transport error: another POST generates a new ID and could duplicate a reading that actually committed.

## 6. Recommended React/TypeScript integration

These are **proposed frontend files**, not backend changes or a claim that they already exist in your separate repository. Adapt imports/build-tool settings to that repository. A useful structure is:

```text
src/api/contracts.ts          # Section 4 wire types, no mock-only fields
src/api/http.ts               # JSON transport, error normalization, response headers
src/api/session.ts            # In-memory tickets, single-flight refresh, session generation
src/api/assets.ts             # Typed resource methods, exact paths
src/api/workOrders.ts
src/api/technicians.ts
src/api/health.ts
src/api/users.ts
src/auth/AuthProvider.tsx      # Current account, login/logout UX and cache boundaries
src/queries/keys.ts            # Session-scoped parameterized keys
src/queries/*.ts               # Query/mutation hooks, permission guards and invalidation
```

### 6.1 Reusable transport core (`http.ts`)

The implementation below intentionally supports these APIs' JSON/204 responses, captures ETag/Location/Retry-After, preserves false/zero filters and distinguishes HTTP, network and protocol failures. It does not parse health-probe text. Runtime body validation beyond JSON is optional separate work; `as T` is not a schema check.

```typescript
import type { ApiResult, ProblemDetails, StrongETag } from './contracts';

export class ApiError extends Error {
  constructor(
    public readonly kind: 'http' | 'network' | 'protocol',
    public readonly status: number,
    public readonly problem: ProblemDetails,
    public readonly retryAfter: string | null = null,
  ) { super(problem.title ?? 'API request failed'); }
}
export interface JsonRequest {
  method?: 'GET' | 'POST' | 'PUT' | 'DELETE';
  query?: object;
  body?: unknown;
  etag?: StrongETag;
  signal?: AbortSignal;
  accessToken?: string;
}
export function queryString(values: object = {}): string {
  const params = new URLSearchParams();
  for (const [key, value] of Object.entries(values)) {
    if (value === null || value === undefined) continue;
    if (!['string', 'number', 'boolean'].includes(typeof value)) {
      throw new TypeError('Only scalar query values are supported');
    }
    params.set(key, String(value)); // Includes status=0 and descending=false.
  }
  const encoded = params.toString();
  return encoded ? `?${encoded}` : '';
}
export function createHttpClient(apiBase: string) {
  const base = apiBase.replace(/\/+$/, '');
  return async function request<T>(path: string, options: JsonRequest = {}): Promise<ApiResult<T>> {
    if (!path.startsWith('/') || path.startsWith('//') || /[?#]/.test(path)) {
      throw new TypeError('Use a relative resource path; pass query values separately');
    }
    const headers = new Headers({ Accept: 'application/json, application/problem+json' });
    if (options.accessToken) headers.set('Authorization', `Bearer ${options.accessToken}`);
    if (options.etag) headers.set('If-Match', options.etag);
    if (options.body !== undefined) headers.set('Content-Type', 'application/json');
    let response: Response;
    try {
      response = await fetch(base + path + queryString(options.query), {
        method: options.method ?? 'GET', headers, signal: options.signal,
        body: options.body === undefined ? undefined : JSON.stringify(options.body),
        credentials: 'omit', cache: 'no-store', redirect: 'error',
      });
    } catch (error) {
      if (options.signal?.aborted || (error instanceof DOMException && error.name === 'AbortError')) throw error;
      throw new ApiError('network', 0, { title: 'Network request failed' });
    }
    const result = {
      status: response.status,
      etag: response.headers.get('ETag'),
      location: response.headers.get('Location'),
    };
    if (response.status === 204) return { ...result, data: undefined as T };
    let raw: string;
    try { raw = await response.text(); }
    catch (error) {
      if (options.signal?.aborted || (error instanceof DOMException && error.name === 'AbortError')) throw error;
      throw new ApiError('network', 0, { title: 'API response could not be read' });
    }
    const contentType = response.headers.get('Content-Type') ?? '';
    const isJson = /(?:\/json|\+json)(?:;|$)/i.test(contentType);
    let payload: unknown;
    let parsed = false;
    if (isJson && raw) {
      try { payload = JSON.parse(raw); parsed = true; } catch { /* handled below */ }
    }
    if (!response.ok) {
      const candidate = parsed && payload && typeof payload === 'object' && !Array.isArray(payload)
        ? payload as ProblemDetails : {};
      throw new ApiError('http', response.status, {
        ...candidate, status: response.status,
        title: typeof candidate.title === 'string' ? candidate.title : `Request failed (${response.status})`,
      }, response.headers.get('Retry-After'));
    }
    if (!parsed) {
      throw new ApiError('protocol', response.status, {
        title: 'Expected JSON; check the API prefix and proxy routing',
      }); // A SPA index.html response must not masquerade as business data.
    }
    return { ...result, data: payload as T };
  };
}
```

Use a trusted configured HTTPS base for remote calls, or `/api` for same-origin; don't let arbitrary user input choose a bearer destination. Resource paths use encoded IDs. Error `status` is actual HTTP status, with0 reserved for network failure; do not confuse a JSON200 protocol error with a server502. Aborts should not generate generic failure toasts. Restrict/sanitize error detail display; do not render proxy HTML or assume every validation problem has a field dictionary. Map known field keys case-insensitively while retaining JSON-path errors as form-level messages.

### 6.2 Session coordinator (`session.ts`)

This compatible baseline keeps tickets in memory. The UI/AuthProvider owns loading me, proactive refresh scheduling if desired, and query cancellation/clearing. `onSessionEnded` must clear user state and session-scoped query/mutation effects. Clear old caches before installing a different login; do not put tickets into those caches. Do not call GET-profile through the refresh function recursively while it is single-flight.

```typescript
import type { AccountResponse, LoginRequest, TokenResponse, ApiResult } from './contracts';
import { ApiError, createHttpClient } from './http';
import type { JsonRequest } from './http';

export class SessionChangedError extends Error {}
export function createSessionApi(apiBase: string, onSessionEnded: () => void) {
  const raw = createHttpClient(apiBase);
  let tokens: TokenResponse | null = null;
  let generation = 0;
  let refreshFlight: { generation: number; task: Promise<void> } | null = null;
  let accessExpiresAt = 0;
  const unauthorized = (e: unknown): e is ApiError => e instanceof ApiError && e.status === 401;
  const ensureCurrent = (expected: number) => {
    if (generation !== expected) throw new SessionChangedError('Session changed during request');
  };
  const save = (next: TokenResponse) => {
    tokens = { ...next };
    accessExpiresAt = Date.now() + next.expiresIn * 1000;
  };
  function clearSession() {
    generation++; tokens = null; accessExpiresAt = 0;
    onSessionEnded();
  }
  async function refresh(expected: number): Promise<void> {
    ensureCurrent(expected);
    if (refreshFlight?.generation === expected) return refreshFlight.task;
    const refreshToken = tokens?.refreshToken;
    if (!refreshToken) {
      clearSession();
      throw new ApiError('http', 401, { title: 'Authentication required' });
    }
    const task = (async () => {
      const timeoutController = new AbortController();
      const timeout = setTimeout(() => timeoutController.abort(), 15_000);
      try {
        const result = await raw<TokenResponse>('/auth/refresh', {
          method: 'POST', body: { refreshToken }, signal: timeoutController.signal,
          // No bearer; shared refresh owns its deadline, not a component's signal.
        });
        ensureCurrent(expected);
        save(result.data);
      } catch (error) {
        if (generation === expected && unauthorized(error)) clearSession();
        if (timeoutController.signal.aborted) {
          throw new ApiError('network', 0, { title: 'Session refresh timed out' });
        }
        throw error; // Retain session on network/429/5xx; let UI handle temporary failure.
      } finally {
        clearTimeout(timeout);
        if (refreshFlight?.generation === expected) refreshFlight = null;
      }
    })();
    refreshFlight = { generation: expected, task };
    return task;
  }
  async function request<T>(path: string, options: Omit<JsonRequest, 'accessToken'> = {}): Promise<ApiResult<T>> {
    const expected = generation;
    const sentToken = tokens?.accessToken;
    const send = (accessToken?: string) => raw<T>(path, { ...options, accessToken });
    try {
      const result = await send(sentToken);
      ensureCurrent(expected);
      return result;
    } catch (error) {
      ensureCurrent(expected);
      if (!unauthorized(error)) throw error;
      if (options.signal?.aborted) throw options.signal.reason;
      if (!tokens || tokens.accessToken === sentToken) await refresh(expected);
      ensureCurrent(expected);
      try {
        const result = await send(tokens?.accessToken); // Only once, following a pre-controller401.
        ensureCurrent(expected);
        return result;
      } catch (retryError) {
        if (generation === expected && unauthorized(retryError)) clearSession();
        throw retryError;
      }
    }
  }
  return {
    request,
    clearSession,
    accessExpiresAt: () => accessExpiresAt,
    generation: () => generation,
    async login(body: LoginRequest): Promise<AccountResponse> {
      clearSession(); // Cancels the old UI/account cache boundary through the callback.
      const expected = generation;
      const result = await raw<TokenResponse>('/auth/login', { method: 'POST', body });
      ensureCurrent(expected);
      save(result.data);
      return (await request<AccountResponse>('/auth/me')).data;
    },
    async logout(): Promise<void> {
      const expected = generation;
      try { await request<void>('/auth/logout', { method: 'POST' }); }
      finally { if (generation === expected) clearSession(); }
    },
  };
}
```

This is reference frontend code, not a newly implemented backend auth feature. Ensure the session callback cancels queries and clears cache/profile on account changes; guard mutation callbacks by captured generation too. A me-request network failure after login should leave an explicit profile-loading/error state (or end the session deliberately); do not grant permissions from form input. Automatic proactive refresh and a persistent-login mechanism are not included. Add frontend unit tests for parallel401, logout during refresh, a late login result, refresh429 and account switching before using any coordinator in production. Never automatically retry a business operation for an arbitrary fetch/network exception; an actual protected401 from this source occurs before the controller executes, which is the narrow retry case used here.

### 6.3 Typed resource methods and TanStack Query

If the frontend uses TanStack Query **v5**, keep its cache as server state and keep tickets/profile lifecycle in a separate auth layer. These examples assume a single exported `api` instance created with `createSessionApi` and a configured API prefix. Obtain the reactive session generation/account from AuthProvider; the getter is not itself a React subscription.

```typescript
// assets.ts; `api` is the AuthProvider-owned shared session API, never one per render.
import type { AssetListRequest, AssetResponse, PagedResult, UpdateAssetRequest, StrongETag } from './contracts';
import { api } from './instance';

export const assetsApi = {
  list: (query: AssetListRequest, signal?: AbortSignal) =>
    api.request<PagedResult<AssetResponse>>('/assets', { query, signal }),
  get: (id: string, signal?: AbortSignal) =>
    api.request<AssetResponse>(`/assets/${encodeURIComponent(id)}`, { signal }),
  update: (id: string, body: UpdateAssetRequest, etag: StrongETag) =>
    api.request<void>(`/assets/${encodeURIComponent(id)}`, { method: 'PUT', body, etag }),
};
```

```typescript
// Example hook options inside a component/custom hook with AuthProvider values.
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { ApiError } from '../api/http';
import { assetsApi } from '../api/assets';
import type { AssetListRequest, UpdateAssetRequest, StrongETag } from '../api/contracts';

export function useAssetIntegration(
  sessionScope: string, // Reactive generation + account identity; never a ticket.
  authenticated: boolean,
  query: AssetListRequest,
) {
  const cache = useQueryClient();
  const prefix = ['fleetops', sessionScope] as const;
  const assets = useQuery({
    queryKey: [...prefix, 'assets', 'list', query],
    queryFn: ({ signal }) => assetsApi.list(query, signal),
    enabled: authenticated,
    staleTime: 10_000,
    retry: (count, error) => count < 1 && error instanceof ApiError &&
      (error.kind === 'network' || [500, 502, 503, 504].includes(error.status)),
  });
  const update = useMutation({
    mutationFn: (input: { id: string; body: UpdateAssetRequest; etag: StrongETag }) =>
      assetsApi.update(input.id, input.body, input.etag),
    retry: false,
    onSuccess: async () => {
      await Promise.all([
        cache.invalidateQueries({ queryKey: [...prefix, 'assets'] }),
        cache.invalidateQueries({ queryKey: [...prefix, 'dashboard'] }),
      ]);
      // Refetch this asset detail before enabling another versioned write.
      // Detail hooks use this same assets prefix for invalidation.
    },
  });
  return { assets, update };
}
```

Use the same `[fleetops, sessionScope, resource, ...params]` convention for detail/order/technician/alert/user/dashboard hooks. Store detail `ApiResult<T>` or `{value, etag}` together; don't strip its ETag. Guard dashboard/technician/user hooks by actual role, not merely logged-in state. Do not reuse previous-account placeholder data, persist protected query caches by default, or retry401/403/409/412/428/429. Alert lists are safe reads but just-accepted reading404 polling is a separate bounded workflow. The sample one-retry GET policy is a recommendation, not permission to load-test or spam a degraded server; honor Retry-After where present.

In this sample, the list hook keeps the transport envelope: render `assets.data?.data.items`, and read page metadata from `assets.data?.data`. You can consistently unwrap list data at the resource boundary instead; keep detail ETags attached to their corresponding snapshots.

The hook uses a captured sessionScope for keys. Integrate a generation check/abort guard for mutation completion before displaying toasts or navigating; session logout must discard old results. Avoid optimistic server lifecycle transitions unless rollback/version handling is fully designed. Disable repeated submission while a mutation is pending and reconcile ambiguous transport failures through reads.

| Mutation | Invalidate/update after confirmed success |
| --- | --- |
| Asset create/edit/delete/lifecycle | Asset lists/details and dashboard; remove deleted detail. Refetch on204 for a new version. Refresh any local joins displaying asset data. |
| Technician create/edit | Technician lists/details, dashboard and assignment UI eligibility options; refresh local technician-name joins. Availability does not automatically follow order state. |
| Work-order create/edit/assign/start/complete/cancel | Order lists/details, dashboard and any derived maintenance-history view; replace200 detail + ETag together. No automatic asset-status/availability change should be invented. |
| Health POST202 | Keep receipt separately. After persisted GET succeeds, invalidate reading/alert views. A202 alone doesn't prove new alerts are queryable. |
| User create/access/reset | User lists/details. Target sessions may be revoked; own password change/logout clears current session and account-scoped caches. |
| New login/account change/session ended | Cancel queries, clear old caches/profile and reject old-generation asynchronous work. Tickets must never be cache keys. |

For a user-facing409/412, refresh relevant detail/list and present a conflict workflow **without losing the unsaved form**. For validation400 normalize field keys and show form errors. For403 retain the session and show access denied. For401 after failed refresh return to login. For429/503 expose retry timing and don't restart mutation automatically.

References for the recommended library patterns: [TanStack invalidation after mutations](https://tanstack.com/query/latest/docs/framework/react/guides/invalidations-from-mutations), [passing AbortSignal to query functions](https://tanstack.com/query/latest/docs/framework/react/guides/query-cancellation). These recommendations do not establish which version is installed in your frontend.

### 6.4 Local development: use a proxy before requesting backend CORS changes

The current backend registers **no AddCors/UseCors policy**. A browser at localhost5173 calling localhost5253 directly is cross-origin; Authorization/If-Match/JSON requests can require a preflight that the current app does not authorize as a CORS integration. A successful curl/Postman request does not prove browser CORS works.

If the React project uses Vite, merge this into its **existing frontend configuration** rather than replacing plugins/build settings:

```typescript
// Illustrative vite.config.ts in the FRONTEND repository.
import { defineConfig } from 'vite';
export default defineConfig({
  server: {
    host: 'localhost',
    proxy: {
      '/api': {
        target: 'http://127.0.0.1:5253', // Match the chosen running Development API.
        changeOrigin: true,
        // No rewrite: ASP.NET expects the /api prefix to remain.
      },
      '/health': { target: 'http://127.0.0.1:5253', changeOrigin: true },
    },
  },
});
```

Frontend `.env.local` and a same-origin `.env.production` can use:

```dotenv
VITE_API_BASE_URL=/api
```

Instantiate `createSessionApi(import.meta.env.VITE_API_BASE_URL ?? '/api', onSessionEnded)` in the frontend. Vite environment variables are build-time/public; rebuilding or a deliberate runtime-public config mechanism is required to change them after bundling. Never add database, AWS credentials, bootstrap password or refresh token values to VITE_* variables. If the frontend uses a different bundler, use its corresponding public environment mechanism without assuming Vite is installed.

The browser calls `http://localhost:5173/api/assets`; the development server forwards to the backend, so the browser sees one origin and response headers remain readable. Do not strip `/api`, point the proxy at the frontend itself, or expose a local API to the network just to solve CORS. If you deliberately choose a cross-origin deployment later, backend work is needed for an exact-origin CORS policy, approved methods/headers and exposure of ETag/Location/Retry-After; that work is **not performed here**. No wildcard credentialed CORS recommendation applies to this bearer-only design.

### 6.5 Same-origin production through Nginx

Recommended browser URLs are `https://<public-origin>/` for the SPA and `/api/...` for backend requests. RDS stays private behind the API. Serve the built SPA, **not** the Vite development server, and preserve backend paths, Authorization, If-Match, status codes, bodies and ETags. The template below is illustrative and has not been applied or validated against your live EC2 topology. Reserved example hostname/paths/upstream must be replaced by operators, not inferred as your deployment values.

```nginx
# Example only: Nginx itself terminates TLS and the API is loopback-bound.
server {
    listen 443 ssl;
    server_name fleetops.example.com;
    ssl_certificate     /etc/nginx/tls/example-fullchain.pem;
    ssl_certificate_key /etc/nginx/tls/example-private-key.pem;
    root /srv/fleetops/frontend/dist;

    location /api/ {
        proxy_pass http://127.0.0.1:8080; # NO trailing URI slash: retain /api/...
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header Authorization $http_authorization;
        proxy_set_header If-Match $http_if_match;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_cache off;
        proxy_intercept_errors off; # Do not convert API401/404 into SPA HTML200.
        gzip off; # Avoid an intermediary weakening/replacing the strong ETag.
    }
    location /health/ {
        proxy_pass http://127.0.0.1:8080;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_intercept_errors off;
        # Restrict probe exposure to your actual monitoring/ingress needs.
    }
    location / {
        try_files $uri $uri/ /index.html;
    }
}
```

This is not a complete TLS/redirect/hardening/asset-cache configuration. If TLS terminates at an AWS load balancer **before** Nginx, the example's `$scheme` can be HTTP and cannot blindly replace the original HTTPS scheme. Configure the real trusted ingress chain and backend KnownProxies/KnownNetworks deliberately; the backend currently processes one forwarded hop. Do not trust browser-supplied forwarded headers. AllowedHosts must include the genuine public hostname; probe Host headers must also match. Keep API process and DB ports inaccessible to public browsers and retain the Data Protection keyring across backend replacements.

An Nginx `proxy_pass .../` URI rewrite can remove `/api` and break routing. Global gzip/CDN/Brotli/ETag rewrite rules can yield weak `W/` tags that this backend rejects; verify the browser receives the original strong version header. Same-origin needs no CORS header exposure; cross-origin does. A200 HTML login/list response usually points to SPA fallback/proxy routing, not a valid empty JSON result. Reference: [Nginx proxy URI/header behavior](https://nginx.org/en/docs/http/ngx_http_proxy_module.html#proxy_pass), [Vite development proxy](https://vite.dev/config/server-options#server-proxy).

## 7. Integration evidence and frontend acceptance checklist

### 7.1 Existing test sources inspected

These are **source-backed workflows**, not newly executed tests against EC2/RDS. Historical suite counts in older reports are not a fresh assertion about the deployed API. This handoff did not run mutating requests, bootstrap credentials, migrations, or the integration suite. The separate frontend has not been inspected, wired or tested here.

| Backend test source | Concrete request/response behavior to reproduce |
| --- | --- |
| `tests/FleetOps.Api.Tests/TestAccounts.cs` | Login JSON → accessToken/refreshToken; bearer GET me; admin-created account then real login. Uses genuine Identity tokens, not a fake auth header scheme. |
| `MaintenanceApiTests.WorkOrderLifecycleCommitsCompletionRecordAndAudit` | Create asset/technician/order → PUT → assign → start → complete, carry each returned ETag;200 completion includes notes; terminal cancel409. |
| `MaintenanceApiTests.AssetLifecycleAndTerminalStateAreEnforced` | Asset maintenance204; stale return-to-service412; refetch/new tag permits return; retired order-create409. |
| `MaintenanceApiTests.Assets.cs` | Asset201/Location/ETag, paged list/detail, PUT/DELETE204, duplicate serial409, stale writes412, missing428, malformed strong tags400, server-owned fields ignored, malformed JSON400 and wrong media415. |
| `MaintenanceApiTests.TechnicianEditAndAvailabilityControlAssignment` | Unavailable assignment409; technician PUT200/new ETag; stale update412; case-insensitive duplicate email409. |
| `MaintenanceApiTests.PaginationFiltersSortsAndDashboardReflectState` | Query shape/filter/order/count matches stored data; dashboard uses documented status counts. |
| `SecurityApiTests` | Invalid/forged/expired tickets, lockout/rate limits, supervisor restrictions, technician own filtering, foreign order403, unsupported escalation, mapping validation, disable/role/logout/password/reset/relink revocation. |
| `SecurityApiTests.Health.cs` | Technician ingestion403, O ingestion202, saturated503/Retry-After5, rate429/Retry-After60, trusted forwarded HTTPS versus spoofed headers. |
| `MaintenanceApiTests.Health.cs` | Reading202/durable=false; wait for persisted row then GET200 and paged alerts; invalid/missing fields400, asset404; readiness503 for missing health schema. |
| Concurrent HTTP assignment/completion tests | Only one authorized concurrent winner; loser has412 or completion409; one persisted completion record/audit outcome. |

### 7.2 Checklist for replacing mocks against a disposable/local backend

- [ ] Agree the API commit/deployed version, actual public origin, local port and SPA/API prefix. Keep production integration read-only until deliberately authorized; never run local setup/test seeding against RDS.
- [ ] Login as each real role with privately entered credentials; verify me's exact fields, account role/mapping and token expiry handling. Validate invalid password, disabled/locked state UX and logout without exposing reasons/secrets.
- [ ] Test concurrent protected401s produce one refresh attempt; new access/refresh pair replaces both; refresh401 clears session/cache; refresh429/network outage does not create a loop or masquerade as revoked identity. Test logout/account switch during pending requests.
- [ ] Gate pages and hooks: Technician does not fetch dashboard/users/directory and never sees unassigned/foreign orders. Server403 is access denied, not an auto-refresh or mock fallback.
- [ ] Render list envelopes and empty states; apply each documented filter/sort/page set, preserve status0/availability0/descendingfalse, reset page after filter changes and validate max100. Unknown enum values render a safe fallback.
- [ ] Create/read/update/delete an asset; verify201 Location,204 empty handling, unique serial409, referential deletion409 and server-generated fields. Preserve input on errors.
- [ ] Test asset lifecycle with current ETags, retirement restrictions and detail refetch after204. Verify Nginx/browser ETag visibility and that it remains strong/quoted.
- [ ] Create/edit technicians separately from login accounts; test normalized email, duplicate409, availability changes and stale version errors. Do not assume assignment auto-changes availability.
- [ ] Create/edit/assign/start/complete/cancel orders according to role/state. Verify exact numeric enums, null dates/assignee/record, full PUT semantics, notes and nested record. Do not invent reassign/reopen/delete calls.
- [ ] Simulate two editors:409/412 preserves unsaved form and prompts reconciliation; no silent retry with a new ETag. Test missing428, malformed400 and current200/204 version replacement.
- [ ] Verify dashboard exact field names and overdue definition; don't substitute page length for a global count or invent absent chart series.
- [ ] Submit a current health reading with all four fields; check202 receipt distinct from persisted reading; bounded404 polling; after persistence refresh alerts. Test zero/equality/exceeded values, invalid finite/time/range inputs, queue503 and rate429. A timeout remains not-confirmed, with no automatic POST replay.
- [ ] Create/administer users with exactly supported fields; test role/mapping requirements, self-access/reset restrictions and disabled-state handling. Password/reset success revokes old target sessions. Technician-record creation is not user creation.
- [ ] Normalize validation dictionaries and non-field ProblemDetails, absent bodies and proxy HTML/502 failures. Do not show stack traces/tickets or persist them in analytics.
- [ ] Test cancellation/navigation without stale data/toasts; clear session-scoped caches on logout/account change. Verify query invalidation versus optimistic UI for all mutation classes.
- [ ] In the browser, verify development proxy and production same-origin routing; deep-link SPA navigation works while `/api` failures retain their actual status/content type. Verify HTTPS mixed-content restrictions and no browser/RDS direct access.
- [ ] Validate supported screen states for missing capabilities below instead of quietly keeping realistic-looking mock data in a supposedly live screen.

## 8. Integration gaps and unsupported functionality

| Frontend expectation | Actual backend support / integration decision |
| --- | --- |
| JWT decoding / OAuth authority / refresh cookie | Unsupported. Use opaque bearer response + me; no cookie/BFF refresh contract exists. Persistent-login or external SSO is separate work. |
| Public registration, forgot-password/recovery, MFA, per-device sessions | Unsupported. Users are administrator-provisioned; account-wide stamp revocation only. |
| General profile/email/avatar/preferences editing | Unsupported; me is read-only account summary and own change-password is the available mutation. |
| Audit-log screen/API/export | Audits persist internally but **no HTTP list/detail/export endpoint**. StoredAuditLog is schema reference only. |
| Standalone maintenance-history CRUD/search API | Unsupported; one nested maintenanceRecord per completed authorized order. Derive only what available authorized data supports, and label any limitations. |
| Reopen/reassign/self-claim/delete work order | Unsupported. Exact action routes are listed; Technician self-claim is403. |
| Delete technician/user | Unsupported. Disable user via full access request; technician deletion is not mapped. |
| Asset categories/type/site/location/manufacturer/model/image/cost | Not in the asset DTO. Do not silently persist mock-only attributes client-side as if the API accepted them. |
| Auto capacity scheduling or exactly one job per technician | Unsupported; availability is manually maintained and assignment does not automatically toggle it. |
| Reading history/list/latest/trends or configurable thresholds UI | No such endpoint. GET is by reading ID only; alert thresholds are returned per alert but live server configuration isn't queryable. |
| Resolve/acknowledge alerts, severity, notifications, real-time streams | Unsupported. Alerts are persisted metric exceedances with immutable HTTP reads. |
| Durable accepted-job state, idempotency keys or bulk ingestion | Unsupported.202 is explicitly nondurable;404 does not reveal pending versus lost/unknown. |
| Dashboard charts/date ranges/health score/alert totals/financial data | Unsupported fields/queries. Summary is the exact count object shown above. |
| Tenant/organization switching or isolated multi-customer views | No organization model/filter/claim/API. Current policies are installation-global plus technician assignment scope. |
| Direct browser cross-origin API access with readable ETags | No CORS policy in source. Use local proxy/same-origin; approved cross-origin support would require backend configuration changes later. |
| Conditional GET304, universal PATCH or batch writes | No explicit contract. Use actual GETs, full editable PUT bodies and exact command routes. |
| Public production OpenAPI/Scalar | Development only. Export contracts from the correct release or use this source-backed handoff. |
| Production URL/NGINX settings inferred from repo | Not available/verified here. Configure only the public HTTPS origin/prefix; private AWS/RDS/secret settings never go into frontend bundles. |

The existing Infrastructure Identity EF package edit and existing audit document were preserved. No API, DTO, CORS, authentication, Nginx or database change has been made to close these gaps. They are decisions for a future authorized backend task, not endpoints to assume while replacing mocks.

## Source map and verification scope

| Source | What this document derives from it |
| --- | --- |
| [Program](../src/FleetOps.Api/Program.cs) | JSON/controller defaults, DI, CLI branches, Development docs, HTTPS/proxy/middleware/probe mappings. |
| [Security configuration](../src/FleetOps.Api/Security/SecurityConfiguration.cs), [session validation](../src/FleetOps.Api/Security/ValidateSessionMiddleware.cs), [actor/policies](../src/FleetOps.Api/Security/HttpCurrentActor.cs), [OpenAPI bearer transformer](../src/FleetOps.Api/Security/BearerDocumentTransformer.cs) | Opaque tickets, lifetimes, role policies, revocation, selected limits and security metadata. |
| [Auth controller](../src/FleetOps.Api/Controllers/AuthController.cs), [users controller](../src/FleetOps.Api/Controllers/UsersController.cs), [security contracts](../src/FleetOps.Api/Contracts/SecurityContracts.cs) | Exact auth/account routes and JSON payloads. |
| [Assets](../src/FleetOps.Api/Controllers/AssetsController.cs), [technicians](../src/FleetOps.Api/Controllers/TechniciansController.cs), [orders](../src/FleetOps.Api/Controllers/WorkOrdersController.cs), [dashboard](../src/FleetOps.Api/Controllers/DashboardController.cs), [health/alerts](../src/FleetOps.Api/Controllers/HealthReadingsController.cs) | All34 controller actions, response codes/shapes and role metadata. |
| [Maintenance contracts](../src/FleetOps.Api/Contracts/MaintenanceContracts.cs), [asset response](../src/FleetOps.Api/Contracts/AssetResponse.cs), [asset list query](../src/FleetOps.Api/Contracts/AssetListRequest.cs), [asset queries](../src/FleetOps.Application/Models/AssetDto.cs), [maintenance queries](../src/FleetOps.Application/Models/MaintenanceModels.cs) | Response projection, query allowlists/defaults, nulls, field lengths and numeric enums. |
| [Maintenance service](../src/FleetOps.Application/Services/MaintenanceService.cs), [asset service](../src/FleetOps.Application/Services/AssetService.cs), [health service](../src/FleetOps.Application/Services/HealthReadingService.cs), [user administration](../src/FleetOps.Infrastructure/Identity/UserAdministration.cs) | Application authorization, assignment scoping, workflow and account restrictions. |
| [Asset](../src/FleetOps.Domain/Entities/Assets.cs), [order](../src/FleetOps.Domain/Entities/WorkOrder.cs), [technician](../src/FleetOps.Domain/Entities/Technician.cs), [readings/alerts](../src/FleetOps.Domain/Entities/EquipmentReading.cs), [audit](../src/FleetOps.Domain/Entities/AuditLog.cs) | Domain state, validation and serialized health/internal audit properties. |
| [ETag utility](../src/FleetOps.Api/Http/EntityTags.cs), [error handler](../src/FleetOps.Api/Errors/ApiExceptionHandler.cs), [SQL maintenance store](../src/FleetOps.Infrastructure/Persistence/EfMaintenanceStore.cs), [SQL health store](../src/FleetOps.Infrastructure/Persistence/EfHealthReadingStore.cs) | Strong version syntax, actual error categories, query ordering/counts/dashboard and persisted reading lookup. |
| [Bootstrap](../src/FleetOps.Infrastructure/Identity/IdentityBootstrap.cs), [private-prompt helper](../scripts/Initialize-Administrator.ps1), [launch profiles](../src/FleetOps.Api/Properties/launchSettings.json), [Compose API overlay](../compose.api.yaml) | Initialization and actual local address choices. |
| [Maintenance HTTP tests](../tests/FleetOps.Api.Tests/MaintenanceApiTests.cs), [asset tests](../tests/FleetOps.Api.Tests/MaintenanceApiTests.Assets.cs), [security tests](../tests/FleetOps.Api.Tests/SecurityApiTests.cs), [health HTTP tests](../tests/FleetOps.Api.Tests/MaintenanceApiTests.Health.cs), [health security tests](../tests/FleetOps.Api.Tests/SecurityApiTests.Health.cs), [test login helper](../tests/FleetOps.Api.Tests/TestAccounts.cs) | Observed assertions and intended acceptance workflows, inspected as source. |

Validation performed for this handoff: all34 controller method/route combinations were extracted from current source and found in the catalog; all29 JSON examples parsed; six TypeScript blocks passed Node's TypeScript syntax/transform checks, and the local PowerShell setup block parsed without execution. Nine mocked transport/session checks passed: false/zero query preservation,204 handling, HTML200 rejection, validation/Retry-After normalization, abort propagation, shared concurrent401 refresh, no refresh/logout on403, discarding late refresh after logout, and retaining session on refresh429. The examples were extracted to ignored `artifacts/frontend-handoff-2026-12-12/` for checking; mocked fetch never contacted the backend. This is **not** a full TypeScript semantic typecheck, resolution of actual frontend imports/packages, browser e2e test or production SDK certification. Local source/documentation links were checked, and pre-existing repository contents were fingerprinted to verify preservation.

Examples are illustrative contract shapes, not recorded production responses. The frontend transport/session/hook/proxy examples are recommendations requiring frontend tests and deployment-topology review. No claim of a fresh backend integration run, production connectivity test, live Nginx validation, AWS inventory inspection or frontend build is made by this handoff. Backend implementation files and your existing Infrastructure package edit were not changed.
