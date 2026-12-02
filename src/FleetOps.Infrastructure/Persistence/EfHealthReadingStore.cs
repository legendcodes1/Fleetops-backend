using FleetOps.Application.Interfaces;
using FleetOps.Application.Models;
using FleetOps.Domain.Entities;
using Microsoft.EntityFrameworkCore;

namespace FleetOps.Infrastructure.Persistence;

public sealed class EfHealthReadingStore(FleetOpsDbContext db) : IHealthReadingStore
{
    public Task<bool> AssetExistsAsync(Guid assetId, CancellationToken token) => db.Assets.AnyAsync(a => a.Id == assetId, token);
    public async Task SaveAsync(EquipmentReading reading, IReadOnlyList<EquipmentAlert> alerts, CancellationToken token)
    {
        // A retry after an ambiguous commit must not generate duplicate readings or alerts.
        if (await db.EquipmentReadings.AnyAsync(r => r.Id == reading.Id, token)) return;
        db.EquipmentReadings.Add(reading);
        db.EquipmentAlerts.AddRange(alerts);
        await db.SaveChangesAsync(token);
    }
    public Task<EquipmentReading?> GetAsync(Guid id, CancellationToken token) =>
        db.EquipmentReadings.AsNoTracking().SingleOrDefaultAsync(r => r.Id == id, token);
    public async Task<PagedResult<EquipmentAlert>> ListAlertsAsync(Guid? assetId, int page, int pageSize, CancellationToken token)
    {
        var query = db.EquipmentAlerts.AsNoTracking();
        if (assetId.HasValue) query = query.Where(a => a.AssetId == assetId);
        var count = await query.CountAsync(token);
        var items = await query.OrderByDescending(a => a.RecordedAt).ThenBy(a => a.Id)
            .Skip((page - 1) * pageSize).Take(pageSize).ToListAsync(token);
        return new(items, page, pageSize, count);
    }
}
