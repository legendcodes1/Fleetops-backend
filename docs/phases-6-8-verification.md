# Phases 6–8 verification

Verified locally on November 20, 2026. No cloud deployment or resource modification was performed. The existing local API, SQL Server container, development data, and administrator were not replaced or migrated.

## Builds, tests, and operational checks

Windows and Linux solution builds passed with zero warnings/errors. The final `./scripts/Test-InDocker.ps1 -Coverage` run passed **165 cases**, with zero failures or skips:

| Project | Passed |
| --- | ---: |
| API | 60 |
| Application | 15 |
| Domain | 67 |
| Infrastructure | 23 |
| Total | 165 |

TRX and per-project Cobertura attachments: `artifacts/test-results/bb1ecb90a94b4df184c52e6f91255947/`. This is 25 additional cases beyond the Phase 5 baseline of 140. Coverage reports overlap in the production assemblies they measure; no unsupported combined coverage percentage is claimed.

New checks cover strict thresholds, measurement/time/identity validation, required JSON fields, queue saturation/completion/cancellation, bounded worker retry and continuation after failure, HTTP 202-to-persisted-reading processing, alerts/pagination/audits, missing assets and invalid requests, authentication/roles, 503 backpressure and Retry-After, 429 limits and ProblemDetails, schema-aware readiness, SQL idempotence and rollback, trusted versus spoofed forwarded HTTPS, and Production HTTP probe availability. Existing domain, HTTP, Identity revocation, audit, SQL constraint, and synchronized assignment/completion concurrency tests continue to pass.

Additional evidence:

- Runtime Docker image `fleetops-api:phase8` built from the Release publish output. The final image is approximately 134 MB, contains the ASP.NET runtime, and executes as `app` / UID 1654.
- A disposable runtime container using an intentionally unreachable dummy SQL endpoint returned liveness 200, readiness 503, and plain-HTTP business-request 400. It was removed after the check.
- The optional Compose overlay passed `docker compose ... config --quiet` with dummy settings; it was not started against the development database.
- `.github/workflows/ci.yml` passed actionlint 1.7.11 with a read-only workflow mount and no container network access. The GitHub-hosted workflow has not been pushed or run as part of this work.
- EF's snapshot check reported no pending model changes. An idempotent script was generated offline at `artifacts/migrations/FleetOps.sql`; no target database was contacted. Existing migrations plus `20261120165658_AddEquipmentHealth` are represented in the script.
- New SQL schema changes were applied only by tests/benchmarks in disposable databases. The development migration remains an explicit reviewed operator step.
- PowerShell helper parsing and `git diff --check` passed. The simulator was not run against the user's database.

## Actual query measurements

Final isolated run at 2026-11-20 17:16 UTC, .NET 10.0.15 on Ubuntu 24.04.5 under Docker Desktop/WSL2. SQL Server used the pinned 2022 digest in the benchmark source. Each scenario had five warmups and 30 timed samples over 10,000 seeded assets, with SQL startup/seeding excluded. Tests and image builds had completed before this run. Raw, parsed JSON: `artifacts/benchmarks/queries.json`.

| Scenario | Returned rows | Median ms | P95 ms |
| --- | ---: | ---: | ---: |
| Unbounded tracked entities | 10,000 | 170.19 | 222.73 |
| Actual paginated DTO repository, including total count | 20 | 7.67 | 10.71 |
| Filtered projected page with (Status, Name, Id) index | 20 | 4.29 | 8.81 |
| Same filtered projected page without that index | 20 | 12.37 | 18.11 |

The first two scenarios return different payload sizes; do not interpret their ratio as a like-for-like optimization. The last two use the same query, status filter, sort, offset 2,000, and page size 20, and support retaining the existing composite index for this workload. Other indexes remain in the comparison. Local timings vary with cache, CPU scheduling, and data distribution; these figures do not establish production throughput or an SLA. No performance thresholds gate CI.

## Design choices and remaining limits

The Channel is bounded and process-local; accepted work can be lost on failure/shutdown/deployment or after exhausted retries. Stable internally generated IDs avoid duplicate saves after an ambiguous commit, but the public API has no idempotency-key or durable status contract. Retries use fresh async scopes; reading, alerts, and audits commit together. No broker or Redis was added.

Liveness does not depend on SQL; readiness does. Authentication precedes the ingestion limiter so partitions can use authenticated user IDs; security-stamp validation still executes before controllers. Production forwarding requires a verified ingress source rather than trusting arbitrary forwarded headers.

The Azure YAML is a review template with placeholders, not an environment validated by an Azure deployment. SQL permissions/networking, identity/Key Vault access, persistent encrypted/access-controlled key storage, public hostname, ingress trust, and costs need concrete review before an authorized rollout. CI is configured and locally linted, not claimed to have succeeded on GitHub.

## Review map

| Phase | Main files and explanation |
| --- | --- |
| 6 | Domain EquipmentReading/EquipmentAlert; Application health queue/store/service contracts; EfHealthReadingStore and additive migration; API Health directory/controllers; simulator and new tests. [Background processing](phase-6-background-processing.md). |
| 7 | Program logging/proxy/probe wiring, RequestLoggingMiddleware, ReadinessCheck, SecurityConfiguration, health indexes, benchmark project/Dockerfile/runner. [Reliability and measurement](phase-7-reliability.md). |
| 8 | Runtime Dockerfile, compose.api.yaml, workflow, deployment template, helper defaults, .dockerignore/.env.example comments. [Deployment preparation](phase-8-deployment.md). |

Each phase guide includes architectural explanations, limitations, two interview questions, and a small implementation challenge. Suggested commits: (1) equipment health queue/domain/persistence migration and tests; (2) probes/logging/proxy handling/rate limits and benchmarks; (3) runtime packaging, CI, deployment template, and documentation.
