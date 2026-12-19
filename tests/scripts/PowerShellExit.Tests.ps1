#requires -Version 7.4
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$fixtures = Join-Path $root ('artifacts/pwsh-exit-verification/' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $fixtures | Out-Null
$pwsh = (Get-Process -Id $PID).Path
$checks = 0
function Assert-WrapperExit([string]$Runner, [bool]$ShouldSucceed, [string]$ExpectedOutput, [string]$Prelude = '') {
    $wrapper = Join-Path $fixtures ([Guid]::NewGuid().ToString('N') + '.ps1')
    # Match the Actions pwsh shell command and injected prologue/epilogue.
    $quotedRunner = $Runner.Replace("'", "''")
    @"
`$ErrorActionPreference = 'stop'
$Prelude
& '$quotedRunner'
if ((Test-Path -LiteralPath variable:\LASTEXITCODE)) { exit `$LASTEXITCODE }
"@ | Set-Content -LiteralPath $wrapper
    $output = & $pwsh -NoLogo -NoProfile -NonInteractive -Command ". '$($wrapper.Replace("'", "''"))'" 2>&1
    $code = $LASTEXITCODE
    if (($code -eq 0) -ne $ShouldSucceed -or ($output -join "`n") -notlike "*$ExpectedOutput*") {
        throw "Unexpected wrapper result (exit $code): $($output -join "`n")"
    }
    $script:checks++
}
$deployment = Join-Path $PSScriptRoot 'Deployment.Tests.ps1'
Assert-WrapperExit $deployment $true 'Deployment PowerShell checks passed: 36'
Assert-WrapperExit $deployment $true 'Deployment PowerShell checks passed: 36' '$global:LASTEXITCODE = 23'
Assert-WrapperExit (Join-Path $PSScriptRoot 'ReleaseSafety.Tests.ps1') $true 'Release safety checks passed: 12'
# Mutate only a disposable copy; exercise a real assertion failure with no test-only
# switch in the actual runner and no network/deployment operations.
$source = [IO.File]::ReadAllText($deployment)
$needle = "Assert-True ((Select-Fixture (New-Metadata)).id -eq 99) 'Valid CI metadata refused.'"
if (-not $source.Contains($needle)) { throw 'Failure-injection assertion not found; update this regression test.' }
$source = $source.Replace($needle, "Assert-True `$false 'Injected assertion failure.'")
$source = $source.Replace('$PSScriptRoot', "'$($PSScriptRoot.Replace("'", "''"))'")
$failureRunner = Join-Path $fixtures 'Deployment.Failure.ps1'
[IO.File]::WriteAllText($failureRunner, $source)
Assert-WrapperExit $failureRunner $false 'Injected assertion failure.'
Write-Output "PowerShell wrapper exit checks passed: $checks."
# Only reached after all child exit codes and assertion output have been checked.
exit 0
