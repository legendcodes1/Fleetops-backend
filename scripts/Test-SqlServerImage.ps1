$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
$defaults = [IO.File]::ReadAllText((Join-Path $repositoryRoot 'tests/Shared/SqlTestDatabase.cs'))
$pins = [regex]::Matches($defaults, 'public const string Image\s*=\s*"(?<image>[^"]+)"\s*;')
if ($pins.Count -ne 1) { throw 'SQL image preflight: expected one shared SqlTestDefaults.Image constant.' }
$image = $pins[0].Groups['image'].Value
if ($image -cnotmatch '^mcr\.microsoft\.com/mssql/server:2022-latest@sha256:[0-9a-f]{64}$') {
    throw 'SQL image preflight: use an immutable official SQL Server 2022 digest.'
}
# Read only the Compose source, never `docker compose config` or a credential-bearing .env.
$compose = [IO.File]::ReadAllText((Join-Path $repositoryRoot 'compose.yaml'))
$composePins = [regex]::Matches($compose, '(?m)^\s+image:\s*(?<image>mcr\.microsoft\.com/mssql/server:\S+)\s*$')
if ($composePins.Count -ne 1 -or $composePins[0].Groups['image'].Value -cne $image) {
    throw 'SQL image preflight: Compose and shared Testcontainers image pins must match exactly.'
}
Write-Output "SQL image preflight: checking registry availability for $image"
$hostPlatform = (& docker info --format '{{.OSType}}/{{.Architecture}}') -join ''
if ($LASTEXITCODE -ne 0 -or $hostPlatform -notin @('linux/x86_64','linux/amd64')) {
    throw 'SQL image preflight: a working native Linux AMD64 Docker engine is required.'
}
# imagetools reads the registry, not the daemon's cached image metadata.
$configuration = (& docker buildx imagetools inspect --format '{{json .Image}}' $image) -join "`n"
if ($LASTEXITCODE -ne 0) {
    throw "SQL image preflight: registry manifest/config unavailable for $image. Tests were not started."
}
$metadata = $configuration | ConvertFrom-Json
$version = [string]$metadata.config.Labels.'com.microsoft.version'
if ($metadata.os -ne 'linux' -or $metadata.architecture -ne 'amd64' -or $version -notmatch '^16\.') {
    throw 'SQL image preflight: registry image must be SQL Server 2022 (16.x) for linux/amd64.'
}
docker pull --platform linux/amd64 $image
if ($LASTEXITCODE -ne 0) {
    throw "SQL image preflight: registry pull failed for $image. Tests were not started."
}
$pulledPlatform = (& docker image inspect --format '{{.Os}}/{{.Architecture}}' $image) -join ''
if ($LASTEXITCODE -ne 0 -or $pulledPlatform -ne 'linux/amd64') { throw 'SQL image preflight: pulled image platform mismatch.' }
Write-Output "SQL image preflight passed: linux/amd64, Microsoft SQL Server $version."
