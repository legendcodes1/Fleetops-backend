using FleetOps.Application.Interfaces;
using Microsoft.Extensions.Options;

namespace FleetOps.Api.Health;

public sealed class HealthWorkerState
{
    private int running;
    public bool IsRunning => Volatile.Read(ref running) == 1;
    public void SetRunning(bool value) => Volatile.Write(ref running, value ? 1 : 0);
}

public sealed class HealthReadingWorker(IHealthReadingQueue queue, IServiceScopeFactory scopes,
    IOptions<HealthReadingOptions> options, HealthWorkerState state, ILogger<HealthReadingWorker> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        state.SetRunning(true);
        try
        {
            await foreach (var reading in queue.ReadAllAsync(stoppingToken))
            {
                var alerts = reading.Evaluate(options.Value.TemperatureThreshold, options.Value.VibrationThreshold);
                for (var attempt = 0; ; attempt++)
                {
                    try
                    {
                        await using var scope = scopes.CreateAsyncScope();
                        await scope.ServiceProvider.GetRequiredService<IHealthReadingStore>().SaveAsync(reading, alerts, stoppingToken);
                        logger.LogInformation("Processed health reading {ReadingId} for asset {AssetId}; alerts={AlertCount}", reading.Id, reading.AssetId, alerts.Count);
                        break;
                    }
                    catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested) { throw; }
                    catch (Exception error)
                    {
                        // Log identifiers only: database exception messages can contain submitted data.
                        logger.LogWarning("Health reading {ReadingId} attempt {Attempt} failed ({ErrorType})", reading.Id, attempt + 1, error.GetType().Name);
                        if (attempt >= options.Value.RetryCount)
                        {
                            logger.LogError("Discarded health reading {ReadingId} after bounded retries; no durable queue is configured", reading.Id);
                            break;
                        }
                        await Task.Delay(TimeSpan.FromMilliseconds(200 * (attempt + 1)), stoppingToken);
                    }
                }
            }
        }
        catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested) { }
        finally { state.SetRunning(false); queue.Complete(); }
    }

    public override Task StopAsync(CancellationToken cancellationToken)
    {
        queue.Complete();
        return base.StopAsync(cancellationToken);
    }
}
