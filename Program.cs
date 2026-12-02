using Microsoft.Win32;
using System.Diagnostics;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Nodes;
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
                "This will close Chrome/Edge and reset their local browser profiles. Saved passwords, cookies, signed-in sessions, history, autofill, site data, extensions and profile settings will be removed. Bookmarks are kept. Continue?",
                "LazyLogout", MessageBoxButtons.YesNo, MessageBoxIcon.Warning);
            if (answer != DialogResult.Yes) return;
        }

        KillBrowser("chrome");
        KillBrowser("msedge");
        Thread.Sleep(700);
        var chromeCleaned = ClearBrowserData(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Google", "Chrome", "User Data"));
        var edgeCleaned = ClearBrowserData(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Microsoft", "Edge", "User Data"));

        if (!shuttingDown)
        {
            var complete = chromeCleaned && edgeCleaned;
            tray.ShowBalloonTip(
                2500,
                "LazyLogout",
                complete ? "Browser profiles were reset; bookmarks were kept." : "Cleanup incomplete. Some browser data could not be removed.",
                complete ? ToolTipIcon.Info : ToolTipIcon.Warning);
        }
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
            try
            {
                if (!p.HasExited)
                {
                    p.Kill(true);
                    p.WaitForExit(3000);
                }
            }
            catch { }
        }
    }

    private static bool ClearBrowserData(string userData)
    {
        if (!Directory.Exists(userData)) return true;

        try
        {
            var profiles = Directory.GetDirectories(userData)
                .Where(IsBrowserProfile)
                .ToArray();
            if (profiles.Length == 0) return false;

            var profileNames = profiles
                .Select(path => Path.GetFileName(path)!)
                .ToHashSet(StringComparer.OrdinalIgnoreCase);
            var success = true;

            // Keep only bookmark files. Removing the rest resets credentials, cookies,
            // account state, extensions, settings, history and site storage.
            foreach (var profile in profiles)
            {
                foreach (var path in Directory.GetFileSystemEntries(profile))
                {
                    var name = Path.GetFileName(path);
                    if ((name.Equals("Bookmarks", StringComparison.OrdinalIgnoreCase) ||
                         name.Equals("Bookmarks.bak", StringComparison.OrdinalIgnoreCase)) &&
                        File.Exists(path))
                        continue;

                    try
                    {
                        if (Directory.Exists(path)) Directory.Delete(path, true);
                        else if (File.Exists(path)) File.Delete(path);
                    }
                    catch (Exception ex)
                    {
                        Debug.WriteLine($"LazyLogout could not remove {path}: {ex.Message}");
                        success = false;
                    }
                }
            }

            // Remove browser-wide state and shared caches; Local State is rebuilt below.
            foreach (var path in Directory.GetFileSystemEntries(userData))
            {
                var name = Path.GetFileName(path);
                if (profileNames.Contains(name) || name.Equals("Local State", StringComparison.OrdinalIgnoreCase))
                    continue;
                try
                {
                    if (Directory.Exists(path)) Directory.Delete(path, true);
                    else if (File.Exists(path)) File.Delete(path);
                }
                catch (Exception ex)
                {
                    Debug.WriteLine($"LazyLogout could not remove {path}: {ex.Message}");
                    success = false;
                }
            }

            if (!WriteSanitizedLocalState(
                Path.Combine(userData, "Local State"),
                profiles.Select(path => Path.GetFileName(path)!).ToArray()))
                success = false;

            return success;
        }
        catch (Exception ex)
        {
            Debug.WriteLine($"LazyLogout could not reset {userData}: {ex.Message}");
            return false;
        }
    }

    private static bool WriteSanitizedLocalState(string path, string[] profileNames)
    {
        try
        {
            string? previousLastUsed = null;
            try
            {
                var oldState = JsonNode.Parse(File.ReadAllText(path)) as JsonObject;
                previousLastUsed = (oldState?["profile"] as JsonObject)?["last_used"]?.GetValue<string>();
            }
            catch { }

            var userProfiles = profileNames
                .Where(name => !name.Equals("Guest Profile", StringComparison.OrdinalIgnoreCase) &&
                               !name.Equals("System Profile", StringComparison.OrdinalIgnoreCase))
                .ToArray();
            var infoCache = new JsonObject();
            foreach (var name in userProfiles)
            {
                infoCache[name] = new JsonObject
                {
                    ["name"] = name,
                    ["user_name"] = "",
                    ["avatar_icon"] = "chrome://theme/IDR_PROFILE_AVATAR_0",
                    ["background_apps"] = false
                };
            }

            var lastUsed = previousLastUsed != null && userProfiles.Contains(previousLastUsed)
                ? previousLastUsed
                : userProfiles.FirstOrDefault() ?? "Default";
            var activeProfiles = new JsonArray(
                userProfiles.Select(name => (JsonNode?)JsonValue.Create(name)).ToArray());
            var safeState = new JsonObject
            {
                ["profile"] = new JsonObject
                {
                    ["info_cache"] = infoCache,
                    ["last_used"] = lastUsed,
                    ["last_active_profiles"] = activeProfiles
                }
            };

            File.WriteAllText(path, safeState.ToJsonString(new JsonSerializerOptions { WriteIndented = true }));
            return true;
        }
        catch (Exception ex)
        {
            Debug.WriteLine($"LazyLogout could not rebuild Local State at {path}: {ex.Message}");
            return false;
        }
    }

    private static bool IsBrowserProfile(string path)
    {
        var name = Path.GetFileName(path);
        if (name.Equals("Default", StringComparison.OrdinalIgnoreCase) ||
            name.Equals("Guest Profile", StringComparison.OrdinalIgnoreCase) ||
            name.Equals("System Profile", StringComparison.OrdinalIgnoreCase) ||
            name.StartsWith("Profile ", StringComparison.OrdinalIgnoreCase))
            return true;

        return new[] { "Preferences", "Bookmarks", "Login Data", "History" }
            .Any(marker => File.Exists(Path.Combine(path, marker)));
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


