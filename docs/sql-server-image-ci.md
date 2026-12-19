# SQL Server image availability in CI

Run `50371021472` failed before database-dependent tests could initialize SQL Server: MCR no longer resolved the previous pinned manifest (digest prefix `4525e3ef`). The reported 126 passing / 70 failing tests were an image availability failure, rather than a SQL authentication or application failure.

## Verified replacement

```text
mcr.microsoft.com/mssql/server:2022-latest@sha256:aa8b3d8c1fcfbc2613c30c9f47df4cdb83cca7d1af3793809be23d9268dc8aff
```

Registry inspection confirmed a Linux AMD64 manifest/config, Microsoft vendor metadata and SQL Server version `16.0.4335.5` (SQL Server 2022). Microsoft documents native x86-64 Linux support in its [container quickstart](https://learn.microsoft.com/en-us/sql/linux/install-upgrade/quickstart-install-docker?view=sql-server-ver16).

Before changing the pins, verification fetched the manifest and all four referenced blobs directly from MCR into an empty temporary directory in a disposable container with no Docker socket or host image store. SHA256 hashes and declared lengths matched for all 485,425,566 bytes; the manifest hash matched the replacement digest. This checked actual remote content independently of Docker's layer cache. A subsequent native `docker pull --platform linux/amd64` also succeeded and reported the exact digest; this image reference was absent from the daemon before verification.

## Pins and fail-fast checks

- `tests/Shared/SqlTestDatabase.cs` supplies the immutable image to both API and infrastructure Testcontainers fixtures, and the benchmark tool.
- `compose.yaml` uses the same immutable reference. Updating that file does not recreate an existing development container.
- `scripts/Test-SqlServerImage.ps1` rejects inconsistent or unpinned references, requires a Linux AMD64 Docker engine, queries MCR using Buildx, validates SQL Server 16.x platform metadata, and explicitly pulls the pinned image. Any failure terminates verification; there is no mutable-tag fallback.
- The CI verification job runs this preflight immediately after checkout, with a five-minute timeout, before dependency restore/build/tests. `scripts/Test-InDocker.ps1` also runs it before building the Linux verification image.

The routine preflight checks remote manifest/config availability even when Docker already has cached layers. It does not promise a cold download of every layer on every run. For an image rotation, additionally verify a fresh pull on an empty Docker content store or independently download and hash all registry blobs as above. Do not delete shared Docker images or volumes to establish freshness.

To rotate, first verify the candidate's official registry origin, Linux AMD64/SQL Server 2022 metadata and fresh content availability; then update both pins together and run:

```powershell
./scripts/Test-SqlServerImage.ps1
./scripts/Test-InDocker.ps1 -Image fleetops-verify:sql-image-fix -Coverage
```

Existing dependency security gates, integration tests, coverage, migration validation, Terraform validation and deployment artifact requirements remain in place. These checks use disposable test databases and do not deploy or apply production migrations.

## Local regression result

The complete Linux Docker verification harness passed with coverage enabled: API 82, Application 15, Domain 67 and Infrastructure 32 tests; **196 passed, 0 failed, 0 skipped**. The verification build completed with zero warnings/errors. TRX and coverage evidence was retained under `artifacts/test-results/7d7c612439ce42bc829ec41e198093f1`. Workflow Actionlint, the repository safety scan and `git diff --check` also passed. A new hosted GitHub Actions run requires review and a subsequent push; no commit, push or production deployment was performed.
