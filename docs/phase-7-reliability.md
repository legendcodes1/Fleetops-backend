# Phase 7 — performance and reliability

FleetOps retains its async, cancellation-aware EF queries, no-tracking DTO projections, capped pagination, deterministic sorting, indexed filters, and optimistic concurrency from earlier phases. Health reading ingestion adds bounded backpressure, bounded worker retries, and a per-user submission rate limit. No Redis was introduced: there is no measured caching benefit or complete invalidation contract to justify it.

## Observability and probes

Console output uses JSON structured logging with timestamps and scopes. RequestLoggingMiddleware logs the method, matched route template, response status, duration, and trace identifier. It excludes raw query strings, arbitrary paths, request bodies, and authorization headers. Background work logs reading IDs and outcomes. Production deployments should collect stdout and define retention/alerts in their hosting platform; no paid monitoring resource was provisioned.

`GET /health/live` anonymously returns a minimal plain-text health status without querying SQL. `GET /health/ready` requires the worker loop to be running and a bounded, schema-aware EquipmentReadings query to succeed. The readiness query uses an independent service scope, a three-second cancellation budget and command timeout, and a five-second health-check registration timeout. Missing/unreachable SQL or the unapplied Phase 6 table makes readiness return 503. Responses expose no connection strings or exception details. Probes can use HTTP internally; other Production endpoints still require HTTPS.

Configure liveness to decide when to restart a hung process; use readiness to decide when to route traffic. Restarting the app for a database outage would discard its memory queue without repairing SQL. Readiness verifies the relevant table is queryable, not every constraint/index or downstream business operation. A saturated but consuming queue remains ready; individual submissions receive 503.

Forwarded headers accept only X-Forwarded-For/Proto from explicitly trusted proxy IPs/CIDRs (plus ASP.NET Core loopback defaults), with ForwardLimit=1. Configure `ReverseProxy__KnownProxies__0` or `ReverseProxy__KnownNetworks__0` to the actual ingress hop. Unknown proxies cannot assert HTTPS. Do not trust arbitrary public networks or disable proxy trust checks. Hostnames should be restricted using AllowedHosts. Session stamp validation remains active after authentication; the ingestion limiter runs before the database-backed session check to bound load from repeated protected requests.

## Indexes and query behavior

Existing asset indexes cover unique serials, (Name, Id), (Status, Name, Id), and (CreatedAt, Id). Work-order indexes cover asset/status, technician/status, status/due date, and priority/creation. The health migration adds (AssetId, RecordedAt, Id) on readings, a unique (ReadingId, Metric) on alerts, and alert indexes ordered for descending RecordedAt with an Id tie-breaker, both globally and per asset.

Alert lists query a count and a bounded ordered page using AsNoTracking, async SQL, and cancellation. As with existing list endpoints, concurrent writes can cause a slight count/page inconsistency because these two reads do not share a snapshot transaction. Offset paging can become expensive at deep pages; keyset paging is a future option. Indexes increase write/storage costs, so more should be added only for observed queries.

## Reproducible measurements

```powershell
./scripts/Measure-Queries.ps1
```

The benchmark tool accepts no external connection string. It starts pinned SQL Server Testcontainers, migrates a guarded generated test database, seeds 10,000 assets and their audits, and measures five warmups plus 30 samples per scenario using fresh DbContexts. Raw results are saved to `artifacts/benchmarks/queries.json`. It compares an unbounded tracked-entity baseline with the actual paginated repository (including count). Those return different row counts; the result demonstrates bounded work, not an equivalent-payload optimization ratio.

A separate comparison runs exactly the same filtered, sorted, projected page with and without the existing (Status, Name, Id) index. Only the disposable benchmark database loses that index. Other indexes remain. See [actual measurements and verification](phases-6-8-verification.md). These are local warm-cache query measurements, not a load test, capacity claim, SLA, or universal speedup. SQL startup/seeding is excluded. Run on an otherwise idle machine to compare changes.

## Files, limitations, and learning

Program.cs wires JSON logs, health checks, proxy handling, and middleware ordering. RequestLoggingMiddleware and ReadinessCheck implement observability; SecurityConfiguration adds ingestion limits and 429 ProblemDetails. Dockerfile.benchmarks, tools/FleetOps.Benchmarks, and Measure-Queries.ps1 provide isolated measurements. New SQL indexes live in AddEquipmentHealth. Existing concurrency tests continue to verify one-winner writes.

Rate limits are process-local fixed windows, not a distributed abuse-control system. The in-memory queue is not durable. No distributed cache, synthetic load service, automatic database failover, or durable retry scheduler was added.

Understand why making a query async does not make an inefficient SQL query cheaper, and why paginating after materializing entities would not bound database work.

Interview questions:

1. Why should readiness depend on SQL while liveness usually should not?
2. How do index column order, sort direction, filtering, and pagination interact, and what evidence would justify another index?

Challenge: inspect the SQL generated by the asset repository and explain which work happens in SQL and which work happens in the API.

References: [ASP.NET Core health checks](https://learn.microsoft.com/en-us/aspnet/core/host-and-deploy/health-checks?view=aspnetcore-10.0), [trusted proxy configuration](https://learn.microsoft.com/en-us/aspnet/core/host-and-deploy/proxy-load-balancer?view=aspnetcore-10.0).
