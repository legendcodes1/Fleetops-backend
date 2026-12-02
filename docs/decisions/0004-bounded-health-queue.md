# ADR 0004: bounded in-process health queue with explicit acceptance limits

Status: accepted for the current simulation feature; durable delivery remains planned.

## Context

Health readings need asynchronous threshold evaluation without blocking API requests on the full persistence workflow. Unbounded producers must not exhaust process memory. No durable delivery SLA, broker deployment or independently scaled consumer has been authorized.

## Decision

Use a singleton bounded Channel through IHealthReadingQueue and a BackgroundService consumer. Validate input, permissions and asset existence before TryEnqueue. Return 202/durable=false only after acceptance, or 503 with Retry-After if full/stopping. Use one reader, fresh async persistence scopes per attempt, bounded cancellable retries, and SQL atomic reading/alert/audit saves. Retain the reading ID across internal retries and check for an existing committed ID. Keep the public POST free of an invented exactly-once or idempotency-key guarantee.

## Alternatives

Synchronous persistence removes the queue but retains request/processing latency coupling. An unbounded queue risks unbounded memory growth. A database outbox or durable broker provides a stronger delivery basis but needs explicit acknowledgement, retry/dead-letter, identity and operational decisions; it is not represented as already implemented.

## Consequences

Memory acceptance is not durability. Crashes, restarts, deployments, shutdown cancellation and exhausted retries can lose readings. There is no guaranteed drain, durable job-status ledger or dead-letter store. GET can return 404 before processing or forever after loss. Repeated client submissions create different IDs. Queue/rate-limit state is process-local. Single-reader retries preserve simple ordering but can delay subsequent items.

Replace the queue/consumer boundary with broker acknowledgements and stable message IDs when delivery guarantees are required. Add an inbox/unique processed-message strategy, and a transactional outbox when acceptance must be atomic with database state. Existing domain evaluation and scoped SQL persistence can remain. See [Phase 6](../phase-6-background-processing.md).
