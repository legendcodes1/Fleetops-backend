using System.Threading.Channels;
using FleetOps.Application.Interfaces;
using FleetOps.Domain.Entities;
using Microsoft.Extensions.Options;

namespace FleetOps.Api.Health;

public sealed class HealthReadingQueue(IOptions<HealthReadingOptions> options) : IHealthReadingQueue
{
    private readonly Channel<EquipmentReading> channel = Channel.CreateBounded<EquipmentReading>(new BoundedChannelOptions(options.Value.Capacity)
    { FullMode = BoundedChannelFullMode.Wait, SingleReader = true, SingleWriter = false, AllowSynchronousContinuations = false });
    public bool TryEnqueue(EquipmentReading reading) => channel.Writer.TryWrite(reading);
    public IAsyncEnumerable<EquipmentReading> ReadAllAsync(CancellationToken token) => channel.Reader.ReadAllAsync(token);
    public void Complete() => channel.Writer.TryComplete();
}
