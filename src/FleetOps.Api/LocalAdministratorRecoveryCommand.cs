using FleetOps.Api.Security;
using FleetOps.Infrastructure.Identity;
using FleetOps.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using System.Text;

namespace FleetOps.Api;

public static class LocalAdministratorRecoveryCommand
{
    public static async Task<int> RunAsync(WebApplicationBuilder builder, string[] args)
    {
        // Disable providers before resolving EF/Identity, including externally configured sensitive logging.
        builder.Logging.ClearProviders();
        try
        {
            LocalAdministratorRecovery.RequireRecoveryBuild();
            var connection = builder.Configuration.GetConnectionString("FleetOps") ?? "";
            LocalAdministratorRecovery.RequireLocalTarget(builder.Environment.EnvironmentName, connection);
            var machine = builder.Configuration["Recovery:ExpectedSqlMachine"];
            if (string.IsNullOrWhiteSpace(machine) || args.Any(a => a is "--bootstrap-admin" or "--initialize-database"))
                throw new InvalidOperationException("Use Recover-LocalAdministrator.ps1 to verify the local SQL container.");
            // Read-only verification before Identity services or a password prompt are used.
            await LocalAdministratorRecovery.VerifyLocalDatabaseAsync(connection, machine);
            Console.WriteLine("Verified local Development database: tcp:127.0.0.1,14333 / FleetOps (Developer Edition).");
            builder.Services.AddSingleton(TimeProvider.System);
            builder.Services.AddFleetOpsSecurity(builder.Configuration);
            builder.Services.AddDbContext<FleetOpsDbContext>(options => options.UseSqlServer(connection).EnableSensitiveDataLogging(false));
            await using var app = builder.Build(); // No Run/Start: no HTTP listener, worker or migrations.
            await using var scope = app.Services.CreateAsyncScope();
            _ = scope.ServiceProvider.GetRequiredService<Microsoft.AspNetCore.Identity.UserManager<FleetOpsUser>>();
            if (args.Contains("--verify-only")) return 0;
            if (Console.IsInputRedirected) throw new InvalidOperationException("Recovery requires an interactive terminal.");
            Console.Write("Existing administrator email: ");
            var email = Console.ReadLine() ?? "";
            Console.Write("Type FleetOps@127.0.0.1:14333 to confirm this local target: ");
            if (Console.ReadLine() != "FleetOps@127.0.0.1:14333") throw new InvalidOperationException("Recovery cancelled.");
            var password = ReadPassword("New password: ");
            if (password != ReadPassword("Confirm new password: ")) throw new ArgumentException("Passwords do not match.");

            await LocalAdministratorRecovery.ResetExistingAdministratorAsync(scope.ServiceProvider, email, password);
            Console.WriteLine("Local administrator password reset. Previous sessions invalidated. No roles or business data changed.");
            return 0;
        }
        catch (ArgumentException error) when (error.ParamName is null)
        {
            // Our own validation messages and Identity codes only.
            Console.Error.WriteLine(error.Message);
            return 1;
        }
        catch
        {
            Console.Error.WriteLine("Recovery refused or failed. Check Development mode, verified local SQL target, credentials, and database availability. No success was confirmed.");
            return 1;
        }
    }

    private static string ReadPassword(string prompt)
    {
        Console.Write(prompt);
        var password = new StringBuilder();
        while (true)
        {
            var key = Console.ReadKey(intercept: true);
            if (key.Key == ConsoleKey.Enter) { Console.WriteLine(); return password.ToString(); }
            if (key.Key == ConsoleKey.Escape) throw new InvalidOperationException("Recovery cancelled.");
            if (key.Key == ConsoleKey.Backspace) { if (password.Length > 0) password.Length--; }
            else if (!char.IsControl(key.KeyChar))
            {
                if (password.Length >= 128) throw new ArgumentException("Password must not exceed 128 characters.");
                password.Append(key.KeyChar);
            }
        }
    }
}

