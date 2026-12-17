param([switch]$VerifyOnly)
$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
$previousConnection = $env:ConnectionStrings__FleetOps
$previousSa = $env:MSSQL_SA_PASSWORD
$previousMachine = $env:Recovery__ExpectedSqlMachine
try {
    # Inspect only the named local Compose container, never a remote Docker context.
    $endpoint = docker context inspect --format '{{.Endpoints.docker.Host}}'
    if ($LASTEXITCODE -ne 0 -or $env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or
        ($endpoint -notlike 'npipe:////./pipe/*' -and $endpoint -notlike 'unix:///*')) {
        throw 'A local Docker Desktop/Unix socket context is required.'
    }
    # Never retrieve .Config.Env: it contains the SQL administrator password.
    function Read-LocalContainerMetadata([string]$Format) {
        $metadata = docker inspect fleetops-sqlserver-1 --format $Format
        if ($LASTEXITCODE -ne 0) { throw 'The existing local fleetops-sqlserver-1 container is required.' }
        return $metadata | ConvertFrom-Json
    }
    $container = [pscustomobject]@{
        Running = (Read-LocalContainerMetadata '{{json .State.Running}}')
        Ports = (Read-LocalContainerMetadata '{{json .NetworkSettings.Ports}}')
        Hostname = (Read-LocalContainerMetadata '{{json .Config.Hostname}}')
        Labels = (Read-LocalContainerMetadata '{{json .Config.Labels}}')
    }
    $bindings = @($container.Ports.'1433/tcp')
    if (-not $container.Running -or $bindings.Count -ne 1 -or
        $bindings[0].HostIp -ne '127.0.0.1' -or $bindings[0].HostPort -ne '14333' -or
        $container.Labels.'com.docker.compose.service' -ne 'sqlserver' -or
        $container.Labels.'com.docker.compose.project.working_dir' -ne $repositoryRoot) {
        throw 'The SQL container does not match this repository and loopback port binding.'
    }
    . (Join-Path $PSScriptRoot 'Use-LocalDatabase.ps1')
    $env:Recovery__ExpectedSqlMachine = $container.Hostname
    $artifacts = Join-Path $repositoryRoot 'artifacts/local-admin-recovery'
    dotnet build (Join-Path $repositoryRoot 'src/FleetOps.Api/FleetOps.Api.csproj') --artifacts-path $artifacts --nologo -v quiet
    if ($LASTEXITCODE -ne 0) { throw 'Build failed. No recovery was attempted.' }
    $options = @('--environment', 'Development', '--recover-local-admin')
    if ($VerifyOnly) { $options += '--verify-only' }
    dotnet (Join-Path $artifacts 'bin/FleetOps.Api/debug/FleetOps.Api.dll') @options
    if ($LASTEXITCODE -ne 0) { throw 'Local recovery did not succeed.' }
}
finally {
    $env:ConnectionStrings__FleetOps = $previousConnection
    $env:MSSQL_SA_PASSWORD = $previousSa
    $env:Recovery__ExpectedSqlMachine = $previousMachine
}


