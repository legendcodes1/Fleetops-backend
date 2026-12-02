param(
    [Parameter(Mandatory)][Guid]$AssetId,
    [Uri]$BaseUri = 'http://localhost:5253',
    [ValidateRange(1, 50)][int]$Count = 5,
    [System.Collections.IDictionary]$Headers = $global:FleetOpsHeaders
)
$ErrorActionPreference = 'Stop'
if ($BaseUri.Scheme -ne 'https' -and -not ($BaseUri.Scheme -eq 'http' -and $BaseUri.IsLoopback)) {
    throw 'Use HTTPS for a remote API.'
}
if (-not $Headers -or -not $Headers.Contains('Authorization')) { throw 'Run ./scripts/Connect-FleetOps.ps1 for this API first.' }
if ($AssetId -eq [Guid]::Empty) { throw 'Use an existing asset ID.' }
for ($index = 0; $index -lt $Count; $index++) {
    # Alternate normal and threshold-exceeding readings. This deliberately creates persisted test readings/alerts.
    $body = @{
        assetId = $AssetId
        temperature = $(if ($index % 2) { 95.5 } else { 60.0 })
        vibration = $(if ($index % 2) { 8.2 } else { 2.0 })
        recordedAt = [DateTimeOffset]::UtcNow.ToString('O')
    } | ConvertTo-Json -Compress
    try {
        $receipt = Invoke-RestMethod -Uri ($BaseUri.AbsoluteUri.TrimEnd('/') + '/api/health-readings') -Method Post -Headers $Headers -ContentType 'application/json' -Body $body
        Write-Output "Queued reading $($receipt.id); acceptance is not durable until processing finishes."
    }
    catch { throw 'Reading submission failed. Check permissions, asset ID, API health, and rate/queue limits.' }
}
