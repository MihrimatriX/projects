using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Windows.Forms;

// <exe klasoru>\python\pythonw.exe <exe klasoru>\app\main.py [app\.launch-args] [kullanici argumanlari]
internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        var root = AppDomain.CurrentDomain.BaseDirectory;
        var python = Path.Combine(root, "python", "pythonw.exe");
        var app = Path.Combine(root, "app");
        var main = Path.Combine(app, "main.py");
        if (!File.Exists(python) || !File.Exists(main))
        {
            MessageBox.Show("Uygulama dosyalari eksik. DEV Projects ile yeniden yukleyin.", "DEV Projects",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }

        var defaults = Path.Combine(app, ".launch-args");
        var all = (File.Exists(defaults) ? File.ReadAllText(defaults).Split(new[] { ' ', '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries) : new string[0])
            .Concat(args);
        var psi = new ProcessStartInfo(python)
        {
            Arguments = string.Join(" ", new[] { Quote(main) }.Concat(all.Select(Quote))),
            WorkingDirectory = app,
            UseShellExecute = false
        };
        psi.EnvironmentVariables["PYTHONNOUSERSITE"] = "1";
        psi.EnvironmentVariables["PYTHONUTF8"] = "1";
        psi.EnvironmentVariables.Remove("PYTHONHOME");
        psi.EnvironmentVariables.Remove("PYTHONPATH");
        using (var p = Process.Start(psi))
        {
            p.WaitForExit();
            return p.ExitCode;
        }
    }

    private static string Quote(string a) =>
        a.Length > 0 && a.IndexOfAny(new[] { ' ', '\t', '"' }) < 0 ? a : "\"" + a.Replace("\\\"", "\\\\\"").Replace("\"", "\\\"") + "\"";
}
