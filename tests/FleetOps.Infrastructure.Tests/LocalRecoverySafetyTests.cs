using FleetOps.Infrastructure.Identity;
namespace FleetOps.Infrastructure.Tests;
public sealed class LocalRecoverySafetyTests
{
    [Fact]
    public void Recovery_is_disabled_in_release_builds()
    {
#if DEBUG
        LocalAdministratorRecovery.RequireRecoveryBuild();
#else
        Assert.Throws<InvalidOperationException>(LocalAdministratorRecovery.RequireRecoveryBuild);
#endif
    }

    [Theory]
    [InlineData("Production", "Server=tcp:127.0.0.1,14333;Database=FleetOps")]
    [InlineData("Staging", "Server=tcp:127.0.0.1,14333;Database=FleetOps")]
    [InlineData("Development", "Server=production.example;Database=FleetOps")]
    [InlineData("Development", "Server=tcp:127.0.0.1,14333;Database=master")]
    [InlineData("Development", "Server=tcp:127.0.0.1,1433;Database=FleetOps")]
    [InlineData("Development", "Server=tcp:127.0.0.1,14333;Database=FleetOps;Failover Partner=remote")]
    [InlineData("Development", "Server=tcp:127.0.0.1,14333;Database=FleetOps;AttachDbFilename=C:\\other.mdf")]
    public void RejectsAnythingExceptExplicitLocalDevelopment(string environment, string connection) =>
        Assert.Throws<InvalidOperationException>(() => LocalAdministratorRecovery.RequireLocalTarget(environment, connection));

    [Fact]
    public void AcceptsOnlyExplicitLocalDevelopment() => LocalAdministratorRecovery.RequireLocalTarget(
        "Development", "Server=tcp:127.0.0.1,14333;Database=FleetOps;Encrypt=true;TrustServerCertificate=true");
}
