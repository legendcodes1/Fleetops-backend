# Testing, debugging and performance practice

Each concept uses the [nine-step loop and review rubric](README.md#the-mentoring-loop). State what actually ran, not just what you expect. Use disposable databases and redact secrets from diagnostics.

## T1. Unit testing

**Problem/code walk:** verify a focused rule without hosting or SQL. In [WorkOrderTransitionTests](../../tests/FleetOps.Domain.Tests/WorkOrderTransitionTests.cs), inspect MemberData state cases, successful transitions, exception assertions and unchanged state on rejected operations. EquipmentReadingTests checks strict threshold equality and invalid measurements.

**Node comparison:** xUnit Fact/Theory resembles test/parameterized test facilities in Jest/Vitest; async .NET tests must return Task so failures are observed.

**Recall:** why assert state after an exception? **Challenge:** write a failure-atomicity test for an asset edit. **Recreate:** Arrange/Act/Assert with a meaningful invalid case. **Review/mistake:** don't test only getters or duplicate implementation branches without checking business outcomes.

## T2. Integration testing

**Problem/code walk:** verify component interactions and provider behavior. Follow [MaintenanceApiTests initialization](../../tests/FleetOps.Api.Tests/MaintenanceApiTests.cs): generated SQL database → migration → WebApplicationFactory → real admin login → HTTP → fresh-context assertions. Health tests prove worker persistence and readiness failure; concurrency tests synchronize before saves.

**Node comparison:** supertest plus a real database/container is closer than a route test with every dependency mocked.

**Recall:** what would a domain test miss about a stale HTTP edit? **Challenge:** design a complete conditional-write integration test and its cleanup. **Recreate:** host/database/login/request/assert lifecycle. **Review/mistake:** Task.WhenAll alone does not prove read/write overlap; avoid shared mutable test data and fake HTTP auth bypasses.

## T3. Test doubles

**Problem/code walk:** control a narrow failure boundary without pretending to verify SQL. [HealthQueueTests.FaultingStore](../../tests/FleetOps.Api.Tests/HealthQueueTests.cs) deliberately fails one reading, allowing bounded retries/continuation to be tested. The saturated HTTP test substitutes queue acceptance; actual Channel capacity and SQL effects have separate tests. PersistenceTestActor supplies an explicit application actor, not an HTTP login bypass.

**Node comparison:** stubs/fakes/spies/mocks are roles, not simply the name of a mocking package.

**Recall:** what behavior does FaultingStore prove, and what can't it prove? **Challenge:** justify one double and one real dependency in a proposed test. **Recreate:** a narrowly faulting save method. **Review/mistake:** don't mock DbSet/IQueryable to claim SQL concurrency, transaction or translation coverage.

## T4. Testcontainers

**Problem/code walk:** create real disposable dependencies automatically. Follow the pinned MsSqlBuilder fixture and [SqlTestDatabase](../../tests/Shared/SqlTestDatabase.cs): generated name → existing migrations → per-test connection → guarded deletion. Fixture container lifetime differs from each test database's lifetime.

**Node comparison:** Node Testcontainers serves a similar role; Docker still consumes real memory/time and provider startup must be awaited.

**Recall:** why must tests not read the repository .env for their target database? **Challenge:** explain the cleanup guard's rejected names and failure paths. **Recreate:** the owned-name validation logic in scratch code. **Review/mistake:** never aim cleanup at a computed unverified development name; don't confuse image pinning with automatic patch maintenance.

## T5. Debugging

**Problem/code walk:** test hypotheses across boundaries. Use [the connection diagnosis](../sql-server-connection-diagnosis.md) and design factory safe settings: compare actual DataSource/auth/encryption rather than assuming shell variables reached every process. Trace HTTP failures through route, binding, policy, service, SQL and error mapper.

**Node comparison:** inspect the environment of the failing process, not merely process.env in a different terminal or another running instance.

**Recall:** what can successful TCP prove, and what can't it prove about SQL pre-login/auth/database selection? **Challenge:** diagnose live=200/ready=503 with a hypothesis/evidence table. **Recreate:** a secret-safe diagnostic checklist. **Review/mistake:** don't recreate containers/delete volumes/apply migrations blindly, print credentials, or call a guessed root cause verified.

## T6. Performance testing

**Problem/code walk:** measure a representative workload before optimizing. Read [the benchmark tool](../../tools/FleetOps.Benchmarks/Program.cs): isolated SQL seed → warmups → fresh-context timed samples → median/P95 → identical filtered page with/without one index. Contrast that with its intentionally different-payload unbounded/paged scenarios.

**Node comparison:** benchmark methodology matters more than runtime language; cold starts, cache, sample size and contention can dominate results in either ecosystem.

**Recall:** why can't a 10,000-row versus 20-row result establish an equal-work optimization ratio? **Challenge:** propose a controlled new scenario, prediction and recorded environment. **Recreate:** the measurement plan without copying timings. **Review/mistake:** don't invent throughput/coverage/SLA or rerun until only a favorable number appears; a local microbenchmark is not a capacity/load test.
