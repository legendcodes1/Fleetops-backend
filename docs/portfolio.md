# FleetOps portfolio notes

These statements describe verified local implementation, not a deployed commercial service. Update evidence when code or measurements change; do not turn a historical test count into a coverage percentage or a local benchmark into a production SLA.

## Resume bullet candidates

1. Built a .NET 10 equipment-maintenance API with EF Core/SQL Server, role- and assignment-based authorization, rowversion-backed HTTP ETags, and transactional work-order completion with maintenance records and audits.
2. Expanded backend verification to 165 passing xUnit cases using WebApplicationFactory and isolated SQL Server Testcontainers, including synchronized concurrent-write races, Identity revocation, database constraints and transactional rollback.
3. Implemented bounded asynchronous equipment-health processing with persisted threshold alerts, retries and backpressure; added health probes, non-root Docker packaging and a locally linted GitHub Actions build/test workflow.

Use one or two bullets that fit the role, and explain the implementation in an interview. These candidates do not claim production users, uptime, cloud deployment, hosted CI success, exactly-once processing or a coverage percentage. Evidence is recorded in [Phases 6–8 verification](phases-6-8-verification.md).

## Demonstration narrative

Explain the business problem before architecture: two supervisors may edit the same repair, a technician must not complete someone else's work, and a sensor submission should not exhaust memory. Trace a work order from POST through assignment/start/completion and show an authorized stale write returning 412. Then show the concurrency integration test proving both writers loaded the same original version and only the winner's side effects persisted.

Show an equipment reading returning 202/durable=false, followed by its persisted alerts. State the queue-loss limitation before discussing the broker/outbox extension. Finish with one measured result: the same filtered page over the isolated 10,000-asset dataset had median 4.29ms with the composite index versus 12.37ms without it in the recorded local run. Name sample count, warmups, differing workloads and environment limits when discussing performance. Do not compare the unbounded 10,000-row query with a 20-row page as though they returned equivalent work.

An actual demo needs a disposable database, applied migrations, a private administrator login and a running current API. No screenshots or public demo URL are supplied because this phase did not create a frontend or deploy the service. Never share access tickets, keyrings, .env or production-shaped credentials in a public demo recording.

## Reviewable commit suggestions

These are suggestions, not commits already created. Earlier Phases 6–8 changes are still present in the working tree; review and group the actual diff, preserving unrelated work.

1. `feat(health): queue readings and persist threshold alerts atomically` — domain, application/store, worker, migration and health tests.
2. `feat(operations): add probes, request logs and protected ingestion limits` — middleware/startup, health/security tests and query indexes where appropriate.
3. `perf(sql): add isolated query measurements and documented findings` — benchmark tool, runner and method/results.
4. `build: add runtime image and verified CI configuration` — Docker/Compose, workflow, deployment template and operational guides.
5. `docs: document FleetOps architecture, API and portfolio evidence` — README, API examples, ADRs and this portfolio note.
6. `docs(learning): add code-linked mentoring workbook and first exercise` — learning materials and phase delivery notes.

The migration/model snapshot and the code requiring it belong in a buildable commit sequence. Do not blindly stage or commit everything just to match these titles. No commit, push, CI trigger, repository settings change or cloud action is performed by creating these notes.

## Interview practice

1. Which repository claims can you demonstrate directly from code/tests, and which require evidence from a hosted environment?
2. How would your design change if the business required every accepted health reading to survive deployment?
