param([string]$OutputDirectory = 'artifacts/security')
$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repositoryRoot
try {
    New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
    $targets = @(
        @{ Path = 'FleetOps.slnx'; Name = 'solution'; Projects = 8 },
        @{ Path = 'tools/FleetOps.Benchmarks/FleetOps.Benchmarks.csproj'; Name = 'benchmarks'; Projects = 1 },
        @{ Path = 'tools/FleetOps.SqlDiagnostics/FleetOps.SqlDiagnostics.csproj'; Name = 'sql-diagnostics'; Projects = 1 }
    )
    foreach ($target in $targets) {
        # NU1903/4 and unavailable advisory data are errors via Directory.Build.props.
        dotnet restore $target.Path --force-evaluate -p:FleetOpsSecurityGate=true
        if ($LASTEXITCODE -ne 0) { throw "Security-gated restore failed: $($target.Name)." }
        $reportText = (& dotnet list $target.Path package --no-restore --vulnerable --include-transitive --format json --output-version 1) -join "`n"
        if ($LASTEXITCODE -ne 0) { throw "Dependency audit failed: $($target.Name)." }
        $report = $reportText | ConvertFrom-Json
        if ($report.version -ne 1 -or @($report.projects).Count -ne $target.Projects) {
            throw "Incomplete dependency report: $($target.Name)."
        }
        [IO.File]::WriteAllText((Join-Path (Resolve-Path $OutputDirectory) "$($target.Name).json"), $reportText, (New-Object Text.UTF8Encoding($false)))
        foreach ($entry in @($report.logs)) {
            if ($entry.level -eq 'error' -or $entry.code -in @('NU1900','NU1905')) {
                throw "Advisory data unavailable: $($target.Name)."
            }
        }
        foreach ($project in $report.projects) {
            foreach ($framework in $project.frameworks) {
                foreach ($package in @($framework.topLevelPackages) + @($framework.transitivePackages)) {
                    foreach ($vulnerability in $package.vulnerabilities) {
                        if ($vulnerability.severity -notin @('Low','Moderate','High','Critical')) { throw 'Unknown advisory severity.' }
                        Write-Output "$($package.id) $($package.resolvedVersion): $($vulnerability.severity) $($vulnerability.advisoryurl)"
                        if ($vulnerability.severity -in @('High','Critical')) { throw 'High/critical dependency vulnerability detected.' }
                    }
                }
            }
        }
        Write-Output "Dependency security gate passed: $($target.Name) (direct and transitive)."
    }
}
finally { Pop-Location }
