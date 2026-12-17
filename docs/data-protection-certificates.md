# Data Protection certificates

FleetOps uses ASP.NET Core Identity opaque bearer tokens, not JWTs. Data Protection
protects the access and refresh tickets. The application name remains `FleetOps`,
and token lifetimes remain 15 minutes and 24 hours respectively. Certificate
configuration changes the encryption of newly persisted Data Protection keys;
it does not change the API, token format, authentication scheme, or database.

## Configuration

The existing `DataProtection:KeysPath` setting selects the persistent key directory.
Optional settings enable certificate encryption:

| Setting | Meaning |
| --- | --- |
| `DataProtection:CertificatePath` | Readable PKCS#12/PFX file containing an RSA private key. |
| `DataProtection:CertificatePassword` | Password for that file. Omit for a passwordless PFX. Supply through protected configuration, never source control or command-line arguments. |
| `DataProtection:DecryptionCertificates` | Optional array of historical certificates, each with `CertificatePath` and optional `CertificatePassword`, used only for decryption during rotation. |

ASP.NET Core environment variable names use double underscores:

```text
DataProtection__KeysPath=/var/lib/fleetops/keys
DataProtection__CertificatePath=/etc/fleetops/data-protection.pfx
```

Supply `DataProtection__CertificatePassword` separately through the service's
protected environment configuration. No password value belongs in repository
files, logs, shell history, or deployment command arguments. A systemd
`EnvironmentFile` containing secrets should be root-owned with mode `0600`;
systemd reads it before launching the service. Environment variables remain
available to the process and privileged users; protect access to the service
account and machine. There is no `CertificatePasswordFile` setting.

For Ubuntu 24.04 / ASP.NET Core 10.0.16, keep application files in `/opt/fleetops`,
certificate configuration in `/etc/fleetops`, and the writable key ring in
`/var/lib/fleetops/keys`. Use absolute paths. The systemd account `fleetops` needs:

- Directory traversal and read access to the PFX (for example, a root-owned
  `/etc/fleetops` directory with group `fleetops`, mode `0750`, and a root-owned
  PFX with group `fleetops`, mode `0640`).
- Read/write/traversal access to the persistent key directory (for example,
  owned by `fleetops`, mode `0700`).
- Access permitted by any additional systemd filesystem restrictions. If
  `ProtectSystem` is enabled, its writable paths must include the key directory.

These are deployment instructions for a future authorized rollout; this change
does not install certificates, edit the systemd service, restart EC2, or change AWS.

The loader uses `X509CertificateLoader.LoadPkcs12FromFile` with
`X509KeyStorageFlags.EphemeralKeySet`, supported by .NET 10 on Linux. Private keys
are held in memory for the service lifetime rather than imported into a machine
certificate store. The original PFX still contains private material and must be
protected. Restart the service to pick up replacement configuration/files.

Startup checks that the private RSA key can actually decrypt a probe encrypted
with the certificate's public key. Missing/unreadable/malformed files, incorrect
passwords, public-only certificates, and unsupported key types fail with a clear
configuration error. Loader exceptions and passwords are not included in that
error. Do not log configuration dumps. This is key wrapping, not TLS certificate
validation: the implementation does not enforce trust-chain, revocation, or
certificate-expiry policy. Manage certificate validity operationally; an expired
historical certificate may still be needed to decrypt old keys.

If all certificate configuration is absent, existing development behavior is
preserved, including the platform's default key protection. With an explicit
filesystem key directory on Linux this can mean plaintext key XML. Supplying
certificate settings that are invalid fails rather than falling back silently.
Removing certificate configuration is not a way to recover an encrypted key ring.

## Rotation and existing keys

The active certificate is used by `ProtectKeysWithCertificate` for new keys.
`UnprotectKeysWithAnyCertificate` receives both the active certificate and any
configured historical certificates. Example configuration without secrets:

```json
{
  "DataProtection": {
    "KeysPath": "/var/lib/fleetops/keys",
    "CertificatePath": "/etc/fleetops/data-protection-next.pfx",
    "DecryptionCertificates": [
      { "CertificatePath": "/etc/fleetops/data-protection-previous.pfx" }
    ]
  }
}
```

Provide the corresponding passwords separately as
`DataProtection__CertificatePassword` and
`DataProtection__DecryptionCertificates__0__CertificatePassword`.

1. Back up the key ring and all necessary PFX files and passwords securely. Verify
   recovery in an isolated environment. Neither the encrypted key ring nor the
   certificate alone is sufficient for recovery.
2. Before any instance writes keys with the new certificate, ensure every reader
   can decrypt both certificates. A staged rollout can first keep the old
   certificate active and add the new certificate to `DecryptionCertificates`.
3. Switch the active certificate to the new PFX and retain the previous PFX in
   `DecryptionCertificates`. Keep the same key directory and application name.
   Rollback instances also need both decryption certificates.
4. Verify an existing token still works and newly generated keys can be read after
   restart. Changing certificates does **not** immediately generate a new Data
   Protection key; automatic key rotation follows the framework's schedule
   (normally 90 days). This change does not force key generation at startup.
5. Retain historical certificates as long as retained keys or protected payloads
   need them. Expired Data Protection keys can still decrypt. Token lifetimes alone
   are insufficient to select a removal date if an old key remains active or
   other Identity token purposes are in use. Use an explicit retention/recovery
   policy before retiring historical material.

Enabling encryption or rotating certificates does **not** rewrite existing key
XML. Existing plaintext files remain plaintext; existing encrypted files remain
wrapped by their original certificates. Protect their permissions and backups.
Any migration of historical files needs a separately reviewed procedure; do not
manually edit key XML, delete the key ring, or discard old certificates to resolve
decryption errors. This implementation provides no historical re-encryption CLI.

Certificate encryption protects persisted keys at rest. An attacker who can read
the key ring, PFX, and password can decrypt them. Restrict filesystem access and
backup access accordingly.

## Local verification

`DataProtectionCertificateTests` generates disposable certificates with random
passwords and temporary key rings. Tests exercise actual Identity ticket
protectors and persisted XML, including restart recovery, wrong certificates,
rotation, legacy key compatibility, passwordless files, and invalid settings.
They do not use deployment certificates or the application database.

Run certificate tests on Windows with a separate artifacts directory if a running
local API holds the normal build output open:

```powershell
dotnet test tests/FleetOps.Api.Tests --artifacts-path artifacts/certificate-tests --filter FullyQualifiedName~DataProtectionCertificateTests
```

Run the complete Linux/SQL Server regression suite with the existing local Docker
harness (its databases are disposable Testcontainers resources):

```powershell
./scripts/Test-InDocker.ps1 -Image fleetops-verify:certificates
```

Verification on 2026-12-13:

| Run | Passed | Failed / skipped |
| --- | ---: | ---: |
| Windows .NET 10.0.15, final certificate suite | 15 | 0 / 0 |
| Linux .NET 10.0.15, full regression snapshot | 190 | 0 / 0 |
| Linux .NET 10.0.16, full regression snapshot | 190 | 0 / 0 |
| Linux .NET 10.0.16, final certificate suite | 15 | 0 / 0 |

The full-suite snapshots contain 14 certificate cases; the final focused runs
include an additional retained-configuration validation case. All 191 distinct
tests passed across these runs. Linux builds completed without warnings or errors.
The 10.0.16 checks used the official runtime in a local verification image; no
deployment configuration or running EC2 service was modified.

Framework references: [certificate key protection and rotation](https://learn.microsoft.com/en-us/aspnet/core/security/data-protection/configuration/overview?view=aspnetcore-10.0)
and [the .NET 10 PKCS#12 loader](https://learn.microsoft.com/en-us/dotnet/api/system.security.cryptography.x509certificates.x509certificateloader.loadpkcs12fromfile?view=net-10.0).
