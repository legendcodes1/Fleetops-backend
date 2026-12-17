param([Parameter(Mandatory = $true)][string]$Path)
$ErrorActionPreference = 'Stop'
$root = (Get-Item -LiteralPath $Path).FullName.TrimEnd([IO.Path]::DirectorySeparatorChar)
if ((Get-Item -LiteralPath $root).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Release root cannot be a link.' }
$items = @(Get-ChildItem -LiteralPath $root -Recurse -Force)
foreach ($item in $items) {
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Links are not allowed in the release.' }
}
$files = @($items | Where-Object { -not $_.PSIsContainer })
foreach ($file in $files) {
    $relative = $file.FullName.Substring($root.Length + 1).Replace('\','/')
    $allowed = $relative -match '^(?:[A-Za-z0-9_.-]+\.dll|[A-Za-z0-9_.-]+\.so(?:\.[0-9]+)*|FleetOps\.Api\.(?:deps|runtimeconfig|staticwebassets\.endpoints)\.json|appsettings\.json)$' -or
        $relative -match '^(?:runtimes/linux[^/]*/(?:native|lib/net[0-9.]+)/|[a-z]{2}(?:-[A-Za-z]+)?/)[A-Za-z0-9_.-]+\.(?:dll|so(?:\.[0-9]+)*)$'
    if (-not $allowed) { throw "Unexpected release content: $relative" }
}
foreach ($required in @('FleetOps.Api.dll','FleetOps.Api.deps.json','FleetOps.Api.runtimeconfig.json','appsettings.json')) {
    if (-not (Test-Path -LiteralPath (Join-Path $root $required) -PathType Leaf)) { throw "Missing release file: $required" }
}
$settingsText = Get-Content -Raw -LiteralPath (Join-Path $root 'appsettings.json')
$settings = $settingsText | ConvertFrom-Json
if (@($settings.PSObject.Properties.Name | Where-Object { $_ -notin @('Logging','AllowedHosts') }).Count -ne 0) {
    throw 'Only Logging and AllowedHosts are permitted in bundled appsettings.json.'
}
if ($settingsText -match '(?i)connectionstring|password|secret|certificate|private.key|data.protection|[a-z0-9.-]+\.rds\.amazonaws\.com') {
    throw 'Sensitive configuration detected in release settings.'
}
$runtime = Get-Content -Raw -LiteralPath (Join-Path $root 'FleetOps.Api.runtimeconfig.json') | ConvertFrom-Json
if ($runtime.runtimeOptions.tfm -ne 'net10.0' -or $runtime.runtimeOptions.includedFrameworks -or
    'Microsoft.AspNetCore.App' -notin @($runtime.runtimeOptions.frameworks.name) -or
    'Microsoft.NETCore.App' -notin @($runtime.runtimeOptions.frameworks.name)) { throw 'A framework-dependent ASP.NET Core 10 package is required.' }
$deps = Get-Content -Raw -LiteralPath (Join-Path $root 'FleetOps.Api.deps.json') | ConvertFrom-Json
if ($deps.runtimeTarget.name -ne '.NETCoreApp,Version=v10.0/linux-x64') { throw 'A linux-x64 dependency target is required.' }
$staticManifestPath = Join-Path $root 'FleetOps.Api.staticwebassets.endpoints.json'
if (Test-Path -LiteralPath $staticManifestPath) {
    $staticManifest = Get-Content -Raw -LiteralPath $staticManifestPath | ConvertFrom-Json
    if ($staticManifest.ManifestType -ne 'Publish' -or @($staticManifest.Endpoints).Count -ne 0) {
        throw 'Static assets require a separate packaging review.'
    }
}
[pscustomobject]@{ FileCount = $files.Count }
