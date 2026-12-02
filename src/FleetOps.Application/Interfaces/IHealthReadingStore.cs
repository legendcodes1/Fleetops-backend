using FleetOps.Application.Models;
using FleetOps.Domain.Entities;

namespace FleetOps.Application.Interfaces;

public interface IHealthReadingStore
{
    Task<bool> AssetExistsAsync(Guid assetId, CancellationToken token);
    Task SaveAsync(EquipmentReading reading, IReadOnlyList<EquipmentAlert> alerts, CancellationToken token);
    Task<EquipmentReading?> GetAsync(Guid id, CancellationToken token);
    Task<PagedResult<EquipmentAlert>> ListAlertsAsync(Guid? assetId, int page, int pageSize, CancellationToken token);
}

public interface IHealthReadingQueue
{
    bool TryEnqueue(EquipmentReading reading);
    IAsyncEnumerable<EquipmentReading> ReadAllAsync(CancellationToken token);
    void Complete();
}
