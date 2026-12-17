param([string]$OutputDirectory = 'artifacts/release')
$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repositoryRoot
try {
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
    $archiveName = 'fleetops-api-linux-x64.tar.gz'
    $archive = Join-Path $output $archiveName
    tar -czf $archive -C $publish .
    if ($LASTEXITCODE -ne 0) { throw 'Release archive creation failed.' }
    $checksum = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText((Join-Path $output ($archiveName + '.sha256')), "$checksum  $archiveName`n", (New-Object Text.UTF8Encoding($false)))
    Write-Output "Validated $($content.FileCount) release files. SHA256: $checksum"
    Write-Output "Release output: $output"
}
finally { Pop-Location }
