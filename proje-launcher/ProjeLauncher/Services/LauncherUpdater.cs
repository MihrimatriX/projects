using Velopack;
using Velopack.Sources;

namespace ProjeLauncher.Services;

/// <summary>
/// Launcher'in kendi guncellemesi (Velopack, GitHub Releases). Yalnizca Setup.exe ile kurulmus
/// surumde calisir; repodan ya da dotnet run ile acilan gelistirici surumunde sessizce atlanir.
/// </summary>
public static class LauncherUpdater
{
    public const string RepoUrl = "https://github.com/MihrimatriX/projects";

    private static UpdateManager? _mgr;
    private static UpdateInfo? _pending;

    private static UpdateManager Manager => _mgr ??= new UpdateManager(new GithubSource(RepoUrl, null, false));

    public static bool IsInstalled
    {
        get
        {
            try { return Manager.IsInstalled; }
            catch (Exception ex) when (ex is not OutOfMemoryException) { return false; }
        }
    }

    /// <summary>Yeni surum varsa indirir ve surum numarasini dondurur; yoksa null.</summary>
    public static async Task<string?> DownloadPendingAsync()
    {
        if (!IsInstalled) return null;
        var info = await Manager.CheckForUpdatesAsync();
        if (info is null) return null;
        await Manager.DownloadUpdatesAsync(info);
        _pending = info;
        return info.TargetFullRelease.Version.ToString();
    }

    public static void ApplyAndRestart()
    {
        if (_pending is not null) Manager.ApplyUpdatesAndRestart(_pending);
    }
}
