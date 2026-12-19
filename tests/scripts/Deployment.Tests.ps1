#requires -Version 7.4
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $root 'scripts/deployment/Artifact.ps1')
$fixtures = Join-Path $root ('artifacts/deployment-script-tests/' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $fixtures | Out-Null
$script:checks = 0
function Assert-True($Condition, [string]$Message) { if (-not $Condition) { throw $Message }; $script:checks++ }
function Assert-Refused([scriptblock]$Action) { $failed=$false; try { & $Action | Out-Null } catch { $failed=$true }; Assert-True $failed 'Unsafe deployment input was accepted.' }
$sha = 'a'*40; $archiveName="fleetops-api-linux-x64-$sha.tar.gz"
$names = @('Audit direct and transitive NuGet dependencies (fail on high/critical)','Build','Build benchmark tool','Test with disposable SQL Server containers',
    'Verify migration snapshot and generate reviewable SQL','Build runtime image (no push or deployment)','Publish and validate systemd/Kestrel deployment package',
    'Verify release content rejection cases','Verify SSH deployment orchestration','Verify Linux deployment and rollback','Upload verified Linux release package')
function New-Metadata {
    return @{
        Run=[pscustomobject]@{id=123;run_attempt=1;status='completed';conclusion='success';event='push';head_sha=$sha;head_branch='main';repository=@{full_name='owner/repo'};head_repository=@{full_name='owner/repo'};workflow_id=4}
        Workflow=[pscustomobject]@{id=4;path='.github/workflows/ci.yml'}
        Jobs=@([pscustomobject]@{name='verify';status='completed';conclusion='success';steps=@($names|ForEach-Object{[pscustomobject]@{name=$_;conclusion='success'}})})
        Artifacts=@([pscustomobject]@{id=99;name="fleetops-api-linux-x64-$sha-1";expired=$false;digest=('sha256:'+('b'*64));size_in_bytes=100;workflow_run=@{id=123;head_sha=$sha}})
    }
}
function Select-Fixture($Metadata) { Select-VerifiedArtifact $Metadata.Run $Metadata.Workflow $Metadata.Jobs $Metadata.Artifacts 'owner/repo' $sha '123' '1' 'main' }
Assert-True ((Select-Fixture (New-Metadata)).id -eq 99) 'Valid CI metadata refused.'
foreach ($change in @(
    {param($m) $m.Run.conclusion='failure'}, {param($m) $m.Run.status='in_progress'},
    {param($m) $m.Run.event='pull_request'}, {param($m) $m.Run.head_branch='feature'},
    {param($m) $m.Run.head_sha='c'*40}, {param($m) $m.Run.run_attempt=2},
    {param($m) $m.Run.head_repository.full_name='fork/repo'}, {param($m) $m.Workflow.path='other.yml'},
    {param($m) $m.Jobs[0].steps[0].conclusion='skipped'}, {param($m) $m.Jobs[0].steps[3].conclusion='failure'},
    {param($m) $m.Artifacts[0].expired=$true}, {param($m) $m.Artifacts[0].digest=''},
    {param($m) $m.Artifacts[0].workflow_run.id=999}, {param($m) $m.Artifacts += $m.Artifacts[0]}
)) { $metadata=New-Metadata; & $change $metadata; Assert-Refused { Select-Fixture $metadata } }

function New-ZipFixture([string]$Mode = '') {
    $folder = Join-Path $fixtures ([Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory $folder | Out-Null
    $output = Join-Path $folder 'out'; New-Item -ItemType Directory $output | Out-Null
    $payload=[Text.Encoding]::UTF8.GetBytes('synthetic compressed payload; server tar validation is tested separately')
    $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($payload)).ToLowerInvariant()
    $manifest=@{schemaVersion=1;commitSha=$sha;runId='123';runAttempt='1';archive=$archiveName;sha256=$hash;runtimeIdentifier='linux-x64';frameworkDependent=$true;sourceDirty=$false}
    if ($Mode -eq 'dirty') { $manifest.sourceDirty=$true }
    if ($Mode -eq 'run') { $manifest.runId='999' }
    if ($Mode -eq 'sha') { $manifest.commitSha='c'*40 }
    $checksum = "$hash  $archiveName`n"
    if ($Mode -eq 'checksum') { $checksum = ('0'*64)+"  $archiveName`n" }
    $entries=@(@{Name=$archiveName;Bytes=$payload},@{Name="$archiveName.sha256";Bytes=[Text.Encoding]::UTF8.GetBytes($checksum)},
        @{Name='release-manifest.json';Bytes=[Text.Encoding]::UTF8.GetBytes(($manifest|ConvertTo-Json))})
    if ($Mode -eq 'traversal') { $entries[2].Name='../release-manifest.json' }
    if ($Mode -eq 'extra') { $entries += @{Name='certificate.pfx';Bytes=[byte[]]@(1,2,3)} }
    $zipPath=Join-Path $folder 'artifact.zip'
    $zip=[IO.Compression.ZipFile]::Open($zipPath,[IO.Compression.ZipArchiveMode]::Create)
    try { foreach ($item in $entries) {
        $entry=$zip.CreateEntry($item.Name)
        if ($Mode -eq 'link' -and $item.Name -eq 'release-manifest.json') { $entry.ExternalAttributes=([int]0xA000 -shl 16) }
        $stream=$entry.Open(); try { $stream.Write($item.Bytes,0,$item.Bytes.Length) } finally { $stream.Dispose() }
    } } finally { $zip.Dispose() }
    $artifact=[pscustomobject]@{digest=('sha256:'+(Get-FileHash $zipPath -Algorithm SHA256).Hash.ToLowerInvariant())}
    if ($Mode -eq 'zip-digest') { $artifact.digest='sha256:'+('0'*64) }
    return @{Path=$zipPath;Artifact=$artifact;Output=$output}
}
$zip=New-ZipFixture
$manifest=Expand-VerifiedArtifact $zip.Path $zip.Artifact $zip.Output $sha '123' '1'
Assert-True ($manifest.commitSha -ceq $sha) 'Verified ZIP was refused.'
foreach ($mode in @('dirty','run','sha','checksum','traversal','extra','link','zip-digest')) {
    $zip=New-ZipFixture $mode
    Assert-Refused { Expand-VerifiedArtifact $zip.Path $zip.Artifact $zip.Output $sha '123' '1' }
}

$originalNative=${function:Invoke-DeploymentNative}
$script:calls=[Collections.Generic.List[object]]::new(); $script:failOn=0
function Invoke-DeploymentNative([string]$Command,[string[]]$Arguments) {
    $script:calls.Add([pscustomobject]@{Command=$Command;Arguments=$Arguments})
    if ($script:calls.Count -eq $script:failOn) { throw 'Simulated native failure.' }
}
$nonce='d'*32; $manifest=[pscustomobject]@{sha256='b'*64;archive=$archiveName}
$key=Join-Path $fixtures 'identity file'; $known=Join-Path $fixtures 'known hosts'
[IO.File]::WriteAllText($key,'synthetic identity fixture'); [IO.File]::WriteAllText($known,'synthetic pin fixture')
Send-VerifiedRelease $manifest $fixtures $nonce $sha '123' '1' 'host.example' 'ubuntu' 22 $key $known 'api.example'
Assert-True ($script:calls.Count -eq 4) 'Unexpected transport sequence.'
Assert-True ($script:calls[2].Command -eq 'scp' -and $script:calls[3].Arguments[-1] -match '--sha256 [0-9a-f]{64}') 'Transfer/activation ordering incorrect.'
foreach ($call in $script:calls) {
    Assert-True ('StrictHostKeyChecking=yes' -in $call.Arguments -and 'ForwardAgent=no' -in $call.Arguments -and 'none' -in $call.Arguments) 'SSH trust policy weakened.'
}
Assert-True (($script:calls[2].Arguments[-4..-2] | ForEach-Object { Split-Path -Leaf $_ }) -join ',' -ceq "$archiveName,$archiveName.sha256,release-manifest.json") 'Unexpected SCP payload.'
$script:calls.Clear(); $script:failOn=3
Assert-Refused { Send-VerifiedRelease $manifest $fixtures $nonce $sha '123' '1' 'host.example' 'ubuntu' 22 $key $known 'api.example' }
Assert-True ($script:calls.Count -eq 3) 'Activation continued after failed SCP.'
Assert-Refused { Send-VerifiedRelease $manifest $fixtures $nonce $sha '123' '1' 'host;unsafe' 'ubuntu' 22 $key $known 'api.example' }
Set-Item function:Invoke-DeploymentNative $originalNative
function Failing-Native { $global:LASTEXITCODE=1 }
# The mock changes process-wide state; the Actions pwsh trailer propagates it.
$savedNativeExitCode = Get-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue
$savedNativeExitValue = if ($null -ne $savedNativeExitCode) { $savedNativeExitCode.Value } else { $null }
try { Assert-Refused { Invoke-DeploymentNative Failing-Native @() } }
finally {
    if ($null -ne $savedNativeExitCode) { $global:LASTEXITCODE = $savedNativeExitValue }
    else { Remove-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue }
}
& (Join-Path $root 'scripts/Deploy-FleetOps.ps1') -Repository owner/repo -RunId 123 -RunAttempt 1 -CommitSha $sha -DownloadOnly -WhatIf
$script:checks++
Write-Output "Deployment PowerShell checks passed: $script:checks (no GitHub/SSH/SCP calls made)."
# Reached only after every assertion succeeds; terminating failures exit nonzero.
exit 0
