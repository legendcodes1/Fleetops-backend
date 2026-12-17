using System.Security.Claims;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Xml.Linq;
using FleetOps.Api.Security;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.BearerToken;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.DataProtection.KeyManagement;
using Microsoft.AspNetCore.Identity;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Options;

namespace FleetOps.Api.Tests;

public sealed class DataProtectionCertificateTests : IDisposable
{
    private readonly string directory = Path.Combine(Path.GetTempPath(), "FleetOps-CertificateTests-" + Guid.NewGuid().ToString("N"));
    private readonly string password = Convert.ToBase64String(RandomNumberGenerator.GetBytes(32));

    public DataProtectionCertificateTests() => Directory.CreateDirectory(directory);

    [Fact]
    public void Encrypted_keys_and_both_opaque_tokens_survive_provider_restart()
    {
        var settings = Settings(CreateCertificate());
        string access, refresh;
        using (var first = Provider(settings))
        {
            Assert.Equal("FleetOps", first.GetRequiredService<IOptions<DataProtectionOptions>>().Value.ApplicationDiscriminator);
            var options = Tokens(first);
            Assert.Equal(TimeSpan.FromMinutes(15), options.BearerTokenExpiration);
            Assert.Equal(TimeSpan.FromHours(24), options.RefreshTokenExpiration);
            access = options.BearerTokenProtector.Protect(Ticket());
            refresh = options.RefreshTokenProtector.Protect(Ticket());
        }
        var files = Directory.GetFiles(Path.Combine(directory, "keys"), "key-*.xml");
        Assert.NotEmpty(files);
        foreach (var file in files)
        {
            var xml = XDocument.Load(file);
            Assert.Contains(xml.Descendants(), x => x.Name.LocalName == "EncryptedData");
            Assert.DoesNotContain(xml.Descendants(), x => x.Name.LocalName == "masterKey");
        }
        using var restarted = Provider(settings);
        Assert.Equal("certificate-test-user", Tokens(restarted).BearerTokenProtector.Unprotect(access)?.Principal.FindFirstValue(ClaimTypes.NameIdentifier));
        Assert.Equal("certificate-test-user", Tokens(restarted).RefreshTokenProtector.Unprotect(refresh)?.Principal.FindFirstValue(ClaimTypes.NameIdentifier));
        using var wrongCertificate = Provider(Settings(CreateCertificate()));
        Assert.Null(Tokens(wrongCertificate).BearerTokenProtector.Unprotect(access));
    }

    [Fact]
    public void Rotation_retains_old_decryption_and_encrypts_new_keys_with_new_certificate()
    {
        var oldPath = CreateCertificate();
        var newPath = CreateCertificate();
        string oldToken, newToken;
        using (var old = Provider(Settings(oldPath)))
        {
            CreateKey(old, -2);
            oldToken = Tokens(old).BearerTokenProtector.Protect(Ticket());
        }
        var oldFile = Directory.GetFiles(Path.Combine(directory, "keys"), "key-*.xml").Single();
        var oldXml = File.ReadAllText(oldFile);
        var rotatedSettings = Settings(newPath);
        rotatedSettings["DataProtection:DecryptionCertificates:0:CertificatePath"] = oldPath;
        rotatedSettings["DataProtection:DecryptionCertificates:0:CertificatePassword"] = password;
        using (var rotated = Provider(rotatedSettings))
        {
            CreateKey(rotated, -1);
            Assert.NotNull(Tokens(rotated).BearerTokenProtector.Unprotect(oldToken));
            newToken = Tokens(rotated).BearerTokenProtector.Protect(Ticket());
        }
        Assert.Equal(oldXml, File.ReadAllText(oldFile));
        using var newOnly = Provider(Settings(newPath));
        Assert.NotNull(Tokens(newOnly).BearerTokenProtector.Unprotect(newToken));
        Assert.Null(Tokens(newOnly).BearerTokenProtector.Unprotect(oldToken));
        using var oldOnly = Provider(Settings(oldPath));
        Assert.Null(Tokens(oldOnly).BearerTokenProtector.Unprotect(newToken));
    }

    [Fact]
    public void Absent_certificate_preserves_local_behavior_and_enabling_it_does_not_rewrite_old_keys()
    {
        string token;
        using (var local = Provider(Settings()))
        {
            CreateKey(local, -2);
            token = Tokens(local).RefreshTokenProtector.Protect(Ticket());
        }
        var oldFile = Directory.GetFiles(Path.Combine(directory, "keys"), "key-*.xml").Single();
        var oldXml = File.ReadAllText(oldFile);
        using var secured = Provider(Settings(CreateCertificate()));
        CreateKey(secured, -1);
        Assert.NotNull(Tokens(secured).RefreshTokenProtector.Unprotect(token));
        Tokens(secured).BearerTokenProtector.Protect(Ticket());
        Assert.Equal(oldXml, File.ReadAllText(oldFile));
        Assert.Contains(Directory.GetFiles(Path.Combine(directory, "keys"), "key-*.xml"),
            file => XDocument.Load(file).Descendants().Any(x => x.Name.LocalName == "EncryptedData"));
    }

    [Theory]
    [InlineData("missing")]
    [InlineData("malformed")]
    [InlineData("wrong-password")]
    [InlineData("public-only")]
    [InlineData("ecdsa")]
    [InlineData("directory")]
    public void Invalid_certificates_fail_clearly_without_exposing_passwords(string kind)
    {
        var path = Path.Combine(directory, "invalid.pfx");
        if (kind == "malformed") File.WriteAllText(path, "invalid certificate");
        if (kind is "wrong-password" or "public-only" or "ecdsa")
            path = CreateCertificate(publicOnly: kind == "public-only", ecdsa: kind == "ecdsa");
        if (kind == "directory") path = directory;
        var settings = Settings(path);
        if (kind == "wrong-password") settings["DataProtection:CertificatePassword"] = password + "wrong";
        var error = Assert.Throws<InvalidOperationException>(() => Provider(settings));
        Assert.Contains("DataProtection:CertificatePath", error.Message);
        Assert.Contains("accessible RSA private key", error.Message);
        Assert.Null(error.InnerException);
        Assert.False(error.ToString().Contains(password, StringComparison.Ordinal), "Certificate password was exposed.");
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("  ")]
    public void Password_without_valid_path_fails(string? path)
    {
        var settings = Settings();
        settings["DataProtection:CertificatePath"] = path;
        settings["DataProtection:CertificatePassword"] = password;
        Assert.Contains("CertificatePath is required", Assert.Throws<InvalidOperationException>(() => Provider(settings)).Message);
    }

    [Fact]
    public void Invalid_retained_certificate_fails_instead_of_silently_discarding_it()
    {
        var settings = Settings(CreateCertificate());
        settings["DataProtection:DecryptionCertificates:0:CertificatePassword"] = password;
        Assert.Contains("DecryptionCertificates:0:CertificatePath", Assert.Throws<InvalidOperationException>(() => Provider(settings)).Message);
        settings["DataProtection:DecryptionCertificates:0:CertificatePath"] = Path.Combine(directory, "missing.pfx");
        Assert.Contains("DecryptionCertificates:0:CertificatePath", Assert.Throws<InvalidOperationException>(() => Provider(settings)).Message);
    }

    [Fact]
    public void Retained_certificates_require_an_active_certificate_and_a_list()
    {
        var settings = Settings();
        settings["DataProtection:DecryptionCertificates:0:CertificatePath"] = CreateCertificate();
        Assert.Contains("CertificatePath is required", Assert.Throws<InvalidOperationException>(() => Provider(settings)).Message);
        settings = Settings(CreateCertificate());
        settings["DataProtection:DecryptionCertificates"] = "invalid-list";
        Assert.Contains("must be a list", Assert.Throws<InvalidOperationException>(() => Provider(settings)).Message);
    }

    [Fact]
    public void Passwordless_pfx_is_supported()
    {
        var settings = Settings(CreateCertificate(unprotected: true));
        settings.Remove("DataProtection:CertificatePassword");
        using var provider = Provider(settings);
        var protector = provider.GetRequiredService<IDataProtectionProvider>().CreateProtector("test");
        Assert.Equal("payload", protector.Unprotect(protector.Protect("payload")));
    }

    private Dictionary<string, string?> Settings(string? path = null)
    {
        var settings = new Dictionary<string, string?> { ["DataProtection:KeysPath"] = Path.Combine(directory, "keys") };
        if (path is not null)
        {
            settings["DataProtection:CertificatePath"] = path;
            settings["DataProtection:CertificatePassword"] = password;
        }
        return settings;
    }

    private static ServiceProvider Provider(Dictionary<string, string?> settings)
    {
        var services = new ServiceCollection();
        services.AddLogging();
        services.AddFleetOpsSecurity(new ConfigurationBuilder().AddInMemoryCollection(settings).Build());
        return services.BuildServiceProvider(new ServiceProviderOptions { ValidateScopes = true });
    }

    private static BearerTokenOptions Tokens(IServiceProvider provider) =>
        provider.GetRequiredService<IOptionsMonitor<BearerTokenOptions>>().Get(IdentityConstants.BearerScheme);

    private static AuthenticationTicket Ticket() => new(
        new ClaimsPrincipal(new ClaimsIdentity([new Claim(ClaimTypes.NameIdentifier, "certificate-test-user")], IdentityConstants.BearerScheme)),
        new AuthenticationProperties { ExpiresUtc = DateTimeOffset.UtcNow.AddMinutes(15) }, IdentityConstants.BearerScheme);

    private static void CreateKey(IServiceProvider provider, int days) =>
        provider.GetRequiredService<IKeyManager>().CreateNewKey(DateTimeOffset.UtcNow.AddDays(days), DateTimeOffset.UtcNow.AddDays(90));

    private string CreateCertificate(bool publicOnly = false, bool ecdsa = false, bool unprotected = false)
    {
        using var rsa = RSA.Create(2048);
        using var ec = ECDsa.Create();
        var request = ecdsa
            ? new CertificateRequest("CN=FleetOps-certificate-test", ec, HashAlgorithmName.SHA256)
            : new CertificateRequest("CN=FleetOps-certificate-test", rsa, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        using var certificate = request.CreateSelfSigned(DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddDays(30));
        using var publicCertificate = X509CertificateLoader.LoadCertificate(certificate.Export(X509ContentType.Cert));
        var path = Path.Combine(directory, Guid.NewGuid().ToString("N") + ".pfx");
        File.WriteAllBytes(path, (publicOnly ? publicCertificate : certificate).Export(X509ContentType.Pkcs12, unprotected ? null : password));
        return path;
    }

    public void Dispose() => Directory.Delete(directory, recursive: true);
}
