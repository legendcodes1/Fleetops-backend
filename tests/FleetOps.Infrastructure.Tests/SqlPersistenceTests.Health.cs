using FleetOps.Domain.Entities;
using FleetOps.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;

namespace FleetOps.Infrastructure.Tests;

public sealed partial class SqlPersistenceTests
{
    [Fact]
    public async Task RetryingCommittedReadingDoesNotDuplicateAlertsOrAudits()
    {
        Guid assetId;
        await using (var db = Context())
        {
            var asset = new Asset("Sensor", "SENSOR-1"); db.Add(asset); await db.SaveChangesAsync(); assetId = asset.Id;
        }
        var reading = new EquipmentReading(assetId, 95, 8, DateTimeOffset.UtcNow, DateTimeOffset.UtcNow, "submitter");
        var alerts = reading.Evaluate(90, 7.1);
        for (var attempt = 0; attempt < 2; attempt++)
        {
            await using var db = Context();
            await new EfHealthReadingStore(db).SaveAsync(reading, alerts, CancellationToken.None);
        }
        await using var check = Context();
        Assert.Single(await check.EquipmentReadings.ToListAsync()); Assert.Equal(2, await check.EquipmentAlerts.CountAsync());
        Assert.Equal(4, await check.AuditLogs.CountAsync());
        Assert.Equal("submitter", (await check.EquipmentReadings.SingleAsync()).SubmittedBy);
    }

    [Fact]
    public async Task ReadingAndAlertFailureRollsBackTogether()
    {
        await using var db = Context();
        var asset = new Asset("Sensor", "SENSOR-1"); db.Add(asset); await db.SaveChangesAsync();
        var reading = new EquipmentReading(asset.Id, 95, 8, DateTimeOffset.UtcNow, DateTimeOffset.UtcNow, "submitter");
        var alerts = reading.Evaluate(90, 7.1);
        db.Add(reading); db.AddRange(alerts);
        db.Entry(alerts[0]).Property(a => a.Threshold).CurrentValue = 2000; // Force real SQL constraint failure.
        await Assert.ThrowsAsync<DbUpdateException>(() => db.SaveChangesAsync());
        await using var check = Context();
        Assert.Empty(await check.EquipmentReadings.ToListAsync()); Assert.Empty(await check.EquipmentAlerts.ToListAsync());
        Assert.Single(await check.AuditLogs.ToListAsync());
    }
}
