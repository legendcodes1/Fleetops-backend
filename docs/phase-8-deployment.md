# Phase 8 — packaging, CI, and deployment preparation

The repository now has a multi-stage runtime Dockerfile, an optional local Compose API overlay, environment-based configuration, a GitHub Actions build/test/image workflow, health endpoints, and a review-only Azure Container Apps template. No image was published, no cloud resources were created or modified, and no deployment was executed. Existing local SQL Server and the Phase 4 API are left running.

## Local runtime image

```powershell
docker build -t fleetops-api:local .
```

The SDK build stage publishes Release output; the final image contains the ASP.NET runtime and published app, not the SDK/source/toolchain. Both base images are pinned by digest. The runtime executes as the built-in `app` user (UID 1654) on port 8080 and creates an app-owned `/keys` directory. The Docker build context excludes .env, build results, Git and local agent configuration. No credentials are passed during image builds. Patch the image digests deliberately as part of dependency maintenance.

Compose's existing SQL Server Developer edition is local infrastructure only. It binds SQL to loopback port 14333 and keeps the existing volume. `compose.api.yaml` adds an optional API on loopback port 5253, a separate persistent key volume, a healthy-SQL dependency, and a 30-second stop grace period. The already-running API on 5252 is not replaced.

Review/apply the additive migration before using new features. Startup never automatically migrates or seeds. A ready API requires the Phase 6 table; a missing migration yields readiness 503. From a trusted local shell with the repository settings loaded, generate or review the script as described below. Applying it is a deliberate operator step, not part of starting Compose or the test runner.

For the overlay, set `FLEETOPS_CONTAINER_CONNECTION` in your shell to your connection string with `Server=tcp:sqlserver,1433` (the Compose DNS name). Host `localhost,14333` refers to the API container itself and is incorrect there. Do not put this extra key in `.env`: the existing Use-LocalDatabase helper intentionally only accepts its original two keys. Avoid typing secrets directly into shell history; obtain the value from a secret source or a private prompt. Do not run `docker compose config` without `--quiet` when secrets are loaded.

```powershell
docker compose -f compose.yaml -f compose.api.yaml --profile api config --quiet
# After schema review/application and local runtime approval:
docker compose -f compose.yaml -f compose.api.yaml --profile api up --build -d api
Invoke-RestMethod http://localhost:5253/health/live
Invoke-RestMethod http://localhost:5253/health/ready
```

Development mode is intentional for this loopback-only overlay; Scalar/OpenAPI are available locally. Production defaults apply when running the image without this overlay. For a production-style HTTP smoke test, probe endpoints remain accessible but business endpoints require a trusted HTTPS ingress. The image relies on orchestrator HTTP probes rather than installing curl in the runtime.

## Configuration and schema changes

| Setting | Purpose |
| --- | --- |
| ConnectionStrings__FleetOps | Required SQL connection; production must validate server certificates and use a least-privilege application login. |
| ASPNETCORE_ENVIRONMENT | Production in the runtime image; Development only in the local overlay. |
| ASPNETCORE_HTTP_PORTS | Container HTTP port, defaults to 8080 behind TLS ingress. |
| DataProtection__KeysPath | Persistent writable key storage, defaults to /keys. |
| AllowedHosts | Production hostnames; replace the permissive local default. |
| ReverseProxy__KnownProxies__0 / KnownNetworks__0 | Verified ingress source IP/CIDR; used for trusted scheme/client-IP forwarding. |
| HealthReadings__* | Validated capacity, thresholds, retries, and submission limits; see Phase 6. |

EF tools still require ConnectionStrings__FleetOps, even for offline script generation. A dummy design-only string is sufficient when generating scripts; these commands do not contact SQL:

```powershell
dotnet tool restore
dotnet ef migrations has-pending-model-changes --project src/FleetOps.Infrastructure --startup-project src/FleetOps.Api
dotnet ef migrations script --idempotent --project src/FleetOps.Infrastructure --startup-project src/FleetOps.Api --output artifacts/migrations/FleetOps.sql
```

The local Windows EF process can still encounter the workstation's assembly-loading restrictions; the same commands were verified in `fleetops-verify:phase8`. The generated SQL is retained under `artifacts/migrations/FleetOps.sql`. The AddEquipmentHealth migration is additive; review it and back up the target database before an authorized application. Use a separate migration identity with DDL rights; the runtime identity should only need normal business-table/Identity reads and writes. A SQL script is not an automatic rollback strategy. For rollback, restore a known-good application revision if schema-compatible; destructive schema rollback requires separate data review.

The bootstrap command remains available in the runtime image (`--bootstrap-admin`), but requires secure BootstrapAdmin environment values and an already-migrated database. Use the existing private-prompt helper workflow as appropriate; never bake an administrator password into the image, YAML, or CI. The first administrator already created locally is not changed by this implementation.

## Continuous integration

`.github/workflows/ci.yml` runs on pushes, pull requests, and manual dispatch. It uses read-only repository permissions and cancels superseded runs. Steps restore/build the Release solution, compile the benchmark tool, execute all tests against disposable SQL Server Testcontainers, check the EF snapshot, generate an idempotent migration script, and build the runtime image. TRX/Cobertura and migration artifacts upload even when a prior step fails. There are no production credentials, database migrations against live systems, registry pushes, or deploy steps.

GitHub-hosted Ubuntu runners supply Docker for Testcontainers. Local Debug solution builds/tests, Release runtime and benchmark publication, image smoke checks, migration checks, and actionlint passed. The hosted Release workflow itself has not run; that requires pushing the workflow to GitHub. Benchmark timing is deliberately not a CI pass/fail threshold because shared-runner noise would make it unreliable.

## Azure Container Apps deployment target

`deployment/containerapp.template.yaml` describes an HTTPS-only ingress to port 8080, startup/liveness/readiness probes, Key Vault SQL-secret reference, user-assigned identity for registry/secret access, an Azure Files keyring mount, and a single always-running replica. It contains placeholders, so it is a review template, not a deployable environment. Do not execute cloud create/update commands without explicit user authorization.

The probe Host header must match an AllowedHosts entry; the template supplies the same public-hostname placeholder for both. Include every genuine ingress hostname you intend to support, and verify the actual probe behavior in the authorized target environment.

Before approval, prepare concrete values for an existing or separately approved environment, private registry image digest, identity and its registry/Key Vault permissions, SQL service/network access, hostname, ingress source IP/CIDR, Key Vault connection secret, and environment-registered Azure Files storage named `fleetops-keyring`. The non-root app must be able to write that mount. Persistent keys must be protected with platform storage encryption, access controls, and restricted networking; consider additional Data Protection key encryption for stricter threat models. Never commit key files. Losing/replacing the keyring invalidates existing access/refresh tickets.

Keep one replica while using process-local queues/rate limits; this does not prevent message loss during deployment or crashes. Use a durable broker before promising delivery or scaling workers across replicas. Collect JSON stdout, monitor queue-failure logs/readiness/429/503 rates, enforce SQL backups and retention, and apply a health-reading retention policy as data grows. No automatic retention deletion is implemented.

An authorized rollout should apply the reviewed schema using a migration identity, push an immutable image, configure secrets/networking/key storage, deploy a revision, wait for readiness, and run authenticated smoke checks. Check that a spoofed forwarded header cannot bypass HTTPS and that ingress forwards the genuine scheme from a trusted hop. Roll back the application revision if checks fail. These steps can incur Azure charges and were not executed.

## Files, evidence, and learning

Files: Dockerfile, compose.api.yaml, deployment/containerapp.template.yaml, .github/workflows/ci.yml, updated .env.example comments and Test-InDocker default, plus health/security startup wiring from Phases 6–7. See [verification results](phases-6-8-verification.md) for exact tests, runtime checks, artifacts, and benchmark findings.

Understand the separation between building an image, publishing it, deploying a revision, and applying a database migration. CI can verify an immutable artifact without granting it production access.

Interview questions:

1. Why should a production API avoid running migrations independently on every replica at startup?
2. Why do HTTPS termination and persistent Data Protection keys matter for containerized bearer authentication?

Challenge: review the deployment template and identify which settings are secrets, which are topology-specific, and which failures readiness can detect.

References: [GitHub .NET CI guidance](https://docs.github.com/en/actions/tutorials/build-and-test-code/net), [Container Apps probes](https://learn.microsoft.com/en-us/azure/container-apps/health-probes), [Container Apps storage mounts](https://learn.microsoft.com/en-us/azure/container-apps/storage-mounts), [Container Apps YAML reference](https://learn.microsoft.com/en-us/azure/container-apps/azure-resource-manager-api-spec).
