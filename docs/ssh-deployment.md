# FleetOps verified-artifact SSH deployment

Implemented locally on **2026-12-18**. No AWS resources, EC2 files, service units,
production database or deployment were accessed/changed. OIDC/SSM deployment is
postponed; the workflow itself has no deployment credentials or deployment job.

This handoff supersedes the older static archive names and `/opt/fleetops`
examples in the December 16 CI review. The supplied production layout is:

- Ubuntu 24.04 x86_64; installed ASP.NET Core 10 runtime.
- `fleetops.service`, dedicated `fleetops` account.
- Stable application/working directory: `/opt/fleetops-hardened`.
- Kestrel `127.0.0.1:5000`; existing Nginx `127.0.0.1:8080`.
- `/health/live` and `/health/ready` on both listeners.
- Existing rsyslog/CloudWatch, Nginx, production configuration and encrypted Data
  Protection state remain external and unchanged.

## CI and release identity

All existing restore/build, SQL integration tests, coverage, dependency security,
model validation, generated review SQL and runtime-image checks remain. Direct and
transitive NuGet audits still fail on high/critical advisories and unavailable
advisory data. New required steps test PowerShell orchestration and isolated Linux
deployment/rollback before release upload. Existing verification artifacts remain.

Successful verification uploads a ZIP artifact named:

```text
fleetops-api-linux-x64-<full-commit-sha>-<run-attempt>
```

Its three files are:

```text
fleetops-api-linux-x64-<full-commit-sha>.tar.gz
fleetops-api-linux-x64-<full-commit-sha>.tar.gz.sha256
release-manifest.json
```

The manifest binds schema version, Git SHA, run ID/attempt, archive name/hash,
`linux-x64`, framework-dependent mode, clean-source status and build UTC. No
configuration values, credentials, certificate passwords or key rings are included.
The archive still passes the existing publish-content allowlist. CI requires a
clean checkout matching `GITHUB_SHA`; local dirty builds are marked dirty and
cannot be deployed through the verifier. Local build output is not equivalent to
a verified GitHub artifact. Artifact retention remains 14 days.

## Workstation prerequisites and verification

Use **PowerShell 7.4+**, a current GitHub CLI supporting `gh api --paginate --slurp`,
and OpenSSH `ssh`/`scp`. Windows PowerShell 5.1 is not supported by the new deployer.
Authenticate `gh` to **github.com** with repository access and Actions read
permission. No GitHub token is copied to EC2 or supplied as a command argument.

An approved operator must independently choose the repository, branch (default
`main`), full lowercase 40-character commit SHA, run ID and run attempt. The client:

1. Fetches that specific attempt and verifies repository/head repository, branch,
   SHA, workflow ID/path, completed success and `push`/`workflow_dispatch` event.
   Fork and pull-request runs are refused.
2. Requires the `verify` job and every named build/audit/test/migration/package/
   deployment-test/upload step to have succeeded. Skipped/continued failures are
   refused. Renaming required CI steps requires updating the client policy.
3. Selects exactly one unexpired artifact for that SHA/attempt/run, requiring a
   GitHub `sha256:` digest and bounded size. It downloads the raw ZIP through the
   authenticated CLI and verifies the ZIP digest before extracting.
4. Accepts exactly the three expected regular ZIP files: no directories, links,
   traversal, duplicates or oversized entries. It validates manifest identity,
   clean-source status and the inner archive SHA256/checksum file.
5. Caches files under ignored `artifacts/deploy/<nonce>`. On Unix the cache is
   private mode `0700`; protect the workstation directory with user-only ACLs on
   Windows. These files contain code/metadata, not production secrets.

Only after verification does SSH begin. Supply a private key file and a dedicated
known_hosts file whose server fingerprint was verified out of band. Keys stay on
the workstation. The client uses `StrictHostKeyChecking=yes`, batch mode,
`IdentitiesOnly=yes`, no agent forwarding and no user SSH config (`-F none`). It
never accepts a new host key automatically or runs `ssh-keyscan` as a trust step.
If the key has a passphrase, load it into the local SSH agent first; batch mode
does not prompt and the agent is never forwarded to EC2.
Only directly reachable IPv4/DNS targets are supported; SSH network access must
already be authorized. No security group, IAM or routing changes are performed.

## First-use server preparation: required, not automated

**The current unit/files were not inspected remotely. Do not run these setup
examples blindly.** An administrator must review the real unit/drop-ins, existing
config/key locations and hardening, then prepare a known-good baseline in a
controlled maintenance window. The scripts refuse the old flat executable layout
rather than move live files, guess secret locations or rewrite a hardened unit.

Required layout:

```text
/opt/fleetops-hardened/                  # existing stable directory, root-owned
  appsettings*.json / existing state    # existing files remain untouched
  releases/
    baseline-known-good/               # application payload only, known working
    <sha>-<run-id>-<attempt>/            # immutable deployed application payload
  current -> releases/baseline-known-good
  previous -> releases/<prior-release>  # written after successful activation
/var/lib/fleetops-deploy/               # root:root 0700; lock, receipts/workspace
/var/tmp/fleetops-upload/               # root:root 1733; private upload subdirs
/usr/local/sbin/fleetops-deploy         # root-owned reviewed Bash helper
/usr/local/lib/fleetops-deploy/
  verify_release.py                    # root-owned standard-library validator
```

Prepare a baseline from the **actual known-working application payload**, ideally
its previously verified artifact. Do not label an arbitrary new build known-good.
The baseline must satisfy the same Linux/.NET 10 payload checks, with no secrets
or mutable state inside it. Keep the real production configuration/key paths in
their existing stable locations; never copy credentials into a baseline archive
or recursively change ownership of the application/config/key trees. If the old
layout cannot satisfy this contract, plan a separate reviewed bootstrap rather
than bypass the checks.

The approved unit must use exactly this executable command and working directory:

```ini
ExecStart=/usr/bin/dotnet /opt/fleetops-hardened/current/FleetOps.Api.dll
WorkingDirectory=/opt/fleetops-hardened
User=fleetops
```

Keeping the working directory stable preserves existing root-level
`appsettings.Production.json` and relative configuration/state paths. Preserve all
other unit directives, environment files, production mode, ports, sandboxing,
limits, filesystem exceptions and key access. Review symlink/release readability
against existing `ReadOnlyPaths`, `InaccessiblePaths` or `ExecPaths` restrictions.
The deployer does not edit units/drop-ins or call `daemon-reload`. An administrator
must approve/apply the one-time ExecStart adoption and prove baseline health first.

The current preflight requires empty `ExecCondition`, `ExecStartPre/Post` and
`ExecStop/Post` hooks to avoid implicit migration/activation scripts. **Do not
remove legitimate hardening hooks merely to pass it**: review/adapt the policy
through code review if the real unit requires them. Other ExecStart arguments or
paths also require explicit policy review; no automatic unit conversion occurs.

Server tools must include Bash, Python 3.12+, curl, flock, coreutils and systemctl.
The helper installs no runtime or packages. Existing `fleetops` must have read
access to release files and its existing write access to mutable state, without
write access to deployed binaries. Allow at least 1 GiB free for private validation
workspace plus expanded-release space/headroom; retain enough for rollback.

Example **future administrator installation**, from reviewed source, not performed
by this implementation:

```bash
sudo install -d -o root -g root -m 0755 /usr/local/lib/fleetops-deploy
sudo install -o root -g root -m 0755 scripts/deployment/deploy-release.sh /usr/local/sbin/fleetops-deploy
sudo install -o root -g root -m 0644 scripts/deployment/verify_release.py /usr/local/lib/fleetops-deploy/verify_release.py
sudo install -d -o root -g root -m 0700 /var/lib/fleetops-deploy
sudo install -d -o root -g root -m 1733 /var/tmp/fleetops-upload
# Prepare the reviewed baseline/current pointer and unit separately as above.
sudo -n /usr/local/sbin/fleetops-deploy --check --health-host api.example.com
```

Use the real approved Host header if AllowedHosts/Nginx virtual hosts require one;
default `localhost` is not assumed to be accepted. All four loopback health URLs
must return exactly 200, not redirects. Existing Nginx configuration is never
rewritten. `--check` may create deployment bookkeeping directories/lock but does
not stop the service, change its pointer or touch production configuration.

Authorize a trusted deployment account through a reviewed sudoers entry allowing
only `/usr/local/sbin/fleetops-deploy`, with `env_reset` and **no SETENV**. Do not
grant `sudo bash`, arbitrary systemctl, install/copy commands or execution from the
user-writable upload directory. For example, substitute the actual account in:

```sudoers
fleetops-deploy ALL=(root) NOPASSWD: /usr/local/sbin/fleetops-deploy
```

Validate sudoers through the normal administrator process. The root helper is
installed independently; the PowerShell client never uploads a script to execute
as root. A deployment account can deploy application code as `fleetops` and must
therefore be trusted with the application's data access. This is not a substitute
for protecting that account/workstation/SSH key.

## Operator invocation

Examples only; replace all sample identities/hosts and complete preparation first.
The final invocation actually deploys when an operator runs it; none was run here.

```powershell
$release = @{
    Repository = 'OWNER/REPOSITORY'
    RunId = '123456789'
    RunAttempt = '1'
    CommitSha = '0123456789abcdef0123456789abcdef01234567'
    Branch = 'main'
}
./scripts/Deploy-FleetOps.ps1 @release -DownloadOnly
./scripts/Deploy-FleetOps.ps1 @release -DownloadOnly -WhatIf

./scripts/Deploy-FleetOps.ps1 @release -SshHost 'ec2.example.com' -SshUser 'fleetops-deploy' `
    -IdentityFile 'C:\Keys\fleetops-deploy' -KnownHostsFile 'C:\Keys\fleetops_known_hosts' `
    -HealthHost 'api.example.com'
```

`-WhatIf` performs no GitHub, SSH or SCP call. `-DownloadOnly` verifies/downloads
without contacting EC2. The deploy path runs server preflight, creates a private
nonce upload directory, copies exactly the archive/checksum/manifest, sets upload
files to `0600`, then invokes the installed helper with validated identity/hash.
SCP failure aborts before activation. Nonzero remote exit is always deployment
failure, even if automatic rollback restored the old application successfully.

## Linux activation, rollback and preservation

The root helper targets only `fleetops` and the fixed application paths. It:

1. Acquires a nonblocking host-wide `flock`; concurrent deployment exits 75.
2. Validates root-owned directory/helper/baseline permissions, unit layout,
   service account, x86_64 and healthy baseline/proxy. An unprepared/unhealthy
   baseline is refused before activation.
3. Copies the three inputs into a root-private workspace using pinned directory
   file descriptors and `O_NOFOLLOW`, checking owner/modes/type/link count/limits.
   It rechecks SHA256, checksum file and manifest identity. EC2 needs no GitHub
   credential: it trusts the authorized operator's verified expected digest.
4. Bounds decompression and tar parsing; rejects traversal, duplicates, links,
   devices/FIFOs, sparse/extended tar formats, oversized entries and unexpected
   payload/configuration. GNU/USTAR regular/directory output is supported; this is
   checked against the real published archive in CI.
5. Installs an immutable `<sha>-<run-id>-<attempt>` release: root:fleetops, `0750`
   directories / `0640` files. Existing release IDs are never overwritten.
6. Records metadata and the old target privately, stops the application, atomically
   switches `current`, and restarts `fleetops`. Stopping before switching avoids
   lazy binary loads following a changed symlink in the old process.
7. Requires a new MainPID, active systemd service and three healthy observations
   with the same process across all four backend/proxy live/ready probes.
8. On failure or caught SIGINT/SIGTERM after activation starts, stops the candidate,
   restores the old pointer, resets only this service's failed/start-limit state,
   restarts it and checks health. Healthy rollback still returns failure. Failed
   rollback returns 70 and emits a critical operator-intervention message.

No migration/bootstrap/recovery command, nginx reload, systemd unit change,
certificate/key rotation, password change or CloudWatch/rsyslog edit is performed.
Configuration and keys are not copied into releases or rollback receipts.
Metadata-only events use stdout and `logger -t fleetops-deploy`; existing logging
routing decides collection. Root-private receipts/status/previous-target records
are under `/var/lib/fleetops-deploy`.

## Tests and limits

Local verification includes **36 PowerShell checks** without network/transports
and **18 isolated Ubuntu integration tests**, including actual published-payload
validation, malformed archives, identity/checksum failures, lock contention,
restart/backend/proxy health failures, stale PID, signal rollback and critical
rollback failure. Sentinels for production settings/keys, Nginx, systemd, rsyslog
and CloudWatch remain byte/permission unchanged. Bash syntax and ShellCheck pass.
The tests replace system tools only inside a dedicated guarded container with no
network or production mounts. Never run the Python integration tests on EC2.

```powershell
pwsh -File ./tests/scripts/Deployment.Tests.ps1
docker build -f tests/deployment/Dockerfile -t fleetops-deployment-tests .
# Supply a fresh published artifact directory; actual payload compatibility is required.
docker run --rm --network none --mount 'type=bind,source=ABSOLUTE_LOCAL_RELEASE_DIRECTORY,target=/published,readonly' fleetops-deployment-tests
```

The existing full Linux backend harness also passed **196/196** (API 82,
Application 15, Domain 67, Infrastructure 32), with no failed/skipped cases and
coverage retained. Fresh solution/standalone-tool dependency gates passed.
Backend evidence is under `artifacts/test-results/4451ae6e347042998679fe073d4e7b82/`;
dependency JSON is under `artifacts/security-ssh-20261218/`. The local versioned
package under `artifacts/release-ssh-20261218/` is marked dirty and is test output,
not an approved deployable GitHub artifact.

Remaining prerequisites/risks:

- The new workflow/source must be reviewed and published by the operator before
  any matching verified artifact exists. This work did not commit/push anything.
- Actual GitHub artifact retrieval, SSH authentication, EC2 layout, sudo policy,
  hardening compatibility and production health were not exercised. Metadata and
  transfers were mocked; deployment/rollback used isolated simulated services.
- The baseline and release-aware unit adoption are mandatory manual prerequisites.
  No destructive flat-directory conversion or guessed secret migration is supplied.
- Single-instance stop/restart has planned downtime. Rollback is application-only:
  it cannot undo database changes or business writes. Use backward-compatible,
  separately reviewed manual schema changes; migrations never run automatically.
- SIGKILL, power loss, filesystem failure or loss of the host can defeat traps.
  Root receipts record the prior target for reviewed manual recovery. Do not assume
  automatic recovery from an uncatchable interruption; investigate actual service/
  pointer/state, restore the recorded known-good target and health-check manually.
- A database/Nginx outage can make both new and old releases fail readiness.
  Exit 70 requires operator intervention; no successful deployment is reported.
- Old/failed releases, upload directories and local downloads are not pruned.
  Define a reviewed retention policy, retaining current/previous and recovery
  material. Disk pressure and the 14-day GitHub artifact expiry remain operational
  considerations. Never delete production keys/certificates as cleanup.
- Hashes bind bytes/metadata and GitHub provenance, not a signing/attestation system.
  A compromised repository/approved branch, deployment account or workstation is
  outside that guarantee. Review the selected commit and protect those identities.

References: [GitHub artifact API](https://docs.github.com/en/rest/actions/artifacts),
[workflow attempts](https://docs.github.com/en/rest/actions/workflow-runs),
[GitHub CLI API](https://cli.github.com/manual/gh_api), and
[systemd service lifecycle](https://www.freedesktop.org/software/systemd/man/systemd.service.html).
