using System.Diagnostics;
using System.Text.Json;
using FleetOps.Application.Models;
using FleetOps.Domain.Entities;
using FleetOps.Domain.Enums;
using FleetOps.Infrastructure.Persistence;
using FleetOps.Testing;
using Microsoft.EntityFrameworkCore;
using Testcontainers.MsSql;
using Microsoft.Extensions.Logging.Abstractions;

// Deliberately accepts no connection string. Never benchmark against the development database.
await using var container = new MsSqlBuilder(SqlTestDefaults.Image).WithLogger(NullLogger.Instance).Build();
await container.StartAsync();
await using var database = await SqlTestDatabase.CreateAsync(container.GetConnectionString());
await using (var db = database.CreateContext())
{
    var assets = Enumerable.Range(0, 10000).Select(i =>
    {
        var asset = new Asset($"Asset {i:D5}", $"BENCH-{i:D5}");
        if (i % 3 == 0) asset.SendToMaintenance();
        return asset;
    }).ToArray();
    db.Assets.AddRange(assets);
    await db.SaveChangesAsync();
}

async Task<object> Measure(string name, Func<Task<int>> query)
{
    for (var i = 0; i < 5; i++) await query();
    var timings = new List<double>();
    var rows = 0;
    for (var i = 0; i < 30; i++)
    {
        var started = Stopwatch.GetTimestamp(); rows = await query();
        timings.Add(Stopwatch.GetElapsedTime(started).TotalMilliseconds);
    }
    timings.Sort();
    return new { name, samples = timings.Count, rows, medianMs = timings[15], p95Ms = timings[28] };
}

async Task<int> FilteredPage()
{
    await using var db = database.CreateContext();
    return (await db.Assets.AsNoTracking().Where(a => a.Status == AssetStatus.Maintenance)
        .OrderBy(a => a.Name).ThenBy(a => a.Id).Skip(2000).Take(20).Select(a => new { a.Id, a.Name }).ToListAsync()).Count;
}

var results = new List<object>();
results.Add(await Measure("unbounded-tracked-entity-baseline", async () =>
{
    await using var db = database.CreateContext(); return (await db.Assets.ToListAsync()).Count;
}));
results.Add(await Measure("paged-projected-repository-with-total-count", async () =>
{
    await using var db = database.CreateContext(); return (await new EfAssetRepository(db).GetAllAsync(new AssetQuery(PageSize: 20))).Items.Count;
}));
results.Add(await Measure("filtered-page-with-status-name-id-index", FilteredPage));
await using (var db = database.CreateContext())
{
    SqlTestDatabase.RequireOwnedDatabase(new Microsoft.Data.SqlClient.SqlConnectionStringBuilder(database.ConnectionString).InitialCatalog);
    await db.Database.ExecuteSqlRawAsync("DROP INDEX IX_Assets_Status_Name_Id ON Assets;");
}
results.Add(await Measure("same-filtered-page-without-status-name-id-index", FilteredPage));
Console.WriteLine(JsonSerializer.Serialize(new
{
    measuredAt = DateTimeOffset.UtcNow, runtime = Environment.Version.ToString(),
    os = System.Runtime.InteropServices.RuntimeInformation.OSDescription,
    sqlImage = SqlTestDefaults.Image, seededAssets = 10000, warmups = 5, results
}, new JsonSerializerOptions { WriteIndented = true }));
