using Microsoft.Win32;
using System.Diagnostics;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace LazyLogout;

internal static class Program
{
    [STAThread]
    static void Main()
    {
        ApplicationConfiguration.Initialize();
        Application.Run(new GuardContext());
    }
}

internal sealed class GuardContext : ApplicationContext
{
    private readonly NotifyIcon tray;
    private readonly ToolStripMenuItem protectionItem;
    private bool protection = true;
    private bool shuttingDown;

    public GuardContext()
    {
        protection = ReadSetting();
        protectionItem = new ToolStripMenuItem("Protection: ON") { Checked = protection };
        protectionItem.Click += (_, _) => ToggleProtection();

        var menu = new ContextMenuStrip();
        menu.Items.Add(new ToolStripMenuItem("Log out browser sessions now", null, (_, _) => Cleanup()));
        menu.Items.Add(protectionItem);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(new ToolStripMenuItem("Start with Windows", null, (_, _) => SetStartup(true)) { Checked = StartupEnabled() });
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(new ToolStripMenuItem("Exit", null, (_, _) => Exit()));

        tray = new NotifyIcon
        {
            Icon = LoadIcon(),
            Text = protection ? "LazyLogout โ€” ON" : "LazyLogout โ€” OFF",
            Visible = true,
            ContextMenuStrip = menu
        };
        tray.DoubleClick += (_, _) => ToggleProtection();
        SystemEvents.SessionEnding += OnSessionEnding;
    }

    private void OnSessionEnding(object? sender, SessionEndingEventArgs e)
    {
        if (!protection || shuttingDown) return;
        shuttingDown = true;
        Cleanup();
    }

    private void Cleanup()
    {
        if (shuttingDown == false)
        {
            var answer = MessageBox.Show(
                "This will close Chrome/Edge and clear their browser cookies, which signs you out of most websites. Continue?",
                "LazyLogout", MessageBoxButtons.YesNo, MessageBoxIcon.Warning);
            if (answer != DialogResult.Yes) return;
        }

        KillBrowser("chrome");
        KillBrowser("msedge");
        Thread.Sleep(700);
        ClearCookies(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Google", "Chrome", "User Data"));
        ClearCookies(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Microsoft", "Edge", "User Data"));

        if (!shuttingDown)
            tray.ShowBalloonTip(2500, "LazyLogout", "Browser session cookies were cleared.", ToolTipIcon.Info);
    }

    private static void KillBrowser(string name)
    {
        foreach (var p in Process.GetProcessesByName(name))
        {
            try { p.CloseMainWindow(); } catch { }
        }
        Thread.Sleep(500);
        foreach (var p in Process.GetProcessesByName(name))
        {
            try { p.Kill(true); } catch { }
        }
    }

    private static void ClearCookies(string userData)
    {
        if (!Directory.Exists(userData)) return;
        foreach (var profile in Directory.GetDirectories(userData))
        {
            var network = Path.Combine(profile, "Network");
            DeleteIfPresent(Path.Combine(network, "Cookies"));
            DeleteIfPresent(Path.Combine(network, "Cookies-journal"));
            DeleteIfPresent(Path.Combine(profile, "Cookies"));
            DeleteIfPresent(Path.Combine(profile, "Cookies-journal"));
        }
    }

    private static void DeleteIfPresent(string path)
    {
        try { if (File.Exists(path)) File.Delete(path); } catch { }
    }

    private void ToggleProtection()
    {
        protection = !protection;
        protectionItem.Checked = protection;
        protectionItem.Text = protection ? "Protection: ON" : "Protection: OFF";
        tray.Text = protection ? "LazyLogout โ€” ON" : "LazyLogout โ€” OFF";
        SaveSetting(protection);
    }

    private static bool ReadSetting()
    {
        try { return (int?)Registry.CurrentUser.CreateSubKey("Software\\LazyLogout")?.GetValue("Protection", 1) == 1; }
        catch { return true; }
    }

    private static void SaveSetting(bool value)
    {
        try { using var k = Registry.CurrentUser.CreateSubKey("Software\\LazyLogout"); k!.SetValue("Protection", value ? 1 : 0); }
        catch { }
    }

    private static bool StartupEnabled()
    {
        try { return Registry.CurrentUser.OpenSubKey("Software\\Microsoft\\Windows\\CurrentVersion\\Run")?.GetValue("LazyLogout") != null; }
        catch { return false; }
    }

    private static void SetStartup(bool enabled)
    {
        try
        {
            using var k = Registry.CurrentUser.CreateSubKey("Software\\Microsoft\\Windows\\CurrentVersion\\Run");
            if (enabled)
                k!.SetValue("LazyLogout", '"' + Application.ExecutablePath + '"');
            else
                k!.DeleteValue("LazyLogout", false);
        }
        catch { }
    }

    private static Icon LoadIcon()
    {
        try
        {
            var path = Path.Combine(AppContext.BaseDirectory, "lazylogout.ico");
            if (File.Exists(path)) return new Icon(path);
        }
        catch { }
        return SystemIcons.Shield;
    }

    private void Exit()
    {
        tray.Visible = false;
        SystemEvents.SessionEnding -= OnSessionEnding;
        tray.Dispose();
        Application.Exit();
    }
}


