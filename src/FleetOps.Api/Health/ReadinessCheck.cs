using FleetOps.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Diagnostics.HealthChecks;

namespace FleetOps.Api.Health;

public sealed class ReadinessCheck(IServiceScopeFactory scopes, HealthWorkerState worker) : IHealthCheck
{
    public async Task<HealthCheckResult> CheckHealthAsync(HealthCheckContext context, CancellationToken cancellationToken = default)
    {
        if (!worker.IsRunning) return HealthCheckResult.Unhealthy();
        try
        {
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
            timeout.CancelAfter(TimeSpan.FromSeconds(3));
            await using var scope = scopes.CreateAsyncScope();
            var db = scope.ServiceProvider.GetRequiredService<FleetOpsDbContext>();
            db.Database.SetCommandTimeout(3);
            // A schema-aware read detects a missing Phase 6 migration, not just an open TCP port.
            await db.EquipmentReadings.AsNoTracking().Select(r => r.Id).Take(1).ToListAsync(timeout.Token);
            return HealthCheckResult.Healthy();
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested) { throw; }
        catch { return HealthCheckResult.Unhealthy(); }
    }
}
