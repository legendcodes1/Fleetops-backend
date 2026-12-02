# Phase 6 — queued equipment health processing

Authenticated administrators and supervisors can submit simulated equipment readings to `POST /api/health-readings`. Staff can read a persisted reading at `GET /api/health-readings/{id}` and query paginated alerts at `GET /api/equipment-alerts?assetId=<guid>&page=1&pageSize=20`. Existing assignment permissions are unchanged.

```json
{
  "assetId": "<existing asset GUID>",
  "temperature": 95.5,
  "vibration": 8.2,
  "recordedAt": "<current ISO 8601 timestamp with offset>"
}
```

All four properties are required. Temperature is Celsius, finite, -100–250 inclusive. Vibration is mm/s, finite, 0–1000 inclusive. RecordedAt must be within the previous 24 hours or next five minutes relative to the server's submission time. These are simulation bounds, not an equipment safety certification. Thresholds should be calibrated for actual equipment before real use.

The API validates the operator, measurement, asset existence, and cancellation before attempting to enqueue an immutable domain reading. It returns 202 with a reading ID, Location, `status: Queued`, and `durable: false`. A full/stopping queue returns 503 ProblemDetails with Retry-After: 5. A per-user fixed window limits submissions to 60/minute by default, returning 429 ProblemDetails and Retry-After: 60. Authorization failures return 401/403. Invalid input returns 400; missing assets return 404.

202 means accepted into memory, not committed to SQL Server. Until processing commits, GET may return 404; a reading lost in a crash will continue to return 404. There is no durable job-status ledger. Clients should not infer processing success from acceptance. Repeating POST creates a new reading ID and may create additional alerts; the public API has no client idempotency-key contract.

## Processing and persistence

`HealthReadingQueue` uses a bounded Channel with one reader and multiple writers. FullMode.Wait plus TryWrite rejects saturation explicitly; it never silently drops an older accepted item. Defaults are capacity 500, temperature threshold 90 C, vibration threshold 7.1 mm/s, and two retries after the initial persistence attempt. Configure through `HealthReadings__Capacity`, `HealthReadings__TemperatureThreshold`, `HealthReadings__VibrationThreshold`, `HealthReadings__RetryCount`, and `HealthReadings__RequestsPerMinute`. Options validate on startup.

`HealthReadingWorker` is a BackgroundService. Each save attempt creates an async DI scope, evaluates strict `>` thresholds, and atomically saves the reading, zero/one/two alerts, and generated audits. Equality to a threshold does not alert. Normal readings are also persisted. Alerts record the observed value and threshold used at processing time. SubmittedBy records the original authenticated user ID; background audit ActorId is `system` because processing does not retain an HTTP principal.

The additive `AddEquipmentHealth` migration creates EquipmentReadings and EquipmentAlerts with foreign keys, measurement/metric/threshold checks, unique (ReadingId, Metric), and indexes for asset/time and global alert pagination. Worker retries reuse the original reading ID. A fresh scope checks for an already-committed ID to handle an ambiguous previous commit without duplicating alerts/audits. This does not promise exactly-once delivery.

Retries use cancellable delays of 200ms and 400ms at default settings. After exhaustion, the worker logs the reading ID and continues to the next item. There is no dead-letter store. Shutdown closes the writer and cancels processing; queued/in-flight work is not guaranteed to drain. A crash, restart, deployment, shutdown, or exhausted persistence failure can therefore lose accepted readings. A deleted asset between enqueue and persistence also causes a bounded failure. Each replica has its own queue and rate limiter.

Logs use structured fields for reading ID, asset ID, attempt, result, and alert count. They do not capture bearer tokens, passwords, or request bodies. Persistence exceptions are summarized by type in the worker.

## Simulate explicitly

After applying the reviewed migration and starting the new API, authenticate with `./scripts/Connect-FleetOps.ps1 -BaseUri http://localhost:5253`. Then:

```powershell
./scripts/Send-SimulatedReadings.ps1 -AssetId <existing-guid> -Count 5
Invoke-RestMethod http://localhost:5253/api/equipment-alerts -Headers $FleetOpsHeaders
```

The simulator deliberately creates readings and alerts. It was not run against the user's development database during implementation; HTTP tests exercise the same behavior in disposable databases. It alternates normal (60, 2) and exceeded (95.5, 8.2) readings. Tokens stay in the PowerShell process.

## Durable replacement

For delivery guarantees, publish a stable message ID to a durable broker such as Azure Service Bus and acknowledge only after SQL commits. Add retry/dead-letter policies, explicit acknowledgement semantics, an inbox/processed-message uniqueness constraint, and payload/version validation. If accepting a reading must be atomic with a business database write, use a transactional outbox and a separate dispatcher. IHealthReadingStore, domain evaluation, and per-message scopes can remain; the Channel/consumer contract must expand to model acknowledgement. No broker or cloud resource is created in this phase.

## Files, tests, and learning

- Domain: EquipmentReading/EquipmentAlert and threshold evaluation.
- Application: IHealthReadingStore/IHealthReadingQueue and authorized HealthReadingService.
- Infrastructure: EfHealthReadingStore, EF mapping, additive migration, audit integration.
- API: HealthReadingsController/EquipmentAlertsController, options, queue, hosted worker, queue-full error handling, Program registrations.
- Tests: EquipmentReadingTests, HealthQueueTests, HTTP health workflow/security tests, SQL idempotence and atomic rollback tests. See [verification results](phases-6-8-verification.md).
- Helper: Send-SimulatedReadings.ps1.

Understand that bounded memory protects the process from unbounded producers but provides no durability. An HTTP request scope must not be captured and used after the response; the worker creates its own scopes instead.

Interview questions:

1. What exactly does a 202 response guarantee here, and how would a broker/outbox change that guarantee?
2. Why must retries use stable message IDs and fresh DbContext scopes after a failed save?

Challenge: trace a threshold-exceeding reading through validation, enqueue, worker evaluation, SQL commit, and alert pagination. Then identify every point where it could be lost.

Reference: [Microsoft hosted-service and bounded-queue guidance](https://learn.microsoft.com/en-us/aspnet/core/fundamentals/host/hosted-services?view=aspnetcore-10.0).
