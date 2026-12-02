using FleetOps.Application.Exceptions;
using FleetOps.Application.Interfaces;
using FleetOps.Application.Models;
using FleetOps.Application.Security;
using FleetOps.Domain.Entities;

namespace FleetOps.Application.Services;

public sealed class HealthQueueFullException() : Exception("The health reading queue is full or stopping. Retry later.");

public sealed class HealthReadingService(IHealthReadingStore store, IHealthReadingQueue queue, ICurrentActor actor, TimeProvider clock)
{
    public async Task<Guid> SubmitAsync(Guid assetId, double temperature, double vibration, DateTimeOffset recordedAt, CancellationToken token)
    {
        Access.Require(actor, Roles.Administrator, Roles.Supervisor);
        var reading = new EquipmentReading(assetId, temperature, vibration, recordedAt, clock.GetUtcNow(), actor.UserId ?? "unknown");
        if (!await store.AssetExistsAsync(assetId, token)) throw new ResourceNotFoundException("Asset was not found.");
        token.ThrowIfCancellationRequested();
        if (!queue.TryEnqueue(reading)) throw new HealthQueueFullException();
        return reading.Id;
    }

    public async Task<EquipmentReading> GetAsync(Guid id, CancellationToken token)
    {
        Access.Require(actor, Roles.All);
        return await store.GetAsync(id, token) ?? throw new ResourceNotFoundException("Reading is not persisted yet or does not exist.");
    }

    public Task<PagedResult<EquipmentAlert>> ListAlertsAsync(Guid? assetId, int page, int pageSize, CancellationToken token)
    {
        Access.Require(actor, Roles.All);
        if (page is < 1 or > 1_000_000 || pageSize is < 1 or > 100 || assetId == Guid.Empty)
            throw new ArgumentException("Invalid asset filter or pagination. PageSize must be 1–100.");
        return store.ListAlertsAsync(assetId, page, pageSize, token);
    }
}
