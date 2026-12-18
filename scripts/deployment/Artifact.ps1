#requires -Version 7.4
Set-StrictMode -Version Latest

function Get-GitHubJson([string]$Endpoint, [switch]$Paginate) {
    $arguments = @('api','--hostname','github.com','-H','X-GitHub-Api-Version: 2022-11-28',$Endpoint)
    if ($Paginate) { $arguments += @('--paginate','--slurp') }
    $json = (& gh @arguments) -join "`n"
    if ($LASTEXITCODE) { throw 'GitHub metadata request failed.' }
    return $json | ConvertFrom-Json -Depth 50
}

function Select-VerifiedArtifact($Run, $Workflow, $Jobs, $Artifacts, [string]$Repository, [string]$Commit, [string]$RunId, [string]$Attempt, [string]$Branch) {
    if ([string]$Run.id -ne $RunId -or [string]$Run.run_attempt -ne $Attempt -or $Run.status -ne 'completed' -or $Run.conclusion -ne 'success' -or
        $Run.event -notin @('push','workflow_dispatch') -or $Run.head_sha -cne $Commit -or $Run.head_branch -cne $Branch -or
        $Run.repository.full_name -ine $Repository -or $Run.head_repository.full_name -ine $Repository -or
        $Workflow.path -cne '.github/workflows/ci.yml' -or $Run.workflow_id -ne $Workflow.id) { throw 'Run is not an approved successful CI run for the selected repository, branch, SHA and attempt.' }
    $verification = @($Jobs | Where-Object { $_.name -ceq 'verify' })
    if ($verification.Count -ne 1 -or $verification[0].status -ne 'completed' -or $verification[0].conclusion -ne 'success') { throw 'Verification job did not succeed.' }
    $required = @('Audit direct and transitive NuGet dependencies (fail on high/critical)','Build','Build benchmark tool','Test with disposable SQL Server containers',
        'Verify migration snapshot and generate reviewable SQL','Build runtime image (no push or deployment)','Publish and validate systemd/Kestrel deployment package',
        'Verify release content rejection cases','Verify SSH deployment orchestration','Verify Linux deployment and rollback','Upload verified Linux release package')
    foreach ($name in $required) {
        $step = @($verification[0].steps | Where-Object { $_.name -ceq $name })
        if ($step.Count -ne 1 -or $step[0].conclusion -ne 'success') { throw 'A required verification step was skipped or failed.' }
    }
    $name = "fleetops-api-linux-x64-$Commit-$Attempt"
    $selected = @($Artifacts | Where-Object { $_.name -ceq $name })
    if ($selected.Count -ne 1) { throw 'Expected exactly one matching release artifact.' }
    $artifact = $selected[0]
    if ($artifact.expired -ne $false -or $artifact.digest -cnotmatch '^sha256:[0-9a-f]{64}$' -or
        $artifact.size_in_bytes -le 0 -or $artifact.size_in_bytes -gt 512MB -or
        [string]$artifact.workflow_run.id -ne $RunId -or $artifact.workflow_run.head_sha -cne $Commit) { throw 'Artifact is expired, oversized, lacks a digest, or belongs to another run.' }
    return $artifact
}

function Save-GitHubArtifact([string]$Endpoint, [string]$Destination) {
    # Binary pipe avoids text conversion and never exposes an auth token or redirect URL.
    $start = [Diagnostics.ProcessStartInfo]::new((Get-Command gh -CommandType Application -ErrorAction Stop).Source)
    foreach ($argument in @('api','--hostname','github.com','-H','X-GitHub-Api-Version: 2022-11-28',$Endpoint)) { $start.ArgumentList.Add($argument) }
    $start.UseShellExecute = $false; $start.RedirectStandardOutput = $true; $start.RedirectStandardError = $true
    $process = [Diagnostics.Process]::Start($start)
    $errors = $process.StandardError.ReadToEndAsync()
    $stream = [IO.File]::Open($Destination, [IO.FileMode]::CreateNew)
    try {
        $copy = $process.StandardOutput.BaseStream.CopyToAsync($stream)
        if (-not $copy.Wait([TimeSpan]::FromMinutes(5))) { throw 'Artifact download timed out.' }
        $copy.GetAwaiter().GetResult()
        if (-not $process.WaitForExit(30000) -or $process.ExitCode -ne 0 -or $stream.Length -gt 512MB) { throw 'Artifact download failed.' }
    } finally {
        if (-not $process.HasExited) { $process.Kill($true) }
        $stream.Dispose(); $process.Dispose()
    }
}

function Expand-VerifiedArtifact([string]$ZipPath, $Artifact, [string]$Directory, [string]$Commit, [string]$RunId, [string]$Attempt) {
    if ((Get-FileHash -LiteralPath $ZipPath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $Artifact.digest.Substring(7)) { throw 'GitHub artifact ZIP digest mismatch.' }
    $archiveName = "fleetops-api-linux-x64-$Commit.tar.gz"
    $allowed = @($archiveName, "$archiveName.sha256", 'release-manifest.json')
    $zip = [IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        if ($zip.Entries.Count -ne 3) { throw 'Unexpected artifact ZIP entries.' }
        $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($entry in $zip.Entries) {
            $kind = ($entry.ExternalAttributes -shr 16) -band 0xF000
            if ($entry.FullName -cnotin $allowed -or -not $seen.Add($entry.FullName) -or $kind -notin @(0,0x8000) -or $entry.Length -le 0 -or $entry.Length -gt 256MB) { throw 'Unsafe ZIP content.' }
            $source = $entry.Open()
            $target = [IO.File]::Open((Join-Path $Directory $entry.FullName), [IO.FileMode]::CreateNew)
            try {
                $buffer = [byte[]]::new(65536); $total = 0L
                while (($read = $source.Read($buffer,0,$buffer.Length)) -gt 0) {
                    $total += $read
                    if ($total -gt 256MB -or $total -gt $entry.Length) { throw 'Expanded ZIP file exceeds limit.' }
                    $target.Write($buffer,0,$read)
                }
                if ($total -ne $entry.Length) { throw 'Truncated ZIP entry.' }
            } finally { $source.Dispose(); $target.Dispose() }
        }
    } finally { $zip.Dispose() }
    $manifest = Get-Content -Raw -LiteralPath (Join-Path $Directory 'release-manifest.json') | ConvertFrom-Json
    $checksum = (Get-FileHash -LiteralPath (Join-Path $Directory $archiveName) -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($manifest.schemaVersion -ne 1 -or $manifest.commitSha -cne $Commit -or [string]$manifest.runId -cne $RunId -or [string]$manifest.runAttempt -cne $Attempt -or
        $manifest.archive -cne $archiveName -or $manifest.sha256 -cne $checksum -or $manifest.runtimeIdentifier -cne 'linux-x64' -or
        $manifest.frameworkDependent -isnot [bool] -or -not $manifest.frameworkDependent -or $manifest.sourceDirty -isnot [bool] -or $manifest.sourceDirty) { throw 'Release manifest identity/content mismatch.' }
    $checksumText = [IO.File]::ReadAllText((Join-Path $Directory "$archiveName.sha256")).TrimEnd("`r","`n")
    if ($checksumText -cne "$checksum  $archiveName") { throw 'Archive checksum mismatch.' }
    return $manifest
}

function Invoke-DeploymentNative([string]$Command, [string[]]$Arguments) {
    & $Command @Arguments
    if ($LASTEXITCODE) { throw "$Command failed; deployment success was not confirmed." }
}

function Send-VerifiedRelease($Manifest, [string]$Cache, [string]$Nonce, [string]$Commit, [string]$RunId, [string]$Attempt,
    [string]$SshHost, [string]$SshUser, [int]$Port, [string]$IdentityFile, [string]$KnownHostsFile, [string]$HealthHost) {
    if ($Nonce -cnotmatch '^[0-9a-f]{32}$' -or $Commit -cnotmatch '^[0-9a-f]{40}$' -or $Manifest.sha256 -cnotmatch '^[0-9a-f]{64}$' -or
        $RunId -notmatch '^[1-9][0-9]{0,19}$' -or $Attempt -notmatch '^[1-9][0-9]{0,8}$' -or
        $SshHost -notmatch '^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$' -or $HealthHost -notmatch '^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$' -or
        $SshUser -notmatch '^[a-z_][a-z0-9_-]{0,31}$' -or $Port -lt 1 -or $Port -gt 65535 -or
        $Manifest.archive -cne "fleetops-api-linux-x64-$Commit.tar.gz" -or $IdentityFile -match '["\r\n]' -or $KnownHostsFile -match '["\r\n]') { throw 'Unsafe deployment transport arguments.' }
    $known = [IO.Path]::GetFullPath($KnownHostsFile).Replace('\','/')
    $options = @('-F','none','-i',[IO.Path]::GetFullPath($IdentityFile),'-o','BatchMode=yes','-o','IdentitiesOnly=yes',
        '-o','StrictHostKeyChecking=yes','-o',("UserKnownHostsFile=`"$known`""),'-o','ForwardAgent=no','-o','ClearAllForwardings=yes',
        '-o','ConnectTimeout=15','-o','ServerAliveInterval=15','-o','ServerAliveCountMax=3')
    $destination = "$SshUser@$SshHost"
    Invoke-DeploymentNative ssh ($options + @('-p',"$Port",$destination,"sudo -n /usr/local/sbin/fleetops-deploy --check --health-host $HealthHost"))
    $remote = "/var/tmp/fleetops-upload/$Nonce"
    Invoke-DeploymentNative ssh ($options + @('-p',"$Port",$destination,"umask 077 && mkdir -- $remote"))
    $files = @((Join-Path $Cache $Manifest.archive),(Join-Path $Cache ($Manifest.archive + '.sha256')),(Join-Path $Cache 'release-manifest.json'))
    Invoke-DeploymentNative scp ($options + @('-P',"$Port",'--') + $files + @("${destination}:$remote/"))
    Invoke-DeploymentNative ssh ($options + @('-p',"$Port",$destination,
        "chmod 600 -- $remote/$($Manifest.archive) $remote/$($Manifest.archive).sha256 $remote/release-manifest.json && sudo -n /usr/local/sbin/fleetops-deploy --upload-id $Nonce --commit $Commit --run-id $RunId --run-attempt $Attempt --sha256 $($Manifest.sha256) --health-host $HealthHost"))
}
