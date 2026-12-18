param(
    [string]$OutputDirectory = 'artifacts/release',
    [string]$CommitSha = $env:GITHUB_SHA,
    [string]$RunId = $env:GITHUB_RUN_ID,
    [string]$RunAttempt = $env:GITHUB_RUN_ATTEMPT
)
$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repositoryRoot
try {
    if (-not $CommitSha) { $CommitSha = (& git rev-parse HEAD).Trim(); if ($LASTEXITCODE) { throw 'Cannot determine source commit.' } }
    if ($CommitSha -cnotmatch '^[0-9a-f]{40}$') { throw 'A full lowercase Git commit SHA is required.' }
    if (($RunId -and $RunId -notmatch '^[1-9][0-9]{0,19}$') -or ($RunAttempt -and $RunAttempt -notmatch '^[1-9][0-9]{0,8}$')) { throw 'Invalid workflow identity.' }
    $dirty = @(& git status --porcelain --untracked-files=normal).Count -ne 0
    if ($LASTEXITCODE) { throw 'Cannot inspect source state.' }
    if ($env:GITHUB_ACTIONS -eq 'true' -and ($dirty -or -not $RunId -or -not $RunAttempt -or $CommitSha -ne (& git rev-parse HEAD).Trim())) {
        throw 'CI release requires a clean checkout and matching workflow commit/run identity.'
    }
    $output = [IO.Path]::GetFullPath((Join-Path $repositoryRoot $OutputDirectory))
    $allowedRoot = [IO.Path]::GetFullPath((Join-Path $repositoryRoot 'artifacts')) + [IO.Path]::DirectorySeparatorChar
    if (-not $output.StartsWith($allowedRoot, [StringComparison]::OrdinalIgnoreCase)) { throw 'Release output must be inside repository artifacts/.' }
    if ((Test-Path -LiteralPath $output) -and @(Get-ChildItem -LiteralPath $output -Force).Count -ne 0) {
        throw 'Release output must be empty; use a fresh output directory.'
    }
    $publish = Join-Path $allowedRoot ('publish/' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $publish,$output | Out-Null
    dotnet publish src/FleetOps.Api/FleetOps.Api.csproj -c Release -r linux-x64 --self-contained false -p:UseAppHost=false -p:DebugType=None -p:DebugSymbols=false -p:FleetOpsSecurityGate=true -p:UseSharedCompilation=false -o $publish
    if ($LASTEXITCODE -ne 0) { throw 'Framework-dependent publish failed.' }

    $content = & (Join-Path $PSScriptRoot 'Test-DeploymentContent.ps1') -Path $publish
    $archiveName = "fleetops-api-linux-x64-$CommitSha.tar.gz"
    $archive = Join-Path $output $archiveName
    tar -czf $archive -C $publish .
    if ($LASTEXITCODE -ne 0) { throw 'Release archive creation failed.' }
    $checksum = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText((Join-Path $output ($archiveName + '.sha256')), "$checksum  $archiveName`n", (New-Object Text.UTF8Encoding($false)))
    $manifest = [ordered]@{
        schemaVersion = 1; commitSha = $CommitSha; runId = [string]$RunId; runAttempt = [string]$RunAttempt
        archive = $archiveName; sha256 = $checksum; runtimeIdentifier = 'linux-x64'; frameworkDependent = $true
        sourceDirty = $dirty; builtUtc = [DateTime]::UtcNow.ToString('O')
    }
    [IO.File]::WriteAllText((Join-Path $output 'release-manifest.json'), ($manifest | ConvertTo-Json) + "`n", (New-Object Text.UTF8Encoding($false)))
    Write-Output "Validated $($content.FileCount) release files. SHA256: $checksum"
    Write-Output "Release output: $output"
}
finally { Pop-Location }
