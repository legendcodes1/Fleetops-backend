param([switch]$SkipBuild)
$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
if (-not $SkipBuild) {
    docker build -f (Join-Path $repositoryRoot 'Dockerfile.benchmarks') -t fleetops-benchmarks:phase7 $repositoryRoot
    if ($LASTEXITCODE -ne 0) { throw 'Benchmark image build failed.' }
}
$artifactDirectory = Join-Path $repositoryRoot 'artifacts/benchmarks'
New-Item -ItemType Directory -Force -Path $artifactDirectory | Out-Null
$result = docker run --rm --mount type=bind,source=/var/run/docker.sock,target=/var/run/docker.sock -e TESTCONTAINERS_HOST_OVERRIDE=host.docker.internal fleetops-benchmarks:phase7
if ($LASTEXITCODE -ne 0) { throw 'Isolated benchmark failed.' }
$report = ($result -join [Environment]::NewLine) | ConvertFrom-Json
$json = $report | ConvertTo-Json -Depth 10
$json | Set-Content -LiteralPath (Join-Path $artifactDirectory 'queries.json') -Encoding utf8
$json
