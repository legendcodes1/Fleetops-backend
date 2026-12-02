# ADR 0005: real SQL verification and deployment preparation without automatic rollout

Status: accepted for the implemented test and packaging workflow.

## Context

FleetOps relies on SQL Server rowversion, constraints, transactions and provider translation. A substitute in-memory database would not verify those guarantees. Deployments also need explicit schema, key-storage and ingress decisions rather than silently modifying a live environment.

## Decision

Use xUnit and WebApplicationFactory with real SQL Server Testcontainers and a generated database per test. Pin SQL/SDK image digests, guard cleanup names and retain TRX/Cobertura artifacts. Use a test-only SaveChanges interceptor to synchronize competing writers; assert durable outcomes with fresh contexts. Use narrow test doubles only where deliberate failure scheduling is the behavior under test.

Package Release output in a non-root ASP.NET runtime image. CI configuration builds/tests, checks the migration snapshot, generates reviewable idempotent SQL and builds the runtime image. It does not publish images, apply live migrations or deploy. Runtime startup does not migrate/seed. Liveness avoids SQL; readiness checks the worker and relevant schema. Azure Container Apps configuration remains a review-only template until topology, permissions, secrets, keys and costs are explicitly approved.

## Consequences and alternatives

SQL tests require Docker/resources and take longer than isolated domain tests. The Windows verification fallback runs Linux tests and does not prove Windows test-host execution. Test images/tooling and package versions still require maintenance; pinned images do not remove patch responsibilities. Coverage reports overlap and cannot be averaged into a defensible overall percentage.

A self-migrating multi-replica startup would combine runtime availability with DDL privileges and rollout races. A fully automatic cloud pipeline would require production credentials and deployment authorization absent here. Hosted CI execution and Azure readiness must be verified in their actual environments; local checks are evidence only for local behavior. No successful GitHub/Azure rollout is claimed.

Evidence: Test-InDocker.ps1, tests/Shared/SqlTestDatabase.cs, ConcurrentWriteGate, Dockerfile, ci.yml and the [verification report](../phases-6-8-verification.md).
