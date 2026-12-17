using FleetOps.Infrastructure.Identity;
using FleetOps.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.FileProviders;
using Microsoft.Extensions.Hosting;

namespace FleetOps.Api.Tests;

public sealed class LocalRecoveryBoundaryTests
{
    [Theory]
    [InlineData("Production", "tcp:127.0.0.1,14333")]
    [InlineData("Staging", "tcp:127.0.0.1,14333")]
    [InlineData("Development", "production.invalid,1433")]
    public async Task Public_reset_refuses_unsafe_targets_before_opening_a_connection(string environment, string server)
    {
        var services = new ServiceCollection();
        services.AddSingleton<IHostEnvironment>(new TestEnvironment { EnvironmentName = environment });
        services.AddDbContext<FleetOpsDbContext>(options => options.UseSqlServer($"Server={server};Database=FleetOps"));
        await using var provider = services.BuildServiceProvider();
        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            LocalAdministratorRecovery.ResetExistingAdministratorAsync(provider, "nobody@example.test", ""));
    }

    [Fact]
    public async Task Missing_machine_attestation_fails_before_connecting() =>
        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            LocalAdministratorRecovery.VerifyLocalDatabaseAsync("Server=production.invalid;Database=FleetOps", null));

    private sealed class TestEnvironment : IHostEnvironment
    {
        public string EnvironmentName { get; set; } = "Production";
        public string ApplicationName { get; set; } = "RecoveryBoundaryTests";
        public string ContentRootPath { get; set; } = Directory.GetCurrentDirectory();
        public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
    }
}
