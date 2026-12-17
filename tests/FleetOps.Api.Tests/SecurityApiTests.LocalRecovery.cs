using System.Net;
using System.Net.Http.Json;
using FleetOps.Infrastructure.Identity;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace FleetOps.Api.Tests;
public sealed partial class SecurityApiTests
{
    [Fact]
    public async Task LocalAdministratorRecovery_ChangesPasswordRevokesBothTokensAndPreservesData()
    {
        await using var db = Db();
        var userCount = await db.Users.CountAsync();
        var roleCount = await db.UserRoles.CountAsync();
        var assetCount = await db.Assets.CountAsync();
        var oldStamp = await db.Users.Where(u => u.Id == admin.Id).Select(u => u.SecurityStamp).SingleAsync();
        var password = TestAccounts.Password();
        await using (var scope = app.Services.CreateAsyncScope())
            await LocalAdministratorRecovery.ResetVerifiedAdministratorAsync(scope.ServiceProvider, admin.Email, password);
        Assert.NotEqual(oldStamp, await db.Users.AsNoTracking().Where(u => u.Id == admin.Id).Select(u => u.SecurityStamp).SingleAsync());
        Assert.Equal(userCount, await db.Users.CountAsync());
        Assert.Equal(roleCount, await db.UserRoles.CountAsync());
        Assert.Equal(assetCount, await db.Assets.CountAsync());
        Assert.Equal(HttpStatusCode.Unauthorized, (await administrator.GetAsync("/api/auth/me")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await anonymous.PostAsJsonAsync("/api/auth/refresh", new { refreshToken = admin.RefreshToken })).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await anonymous.PostAsJsonAsync("/api/auth/login", new { email = admin.Email, password = admin.Password })).StatusCode);
        var replacement = await TestAccounts.LoginAsync(anonymous, admin.Email, password);
        Assert.Equal(admin.Id, replacement.Id);
    }

    [Fact]
    public async Task LocalAdministratorRecovery_RejectsWeakPasswordAndUnknownEmailWithoutChangingPassword()
    {
        foreach (var attempt in new[] { (admin.Email, "abcdefghijkl"), ("missing@example.test", TestAccounts.Password()) })
        {
            await using var scope = app.Services.CreateAsyncScope();
            await Assert.ThrowsAsync<ArgumentException>(() => LocalAdministratorRecovery.ResetVerifiedAdministratorAsync(scope.ServiceProvider, attempt.Item1, attempt.Item2));
        }
        Assert.Equal(admin.Id, (await TestAccounts.LoginAsync(anonymous, admin.Email, admin.Password)).Id);
        Assert.Equal(HttpStatusCode.OK, (await administrator.GetAsync("/api/auth/me")).StatusCode);
    }

    [Fact]
    public async Task LocalAdministratorRecovery_RefusesNonAdministratorAndDisabledAccounts()
    {
        var supervisor = await TestAccounts.CreateAsync(administrator, anonymous, "supervisor@example.test", "Supervisor");
        await using (var scope = app.Services.CreateAsyncScope())
            await Assert.ThrowsAsync<ArgumentException>(() => LocalAdministratorRecovery.ResetVerifiedAdministratorAsync(scope.ServiceProvider, supervisor.Email, TestAccounts.Password()));
        await using (var scope = app.Services.CreateAsyncScope())
        {
            var users = scope.ServiceProvider.GetRequiredService<UserManager<FleetOpsUser>>();
            var user = (await users.FindByEmailAsync(admin.Email))!;
            user.IsEnabled = false;
            Assert.True((await users.UpdateAsync(user)).Succeeded);
        }
        await using (var scope = app.Services.CreateAsyncScope())
            await Assert.ThrowsAsync<ArgumentException>(() => LocalAdministratorRecovery.ResetVerifiedAdministratorAsync(scope.ServiceProvider, admin.Email, TestAccounts.Password()));
        await using var db = Db();
        Assert.False((await db.Users.SingleAsync(u => u.Id == admin.Id)).IsEnabled);
    }
}
