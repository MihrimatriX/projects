using System.IO;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text.Json;
using ProjeLauncher.Models;
using ProjeLauncher.Services;
using Xunit;

namespace ProjeLauncher.Tests;

/// <summary>
/// Magaza modu: yerel dosya adresli katalog ve zip ile kurulum, dogrulama, guncelleme, kaldirma.
/// Ag kullanilmaz (catalog.json ve paket adresleri gecici klasordeki dosyalardir).
/// </summary>
public sealed class StoreTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "devprojects-store-" + Guid.NewGuid().ToString("N")[..8]);
    private string Feed => Path.Combine(_dir, "feed");
    private string Home => Path.Combine(_dir, "home");
    private string CatalogPath => Path.Combine(Feed, "catalog.json");

    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    public StoreTests() => Directory.CreateDirectory(Feed);

    public void Dispose()
    {
        try { Directory.Delete(_dir, recursive: true); } catch (IOException) { }
    }

    /// <summary>Tek exe + bir yardimci dosya iceren zip; (yol, sha256, boyut).</summary>
    private (string Path, string Sha, long Size) MakeZip(string name, string exe, string content)
    {
        var src = Path.Combine(_dir, "src-" + name);
        Directory.CreateDirectory(src);
        File.WriteAllText(Path.Combine(src, exe), content);
        File.WriteAllText(Path.Combine(src, "lib.dll"), "x");
        var zip = Path.Combine(Feed, name + ".zip");
        ZipFile.CreateFromDirectory(src, zip);
        var bytes = File.ReadAllBytes(zip);
        return (zip, Convert.ToHexStringLower(SHA256.HashData(bytes)), bytes.Length);
    }

    private void WriteCatalog(params object[] apps) =>
        File.WriteAllText(CatalogPath, JsonSerializer.Serialize(new { schema = 1, repo = "o/r", tag = "v1", apps }));

    private static object App(string id, string version, (string Path, string Sha, long Size)? zip, string exe = "App.exe", string? sha = null) => new
    {
        id, name = id.ToUpperInvariant(), version, description = "Açıklama", category = "Verimlilik", tags = new[] { "t" },
        stack = "dotnet", features = new[] { "Özellik 1" }, screenshots = new[] { "https://example.invalid/" + id + ".png" },
        download = zip is { } z ? new { url = z.Path, size = z.Size, sha256 = sha ?? z.Sha, exe, version } : null
    };

    private AppStore Store() => new(Home, catalogUrl: CatalogPath);

    private async Task<ProjectEntry> Load(string id)
    {
        var s = Store();
        var (c, _) = await s.LoadCatalogAsync(Ct);
        return s.ToEntries(c).Single(e => e.Folder == id);
    }

    [Fact]
    public async Task Catalog_maps_to_store_entries_and_is_cached()
    {
        WriteCatalog(App("beta", "1.0.0", MakeZip("beta", "App.exe", "v1")), App("alfa", "0.1.0", null));
        var s = Store();
        var (c, fromCache) = await s.LoadCatalogAsync(Ct);
        var list = s.ToEntries(c);

        Assert.False(fromCache);
        Assert.Equal(["alfa", "beta"], list.Select(e => e.Folder));
        var b = list[1];
        Assert.True(b.IsStoreApp);
        Assert.Equal(ProjectStack.Dotnet, b.Stack);
        Assert.False(b.HasExe);
        Assert.True(b.CanInstall);
        Assert.True(b.CanLaunch);
        Assert.StartsWith("İndir", b.ExeStatus);
        Assert.Equal("https://github.com/o/r/tree/main/beta", b.HomepageUrl);
        Assert.Equal(["Özellik 1"], b.Summary!.Features);
        Assert.Equal("Yakında", list[0].ExeStatus);
        Assert.False(list[0].CanLaunch);

        // Katalog silinse de onbellekten acilir.
        File.Delete(CatalogPath);
        var (_, cached) = await Store().LoadCatalogAsync(Ct);
        Assert.True(cached);
    }

    [Fact]
    public async Task No_catalog_and_no_cache_is_a_readable_error()
    {
        var ex = await Assert.ThrowsAsync<IOException>(() => Store().LoadCatalogAsync(Ct));
        Assert.Contains("indirilemedi", ex.Message);
    }

    [Fact]
    public async Task Unsafe_ids_and_exe_names_are_ignored()
    {
        WriteCatalog(App("../evil", "1.0.0", null), App("ok", "1.0.0", MakeZip("ok", "App.exe", "v1"), exe: @"..\x.exe"));
        var s = Store();
        var (c, _) = await s.LoadCatalogAsync(Ct);
        var only = Assert.Single(s.ToEntries(c));
        Assert.Equal("ok", only.Folder);
        Assert.Null(only.Download);
    }

    [Fact]
    public async Task Install_update_and_uninstall()
    {
        WriteCatalog(App("beta", "1.0.0", MakeZip("beta1", "App.exe", "v1")));
        var p = await Load("beta");
        var reports = new List<double>();
        await Store().InstallAsync(p, new SyncProgress(reports.Add), Ct);

        Assert.True(p.IsInstalled);
        Assert.Equal("1.0.0", p.InstalledVersion);
        Assert.Equal("v1", File.ReadAllText(p.ExePath!));
        Assert.True(File.Exists(Path.Combine(Home, "apps", "beta", "lib.dll")));
        Assert.Contains(1.0, reports);
        Assert.False(p.CanInstall);

        // Yeni surum: ayni klasor, eski dosyalar degisir.
        WriteCatalog(App("beta", "1.1.0", MakeZip("beta2", "App.exe", "v2")));
        var p2 = await Load("beta");
        Assert.True(p2.IsInstalled);
        Assert.True(p2.HasUpdate);
        Assert.Equal("Güncelleme: 1.1.0", p2.ExeStatus);
        await Store().InstallAsync(p2, ct: Ct);
        Assert.Equal("v2", File.ReadAllText(p2.ExePath!));
        Assert.False(p2.HasUpdate);
        Assert.False(Directory.Exists(Path.Combine(Home, "apps", "beta.old")));
        Assert.False(Directory.Exists(Path.Combine(Home, "apps", "beta.new")));

        Store().Uninstall(p2);
        Assert.False(p2.IsInstalled);
        Assert.False(Directory.Exists(Path.Combine(Home, "apps", "beta")));
        Assert.False((await Load("beta")).IsInstalled);
    }

    [Fact]
    public async Task Hash_mismatch_leaves_nothing_installed()
    {
        WriteCatalog(App("beta", "1.0.0", MakeZip("beta", "App.exe", "v1"), sha: new string('0', 64)));
        var p = await Load("beta");
        await Assert.ThrowsAsync<InvalidDataException>(() => Store().InstallAsync(p, ct: Ct));
        Assert.False(p.IsInstalled);
        Assert.False(Directory.Exists(Path.Combine(Home, "apps", "beta")));
    }

    [Fact]
    public async Task Package_without_declared_exe_is_rejected()
    {
        WriteCatalog(App("beta", "1.0.0", MakeZip("beta", "Other.exe", "v1")));
        var p = await Load("beta");
        await Assert.ThrowsAsync<InvalidDataException>(() => Store().InstallAsync(p, ct: Ct));
        Assert.False(Directory.Exists(Path.Combine(Home, "apps", "beta")));
    }

    [Fact]
    public void Unsupported_schema_is_rejected()
    {
        Assert.Throws<InvalidDataException>(() => AppStore.Parse("""{ "schema": 2, "repo": "o/r", "apps": [] }"""));
    }

    /// <summary>Progress&lt;T&gt; senkronizasyon baglamina gonderir; testte dogrudan cagri gerekir.</summary>
    private sealed class SyncProgress(Action<double> report) : IProgress<double>
    {
        public void Report(double value) => report(value);
    }
}
