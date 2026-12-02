# C# concepts in FleetOps

Apply the [nine-step loop and review protocol](README.md#the-mentoring-loop) to every entry. Source paths below are relative links to the actual implementation. Review is pending your attempts.

## C1. Classes and objects

**Problem/code walk:** keep related state and rules together. In [Asset](../../src/FleetOps.Domain/Entities/Assets.cs), follow constructor validation → generated Id/status/time → private setters → UpdateDetails/Retire. Two `new Asset(...)` calls create distinct instances. Methods can change state while callers cannot assign private-set properties.

**Node comparison:** TypeScript classes are familiar; C# accessibility and type rules are compiler-enforced, while JS objects can be modified through runtime techniques. Neither private setters nor TypeScript types replace business validation.

**Recall:** why should callers use Retire instead of assigning Status? **Challenge:** implement a small PracticeAsset with validated name/serial and atomic edits. **Recreate:** constructor and UpdateDetails with the source closed. **Review/mistake:** reject a bad serial without partially changing Name; avoid putting HTTP status codes in the entity.

## C2. Interfaces

**Problem/code walk:** decouple use cases from storage. Compare [IAssetRepository](../../src/FleetOps.Application/Interfaces/IAssetRepository.cs), [AssetService](../../src/FleetOps.Application/Services/AssetService.cs) constructor and [EfAssetRepository](../../src/FleetOps.Infrastructure/Persistence/EfAssetRepository.cs). Follow the service calling a contract and Program registering its implementation.

**Node comparison:** a TS interface is erased; C# interfaces are runtime type contracts used by the DI container. Neither creates an implementation automatically.

**Recall:** who chooses which repository is injected? **Challenge:** describe a test implementation of one read method and when a real SQL test is still required. **Recreate:** the GetByIdAsync signature including nullable result/token. **Review/mistake:** keep EF IQueryable/DbContext out of this contract; do not invent an interface for every trivial type.

## C3. Abstract classes

**Problem/code walk:** share a lifecycle while requiring specialized behavior. [HealthReadingWorker](../../src/FleetOps.Api/Health/HealthReadingWorker.cs) inherits the framework's abstract BackgroundService and overrides ExecuteAsync and StopAsync. Trace the host starting execution, the loop observing its stopping token, and cleanup changing worker state.

**Node comparison:** TS abstract classes provide a similar compile-time template; the .NET host additionally manages this object's lifecycle. An abstract class is not just an interface with another name.

**Recall:** why implement ExecuteAsync rather than launch an unobserved task from a controller? **Challenge:** outline a cancellable heartbeat worker in a scratch project. **Recreate:** the ExecuteAsync override signature. **Review/mistake:** do not inject scoped DbContext into the singleton worker or swallow unexpected loop failures silently.

## C4. Records

**Problem/code walk:** represent data-shaped values. In [AssetDto/PagedResult/AssetQuery](../../src/FleetOps.Application/Models/AssetDto.cs), inspect positional record parameters and query validation. In [MaintenanceService.ListWorkOrdersAsync](../../src/FleetOps.Application/Services/MaintenanceService.cs), `query with { TechnicianId = ownId }` produces a modified record copy before SQL filtering.

**Node comparison:** object spread resembles a with copy; records add generated equality/member behavior. Copies are shallow: a byte[] RowVersion is not deeply immutable and array equality is not element-wise simply because it is inside a record.

**Recall:** why is WorkOrder an entity class rather than just an updateable response record? **Challenge:** add a scratch record query with one validated option. **Recreate:** the ownership-filter with expression. **Review/mistake:** do not infer deep immutability or collection value equality.

## C5. Generics

**Problem/code walk:** reuse structure without losing element types. Follow PagedResult<AssetDto>, Task<AssetDto?> and [Channel<EquipmentReading>](../../src/FleetOps.Api/Health/HealthReadingQueue.cs). The type argument describes the actual item/result, not an untyped object to cast later.

**Node comparison:** TS `Page<T>` serves a similar modeling goal; C# generic types remain part of runtime type identity. Task<T> is not a promise that automatically serializes T.

**Recall:** what differs between PagedResult<AssetDto> and PagedResult<TechnicianDto>? **Challenge:** write a generic page-construction helper in scratch code. **Recreate:** PagedResult<T>'s four fields. **Review/mistake:** preserve item type and distinguish totalCount from Items.Count; avoid a generic repository without a real use case.

## C6. Collections

**Problem/code walk:** choose operations and mutability intentionally. [EquipmentReading.Evaluate](../../src/FleetOps.Domain/Entities/EquipmentReading.cs) builds a List<EquipmentAlert> and exposes IReadOnlyList; [ConcurrentWriteGate](../../tests/FleetOps.Api.Tests/ConcurrentWriteGate.cs) uses ConcurrentQueue for cross-request observations. The bounded Channel additionally coordinates producer/consumer waiting and completion.

**Node comparison:** arrays and readonly arrays resemble List/IReadOnlyList at an API level; a shared JS array is not equivalent to a thread-safe C# concurrent collection. IReadOnlyList limits interface operations, not every possible mutation of the underlying object.

**Recall:** why is List<T> alone insufficient for concurrent producers? **Challenge:** choose collection types for a page, shared observations and a bounded work queue. **Recreate:** the alert list construction. **Review/mistake:** explain synchronization and lifetime rather than assuming readonly means immutable/thread-safe.

## C7. IEnumerable versus IQueryable

**Problem/code walk:** distinguish iterating values from composing a provider-translated query. In [EfAssetRepository.GetAllAsync](../../src/FleetOps.Infrastructure/Persistence/EfAssetRepository.cs), follow AsNoTracking → Where → ordered Skip/Take → Select → ToListAsync. Until execution, the provider can translate the expression tree to SQL; an already materialized collection operates in memory.

**Node comparison:** Array.filter/map usually execute immediately. An ORM query builder is closer to IQueryable; ordinary JS iteration is closer to IEnumerable. IEnumerable itself can also be deferred and is not synonymous with a List.

**Recall:** what changes if ToListAsync is moved before Where/Take? **Challenge:** identify the execution boundaries in the method. **Recreate:** a bounded provider-side query. **Review/mistake:** do not expose IQueryable through the application contract or assume every C# helper can translate to SQL.

## C8. LINQ

**Problem/code walk:** compose selection, filtering, ordering and aggregation. Compare SQL-backed Where/CountAsync with the in-memory Assets/Orders count helpers in [EfMaintenanceStore.SummaryAsync](../../src/FleetOps.Infrastructure/Persistence/EfMaintenanceStore.cs). The same-looking operators can run in different places after materialization.

**Node comparison:** filter/map/reduce are useful analogies, but a LINQ provider controls translation and execution. More concise syntax does not establish efficient SQL.

**Recall:** where does the dashboard grouping execute, and where do its small status lookups execute? **Challenge:** project only IDs/names for a scratch asset page. **Recreate:** OrderBy/ThenBy/Skip/Take/Select in the correct order. **Review/mistake:** preserve deterministic paging and inspect generated SQL when translation/performance is uncertain.

## C9. Lambda expressions

**Problem/code walk:** supply behavior or a query expression inline. In EfAssetRepository, `a => a.Status == query.Status` describes a filter; its static Projection is an Expression<Func<Asset, AssetDto>> consumed by EF. In [HealthQueueTests](../../tests/FleetOps.Api.Tests/HealthQueueTests.cs), lambdas supply assertions/DI registrations instead.

**Node comparison:** arrow functions look similar, but an expression tree can be inspected/translated rather than simply executed as a JS function.

**Recall:** why might calling an arbitrary local function inside an EF projection fail? **Challenge:** write a predicate and explain whether it runs in SQL or memory. **Recreate:** the Asset-to-AssetDto projection shape. **Review/mistake:** distinguish Func from Expression<Func<...>> and avoid capturing request-scoped objects in long-lived callbacks.

## C10. async/await

**Problem/code walk:** wait for I/O without blocking a thread for the entire wait. Trace controller await → service → repository ToListAsync/SaveChangesAsync and cancellation. [HealthReadingWorker](../../src/FleetOps.Api/Health/HealthReadingWorker.cs) awaits channel enumeration, SQL saves and retry delays.

**Node comparison:** async functions/await feel familiar, but .NET can execute work on multiple threads; DbContext still forbids concurrent use of one instance. Await does not automatically create a new thread or make CPU work cheap.

**Recall:** why is Task.Run around an EF query unnecessary here? **Challenge:** propagate a CancellationToken through a scratch service signature. **Recreate:** an awaited save followed by a read. **Review/mistake:** avoid .Result/.Wait, async void business methods, fire-and-forget saves and concurrent operations on one context.

## C11. Task and Task<T>

**Problem/code walk:** represent eventual completion or a typed result. [IMaintenanceStore](../../src/FleetOps.Application/Interfaces/IMaintenanceStore.cs) uses Task for SaveAsync and Task<WorkOrderDto?> for a read. Some service methods return a task directly because no additional work follows; others await before mapping/continuing.

**Node comparison:** Task resembles Promise<void> and Task<T> resembles Promise<T>, but scheduling/exception observation and thread-safety rules belong to .NET's model.

**Recall:** why can a method return Task without the async keyword? **Challenge:** write one forwarding method and one method that must await before continuing. **Recreate:** both signatures and return paths. **Review/mistake:** observe faults/cancellation; returning from a scope before its asynchronous work completes can dispose dependencies too early.

## C12. Exceptions

**Problem/code walk:** communicate failed operations across layers. Follow WorkOrder.Assign throwing DomainRuleException, application/persistence conflict exceptions, then [ApiExceptionHandler](../../src/FleetOps.Api/Errors/ApiExceptionHandler.cs) selecting 400/403/409/412/428/503 versus generic 500. Domain code does not construct HTTP responses.

**Node comparison:** throw/catch is familiar; typed exception categories provide a contract beyond matching error-message strings. Validation failures and cancellation need deliberate treatment.

**Recall:** why should a SQL outage not become a client validation 400? **Challenge:** propose a focused test for one error mapping. **Recreate:** a try/catch around one expected failure category. **Review/mistake:** avoid catch-all success responses, swallowed cancellation and exposing secret-rich provider errors to clients.

## C13. Nullable reference types

**Problem/code walk:** make possible absence visible to the compiler. In [IAssetRepository](../../src/FleetOps.Application/Interfaces/IAssetRepository.cs), AssetDto? distinguishes not-found from a value; controllers explicitly choose 404. Compare Guid? AssignedTechnicianId (nullable value type) with string? and the null-forgiving `!` used after a checked invariant.

**Node comparison:** TS strictNullChecks is a useful analogy. C# nullable annotations are analysis, not automatic runtime validation; JSON, database values and reflection still need boundary checks.

**Recall:** does adding ! prove a value cannot be null? **Challenge:** rewrite a nullable read path with an explicit missing-resource branch. **Recreate:** a safe nullable result check. **Review/mistake:** don't blanket-suppress warnings or confuse an absent value with Guid.Empty/an empty string.
