using System.Windows;
using System.Windows.Threading;
using Velopack;

namespace ProjeLauncher;

public partial class App : Application
{
    [STAThread]
    private static void Main()
    {
        // Kurulum/guncelleme/kaldirma kancalari: Setup.exe launcher'i bu argumanlarla cagirir ve hemen cikar.
        VelopackApp.Build().Run();
        var app = new App();
        app.InitializeComponent();
        app.Run();
    }

    protected override void OnStartup(StartupEventArgs e)
    {
        // Beklenmeyen hata uygulamayi kapatmasin; kullaniciya gosterilir.
        DispatcherUnhandledException += (_, args) =>
        {
            MessageBox.Show(args.Exception.GetBaseException().ToString(), "DEV Projects", MessageBoxButton.OK, MessageBoxImage.Error);
            args.Handled = true;
        };
        // Varsayilan: Windows acik/koyu temasi + vurgu rengi. DEVPROJECTS_THEME=Light|Dark ile zorlanabilir.
        if (Environment.GetEnvironmentVariable("DEVPROJECTS_THEME") is "Light" or "Dark")
            ThemeMode = new ThemeMode(Environment.GetEnvironmentVariable("DEVPROJECTS_THEME")!);
        base.OnStartup(e);
    }
}
