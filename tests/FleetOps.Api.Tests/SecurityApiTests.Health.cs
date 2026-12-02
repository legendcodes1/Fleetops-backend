using FleetOps.Api.Health;
using FleetOps.Application.Interfaces;
using FleetOps.Application.Security;
using FleetOps.Domain.Entities;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.EntityFrameworkCore;
using System.Runtime.CompilerServices;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.Configuration;

namespace FleetOps.Api.Tests;

public sealed partial class SecurityApiTests
{
    [Fact]
    public async Task HealthReadingsRequireAuthenticationAndOperationsRole()
    {
        var asset = await Asset();
        var body = new { assetId = asset.Id, temperature = 50, vibration = 1, recordedAt = DateTimeOffset.UtcNow };
        using var unauthenticated = await Send(anonymous, HttpMethod.Post, "/api/health-readings", body);
        await Problem(unauthenticated, 401);
        using var alerts = await anonymous.GetAsync("/api/equipment-alerts");
        await Problem(alerts, 401);
        var techId = await Technician("sensor-tech@example.test");
        var tech = await Account("sensor-login@example.test", Roles.Technician, techId);
        using var denied = await Send(anonymous, HttpMethod.Post, "/api/health-readings", body, tech.AccessToken);
        await Problem(denied, 403);
        var supervisor = await Account("sensor-supervisor@example.test", Roles.Supervisor);
        using var accepted = await Send(anonymous, HttpMethod.Post, "/api/health-readings", body, supervisor.AccessToken);
        Assert.Equal(202, (int)accepted.StatusCode);
    }

    [Fact]
    public async Task SaturatedQueueReturns503WithRetryAfterWithoutPersisting()
    {
        var asset = await Asset();
        await using var saturated = app.WithWebHostBuilder(builder => builder.ConfigureTestServices(services =>
            services.AddSingleton<IHealthReadingQueue, RejectingQueue>()));
        using var caller = saturated.CreateClient();
        using var response = await Send(caller, HttpMethod.Post, "/api/health-readings",
            new { assetId = asset.Id, temperature = 95, vibration = 8, recordedAt = DateTimeOffset.UtcNow }, admin.AccessToken);
        await Problem(response, 503);
        Assert.Equal("5", response.Headers.GetValues("Retry-After").Single());
        await using var db = Db(); Assert.Empty(await db.EquipmentReadings.ToListAsync());
    }

    [Fact]
    public async Task ReadingRateLimitReturns429AndProblemDetails()
    {
        var asset = await Asset();
        await using var limited = app.WithWebHostBuilder(builder => builder.ConfigureTestServices(services =>
            services.PostConfigure<HealthReadingOptions>(o => o.RequestsPerMinute = 1)));
        using var caller = limited.CreateClient();
        var body = new { assetId = asset.Id, temperature = 50, vibration = 0, recordedAt = DateTimeOffset.UtcNow };
        using var first = await Send(caller, HttpMethod.Post, "/api/health-readings", body, admin.AccessToken);
        Assert.Equal(202, (int)first.StatusCode);
        using var second = await Send(caller, HttpMethod.Post, "/api/health-readings", body, admin.AccessToken);
        await Problem(second, 429);
        Assert.Equal("60", second.Headers.GetValues("Retry-After").Single());
    }

    [Fact]
    public async Task ProductionAcceptsForwardedHttpsOnlyFromTrustedProxyAndLeavesProbesAvailable()
    {
        await using var production = new FleetOpsTestApplication(connection, "Production").WithWebHostBuilder(builder =>
            builder.ConfigureAppConfiguration((_, config) => config.AddInMemoryCollection(new Dictionary<string, string?>
            { ["ReverseProxy:KnownProxies:0"] = "203.0.113.10" })));
        using var caller = production.CreateClient(new WebApplicationFactoryClientOptions { AllowAutoRedirect = false });
        foreach (var source in new[] { "203.0.113.10", "203.0.113.11" })
        {
            var context = await production.Server.SendAsync(context =>
            {
                context.Connection.RemoteIpAddress = System.Net.IPAddress.Parse(source);
                context.Request.Method = "GET";
                context.Request.Scheme = "http";
                context.Request.Path = "/api/assets";
                context.Request.Headers["X-Forwarded-Proto"] = "https";
            });
            Assert.Equal(source.EndsWith(".10") ? 401 : 400, context.Response.StatusCode);
        }
        using var live = await caller.GetAsync("/health/live"); Assert.Equal(200, (int)live.StatusCode);
        using var ready = await caller.GetAsync("/health/ready"); Assert.Equal(200, (int)ready.StatusCode);
    }

    private sealed class RejectingQueue : IHealthReadingQueue
    {
        public bool TryEnqueue(EquipmentReading reading) => false;
        public void Complete() { }
        public async IAsyncEnumerable<EquipmentReading> ReadAllAsync([EnumeratorCancellation] CancellationToken token)
        { await Task.Delay(Timeout.Infinite, token); yield break; }
    }
}
