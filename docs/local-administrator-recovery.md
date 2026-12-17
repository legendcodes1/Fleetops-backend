# Recover an existing local administrator

There was no unauthenticated CLI password recovery operation: IdentityBootstrap and Initialize-Administrator.ps1 only create the first administrator. The authenticated user-management reset cannot reset the caller's own password. Bootstrap remains unchanged.

From an interactive PowerShell terminal:

```powershell
Set-Location C:\Dev\FleetOps
.\scripts\Recover-LocalAdministrator.ps1 -VerifyOnly
.\scripts\Recover-LocalAdministrator.ps1
```

The second command prompts for the existing administrator email, exact target confirmation, and the new password twice. Password input is hidden, never placed in command arguments or environment variables, and never trimmed. Use the existing Identity policy: 12–128 characters, uppercase, lowercase, digit, non-alphanumeric, and at least four distinct characters. Escape cancels password entry. The command returns a nonzero exit status on failure.

The launcher requires a local Docker socket, the running fleetops-sqlserver-1 container belonging to this repository's Compose project, and its single loopback binding 127.0.0.1:14333. It loads the ignored local .env through the existing helper, restores process settings afterward, and builds into ignored artifacts/local-admin-recovery so the running local API's DLLs are not overwritten.

Recovery is disabled in Release builds, even with a Development environment argument. The launcher intentionally builds Debug and inspects selected metadata rather than the container environment containing the SQL password. The public reset helper repeats environment, actual DbContext connection and physical SQL identity checks before the transaction. The transaction core is internal; the friend API test assembly exercises it directly on isolated test databases.

The CLI independently requires Development, the exact tcp:127.0.0.1,14333 / FleetOps connection, no failover or attached database, and a read-only SQL check matching the actual container's machine name and Developer Edition before any password input. Verification-only does not reset an account. Do not bypass the launcher or point a loopback tunnel at another server.

Recovery requires an existing enabled Administrator; it never creates/promotes/enables accounts. Identity UserManager generates and consumes a reset token, enforces its password validators, rotates the security stamp, and clears password lockout/failure counts in a serializable transaction. Previous access and refresh sessions fail the existing stamp validation. Other users, roles, mappings, and business data are preserved. No migrations, seeding, HTTP listener, recovery endpoint, production database access, or infrastructure changes occur. Logging is disabled for the recovery process; password hashes/tokens are not printed. Like all Identity operations, the new password exists briefly as managed process memory.

Automated verification (disposable SQL test containers/databases only):

```powershell
dotnet test tests/FleetOps.Infrastructure.Tests --artifacts-path artifacts/local-recovery-tests --filter FullyQualifiedName~LocalRecoverySafetyTests
dotnet test tests/FleetOps.Api.Tests --artifacts-path artifacts/local-recovery-tests --filter FullyQualifiedName~LocalAdministratorRecovery
```

Coverage includes rejecting Production/Staging/remote/wrong-port/wrong-database/failover/attached-file targets, successful reset and same account ID, old password and both old session token types rejected, weak password rollback, missing/non-admin/disabled account rejection, and preservation of user/role/asset counts. Testcontainers owns newly generated FleetOps_Test_* databases and does not use your local .env database. The CLI's actual local-target verification can be run separately with -VerifyOnly; an interactive reset is deliberately left for the operator.
