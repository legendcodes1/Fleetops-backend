using FleetOps.Application.Security;
using FleetOps.Infrastructure.Persistence;
using Microsoft.AspNetCore.Identity;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Hosting;

namespace FleetOps.Infrastructure.Identity;

// Local operator tooling only. No HTTP endpoint or service registration.
public static class LocalAdministratorRecovery
{
    public static void RequireRecoveryBuild()
    {
#if !DEBUG
        throw new InvalidOperationException("Local administrator recovery is unavailable in Release builds.");
#endif
    }

    public static void RequireLocalTarget(string environment, string connectionString)
    {
        var sql = new SqlConnectionStringBuilder(connectionString);
        if (environment != "Development" || sql.DataSource != "tcp:127.0.0.1,14333" ||
            sql.InitialCatalog != "FleetOps" || !string.IsNullOrEmpty(sql.FailoverPartner) ||
            !string.IsNullOrEmpty(sql.AttachDBFilename) || sql.UserInstance)
            throw new InvalidOperationException("Recovery requires Development and the explicit local FleetOps database at tcp:127.0.0.1,14333. No database was changed.");
    }

    public static async Task ResetExistingAdministratorAsync(IServiceProvider services, string email, string password)
    {
        RequireRecoveryBuild();
        var environment = services.GetRequiredService<IHostEnvironment>();
        var db = services.GetRequiredService<FleetOpsDbContext>();
        var connection = db.Database.GetConnectionString() ?? "";
        RequireLocalTarget(environment.EnvironmentName, connection);
        await VerifyLocalDatabaseAsync(connection, services.GetRequiredService<IConfiguration>()["Recovery:ExpectedSqlMachine"]);
        await ResetVerifiedAdministratorAsync(services, email, password);
    }

    public static async Task VerifyLocalDatabaseAsync(string connection, string? expectedMachine)
    {
        if (string.IsNullOrWhiteSpace(expectedMachine))
            throw new InvalidOperationException("A verified local SQL container machine name is required.");
        await using var sql = new SqlConnection(connection);
        await sql.OpenAsync();
        await using var command = sql.CreateCommand();
        command.CommandText = "SELECT DB_NAME(), CONVERT(nvarchar(128), SERVERPROPERTY('MachineName')), CONVERT(nvarchar(128), SERVERPROPERTY('Edition'))";
        await using var reader = await command.ExecuteReaderAsync();
        if (!await reader.ReadAsync() || reader.GetString(0) != "FleetOps" ||
            !string.Equals(reader.GetString(1), expectedMachine, StringComparison.OrdinalIgnoreCase) ||
            !reader.GetString(2).StartsWith("Developer Edition", StringComparison.Ordinal))
            throw new InvalidOperationException("The connected database did not match the verified local development container.");
    }

    // Only the guarded entry point and the friend test assembly can call this operation.
    internal static async Task ResetVerifiedAdministratorAsync(IServiceProvider services, string email, string password)
    {
        if (string.IsNullOrWhiteSpace(email)) throw new ArgumentException("An existing administrator email is required.");
        if (password.Length is < 12 or > 128) throw new ArgumentException("Password must have 12–128 characters.");
        var db = services.GetRequiredService<FleetOpsDbContext>();
        var users = services.GetRequiredService<UserManager<FleetOpsUser>>();
        await using var transaction = await db.Database.BeginTransactionAsync(System.Data.IsolationLevel.Serializable);
        var user = await users.FindByEmailAsync(email.Trim());
        if (user is null || !user.IsEnabled || !await users.IsInRoleAsync(user, Roles.Administrator))
            throw new ArgumentException("An existing enabled administrator with that email is required. No account was changed.");
        var resetToken = await users.GeneratePasswordResetTokenAsync(user);
        Check(await users.ResetPasswordAsync(user, resetToken, password));
        // ResetPasswordAsync rotates the stamp; explicitly enforce revocation as an invariant.
        Check(await users.UpdateSecurityStampAsync(user));
        Check(await users.SetLockoutEndDateAsync(user, null));
        Check(await users.ResetAccessFailedCountAsync(user));
        await transaction.CommitAsync();
    }

    private static void Check(IdentityResult result)
    {
        // Codes only: no password, hash, token, or arbitrary validator descriptions in output.
        if (!result.Succeeded) throw new ArgumentException("Identity rejected recovery: " + string.Join(", ", result.Errors.Select(e => e.Code)));
    }
}
