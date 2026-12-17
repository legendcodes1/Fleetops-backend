using FleetOps.Application.Security;
using FleetOps.Infrastructure.Identity;
using Microsoft.AspNetCore.Authentication.BearerToken;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.Identity;
using System.Threading.RateLimiting;
using Microsoft.Extensions.Options;
using FleetOps.Api.Health;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using Microsoft.AspNetCore.DataProtection.KeyManagement;

namespace FleetOps.Api.Security;

public static class SecurityConfiguration
{
    public static void AddFleetOpsSecurity(this IServiceCollection services, IConfiguration configuration)
    {
        services.AddHttpContextAccessor();
        services.AddScoped<ICurrentActor, HttpCurrentActor>();
        services.AddScoped<IUserAdministration, UserAdministration>();
        services.AddAuthentication(IdentityConstants.BearerScheme).AddBearerToken(IdentityConstants.BearerScheme, options =>
        {
            options.BearerTokenExpiration = TimeSpan.FromMinutes(15);
            options.RefreshTokenExpiration = TimeSpan.FromHours(24);
        });
        services.AddIdentityCore<FleetOpsUser>(options =>
        {
            options.User.RequireUniqueEmail = true;
            options.Password.RequiredLength = 12;
            options.Password.RequiredUniqueChars = 4;
            options.Lockout.MaxFailedAccessAttempts = 5;
            options.Lockout.DefaultLockoutTimeSpan = TimeSpan.FromMinutes(5);
        }).AddRoles<IdentityRole<Guid>>()
          .AddEntityFrameworkStores<FleetOps.Infrastructure.Persistence.FleetOpsDbContext>()
          .AddSignInManager()
          .AddDefaultTokenProviders();
        services.AddScoped<IUserClaimsPrincipalFactory<FleetOpsUser>, FleetOpsClaimsFactory>();
        var protection = services.AddDataProtection().SetApplicationName("FleetOps");
        if (configuration["DataProtection:KeysPath"] is { Length: > 0 } path)
            protection.PersistKeysToFileSystem(new DirectoryInfo(path));
        ConfigureCertificateProtection(protection, configuration);
        services.AddAuthorization(options =>
        {
            var staff = new AuthorizationPolicyBuilder(IdentityConstants.BearerScheme)
                .RequireAuthenticatedUser().RequireRole(Roles.All).Build();
            options.DefaultPolicy = staff;
            options.FallbackPolicy = staff;
            options.AddPolicy(Policies.Staff, staff);
            options.AddPolicy(Policies.Administrator, p => p.RequireAuthenticatedUser().RequireRole(Roles.Administrator));
            options.AddPolicy(Policies.Operations, p => p.RequireAuthenticatedUser().RequireRole(Roles.Administrator, Roles.Supervisor));
        });
        services.AddRateLimiter(options =>
        {
            options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
            options.OnRejected = async (context, token) =>
            {
                context.HttpContext.Response.Headers.RetryAfter = "60";
                await Results.Problem(statusCode: 429, title: "Too many requests").ExecuteAsync(context.HttpContext);
            };
            options.AddPolicy("health-readings", context => RateLimitPartition.GetFixedWindowLimiter(
                context.User.FindFirstValue(ClaimTypes.NameIdentifier) ?? context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
                _ => new FixedWindowRateLimiterOptions
                {
                    PermitLimit = context.RequestServices.GetRequiredService<IOptions<HealthReadingOptions>>().Value.RequestsPerMinute,
                    Window = TimeSpan.FromMinutes(1), QueueLimit = 0
                }));
            options.AddPolicy("credentials", context => RateLimitPartition.GetFixedWindowLimiter(
                context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
                _ => new FixedWindowRateLimiterOptions { PermitLimit = 20, Window = TimeSpan.FromMinutes(1), QueueLimit = 0 }));
        });
    }

    private static void ConfigureCertificateProtection(IDataProtectionBuilder protection, IConfiguration configuration)
    {
        var path = configuration["DataProtection:CertificatePath"];
        var password = configuration["DataProtection:CertificatePassword"];
        var retainedSection = configuration.GetSection("DataProtection:DecryptionCertificates");
        var retained = retainedSection.GetChildren().ToArray();
        if (path is null && password is null && !retainedSection.Exists()) return;
        if (string.IsNullOrWhiteSpace(path))
            throw new InvalidOperationException("DataProtection:CertificatePath is required when certificate configuration is supplied.");
        if (retainedSection.Value is not null)
            throw new InvalidOperationException("DataProtection:DecryptionCertificates must be a list of certificate settings.");

        var loaded = new List<X509Certificate2>();
        try
        {
            loaded.Add(LoadCertificate(path, password, "DataProtection:CertificatePath"));
            foreach (var entry in retained)
            {
                var retainedPath = entry["CertificatePath"];
                var setting = $"DataProtection:DecryptionCertificates:{entry.Key}:CertificatePath";
                if (string.IsNullOrWhiteSpace(retainedPath))
                    throw new InvalidOperationException($"{setting} is required.");
                loaded.Add(LoadCertificate(retainedPath, entry["CertificatePassword"], setting));
            }

            var certificates = new ProtectionCertificates(loaded.ToArray());
            protection.ProtectKeysWithCertificate(certificates.All[0]);
            protection.UnprotectKeysWithAnyCertificate(certificates.All);
            // Factory registration makes the container own disposal. Startup/options validation
            // resolves the owner even before the first request creates a Data Protection key.
            protection.Services.AddSingleton(_ => certificates);
            protection.Services.AddOptions<KeyManagementOptions>()
                .Validate<ProtectionCertificates>((_, owner) => owner.All.All(c => c.HasPrivateKey),
                    "Data Protection certificates must retain their private keys for the application lifetime.")
                .ValidateOnStart();
        }
        catch
        {
            foreach (var certificate in loaded) certificate.Dispose();
            throw;
        }
    }

    private static X509Certificate2 LoadCertificate(string path, string? password, string setting)
    {
        X509Certificate2? certificate = null;
        try
        {
            certificate = X509CertificateLoader.LoadPkcs12FromFile(path, password, X509KeyStorageFlags.EphemeralKeySet);
            using var privateKey = certificate.GetRSAPrivateKey();
            using var publicKey = certificate.GetRSAPublicKey();
            if (!certificate.HasPrivateKey || privateKey is null || publicKey is null)
                throw new CryptographicException();
            // HasPrivateKey alone does not establish that the key can actually decrypt.
            var probe = RandomNumberGenerator.GetBytes(32);
            byte[]? decrypted = null;
            try
            {
                var encrypted = publicKey.Encrypt(probe, RSAEncryptionPadding.Pkcs1);
                decrypted = privateKey.Decrypt(encrypted, RSAEncryptionPadding.Pkcs1);
                if (!CryptographicOperations.FixedTimeEquals(probe, decrypted)) throw new CryptographicException();
            }
            finally
            {
                CryptographicOperations.ZeroMemory(probe);
                if (decrypted is not null) CryptographicOperations.ZeroMemory(decrypted);
            }
            return certificate;
        }
        catch (Exception error) when (error is CryptographicException or IOException or UnauthorizedAccessException
            or ArgumentException or NotSupportedException or System.Security.SecurityException)
        {
            certificate?.Dispose();
            // Do not attach loader exceptions or configuration values: startup logs include ToString().
            throw new InvalidOperationException($"Unable to use {setting}. Supply a readable PKCS#12/PFX file, its correct password if protected, and an accessible RSA private key.");
        }
        catch
        {
            certificate?.Dispose();
            throw;
        }
    }

    private sealed class ProtectionCertificates(X509Certificate2[] certificates) : IDisposable
    {
        public X509Certificate2[] All { get; } = certificates;
        public void Dispose()
        {
            foreach (var certificate in All) certificate.Dispose();
        }
    }
}
