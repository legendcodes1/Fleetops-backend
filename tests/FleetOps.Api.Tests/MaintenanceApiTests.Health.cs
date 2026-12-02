using Microsoft.EntityFrameworkCore;

namespace FleetOps.Api.Tests;

public sealed partial class MaintenanceApiTests
{
    [Fact]
    public async Task QueuedReadingPersistsAlertsAndAuditsThroughHostedWorker()
    {
        var asset = await Asset();
        using var response = await Send(HttpMethod.Post, "/api/health-readings", new
        { assetId = asset.Id, temperature = 95.5, vibration = 8.2, recordedAt = DateTimeOffset.UtcNow });
        Assert.Equal(202, (int)response.StatusCode);
        var receipt = await Json(response);
        Assert.False(receipt.GetProperty("durable").GetBoolean());
        var id = receipt.GetProperty("id").GetGuid();
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(10));
        while (true)
        {
            await using var check = Db();
            if (await check.EquipmentReadings.AnyAsync(r => r.Id == id, timeout.Token)) break;
            await Task.Delay(25, timeout.Token);
        }
        using var stored = await client.GetAsync(response.Headers.Location);
        Assert.Equal(200, (int)stored.StatusCode);
        Assert.Equal(95.5, (await Json(stored)).GetProperty("temperature").GetDouble());
        using var alerts = await client.GetAsync($"/api/equipment-alerts?assetId={asset.Id}&pageSize=1");
        Assert.Equal(200, (int)alerts.StatusCode);
        var page = await Json(alerts);
        Assert.Equal(2, page.GetProperty("totalCount").GetInt32());
        Assert.Equal(1, page.GetProperty("items").GetArrayLength());
        await using var db = Db();
        Assert.Equal(2, await db.EquipmentAlerts.CountAsync());
        Assert.Equal(3, await db.AuditLogs.CountAsync(a => a.EntityType == "EquipmentReading" || a.EntityType == "EquipmentAlert"));
    }

    [Fact]
    public async Task InvalidAndMissingAssetReadingsAreNotEnqueued()
    {
        var asset = await Asset();
        using var invalid = await Send(HttpMethod.Post, "/api/health-readings", new
        { assetId = asset.Id, temperature = 300, vibration = 0, recordedAt = DateTimeOffset.UtcNow });
        await Problem(invalid, 400);
        using var missingField = await Send(HttpMethod.Post, "/api/health-readings", new
        { assetId = asset.Id, vibration = 0, recordedAt = DateTimeOffset.UtcNow });
        await Problem(missingField, 400);
        using var missingAsset = await Send(HttpMethod.Post, "/api/health-readings", new
        { assetId = Guid.NewGuid(), temperature = 50, vibration = 0, recordedAt = DateTimeOffset.UtcNow });
        await Problem(missingAsset, 404);
        using var invalidPage = await client.GetAsync("/api/equipment-alerts?pageSize=101");
        await Problem(invalidPage, 400);
        await using var db = Db(); Assert.Empty(await db.EquipmentReadings.ToListAsync());
    }

    [Fact]
    public async Task AnonymousHealthProbesAreMinimalAndReadinessDetectsMissingSchema()
    {
        using var anonymous = app.CreateClient();
        using var live = await anonymous.GetAsync("/health/live");
        Assert.Equal(200, (int)live.StatusCode);
        using var ready = await anonymous.GetAsync("/health/ready");
        Assert.Equal(200, (int)ready.StatusCode);
        await using (var db = Db()) await db.Database.ExecuteSqlRawAsync("DROP TABLE EquipmentAlerts; DROP TABLE EquipmentReadings;");
        using var broken = await anonymous.GetAsync("/health/ready");
        Assert.Equal(503, (int)broken.StatusCode);
        Assert.Equal("Unhealthy", await broken.Content.ReadAsStringAsync());
        using var stillLive = await anonymous.GetAsync("/health/live");
        Assert.Equal(200, (int)stillLive.StatusCode);
    }
}
