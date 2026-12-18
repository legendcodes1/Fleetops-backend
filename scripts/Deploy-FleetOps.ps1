#requires -Version 7.4
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$')][string]$Repository,
    [Parameter(Mandatory)][ValidatePattern('^[1-9][0-9]{0,19}$')][string]$RunId,
    [Parameter(Mandatory)][ValidatePattern('^[1-9][0-9]{0,8}$')][string]$RunAttempt,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string]$CommitSha,
    [ValidatePattern('^[A-Za-z0-9._/-]+$')][string]$Branch = 'main',
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$')][string]$SshHost,
    [ValidatePattern('^[a-z_][a-z0-9_-]{0,31}$')][string]$SshUser = 'ubuntu',
    [ValidateRange(1,65535)][int]$Port = 22,
    [string]$IdentityFile,
    [string]$KnownHostsFile,
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$')][string]$HealthHost = 'localhost',
    [switch]$DownloadOnly
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'deployment/Artifact.ps1')
if (@($Repository.Split('/') | Where-Object { $_ -in @('.','..') }).Count) { throw 'Invalid repository.' }
if (-not $DownloadOnly) {
    if (-not $SshHost -or -not $IdentityFile -or -not $KnownHostsFile) { throw 'SSH host, identity and pinned known_hosts file are required.' }
    foreach ($path in @($IdentityFile,$KnownHostsFile)) {
        if ($path -match '["\r\n]' -or -not (Test-Path -LiteralPath $path -PathType Leaf) -or (Get-Item -LiteralPath $path).Length -eq 0) { throw 'Invalid SSH identity/known_hosts path.' }
    }
}
if (-not $PSCmdlet.ShouldProcess("$Repository run $RunId/$RunAttempt ($CommitSha)", 'Retrieve verified artifact and optionally deploy through SSH')) { return }
$run = Get-GitHubJson "repos/$Repository/actions/runs/$RunId/attempts/$RunAttempt"
$workflow = Get-GitHubJson "repos/$Repository/actions/workflows/ci.yml"
$jobPages = @(Get-GitHubJson "repos/$Repository/actions/runs/$RunId/attempts/$RunAttempt/jobs?per_page=100" -Paginate)
$artifactPages = @(Get-GitHubJson "repos/$Repository/actions/runs/$RunId/artifacts?per_page=100" -Paginate)
$jobs = @($jobPages | ForEach-Object { $_.jobs }); $artifacts = @($artifactPages | ForEach-Object { $_.artifacts })
$artifact = Select-VerifiedArtifact $run $workflow $jobs $artifacts $Repository $CommitSha $RunId $RunAttempt $Branch
$nonce = [Guid]::NewGuid().ToString('N')
$cache = Join-Path (Split-Path -Parent $PSScriptRoot) "artifacts/deploy/$nonce"
New-Item -ItemType Directory -Path $cache -Force | Out-Null
if (-not $IsWindows) { [IO.File]::SetUnixFileMode($cache, [IO.UnixFileMode]::UserRead -bor [IO.UnixFileMode]::UserWrite -bor [IO.UnixFileMode]::UserExecute) }
$zipPath = Join-Path $cache 'github-artifact.zip'
Save-GitHubArtifact "repos/$Repository/actions/artifacts/$($artifact.id)/zip" $zipPath
$manifest = Expand-VerifiedArtifact $zipPath $artifact $cache $CommitSha $RunId $RunAttempt
Write-Output "Verified GitHub run $RunId/$RunAttempt, commit $CommitSha. Local package: $cache"
if ($DownloadOnly) { return }
Send-VerifiedRelease $manifest $cache $nonce $CommitSha $RunId $RunAttempt $SshHost $SshUser $Port $IdentityFile $KnownHostsFile $HealthHost
Write-Output "Deployment confirmed healthy: $CommitSha ($RunId/$RunAttempt)."
