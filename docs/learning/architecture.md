# Architecture concepts and deliberate non-features

Use the [nine-step loop](README.md#the-mentoring-loop). For planned/comparative concepts, the code walk identifies the current boundary and the missing production mechanism; do not invent an implementation. Submit design traces as well as code for review.

## R1. Layered architecture

**Problem/code walk:** separate transport, orchestration, rules and storage. Follow [AssetsController](../../src/FleetOps.Api/Controllers/AssetsController.cs) → AssetService → Asset → IAssetRepository/EfAssetRepository; compare the four csproj dependency directions with the README diagram.

**Node comparison:** route/service/domain/data folders are analogous, but separate C# assemblies enforce some reference boundaries.

**Recall:** which layer chooses HTTP 404 and which issues SQL? **Challenge:** place a proposed rule in the right layer with a reason. **Recreate:** the dependency diagram. **Review/mistake:** folder names alone don't prevent leakage; API composition references Infrastructure intentionally.

## R2. Clean Architecture

**Problem/code walk:** protect business policy from framework choices. [Application interfaces](../../src/FleetOps.Application/Interfaces/IAssetRepository.cs) point toward Domain; Infrastructure implements them. Program connects the graph. The current project is a pragmatic layered monolith, not a strict all-features Clean Architecture template.

**Node comparison:** dependency direction matters more than whether a project uses a particular folder naming convention.

**Recall:** would an application interface returning DbSet preserve the intended boundary? **Challenge:** identify one current tradeoff, such as health responses serializing domain types. **Recreate:** an inward-facing storage contract. **Review/mistake:** don't add architectural ceremony without a concrete change/test benefit.

## R3. SOLID principles

**Problem/code walk:** make change responsibilities explicit. Trace controller transport responsibility, domain transition responsibility, narrow store interfaces and constructor injection. [HealthReadingWorker](../../src/FleetOps.Api/Health/HealthReadingWorker.cs) overrides BackgroundService's contract. Use these as examples to evaluate, not proof that every principle is perfectly satisfied.

**Node comparison:** focused modules/contracts and substitutable implementations matter in TS too; C# interfaces add nominal runtime contracts.

Apply each principle concretely: **single responsibility** separates HTTP adaptation from domain transitions; **open/closed** can support another store behind a stable contract, though a genuinely new use case may require changing that contract; **Liskov substitution** requires replacement stores to honor the documented outcomes/failure semantics, not just compile; **interface segregation** favors the existing focused asset/maintenance/health contracts over an unrelated all-purpose interface; **dependency inversion** puts the storage contract on the application side. These are review questions, not a checklist that proves the design perfect.

**Recall:** what behavior must a substituted IHealthReadingStore preserve? **Challenge:** analyze all five principles against one proposed refactor. **Recreate:** a small responsibility/dependency sketch. **Review/mistake:** distinguish substitution behavior from matching method signatures; avoid splitting a cohesive use case into meaningless classes just for a slogan.

## R4. Dependency inversion

**Problem/code walk:** let application policy own the storage abstraction. AssetService depends on IAssetRepository; EfAssetRepository depends on that contract's assembly; [Program](../../src/FleetOps.Api/Program.cs) selects the concrete implementation.

**Node comparison:** injecting a repository object rather than importing a concrete database module expresses a similar choice. Dependency injection is a construction technique; inversion is the dependency-design decision.

**Recall:** can DI exist without dependency inversion? **Challenge:** contrast injecting FleetOpsDbContext directly with injecting the current repository. **Recreate:** both arrows and registration. **Review/mistake:** don't claim an interface eliminates the need for SQL integration tests.

## R5. Repository pattern

**Problem/code walk:** expose use-case-oriented persistence. Inspect [IAssetRepository](../../src/FleetOps.Application/Interfaces/IAssetRepository.cs) and EfAssetRepository: typed reads, conditional updates, transitions and conflict translation. Maintenance uses a broader workflow store because it stages multiple entity effects.

**Node comparison:** a data-access module is analogous; a generic CRUD wrapper is not required to call it a repository.

**Recall:** why avoid returning IQueryable here? **Challenge:** specify a new narrow query contract without HTTP/EF types. **Recreate:** one current operation and its cancellation/result contract. **Review/mistake:** avoid exposing provider internals or pretending a mocked repository proves SQL semantics.

## R6. Unit of Work pattern

**Problem/code walk:** coordinate multiple changes at one commit boundary. [FleetOpsDbContext](../../src/FleetOps.Infrastructure/Persistence/FleetOpsDbContext.cs) tracks order, record and generated audits; IMaintenanceStore.SaveAsync commits them. No separate custom IUnitOfWork type exists.

**Node comparison:** a transaction-scoped ORM session is closer than unrelated repository calls each committing independently.

**Recall:** which operations are staged before completing an order? **Challenge:** describe what fails if each repository commits immediately. **Recreate:** the completion unit-of-work trace. **Review/mistake:** don't introduce a second transaction abstraction merely to rename DbContext; preserve the actual atomic boundary.

## R7. Modular monoliths

**Problem/code walk:** organize capabilities within one deployment. Assets, maintenance, accounts and health have recognizable source boundaries but share one API/DbContext/database. [ADR 0001](../decisions/0001-layered-monolith.md) deliberately does not claim strict independent module isolation.

**Node comparison:** packages in one service can provide similar organization, but shared tables and imports still couple them.

**Recall:** what would enforce a stronger module boundary here? **Challenge:** identify one allowed integration point and one unwanted cross-module shortcut. **Recreate:** current capabilities and shared dependencies. **Review/mistake:** don't confuse multiple projects with independently deployable services or claim bounded contexts are enforced when they are not.

## R8. Microservices

**Problem/code walk:** separate independently owned/deployed/scaled capabilities when justified. FleetOps currently has none. Trace the in-process health worker sharing SQL before proposing it as a separate service; identify new network/authentication/ownership/failure contracts.

**Node comparison:** splitting Express processes has the same deployment/consistency consequences; language choice doesn't remove them.

**Recall:** what evidence would justify the split? **Challenge:** design a hypothetical health-service boundary with data ownership and rollout failure handling. **Recreate:** before/after deployment diagrams. **Review/mistake:** don't assume HTTP between components improves reliability or move shared database writes behind a service label without ownership decisions.

## R9. Event-driven architecture

**Problem/code walk:** decouple producers from asynchronous processing. Follow health submission → [Channel](../../src/FleetOps.Api/Health/HealthReadingQueue.cs) → worker → SQL. This is local queued processing, not a durable distributed event platform. Work-order completion does not publish a durable integration event.

**Node comparison:** an in-process EventEmitter isn't a broker; similarly, the Channel's async handoff is not persistence or broadcast.

**Recall:** what data/lifetime must survive after the HTTP scope ends? **Challenge:** design an event envelope with stable ID/version and acknowledgement rules as future work. **Recreate:** the current failure timeline. **Review/mistake:** don't treat 202, publish or delivery as interchangeable with a durable business commit.

## R10. REST

**Problem/code walk:** provide resource-oriented HTTP contracts with meaningful method/status/header semantics. Assets expose CRUD with Location/ETag; work-order lifecycle POST actions express domain commands. GET is read-only. [API examples](../api-usage.md) show conditional writes and ProblemDetails.

**Node comparison:** an Express API can follow the same protocol; returning 200 for every outcome is not required by REST or Node.

**Recall:** why are GET and POST retries different for reading ingestion? **Challenge:** specify create/update/error responses for one resource. **Recreate:** an If-Match request/response trace. **Review/mistake:** avoid claiming full hypermedia REST maturity or public POST idempotency; client/server contracts need explicit semantics.

## R11. Message queues

**Problem/code walk:** buffer producer/consumer rates within capacity. Inspect [HealthReadingQueue](../../src/FleetOps.Api/Health/HealthReadingQueue.cs)'s bound, TryWrite, one reader and Complete; inspect worker retries/cancellation. [ADR 0004](../decisions/0004-bounded-health-queue.md) describes the absent broker/acknowledgement/outbox mechanisms.

**Node comparison:** a bounded async queue in one Node process has similar loss limits; a remote durable queue is a different operational contract.

**Recall:** can graceful shutdown still lose accepted items here? **Challenge:** contrast rejection, accepted-but-lost and persisted reading timelines. **Recreate:** the TryEnqueue acceptance decision. **Review/mistake:** preserve backpressure and stable internal retry IDs; don't claim exactly-once delivery or a guaranteed drain.

## R12. Caching

**Problem/code walk:** avoid repeated work only when measured benefit and invalidation rules justify it. FleetOps has no Redis/dashboard cache. Follow [EfMaintenanceStore.SummaryAsync](../../src/FleetOps.Infrastructure/Persistence/EfMaintenanceStore.cs)'s current SQL aggregates and identify every asset/technician/order mutation that could stale a cached result. This is an inspection/design exercise, not a shipped feature.

**Node comparison:** a process Map cache and Redis differ in sharing, failure and consistency just as they do in .NET.

**Recall:** what staleness is acceptable, and how would it be measured? **Challenge:** propose TTL/invalidation/key scope/benchmark criteria before adding code. **Recreate:** the invalidation dependency list. **Review/mistake:** account for authorization and replicas; don't claim a cache exists or invent a hit-rate/performance gain.

## R13. Distributed systems fundamentals

**Problem/code walk:** reason about partial failure, retries, identity and consistency across boundaries. FleetOps crosses client/API and API/SQL boundaries today; the in-process queue is not a distributed broker. Trace an ambiguous SQL commit followed by worker retry's existing-ID check in [EfHealthReadingStore](../../src/FleetOps.Infrastructure/Persistence/EfHealthReadingStore.cs), plus keyring and process-local limits in deployment notes.

**Node comparison:** network timeouts, at-least-once delivery and idempotence are language-independent.

**Recall:** why doesn't a timeout prove no write committed? **Challenge:** design a durable broker acknowledgement sequence and an outbox case, including duplicates and poison messages. **Recreate:** the partial-failure timeline. **Review/mistake:** distinguish internal retry deduplication from public client idempotency and avoid a blanket exactly-once claim.
