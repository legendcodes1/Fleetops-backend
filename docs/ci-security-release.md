# CI security review and Linux release artifacts

Current deployment tooling: see the [December 18 SSH deployment handoff](ssh-deployment.md).
Archives now include the commit SHA in their filename and a separate release
manifest. The deployment root is `/opt/fleetops-hardened`; the dated review below
retains its original verification evidence and earlier packaging examples.

Review date: **2026-12-16, America/Chicago**. Scope: all pending tracked/untracked
changes and `.github/workflows/ci.yml`. Nothing was staged, committed, pushed, or
deployed. No AWS resources or production databases were accessed. The supplied
production topology remains Ubuntu 24.04 EC2, **systemd and Kestrel**, with private
RDS SQL Server. Docker is used for verification, not introduced as production hosting.

## Pending changes and findings

| Area | Review and disposition |
| --- | --- |
| `Program.cs`, recovery command/helper | The original public reset helper trusted callers to check the target. Fixed: it now independently checks the actual DbContext connection, Development environment, expected SQL machine and Developer Edition before the reset transaction. Both CLI and helper reject non-Debug builds before SQL access. No recovery HTTP endpoint was added. |
| Recovery PowerShell launcher | Preserved local Docker context, Compose ownership, single loopback binding and interactive confirmation. It now retrieves selected metadata instead of the full container JSON/environment containing the SQL password. It intentionally builds Debug. |
| Recovery tests | Transactional reset tests use the internal core on isolated databases through a friend test assembly. New public-boundary tests reject Production, Staging, remote targets and missing machine verification before connecting. Release refusal is tested separately. Password policy, stamp revocation, account/role preservation and rollback tests pass. |
| Data Protection configuration/tests/docs | Reviewed: `FleetOps` application name and opaque Identity bearer tokens remain unchanged. The implementation uses `X509CertificateLoader` / `EphemeralKeySet`, probes the RSA private key, retains certificate ownership until service disposal, supports active/old decryption certificates, and sanitizes failures. All 15 certificate cases pass. No certificate password is hardcoded or logged. |
| Infrastructure dependency update | Preserved Identity EF 10.0.16. Added Hosting Abstractions 10.0.16 for the environment check at the recovery boundary. All project dependency graphs pass the current advisory audit. EF CLI was patched to 10.0.16 to align with the effective EF runtime and remove the observed older-tool warning; no major upgrade. |
| README and recovery documentation | Preserved the local recovery handoff; added Release restrictions and this CI/release reference. Pending recovery text was normalized from legacy encoding to UTF-8 where needed. |
| `FLEETOPS_ENGINEERING_AUDIT.md` | Historical December 1 audit, not current deployment/test evidence. Reviewed for sensitive content; proposed staging remains separate. |
| `docs/FLEETOPS_API_INTEGRATION.md` | Independent frontend handoff, illustrative examples and qualified production assumptions. Reviewed for credential/configuration exposure; no frontend functionality changed. Stage separately if desired. |
| Existing workflow | Floating action tags and blanket `artifacts/` upload were unnecessary risks. Replaced with verified immutable action commits and explicit evidence/release paths. Existing tests, coverage, model check, review SQL and runtime-image build are retained. |
| SQL test fixture | First full attempt: 195 passed and 1 TCP timeout during fixture initialization, before an application assertion. Added a read-only published-port readiness check, bounded to ten attempts with two-second connect timeouts and 250 ms delays. Authentication failures, migrations and assertions are not retried. Subsequent full runs pass. |
| Ignore/publish rules | Certificates, key XML, production/local settings and private directories are excluded. A separate package guard rejects unexpected content and links rather than relying only on ignore rules. |

All tracked/non-ignored untracked paths, including pending documents, passed the
repository pattern scan: no private-key headers, AWS access-key IDs, GitHub tokens,
credential URLs, matching SQL password literals, or forbidden secret/configuration
files were found. `.env.example` contains placeholders. Ignored local environment
and private configuration were not read or bundled. This is not a full-history,
entropy-based secret audit or a guarantee against deliberately disguised secrets.

Release refusal and target checks protect the supported recovery operation from
accidental production use. They cannot protect against a privileged operator who
replaces binaries/source or already controls SQL. Production credentials and
network access must remain restricted independently.

## Workflow and permissions

The job uses `ubuntu-24.04`, a 40-minute timeout and the existing concurrency
cancellation. Permissions remain **`contents: read`**; checkout credentials are
not persisted. There is no AWS/OIDC/deployment permission, production environment
or production secret reference. Design-time EF uses a credential-free dummy
configuration; integration tests use separate disposable Testcontainers SQL servers.

Official release tags and pinned manifests were verified:

| Action | Release | Commit |
| --- | --- | --- |
| checkout | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| setup-dotnet | v6.1.0 | `0f4a354dd5547a28c70b7853dbd95d5b67886e73` |
| upload-artifact | v7.0.2 | `cf430e030ddbb5b0abf93d22962f4752f3646cd9` |

These actions use Node 24 on the hosted runner. Weekly GitHub Actions Dependabot
checks maintain the pins; upgrades require review. GitHub installs the supported
`10.0.x` SDK line. Local Docker checks use digest-pinned SDK 10.0.405 / ASP.NET Core
10.0.16 images. The existing runtime-image build is a compatibility check only;
it is not pushed or used as the new systemd deployment artifact.

Job sequence:

1. Checkout/setup and repository safety scan.
2. Security-gated restores and direct/transitive NuGet reports for eight solution
   projects and both standalone tool projects.
3. EF tool restore, Release builds and full SQL-backed tests. CI creates a private
   `0700` VSTest session directory in the runner temp directory. Security checks
   are not disabled; TRX/coverage are retained under `artifacts/test-results`.
4. Pending-model check and idempotent migration SQL generation, without applying
   migrations or connecting to a database.
5. Runtime-image compatibility build, Linux package publish/validation/checksum,
   and adversarial package-content tests.
6. Evidence upload even on failure; dedicated release upload only on success.

## NuGet gate

`NuGet.Config` explicitly supplies the public package/advisory source without
credentials. When `FleetOpsSecurityGate=true`, `Directory.Build.props` enables
`NuGetAudit=true`, `NuGetAuditMode=all`, `NuGetAuditLevel=low` and treats high/critical
advisories (`NU1903`, `NU1904`) and unavailable advisory data (`NU1900`, `NU1905`)
as errors. Low/moderate advisories remain visible. There are no suppressions.

`Audit-Dependencies.ps1` restores with this policy, writes JSON reports, validates
report coverage and checks reported severities independently. A vulnerability-list
command's exit zero alone is not treated as proof of safety. The two tool projects
outside the solution are included explicitly; update the inventory when projects
are added. Current project graphs report **no known advisories at any severity**.

Ignored negative fixtures proved a vulnerable `System.Text.Json` 8.0.0 dependency
fails with `NU1903`, and unavailable advisory data fails with `NU1900`/`NU1905`.
Neither fixture is part of the solution/package. This audits NuGet project graphs,
not OS images, SDK/CLI bundled binaries or the deployed host.

```powershell
./scripts/Test-RepositorySafety.ps1
./scripts/Audit-Dependencies.ps1
./scripts/Test-InDocker.ps1 -Image fleetops-verify:devops-review -Coverage
```

## Artifacts and systemd-compatible package

| GitHub artifact | Contents | Condition / retention |
| --- | --- | --- |
| `backend-verification-<run_attempt>` | TRX, Cobertura XML, `migrations/FleetOps.sql`, three NuGet JSON reports | Always when files exist / 14 days |
| `fleetops-api-linux-x64-<commit_sha>-<run_attempt>` | `fleetops-api-linux-x64.tar.gz` and `.sha256` only | Success only; missing files fail upload / 14 days |

Attempt suffixes prevent immutable-artifact collisions on reruns and retain each
attempt's evidence. There is no blanket upload of `artifacts/`, private configuration,
generated certificates, test fixtures or raw publish trees. Hidden-file exclusion
is additional defense, not the primary control.

`Publish-DeploymentPackage.ps1` creates a fresh staging directory and requires an
empty output directory. It publishes Release / `linux-x64` / `--self-contained false`
with `UseAppHost=false` and no PDBs. Before archiving, `Test-DeploymentContent.ps1`:

- Allows DLLs, Linux libraries/culture resources, runtime/deps metadata, the
  reviewed empty static-assets manifest, and safe `appsettings.json` only.
- Rejects environment files, certificates, key rings, production/local overlays,
  arbitrary JSON/XML/SQL, source/debug files and links/junctions.
- Requires framework-dependent ASP.NET Core 10 and `linux-x64` metadata.
- Allows only `Logging`/`AllowedHosts` in bundled settings and detects sensitive
  configuration. No connection string or certificate/password setting is bundled.

The verified Linux archive has **50 files**. Its SHA256, independently verified
after copying it out, is:

```text
998e64c16e3b8b0fa6cb1a272f4f5f4954541c257342326b10ca63222862b5d3
```

This identifies the reviewed archive, not a promise of identical future build
bytes or a signing/attestation scheme. Trust the originating successful run and
commit as well. After downloading, verify with
`sha256sum -c fleetops-api-linux-x64.tar.gz.sha256`.

```powershell
# Choose a fresh output directory on each invocation.
./scripts/Publish-DeploymentPackage.ps1 -OutputDirectory artifacts/release-review
./tests/scripts/ReleaseSafety.Tests.ps1
```

The package supports the systemd command `dotnet /opt/fleetops/FleetOps.Api.dll`
using the existing installed ASP.NET Core runtime (supplied baseline: 10.0.16).
Keep configuration in `/etc/fleetops` and keys in `/var/lib/fleetops/keys`, outside
the archive. Supply `ConnectionStrings__FleetOps`, host/proxy settings and Data
Protection certificate settings through protected external service configuration.
See [certificate configuration/rotation](data-protection-certificates.md).

Certificate configuration remains optional in source: the live service's values
were not inspected. Enabling it does not retroactively encrypt old key XML; old
decryption certificates must be retained. The workflow transfers nothing to EC2,
edits no service/Nginx configuration, starts no production process, initializes no
administrator and applies no migrations.

## Exact verification and remaining limits

| Check | Observed result |
| --- | --- |
| Initial full harness | 195 passed, 1 failed, 0 skipped; SQL port initialization timeout |
| Full Linux harness after readiness fix, .NET 10.0.16 | **196 passed, 0 failed/skipped**: API 82, Application 15, Domain 67, Infrastructure 32; four TRX and four distinct coverage reports (session copies are also retained) |
| Ubuntu 24.04 full Release suite, .NET 10.0.16 | **196 passed, 0 failed/skipped**, same project counts; TRX retained |
| Windows Debug certificate/public-boundary suite | 19 passed |
| Windows Release certificate/recovery checks | 28 passed: API 19, Infrastructure 9 |
| Packaging safety | 12 passed on Windows and Ubuntu |
| Ubuntu audit/build/publish | All dependency graphs, Release builds and package checks passed; builds had 0 warnings/errors |
| Retained runtime-image compatibility build | Local `fleetops-api:ci-review` build passed; no push/deployment |
| EF 10.0.16 | No pending model changes; review-only idempotent SQL generated offline |
| Isolated package smoke | Kestrel `/health/live` HTTP 200; Release recovery exit 1 even with Development argument and no external network |
| Artifact-directory check | Focused Ubuntu Release run: 15 passed and coverage saved with the private session directory. Earlier local missing/insecure-directory warnings motivated the explicit CI `0700` setup. |
| Workflow validation | Checksum-verified actionlint 1.7.12, official pinned inputs, PowerShell syntax and repository safety checks passed |

Evidence remains under ignored `artifacts/`:

- Initial failure: `test-results/80926f59f7d1450486e86be08b72396e/`.
- Successful harness: `test-results/cbba7a52019e4ed5b7ad9697890acec9/`.
- Ubuntu Release: `ci-release-regression-20261216/`.
- Linux archive/audits: `ci-linux-output/`.
- Updated EF script: `ef-review-20261216/FleetOps.sql`.
- Private-session coverage: `ci-private-collector-check/`.

No implementation blocker remains in these checks. Actual GitHub-hosted execution,
artifact upload and branch protections remain unverified because nothing was
pushed. Live EC2/RDS configuration, key recovery/backups, OS security and runtime
patch posture were deliberately not inspected. These local results do not certify
the deployed service. Review a successful hosted run and required status checks
through the normal authorized repository process before release.

## Proposed staging commands, not executed

Review named paths and rerun the scan before staging. Avoid `git add .`; do not
stage ignored configuration, archives, fixtures or test results. This includes
the previously pending certificate/recovery work:

```powershell
./scripts/Test-RepositorySafety.ps1
git add -- .github/workflows/ci.yml .github/dependabot.yml .gitignore .dockerignore Directory.Build.props NuGet.Config dotnet-tools.json Dockerfile Dockerfile.verify Dockerfile.benchmarks
git add -- scripts/Audit-Dependencies.ps1 scripts/Publish-DeploymentPackage.ps1 scripts/Test-DeploymentContent.ps1 scripts/Test-RepositorySafety.ps1 tests/scripts/ReleaseSafety.Tests.ps1
git add -- src/FleetOps.Api/Program.cs src/FleetOps.Api/FleetOps.Api.csproj src/FleetOps.Api/Security/SecurityConfiguration.cs src/FleetOps.Api/LocalAdministratorRecoveryCommand.cs
git add -- src/FleetOps.Infrastructure/FleetOps.Infrastructure.csproj src/FleetOps.Infrastructure/Identity/LocalAdministratorRecovery.cs src/FleetOps.Infrastructure/Properties/AssemblyInfo.cs scripts/Recover-LocalAdministrator.ps1
git add -- tests/FleetOps.Api.Tests/DataProtectionCertificateTests.cs tests/FleetOps.Api.Tests/LocalRecoveryBoundaryTests.cs tests/FleetOps.Api.Tests/SecurityApiTests.LocalRecovery.cs tests/FleetOps.Infrastructure.Tests/LocalRecoverySafetyTests.cs tests/Shared/SqlTestDatabase.cs
git add -- README.md docs/ci-security-release.md docs/data-protection-certificates.md docs/local-administrator-recovery.md
git diff --cached --check
git diff --cached --stat
```

Optional independent documentation staging after reviewing its dates/scope:

```powershell
git add -- FLEETOPS_ENGINEERING_AUDIT.md docs/FLEETOPS_API_INTEGRATION.md
```

References: [GitHub workflow security](https://docs.github.com/en/actions/reference/security/secure-use),
[NuGet auditing](https://learn.microsoft.com/en-us/nuget/concepts/auditing-packages),
and [.NET publishing](https://learn.microsoft.com/en-us/dotnet/core/deploying/).
