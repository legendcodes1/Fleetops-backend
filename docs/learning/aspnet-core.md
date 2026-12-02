# ASP.NET Core concepts in FleetOps

Use the [nine-step loop](README.md#the-mentoring-loop), including source-closed recreation and review of your submitted attempt, for every entry. Runtime code is the authority; framework features mentioned as comparisons are not automatically configured here.

## A1. Dependency injection

**Problem/code walk:** construct an object graph in one place. In [Program.cs](../../src/FleetOps.Api/Program.cs), trace AddScoped<IAssetService, AssetService>, IAssetRepository/EfAssetRepository and AddDbContext. Follow [AssetsController](../../src/FleetOps.Api/Controllers/AssetsController.cs)'s constructor to the injected service and its repository contract.

**Node comparison:** this replaces manually importing/constructing dependencies in each route; it resembles an IoC container, not a magical global object.

**Recall:** where is the concrete repository chosen? **Challenge:** draw the create-asset object graph. **Recreate:** the two service registrations from memory. **Review/mistake:** avoid service location inside ordinary application code; the worker's explicit scope is a lifecycle boundary with a distinct need.

## A2. Singleton, Scoped and Transient

**Problem/code walk:** give shared and per-operation state correct lifetimes. Program registers a singleton queue/state/clock, scoped services/stores/DbContext, and a hosted worker. [HealthReadingWorker](../../src/FleetOps.Api/Health/HealthReadingWorker.cs) creates a new async scope for each persistence attempt. No custom production AddTransient registration is required here; transient means a new resolution instance, not a new thread.

**Node comparison:** a module export often behaves like process-wide state; request-scoped containers and factory calls are closer to scoped/transient. .NET request processing can be concurrent.

**Recall:** what breaks if the queue is scoped or the DbContext singleton? **Challenge:** classify these registrations and justify each. **Recreate:** the async-scope save block. **Review/mistake:** do not capture scoped state in a singleton; transient does not imply thread-safe or automatically short-lived if retained.

## A3. Controllers

**Problem/code walk:** adapt HTTP to a use case. In [AssetsController.CreateAsset](../../src/FleetOps.Api/Controllers/AssetsController.cs), request binding feeds CreateAsync; the response adds ETag and CreatedAtAction. Rules remain in the domain/application layers. Health controllers currently serialize persisted domain types, so that boundary is less isolated than asset/order response contracts.

**Node comparison:** an Express route handler is the transport analogue, but ASP.NET supplies binding, metadata and action-result execution.

**Recall:** who decides 201 versus domain validity? **Challenge:** sketch a read action returning 404 when absent. **Recreate:** the create action's control flow. **Review/mistake:** avoid moving SQL/authentication/business rules wholesale into controllers or claiming every endpoint uses a dedicated DTO.

## A4. Routing

**Problem/code walk:** match method/path to an action. Combine AssetsController's `api/assets` prefix with HttpGet("{id:guid}") and lifecycle suffixes. Compare attribute controller routes with Program's mapped health/OpenAPI endpoints.

**Node comparison:** router prefixes and `router.get('/:id', ...)` are similar; a GUID route constraint participates in matching before the action.

**Recall:** is an invalid GUID route segment necessarily an action validation error? **Challenge:** list the exact path for work-order completion. **Recreate:** route/action attributes for a GUID read. **Review/mistake:** distinguish 404 route mismatch, 405 method mismatch and 400 bound-input validation; a route constraint is not authorization.

## A5. Middleware

**Problem/code walk:** apply cross-cutting behavior around endpoint execution. Trace [Program.cs](../../src/FleetOps.Api/Program.cs): forwarded headers, request logging, exception/status handling, Production HTTPS branch, authentication, rate limiting, session validation and authorization. ASP.NET also supplies routing around endpoint-aware middleware. [RequestLoggingMiddleware](../../src/FleetOps.Api/Http/RequestLoggingMiddleware.cs) uses try/finally around next.

**Node comparison:** Express next-based middleware is similar; order and short-circuit behavior matter in both.

**Recall:** why must forwarded headers be processed before HTTPS checks and authentication before the per-user limiter? **Challenge:** draw inbound/outbound flow for a rejected request. **Recreate:** a small timing middleware. **Review/mistake:** don't log tokens/bodies or trust arbitrary forwarded headers; exception handling must cover the failing work.

## A6. Model binding

**Problem/code walk:** convert wire data into typed arguments. Compare FromQuery [list requests](../../src/FleetOps.Api/Contracts/MaintenanceContracts.cs), GUID route IDs, JSON body contracts and action CancellationToken. [SubmitHealthReadingRequest](../../src/FleetOps.Api/Controllers/HealthReadingsController.cs) marks all four JSON properties required.

**Node comparison:** req.params/query/body parsing is the counterpart; the framework handles conversion rather than leaving every handler an untyped object.

**Recall:** why can an omitted numeric JSON property be dangerous without a required-field contract? **Challenge:** predict omitted, null and out-of-range reading inputs. **Recreate:** a typed request with one required field and one optional date. **Review/mistake:** binding success is not business validity; Guid.Empty and zero may still need checks.

## A7. Validation

**Problem/code walk:** reject invalid data at the right boundary. Trace request DataAnnotations in MaintenanceContracts → domain Guard/WorkOrder transitions → SQL checks in [FleetOpsDbContext](../../src/FleetOps.Infrastructure/Persistence/FleetOpsDbContext.cs). Health options also validate at startup in Program.

**Node comparison:** schema validation plus domain guards plus SQL constraints is more accurate than assuming TS interfaces validate incoming JSON.

**Recall:** why keep a database constraint when the HTTP validator already checks input? **Challenge:** design one test per boundary for invalid completion notes. **Recreate:** validation-before-mutation ordering. **Review/mistake:** avoid partially changing an entity before discovering a later invalid field; don't equate every rule with 400.

## A8. Authentication

**Problem/code walk:** establish a trusted principal. Follow [AuthController.Login/Refresh](../../src/FleetOps.Api/Controllers/AuthController.cs), [SecurityConfiguration](../../src/FleetOps.Api/Security/SecurityConfiguration.cs) Identity bearer registration, and [ValidateSessionMiddleware](../../src/FleetOps.Api/Security/ValidateSessionMiddleware.cs) live stamp/enabled/lockout checks.

**Node comparison:** password/session middleware is a useful analogue; these are opaque Data Protection tickets, not JWTs to decode in JS. Signing out a local client alone would not revoke other tickets.

**Recall:** why can a previously valid ticket fail after a role/password change? **Challenge:** trace access-ticket validation and refresh separately. **Recreate:** the stamp/enabled/lockout decision tree. **Review/mistake:** never trust client-provided role headers or expose passwords/tokens; key persistence and expiry are different concerns from stamps.

## A9. Authorization

**Problem/code walk:** decide which authenticated actor may do what. Follow named controller policies, [Access](../../src/FleetOps.Application/Security/Access.cs), and MaintenanceService.CheckAssignment/ListWorkOrdersAsync. Technician filtering is added before SQL count/page operations, and resource mutations repeat assignment checks.

**Node comparison:** role middleware alone resembles only the controller check; resource ownership checks must also live in the use case/query boundary.

**Recall:** why can two authenticated technicians both receive 403 on self-assignment? **Challenge:** draw the permission matrix for assign/start/complete. **Recreate:** the ownership filter without looking. **Review/mistake:** avoid filtering after pagination, accepting spoofed IDs, or assuming authentication implies access.

## A10. Configuration

**Problem/code walk:** separate settings/secrets from code. Follow RequiredConnection in Program, HealthReadingOptions binding/ValidateOnStart and the [design-time factory](../../src/FleetOps.Infrastructure/Persistence/FleetOpsDbContextFactory.cs)'s explicit environment read. The factory does not load .env; Use-LocalDatabase does that for PowerShell.

**Node comparison:** process.env is familiar; ASP.NET combines configuration providers and maps `__` environment separators to nested keys. The design factory intentionally takes a narrower path.

**Recall:** why can EF and a separately running API see different connection settings? **Challenge:** propose safe diagnostics using SqlConnectionStringBuilder without printing credentials. **Recreate:** a validated options registration. **Review/mistake:** localhost inside a container is that container; don't log a whole configuration or commit .env.

## A11. Logging

**Problem/code walk:** preserve useful context without secret leakage. Program enables JSON console output; RequestLoggingMiddleware records route/status/elapsed/trace fields. HealthReadingWorker logs stable IDs, attempts and outcomes, using exception type rather than full persistence messages.

**Node comparison:** structured logger fields are preferable to unstructured console strings in both ecosystems. A named template field is not C# string interpolation.

**Recall:** why log a route template instead of the full raw URL? **Challenge:** specify the minimum fields for diagnosing a failed health save. **Recreate:** one structured worker log call. **Review/mistake:** separate observability from business audit guarantees; don't log ticket values, request passwords or connection strings.
