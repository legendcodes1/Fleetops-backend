# API usage walkthrough

These examples target a running current API at http://localhost:5253 after the reviewed migrations have been applied. They deliberately create business data. They were checked against controller/contracts and existing integration tests; this documentation task does not run them against the user's development database. Use a disposable/demo database when practicing. Do not paste credentials, bearer tickets or key files into chat/logs/issues.

## Authenticate and list

```powershell
$base = 'http://localhost:5253'
./scripts/Connect-FleetOps.ps1 -BaseUri $base
# Private prompt; sets $FleetOpsHeaders in this PowerShell process.
$assets = Invoke-RestMethod "$base/api/assets?page=1&pageSize=20&sortBy=name" -Headers $FleetOpsHeaders
```

Login/refresh return opaque protected bearer tickets, not JWTs. Login fields are email/password; refresh accepts refreshToken. Access tickets last 15 minutes and refresh tickets 24 hours. Store/use them as secrets; do not decode them to infer permissions. `/api/auth/me` returns the current account/role/mapping. Logout updates the account security stamp and revokes all that account's sessions on subsequent requests.

## Create and edit an asset (administrator)

```powershell
$assetBody = @{ name = 'Demo Hydraulic Pump'; serialNumber = 'DEMO-' + [Guid]::NewGuid().ToString('N') } | ConvertTo-Json
$created = Invoke-WebRequest -UseBasicParsing "$base/api/assets" -Method Post -Headers $FleetOpsHeaders -ContentType 'application/json' -Body $assetBody
$asset = $created.Content | ConvertFrom-Json
$etag = [string]$created.Headers['ETag']
$writeHeaders = @{ Authorization = $FleetOpsHeaders.Authorization; 'If-Match' = $etag }
$edit = @{ name = 'Demo Pump Updated'; serialNumber = $asset.serialNumber } | ConvertTo-Json
Invoke-WebRequest -UseBasicParsing "$base/api/assets/$($asset.id)" -Method Put -Headers $writeHeaders -ContentType 'application/json' -Body $edit | Out-Null
```

POST returns 201 with Location, the asset and a quoted ETag. PUT returns 204. Before another write, GET the resource and use its latest ETag. The rowVersion JSON property is Base64; the If-Match header must contain its **quoted** strong ETag form. Prefer copying the header instead of constructing it.

Asset name is required/max 200 and serialNumber required/max 100. Server generates IDs/timestamps/status. Serial uniqueness is case-insensitive under the database collation. DELETE is administrator-only and may return 409 when referenced by orders/readings/alerts. Asset lifecycle operations use POST with current If-Match; maintenance/return-to-service permit Operations, retirement requires Administrator.

## Technician and complete work-order lifecycle

An administrator creates the technician; an administrator or supervisor creates/assigns orders. A technician login requires an administrator-created account explicitly linked to the technician record. Creating a record does not create an account. For this walkthrough an administrator performs the lifecycle, so it does not require provisioning another login.

```powershell
$technicianBody = @{ name = 'Demo Technician'; email = ('demo-' + [Guid]::NewGuid().ToString('N') + '@example.test'); specialization = 'Hydraulics'; availability = 0 } | ConvertTo-Json
$technician = Invoke-RestMethod "$base/api/technicians" -Method Post -Headers $FleetOpsHeaders -ContentType 'application/json' -Body $technicianBody
$orderBody = @{ assetId = $asset.id; title = 'Inspect pump'; description = 'Inspect seals and record repairs'; priority = 2 } | ConvertTo-Json
$orderResponse = Invoke-WebRequest -UseBasicParsing "$base/api/work-orders" -Method Post -Headers $FleetOpsHeaders -ContentType 'application/json' -Body $orderBody
$order = $orderResponse.Content | ConvertFrom-Json
$orderPath = "$base/api/work-orders/$($order.id)"
$orderHeaders = @{ Authorization = $FleetOpsHeaders.Authorization; 'If-Match' = [string]$orderResponse.Headers['ETag'] }
$assignBody = @{ technicianId = $technician.id } | ConvertTo-Json
$assigned = Invoke-WebRequest -UseBasicParsing "$orderPath/assign" -Method Post -Headers $orderHeaders -ContentType 'application/json' -Body $assignBody
$orderHeaders['If-Match'] = [string]$assigned.Headers['ETag']
$started = Invoke-WebRequest -UseBasicParsing "$orderPath/start" -Method Post -Headers $orderHeaders
$orderHeaders['If-Match'] = [string]$started.Headers['ETag']
$completion = @{ notes = 'Inspected and replaced worn seal.' } | ConvertTo-Json
$completed = Invoke-RestMethod "$orderPath/complete" -Method Post -Headers $orderHeaders -ContentType 'application/json' -Body $completion
```

Assignment/start/completion return 200 with the updated order and ETag; completion embeds maintenanceRecord. Completion notes are required/max 4,000. Title/description limits are 200/4,000. An optional dueDate cannot precede order creation. Terminal orders reject detail edits and further transitions. Retired assets reject order creation, assignment and start. An unavailable technician cannot be assigned; assigning does not automatically mark the technician unavailable.

Two valid authorized assignments with the same version cannot both commit: SQL rowversion detects the losing write and yields 412. For simultaneous completions, the loser can be 409 (unique maintenance record) or 412 (rowversion), depending on SQL ordering; only one record and its audits persist. Two technician self-assignment requests both return 403 because that operation is restricted to Operations.

## Numeric enums and paging

| Field | Values |
| --- | --- |
| Asset status | 0 Operational, 1 Maintenance, 2 Retired |
| Technician availability | 0 Available, 1 Unavailable |
| Work-order priority | 0 Low, 1 Medium, 2 High, 3 Critical |
| Work-order status | 0 Open, 1 Assigned, 2 InProgress, 3 Completed, 4 Cancelled |
| Alert metric | 0 Temperature, 1 Vibration |

Assets support search/status and sortBy name/serialNumber/createdAt/status. Technicians support search/availability and name/email/specialization/availability sorting. Work orders support search/status/priority/assetId/technicianId and title/createdAt/dueDate/priority/status sorting. Use descending=true to reverse the primary sort. Queries add an ID tie-breaker. Technicians cannot broaden work-order queries to other technicians; scope is enforced before counting/paging. Page starts at 1; pageSize is 1–100. Alert lists use fixed descending recordedAt then ascending ID ordering and an optional assetId filter.

## Queue a health reading

```powershell
$readingBody = @{ assetId = $asset.id; temperature = 95.5; vibration = 8.2; recordedAt = [DateTimeOffset]::UtcNow.ToString('O') } | ConvertTo-Json
$receipt = Invoke-RestMethod "$base/api/health-readings" -Method Post -Headers $FleetOpsHeaders -ContentType 'application/json' -Body $readingBody
# After processing, GET /api/health-readings/<receipt.id> and query alerts:
$alerts = Invoke-RestMethod "$base/api/equipment-alerts?assetId=$($asset.id)&page=1&pageSize=20" -Headers $FleetOpsHeaders
```

POST returns 202 with id/status/durable=false and a Location for the reading. This is not a SQL commit acknowledgement. GET may initially return 404, and a lost reading never becomes available. Do not blindly retry POST after an ambiguous response; it creates a new ID each time. Thresholds default to temperature > 90 C and vibration > 7.1 mm/s, producing one alert per exceeded metric. All four input fields are required. Supported ranges/time windows and loss/retry limits are in the [background guide](phase-6-background-processing.md).

The default per-user limit is 60 submissions/minute. A full/stopping queue returns 503, Retry-After: 5; a limiter rejection returns 429, Retry-After: 60. For repeated sample data use Send-SimulatedReadings.ps1 after authenticating; that script deliberately writes readings.

## Handle errors deliberately

| Response | Client action |
| --- | --- |
| 400 | Correct malformed JSON, fields, filters or ETag; inspect ProblemDetails/validation errors. |
| 401 | Authenticate/refresh if appropriate; a disabled/revoked account cannot refresh successfully. |
| 403 | Respect the account role/resource assignment; do not retry with spoofed headers. |
| 404 | Check the ID; a queued reading might not yet be persisted. |
| 409 | Inspect lifecycle/unique/relationship conflict and current resource state. |
| 412 | Reload, reconcile the user's intended edit, and use the new ETag. |
| 428 | Supply the ETag from the latest GET. |
| 429 / 503 | Honor Retry-After; distinguish rejection from previously accepted work. |
| 500 | Preserve the server trace identifier and investigate logs; do not expose server internals to users. |

Examples intentionally omit token values, passwords, blanket retry loops and full response dumps containing secrets. Browser integration additionally needs a reviewed origin/authentication design; this repository does not configure CORS for an arbitrary frontend origin.
