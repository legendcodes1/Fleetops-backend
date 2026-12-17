
using FleetOps.Api.Errors;
using FleetOps.Application.Interfaces;
using FleetOps.Application.Services;
using FleetOps.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.OpenApi;
using FleetOps.Api.Security;
using FleetOps.Infrastructure.Identity;
using Microsoft.AspNetCore.Identity;

using Scalar.AspNetCore;
using FleetOps.Api.Health;
using FleetOps.Api.Http;
using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.AspNetCore.HttpOverrides;

var builder = WebApplication.CreateBuilder(args);
if (args.Contains("--recover-local-admin"))
{
    Environment.ExitCode = await FleetOps.Api.LocalAdministratorRecoveryCommand.RunAsync(builder, args);
    return;
}
builder.Logging.AddJsonConsole(options => { options.IncludeScopes = true; options.TimestampFormat = "O"; });
builder.Services.AddSingleton(TimeProvider.System);
builder.Services.AddOptions<HealthReadingOptions>().BindConfiguration("HealthReadings")
    .Validate(o => o.Capacity is >= 1 and <= 10000 && o.RetryCount is >= 0 and <= 5 && o.RequestsPerMinute is >= 1 and <= 1000,
        "Health reading capacity, retry count, or rate limit is invalid.")
    .Validate(o => double.IsFinite(o.TemperatureThreshold) && o.TemperatureThreshold is >= -100 and <= 250 &&
        double.IsFinite(o.VibrationThreshold) && o.VibrationThreshold is >= 0 and <= 1000, "Health thresholds are invalid.")
    .ValidateOnStart();
builder.Services.AddSingleton<IHealthReadingQueue, HealthReadingQueue>();
builder.Services.AddSingleton<HealthWorkerState>();
builder.Services.AddHostedService<HealthReadingWorker>();
builder.Services.AddScoped<IHealthReadingStore, EfHealthReadingStore>();
builder.Services.AddScoped<HealthReadingService>();
builder.Services.AddHealthChecks().AddCheck<ReadinessCheck>("database-and-worker", tags: ["ready"], timeout: TimeSpan.FromSeconds(5));
builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    options.ForwardLimit = 1;
    foreach (var address in builder.Configuration.GetSection("ReverseProxy:KnownProxies").Get<string[]>() ?? [])
        options.KnownProxies.Add(System.Net.IPAddress.Parse(address));
    foreach (var network in builder.Configuration.GetSection("ReverseProxy:KnownNetworks").Get<string[]>() ?? [])
        options.KnownIPNetworks.Add(System.Net.IPNetwork.Parse(network));
});

builder.Services.AddControllers();
builder.Services.AddFleetOpsSecurity(builder.Configuration);
builder.Services.AddOpenApi(options => options.AddOperationTransformer((operation, context, token) =>
{
    if (context.Description.RelativePath is { } route && route.Contains("{id}")
        && (route.StartsWith("api/assets") || route.StartsWith("api/work-orders") || route.StartsWith("api/technicians"))
        && context.Description.HttpMethod is "PUT" or "DELETE" or "POST")
    {
        operation.Parameters ??= [];
        operation.Parameters.Add(new OpenApiParameter
        {
            Name = "If-Match", In = ParameterLocation.Header, Required = true,
            Description = "One strong quoted ETag from the latest GET. Missing: 428; malformed: 400; stale: 412.",
            Schema = new OpenApiSchema { Type = JsonSchemaType.String }
        });
    }
    return Task.CompletedTask;
}));
builder.Services.AddOpenApi(options => options.AddDocumentTransformer<BearerDocumentTransformer>());
builder.Services.AddProblemDetails();
builder.Services.AddExceptionHandler<ApiExceptionHandler>();
builder.Services.AddScoped<IAssetService, AssetService>();
builder.Services.AddScoped<IMaintenanceService, MaintenanceService>();
builder.Services.AddScoped<IMaintenanceStore, EfMaintenanceStore>();
builder.Services.AddDbContext<FleetOpsDbContext>((services, options) =>
    options.UseSqlServer(RequiredConnection(services.GetRequiredService<IConfiguration>())));
builder.Services.AddScoped<IAssetRepository, EfAssetRepository>();

var app = builder.Build();
_ = RequiredConnection(app.Configuration);
if (args.Contains("--bootstrap-admin"))
{
    try
    {
        await using var scope = app.Services.CreateAsyncScope();
        var created = await IdentityBootstrap.CreateAdministratorAsync(scope.ServiceProvider,
            app.Configuration["BootstrapAdmin:Email"] ?? "", app.Configuration["BootstrapAdmin:Password"] ?? "");
        Console.WriteLine(created ? "Administrator created." : "An administrator already exists; no account changed.");
    }
    catch (ArgumentException error)
    {
        Console.Error.WriteLine("Administrator was not created. " + error.Message);
        Environment.ExitCode = 1;
    }
    catch (FleetOps.Application.Exceptions.PersistenceConflictException)
    {
        Console.Error.WriteLine("Administrator was not created because the account already exists or changed concurrently.");
        Environment.ExitCode = 1;
    }
    return;
}
if (args.Contains("--initialize-database"))
{
    if (!app.Environment.IsDevelopment())
        throw new InvalidOperationException("Database initialization is only available in Development.");
    await using var scope = app.Services.CreateAsyncScope();
    var db = scope.ServiceProvider.GetRequiredService<FleetOpsDbContext>();
    await db.Database.MigrateAsync();
    await DevelopmentSeeder.SeedAsync(db);
    return;
}
app.UseForwardedHeaders();
app.UseMiddleware<RequestLoggingMiddleware>();
app.UseExceptionHandler();
app.UseStatusCodePages();

if (app.Environment.IsDevelopment())
{
    app.MapOpenApi().AllowAnonymous();
    app.MapScalarApiReference().AllowAnonymous();
}

if (!app.Environment.IsDevelopment())
{
    app.UseWhen(context => context.Request.Path != "/health/live" && context.Request.Path != "/health/ready", secure =>
    {
        secure.UseHsts();
        secure.UseHttpsRedirection();
        secure.Use(async (context, next) =>
        {
            if (!context.Request.IsHttps)
            {
                await Results.Problem(statusCode: 400, title: "HTTPS is required.").ExecuteAsync(context);
                return;
            }
            await next(context);
        });
    });
}

app.UseAuthentication();
app.UseRateLimiter();
app.UseMiddleware<ValidateSessionMiddleware>();
app.UseAuthorization();
app.MapControllers();
app.MapHealthChecks("/health/live", new HealthCheckOptions { Predicate = _ => false }).AllowAnonymous();
app.MapHealthChecks("/health/ready", new HealthCheckOptions { Predicate = c => c.Tags.Contains("ready") }).AllowAnonymous();

app.Run();

static string RequiredConnection(IConfiguration configuration) => configuration.GetConnectionString("FleetOps")
    ?? throw new InvalidOperationException("Configure ConnectionStrings__FleetOps before starting FleetOps.");

public partial class Program { }
