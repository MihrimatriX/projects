using System.IO.Compression;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.RegularExpressions;
using ProjeLauncher.Models;

namespace ProjeLauncher.Services;

public sealed record StoreDownload(string Url, long Size, string Sha256, string Exe, string Version);

public sealed record StoreApp(
    string Id, string Name, string Version, string? Description, string? Category, string[]? Tags,
    string? Stack, string[]? Features, string[]? Screenshots, StoreDownload? Download);

public sealed record StoreCatalog(int Schema, string Repo, string? Tag, List<StoreApp> Apps);

/// <summary>Yuklu uygulama klasorundeki isaret dosyasi: hangi surum, hangi exe.</summary>
public sealed record InstalledApp(string Id, string Version, string Exe);

/// <summary>
/// Magaza modu: catalog.json'u (GitHub Releases) okur, uygulamalari
/// %LOCALAPPDATA%\DevProjects\apps\&lt;klasor&gt;\ altina indirir, gunceller ve kaldirir.
/// Repo koku bulunamadiginda (son kullanici kurulumu) launcher bu moda gecer.
/// </summary>
public sealed partial class AppStore
{
    public const string DefaultCatalogUrl = "https://github.com/MihrimatriX/projects/releases/latest/download/catalog.json";
    private const string MarkerFile = ".devprojects-app.json";

    private static readonly JsonSerializerOptions Json = new()
    {
        PropertyNameCaseInsensitive = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        WriteIndented = true
    };

    [GeneratedRegex("^[a-z0-9][a-z0-9-]{0,80}$")]
    private static partial Regex SafeId();

    private readonly HttpClient _http;

    public string BaseDir { get; }
    public string AppsDir => Path.Combine(BaseDir, "apps");
    public string CacheDir => Path.Combine(BaseDir, "cache");
    public string CatalogCachePath => Path.Combine(CacheDir, "catalog.json");
    /// <summary>DEVPROJECTS_CATALOG_URL: http(s) adresi ya da yerel dosya (testler, yerel deneme).</summary>
    public string CatalogUrl { get; }

    public AppStore(string? baseDir = null, HttpClient? http = null, string? catalogUrl = null)
    {
        BaseDir = baseDir ?? StateStore.DefaultDir();
        CatalogUrl = catalogUrl ?? (Environment.GetEnvironmentVariable("DEVPROJECTS_CATALOG_URL") is { Length: > 0 } env ? env : DefaultCatalogUrl);
        _http = http ?? CreateHttp();
    }

    private static HttpClient CreateHttp()
    {
        var h = new HttpClient { Timeout = TimeSpan.FromMinutes(30) };
        h.DefaultRequestHeaders.UserAgent.ParseAdd("DevProjects-Launcher");
        return h;
    }

    // --- Katalog ----------------------------------------------------------------

    /// <summary>Katalogu indirir ve onbellege yazar; ag yoksa onbellekteki son katalog kullanilir.</summary>
    public async Task<(StoreCatalog Catalog, bool FromCache)> LoadCatalogAsync(CancellationToken ct = default)
    {
        try
        {
            var text = IsLocal(CatalogUrl, out var local)
                ? await File.ReadAllTextAsync(local, ct)
                : await _http.GetStringAsync(CatalogUrl, ct);
            var catalog = Parse(text);
            Directory.CreateDirectory(CacheDir);
            await File.WriteAllTextAsync(CatalogCachePath + ".tmp", text, ct);
            File.Move(CatalogCachePath + ".tmp", CatalogCachePath, overwrite: true);
            return (catalog, false);
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or JsonException or IOException or InvalidDataException)
        {
            if (File.Exists(CatalogCachePath))
            {
                try { return (Parse(await File.ReadAllTextAsync(CatalogCachePath, ct)), true); }
                catch (Exception inner) when (inner is JsonException or InvalidDataException) { }
            }
            throw new IOException("Uygulama listesi indirilemedi. İnternet bağlantınızı kontrol edip F5 ile yenileyin. (" + ex.Message + ")", ex);
        }
    }

    internal static StoreCatalog Parse(string text)
    {
        var c = JsonSerializer.Deserialize<StoreCatalog>(text, Json) ?? throw new InvalidDataException("Katalog boş.");
        if (c.Schema != 1) throw new InvalidDataException($"Desteklenmeyen katalog sürümü: {c.Schema}. Launcher'ı güncelleyin.");
        return c with { Apps = c.Apps?.Where(a => a.Id is not null && SafeId().IsMatch(a.Id)).ToList() ?? [] };
    }

    private static bool IsLocal(string url, out string path)
    {
        if (Uri.TryCreate(url, UriKind.Absolute, out var u) && u.IsFile) { path = u.LocalPath; return true; }
        path = url;
        return !url.StartsWith("http://", StringComparison.OrdinalIgnoreCase) && !url.StartsWith("https://", StringComparison.OrdinalIgnoreCase);
    }

    public IReadOnlyList<ProjectEntry> ToEntries(StoreCatalog catalog)
    {
        var tr = StringComparer.Create(System.Globalization.CultureInfo.GetCultureInfo("tr-TR"), ignoreCase: true);
        return catalog.Apps.Select(a => ToEntry(catalog, a)).OrderBy(e => e.Name, tr).ToList();
    }

    private ProjectEntry ToEntry(StoreCatalog catalog, StoreApp a)
    {
        var dir = Path.Combine(AppsDir, a.Id);
        var installed = ReadInstalled(dir);
        var urls = a.Screenshots ?? [];
        var download = a.Download is { } d && IsSafeExe(d.Exe) ? d : null;
        return new ProjectEntry
        {
            Folder = a.Id,
            Name = a.Name,
            Path = dir,
            DistDir = dir,
            Stack = ParseStack(a.Stack),
            Description = a.Description,
            Tags = a.Tags ?? [],
            Category = a.Category,
            IsStoreApp = true,
            Download = download,
            ScreenshotUrls = urls,
            Screenshots = urls.Select(ShotCachePath).ToArray(),
            Summary = new ReadmeSummary(a.Description ?? "", a.Features ?? []),
            HomepageUrl = $"https://github.com/{catalog.Repo}/tree/main/{a.Id}",
            ExePath = installed is not null && File.Exists(Path.Combine(dir, installed.Exe)) ? Path.Combine(dir, installed.Exe) : null,
            InstalledVersion = installed?.Version
        };
    }

    private static ProjectStack ParseStack(string? s) => s switch
    {
        "dotnet" => ProjectStack.Dotnet,
        "flutter" => ProjectStack.Flutter,
        "python" => ProjectStack.Python,
        "node" => ProjectStack.Node,
        "electron" => ProjectStack.Electron,
        _ => ProjectStack.Other
    };

    private static bool IsSafeExe(string? exe) =>
        exe is { Length: > 4 } && exe.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) &&
        exe.IndexOfAny([.. Path.GetInvalidFileNameChars(), '/', '\\']) < 0 && exe != "..";

    private static InstalledApp? ReadInstalled(string dir)
    {
        var f = Path.Combine(dir, MarkerFile);
        try { return File.Exists(f) ? JsonSerializer.Deserialize<InstalledApp>(File.ReadAllText(f), Json) : null; }
        catch (Exception ex) when (ex is JsonException or IOException or UnauthorizedAccessException) { return null; }
    }

    // --- Ekran goruntuleri ------------------------------------------------------

    public string ShotCachePath(string url)
    {
        var hash = Convert.ToHexStringLower(SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(url)))[..16];
        return Path.Combine(CacheDir, "shots", hash + ".png");
    }

    /// <summary>Ekran goruntusunu onbellege indirir; basarisizsa sessizce gecer (kartta yer tutucu gorunur).</summary>
    public async Task EnsureShotAsync(ProjectEntry p, int index, CancellationToken ct = default)
    {
        if (index >= p.ScreenshotUrls.Length || index >= p.Screenshots.Length) return;
        var path = p.Screenshots[index];
        if (File.Exists(path)) return;
        try
        {
            var bytes = await _http.GetByteArrayAsync(p.ScreenshotUrls[index], ct);
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            var tmp = path + "." + Guid.NewGuid().ToString("N")[..8] + ".tmp";
            await File.WriteAllBytesAsync(tmp, bytes, ct);
            File.Move(tmp, path, overwrite: true);
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or IOException or UnauthorizedAccessException) { }
    }

    // --- Kurulum ----------------------------------------------------------------

    /// <summary>
    /// Zip'i indirir, SHA-256'yi dogrular, &lt;klasor&gt;.new altina acar ve eski surumle yer degistirir.
    /// Uygulama calisiyorsa eski klasor tasinamaz; kurulum yarida kalmaz, IOException ile durur.
    /// </summary>
    public async Task InstallAsync(ProjectEntry p, IProgress<double>? progress = null, CancellationToken ct = default)
    {
        if (!p.IsStoreApp || p.Download is not { } d) throw new InvalidOperationException("Bu uygulamanın indirilebilir paketi yok.");
        if (!SafeId().IsMatch(p.Folder)) throw new InvalidOperationException("Geçersiz uygulama adı: " + p.Folder);

        var downloads = Path.Combine(CacheDir, "downloads");
        Directory.CreateDirectory(downloads);
        Directory.CreateDirectory(AppsDir);
        var zip = Path.Combine(downloads, $"{p.Folder}-{d.Version}.zip");
        var target = Path.Combine(AppsDir, p.Folder);
        var staging = target + ".new";
        var old = target + ".old";

        try
        {
            await DownloadVerifiedAsync(d, zip, progress, ct);
            progress?.Report(1);

            if (Directory.Exists(staging)) Directory.Delete(staging, recursive: true);
            // ExtractToDirectory, hedef klasorun disina yazmaya calisan girdileri reddeder (zip slip).
            await Task.Run(() => ZipFile.ExtractToDirectory(zip, staging), ct);
            if (!File.Exists(Path.Combine(staging, d.Exe)))
                throw new InvalidDataException($"Paket beklenen exe'yi içermiyor: {d.Exe}");
            await File.WriteAllTextAsync(Path.Combine(staging, MarkerFile),
                JsonSerializer.Serialize(new InstalledApp(p.Folder, d.Version, d.Exe), Json), ct);

            if (Directory.Exists(old)) Directory.Delete(old, recursive: true);
            if (Directory.Exists(target))
            {
                try { Directory.Move(target, old); }
                catch (IOException ex) { throw new IOException($"{p.Name} çalışıyor ya da dosyaları kullanımda. Uygulamayı kapatıp tekrar deneyin.", ex); }
            }
            Directory.Move(staging, target);
            TryDelete(old);
        }
        finally
        {
            TryDelete(staging);
            try { File.Delete(zip); } catch (IOException) { } catch (UnauthorizedAccessException) { }
        }

        p.InstalledVersion = d.Version;
        p.ExePath = Path.Combine(target, d.Exe);
    }

    private async Task DownloadVerifiedAsync(StoreDownload d, string file, IProgress<double>? progress, CancellationToken ct)
    {
        var part = file + ".part";
        using (var sha = IncrementalHash.CreateHash(HashAlgorithmName.SHA256))
        {
            if (IsLocal(d.Url, out var local))
            {
                await using var src = File.OpenRead(local);
                await CopyHashedAsync(src, part, sha, src.Length, progress, ct);
            }
            else
            {
                using var resp = await _http.GetAsync(d.Url, HttpCompletionOption.ResponseHeadersRead, ct);
                resp.EnsureSuccessStatusCode();
                await using var src = await resp.Content.ReadAsStreamAsync(ct);
                await CopyHashedAsync(src, part, sha, resp.Content.Headers.ContentLength ?? d.Size, progress, ct);
            }
            var actual = Convert.ToHexStringLower(sha.GetHashAndReset());
            if (!string.Equals(actual, d.Sha256, StringComparison.OrdinalIgnoreCase))
            {
                File.Delete(part);
                throw new InvalidDataException("İndirilen paket doğrulanamadı (SHA-256 uyuşmuyor). Tekrar deneyin.");
            }
        }
        File.Move(part, file, overwrite: true);
    }

    private static async Task CopyHashedAsync(Stream src, string dest, IncrementalHash sha, long total, IProgress<double>? progress, CancellationToken ct)
    {
        await using var dst = new FileStream(dest, FileMode.Create, FileAccess.Write, FileShare.None, 1 << 16, useAsync: true);
        var buf = new byte[1 << 16];
        long done = 0;
        var lastReport = 0.0;
        int n;
        while ((n = await src.ReadAsync(buf, ct)) > 0)
        {
            sha.AppendData(buf, 0, n);
            await dst.WriteAsync(buf.AsMemory(0, n), ct);
            done += n;
            if (total > 0 && progress is not null)
            {
                var f = Math.Min(0.99, (double)done / total);
                if (f - lastReport >= 0.01) { progress.Report(f); lastReport = f; }
            }
        }
    }

    /// <summary>Uygulama klasorunu siler. Calisiyorsa dosyalar kilitli oldugu icin IOException firlatir.</summary>
    public void Uninstall(ProjectEntry p)
    {
        if (!p.IsStoreApp || !SafeId().IsMatch(p.Folder)) throw new InvalidOperationException("Bu uygulama kaldırılamaz.");
        var target = Path.Combine(AppsDir, p.Folder);
        if (Directory.Exists(target))
        {
            // Once tasi: kilitli dosya varsa klasor yarim silinmez.
            var trash = target + ".del";
            TryDelete(trash);
            try { Directory.Move(target, trash); }
            catch (IOException ex) { throw new IOException($"{p.Name} çalışıyor. Uygulamayı kapatıp tekrar deneyin.", ex); }
            TryDelete(trash);
        }
        p.ExePath = null;
        p.InstalledVersion = null;
    }

    private static void TryDelete(string dir)
    {
        try { if (Directory.Exists(dir)) Directory.Delete(dir, recursive: true); }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }
}
