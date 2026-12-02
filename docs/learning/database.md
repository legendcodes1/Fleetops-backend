# EF Core and SQL concepts

For each entry, follow the [nine-step mentoring loop](README.md#the-mentoring-loop), close the source for recreation, and submit your attempt for review. Do not apply schema/data experiments to the development database.

## D1. EF Core

**Problem/code walk:** map typed objects/queries to relational persistence. Follow [FleetOpsDbContext.OnModelCreating](../../src/FleetOps.Infrastructure/Persistence/FleetOpsDbContext.cs): entity keys, lengths, relations, checks, indexes and rowversion. Follow UseSqlServer in Program to the real provider; EF is not the database itself.

**Node comparison:** an ORM such as a Node query/mapping library is analogous, but its tracking and translation behavior need separate verification.

**Recall:** which FleetOps guarantees require SQL Server rather than a dictionary? **Challenge:** explain one entity mapping from object to columns/constraints. **Recreate:** a scratch key/max-length mapping. **Review/mistake:** don't infer SQL guarantees from a domain-only test or assume all providers behave identically.

## D2. DbContext

**Problem/code walk:** coordinate a persistence session. Program registers a scoped context; stores share it within a request, while [HealthReadingWorker](../../src/FleetOps.Api/Health/HealthReadingWorker.cs) creates a fresh scope/context for each attempt. Follow a request resolving repositories, saving, then disposing its scope.

**Node comparison:** think session/unit-of-work, not a globally reusable raw SQL connection or an application-wide cache.

**Recall:** why is a DbContext unsafe for concurrent operations? **Challenge:** identify how separate test requests obtain separate contexts. **Recreate:** the per-attempt scope lifecycle. **Review/mistake:** await an operation before starting another on the same context; a failed context should not be blindly reused for worker retries.

## D3. Change tracking

**Problem/code walk:** detect mutations and preserve original concurrency values. In [EfMaintenanceStore.ExpectVersion](../../src/FleetOps.Infrastructure/Persistence/EfMaintenanceStore.cs), inspect current/original RowVersion and the marked modified property. In DbContext.AddAuditEntries, follow DetectChanges → entity states → generated logs. Compare AsNoTracking read projections.

**Node comparison:** mutating a JS object does not normally schedule a SQL update; tracking is additional ORM behavior, not language magic.

**Recall:** why do read-only lists use AsNoTracking? **Challenge:** predict tracked states after load/edit/add/save. **Recreate:** original-version assignment. **Review/mistake:** don't attach arbitrary client entities or assume no-op updates necessarily test concurrency unless the implementation forces a write.

## D4. Migrations

**Problem/code walk:** version schema changes separately from runtime requests. Read [AddEquipmentHealth](../../src/FleetOps.Infrastructure/Persistence/Migrations/20261120165658_AddEquipmentHealth.cs) Up/Down and the model snapshot. Trace design factory → generated migration/script → deliberately applied target change. Startup does not apply it automatically.

**Node comparison:** migration files in other ORMs serve the same rollout role; editing a model does not itself update an existing SQL schema.

**Recall:** how can code compile while readiness fails on an older database? **Challenge:** review the health migration's impact without executing it. **Recreate:** an offline schema-change checklist. **Review/mistake:** don't delete/regenerate deployed migrations, confuse script generation with application, or call destructive Down a complete recovery plan.

## D5. LINQ to SQL

**Problem/code walk:** push bounded work to the database. In [EfAssetRepository.GetAllAsync](../../src/FleetOps.Infrastructure/Persistence/EfAssetRepository.cs), inspect filter composition, CountAsync, ordered page/projection and ToListAsync. In EfMaintenanceStore, inspect projected maintenance-record lookup instead of per-item HTTP/application reads.

**Node comparison:** an ORM query builder is the useful counterpart; array filtering after fetching every row is different work.

**Recall:** how many principal query executions does an asset list make, and can its count/page disagree under concurrent writes? **Challenge:** describe generated SQL shape and parameters. **Recreate:** filter/order/page/project sequence. **Review/mistake:** detect N+1 patterns, premature materialization and untranslated helper calls; async alone doesn't fix them.

## D6. Transactions

**Problem/code walk:** commit related effects together. [MaintenanceService.CompleteAsync](../../src/FleetOps.Application/Services/MaintenanceService.cs) mutates the tracked order and adds a record before one SaveAsync; DbContext adds audits before that save. [SQL rollback tests](../../tests/FleetOps.Infrastructure.Tests/SqlPersistenceTests.Health.cs) force a real failure and check fresh persisted state. Identity administration also uses explicit transactions for multi-step account changes.

**Node comparison:** a database transaction spans SQL work; it cannot atomically include an arbitrary broker publish or an HTTP response.

**Recall:** what would separate SaveChanges calls risk during completion? **Challenge:** draw the atomic boundary and one forced-failure test. **Recreate:** completion's orchestration order. **Review/mistake:** don't assume a changed tracked object proves a committed row; don't add global EF retries around explicit transactions without execution-strategy design.

## D7. Indexing

**Problem/code walk:** support selective/ordered queries and enforce uniqueness. Match (Status, Name, Id) to the benchmark filter/order and alert asset/time indexes to [EfHealthReadingStore.ListAlertsAsync](../../src/FleetOps.Infrastructure/Persistence/EfHealthReadingStore.cs). Inspect unique serial and (ReadingId, Metric) constraints separately from nonunique performance indexes.

**Node comparison:** this is SQL engine work, not an in-process Map lookup, though both trade storage/write work for access efficiency.

**Recall:** why does column order matter? **Challenge:** propose an index for one measured query, including write cost and validation method. **Recreate:** the alert ordering/index shape. **Review/mistake:** use actual plans/measurements; don't promise that every Contains search or deep offset can seek efficiently.

## D8. Optimistic concurrency

**Problem/code walk:** detect stale state without locking across human edit time. Trace [EntityTags.Read](../../src/FleetOps.Api/Http/EntityTags.cs) → ExpectVersion → SQL rowversion predicate → DbUpdateConcurrencyException mapping. The test-only [ConcurrentWriteGate](../../tests/FleetOps.Api.Tests/ConcurrentWriteGate.cs) makes both authorized writers reach save with the same original version.

**Node comparison:** conditional version updates resemble `UPDATE ... WHERE version = expected`; a prior read/comparison alone still races in any language.

**Recall:** why can both prechecks pass while only one SQL write wins? **Challenge:** trace a stale PUT and a simultaneous completion separately. **Recreate:** read/check/original-value/save/error handling from memory. **Review/mistake:** don't silently retry a user's stale edit with the newest version, treat rowversion as a time value, or weaken assignment authorization to manufacture a race.
