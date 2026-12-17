$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$guard = Join-Path $repositoryRoot 'scripts/Test-DeploymentContent.ps1'
$fixtures = Join-Path $repositoryRoot ('artifacts/release-safety/' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $fixtures | Out-Null
function New-Fixture {
    $fixture = Join-Path $fixtures ([Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $fixture | Out-Null
    [IO.File]::WriteAllText((Join-Path $fixture 'FleetOps.Api.dll'), 'synthetic fixture, never executed')
    [IO.File]::WriteAllText((Join-Path $fixture 'appsettings.json'), '{"Logging":{"LogLevel":{"Default":"Information"}},"AllowedHosts":"*"}')
    [IO.File]::WriteAllText((Join-Path $fixture 'FleetOps.Api.runtimeconfig.json'), '{"runtimeOptions":{"tfm":"net10.0","frameworks":[{"name":"Microsoft.NETCore.App","version":"10.0.0"},{"name":"Microsoft.AspNetCore.App","version":"10.0.0"}]}}')
    [IO.File]::WriteAllText((Join-Path $fixture 'FleetOps.Api.deps.json'), '{"runtimeTarget":{"name":".NETCoreApp,Version=v10.0/linux-x64"}}')
    return $fixture
}
function Assert-Rejected([string]$Fixture) {
    $rejected = $false
    try { $null = & $guard -Path $Fixture } catch { $rejected = $true }
    if (-not $rejected) { throw 'Unsafe release fixture was accepted.' }
}
$baseline = New-Fixture
$null = & $guard -Path $baseline
$count = 1
foreach ($file in @('.env','.env.production','certificate.pfx','private.key','key-synthetic.xml','appsettings.Production.json','schema.sql','unexpected.json')) {
    $fixture = New-Fixture
    [IO.File]::WriteAllText((Join-Path $fixture $file), 'synthetic fixture')
    Assert-Rejected $fixture
    $count++
}
$fixture = New-Fixture
[IO.File]::WriteAllText((Join-Path $fixture 'appsettings.json'), '{"ConnectionStrings":{"FleetOps":"synthetic fixture"}}')
Assert-Rejected $fixture
$count++
$fixture = New-Fixture
[IO.File]::WriteAllText((Join-Path $fixture 'FleetOps.Api.runtimeconfig.json'), '{"runtimeOptions":{"tfm":"net10.0","includedFrameworks":[{"name":"Microsoft.NETCore.App"}]}}')
Assert-Rejected $fixture
$count++
$fixture = New-Fixture
$linkType = if ([IO.Path]::DirectorySeparatorChar -eq '\') { 'Junction' } else { 'SymbolicLink' }
New-Item -ItemType $linkType -Path (Join-Path $fixture 'linked-content') -Target $baseline | Out-Null
Assert-Rejected $fixture
$count++
Write-Output "Release safety checks passed: $count (baseline, forbidden content, secret settings, self-contained runtime, and links)."
