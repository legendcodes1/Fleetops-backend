$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repositoryRoot
try {
    $paths = @(& git ls-files --cached --others --exclude-standard) | Sort-Object -Unique
    if ($LASTEXITCODE -ne 0) { throw 'Cannot enumerate repository files.' }
    $failures = 0
    $rules = @{
        'private-key' = '-----BEGIN (?:RSA |EC |OPENSSH |ENCRYPTED )?PRIVATE KEY-----'
        'aws-access-key' = '(?:AKIA|ASIA)[A-Z0-9]{16}'
        'github-token' = '(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{50,})'
        'credential-url' = 'https?://[^/\s:@]+:[^/\s@]+@'
        'sql-password-literal' = '(?i);\s*(?:Password|Pwd)\s*=\s*(?!\$|<|\{|replace|your|example|\.\.\.)[A-Za-z0-9!@#%^&*+_-]{8,}(?=;|["\s])'
    }
    foreach ($path in $paths) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
        if ($path -match '(?i)(?:^|/)(?:\.terraform|\.terraform\.d|terraform\.tfstate\.d)(?:/|$)|\.tfstate(?:\..*)?$|\.tfvars(?:\.json)?$|\.tfplan(?:\..*)?$|\.plan(?:\.json)?$|(?:^|/)(?:tfplan(?:\..*)?|plan\.out|plan\.json|credentials\.tfrc\.json|terraform\.rc|\.terraformrc|backend(?:\.[^/]+)?\.hcl)$|^infrastructure/terraform/(?:private|plans|state)/') {
            Write-Output "Disallowed Terraform state/inventory/plan file: $path"
            $failures++
            continue
        }
        if ($path -match '(?i)(?:^|/)(?:\.aws|\.codex|\.agents|DataProtection-Keys)(?:/|$)|(?:^|/)\.env(?:\..*)?$|\.(?:pfx|p12|pem|key|cer|crt)$|(?:^|/)key-[^/]+\.xml$|(?:^|/)appsettings\.Production\.json$') {
            if ($path -ne '.env.example') { Write-Output "Disallowed repository file: $path"; $failures++; continue }
        }
        $lines = [IO.File]::ReadAllLines((Join-Path $repositoryRoot $path))
        for ($index = 0; $index -lt $lines.Length; $index++) {
            foreach ($rule in $rules.GetEnumerator()) {
                if ($lines[$index] -cmatch $rule.Value) {
                    # Locations/rules only: never echo a matched credential or source line.
                    Write-Output "Sensitive content candidate [$($rule.Key)]: ${path}:$($index + 1)"
                    $failures++
                }
            }
        }
    }
    if ($failures -gt 0) { throw "Repository safety scan found $failures issue(s). Review locally without sharing values." }
    Write-Output "Repository safety scan passed: $($paths.Count) tracked/untracked non-ignored paths. This is a pattern scan, not a full-history or entropy-based secret audit."
}
finally { Pop-Location }
