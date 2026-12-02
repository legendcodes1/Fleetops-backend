using FleetOps.Api.Health;
using FleetOps.Application.Interfaces;
using FleetOps.Application.Models;
using FleetOps.Domain.Entities;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;

namespace FleetOps.Api.Tests;

public sealed class HealthQueueTests
{
    private static EquipmentReading Reading() => new(Guid.NewGuid(), 95, 8, DateTimeOffset.UtcNow, DateTimeOffset.UtcNow, "test");
    [Fact]
    public async Task BoundedQueueRejectsOverflowPreservesAcceptedItemAndCompletes()
    {
        var queue = new HealthReadingQueue(Options.Create(new HealthReadingOptions { Capacity = 1 }));
        var first = Reading();
        Assert.True(queue.TryEnqueue(first)); Assert.False(queue.TryEnqueue(Reading()));
        queue.Complete(); Assert.False(queue.TryEnqueue(Reading()));
        var items = new List<EquipmentReading>();
        await foreach (var reading in queue.ReadAllAsync(CancellationToken.None)) items.Add(reading);
        Assert.Same(first, Assert.Single(items));
    }

    [Fact]
    public async Task WaitingReaderHonorsCancellation()
    {
        var queue = new HealthReadingQueue(Options.Create(new HealthReadingOptions()));
        using var stop = new CancellationTokenSource();
        await using var reader = queue.ReadAllAsync(stop.Token).GetAsyncEnumerator();
        var waiting = reader.MoveNextAsync().AsTask();
        stop.Cancel();
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => waiting);
    }

    [Fact]
    public async Task WorkerRetriesThenContinuesAfterExhaustedFailureAndStopsCleanly()
    {
        var options = Options.Create(new HealthReadingOptions { RetryCount = 1 });
        var queue = new HealthReadingQueue(options);
        var store = new FaultingStore();
        await using var services = new ServiceCollection().AddScoped<IHealthReadingStore>(_ => store).BuildServiceProvider();
        var state = new HealthWorkerState();
        using var worker = new HealthReadingWorker(queue, services.GetRequiredService<IServiceScopeFactory>(), options, state,
            NullLogger<HealthReadingWorker>.Instance);
        var failing = Reading(); store.FailingId = failing.Id;
        Assert.True(queue.TryEnqueue(failing)); Assert.True(queue.TryEnqueue(Reading()));
        await worker.StartAsync(CancellationToken.None);
        await store.Success.Task.WaitAsync(TimeSpan.FromSeconds(5));
        Assert.Equal(2, store.Failures); Assert.True(state.IsRunning);
        await worker.StopAsync(CancellationToken.None);
        Assert.False(state.IsRunning); Assert.False(queue.TryEnqueue(Reading()));
    }

    // Only failure scheduling is substituted here; SQL behavior is tested by the HTTP/SQL suites.
    private sealed class FaultingStore : IHealthReadingStore
    {
        public Guid FailingId { get; set; }
        public int Failures { get; private set; }
        public TaskCompletionSource Success { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);
        public Task SaveAsync(EquipmentReading reading, IReadOnlyList<EquipmentAlert> alerts, CancellationToken token)
        {
            if (reading.Id == FailingId) { Failures++; throw new InvalidOperationException("Simulated persistence failure"); }
            Success.TrySetResult(); return Task.CompletedTask;
        }
        public Task<bool> AssetExistsAsync(Guid assetId, CancellationToken token) => throw new NotSupportedException();
        public Task<EquipmentReading?> GetAsync(Guid id, CancellationToken token) => throw new NotSupportedException();
        public Task<PagedResult<EquipmentAlert>> ListAlertsAsync(Guid? assetId, int page, int pageSize, CancellationToken token) => throw new NotSupportedException();
    }
}
