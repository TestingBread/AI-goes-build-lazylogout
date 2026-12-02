# LazyLogout

LazyLogout is a local browser-profile cleanup utility for people who use shared computers, such as school, library, lab and public PCs. It is designed to remove locally stored browser credentials and session data when the user session ends.

## Supported platforms

| Platform | App type | Browser scope |
|---|---|---|
| Windows | System-tray app (.NET 8 / Windows Forms) | Google Chrome and Microsoft Edge |
| macOS 13 or later | Native menu-bar app (Swift / AppKit) | Google Chrome and Microsoft Edge |

Safari, Firefox, Chromium variants and browsers using custom user-data directories are not currently supported.

## What cleanup removes

LazyLogout closes the supported browsers and resets each recognized local browser profile. It removes profile contents and browser-wide state, then rebuilds Chromium's profile index with generic profile names and no stored account identifiers. The only original profile files retained are:

- `Bookmarks`
- `Bookmarks.bak`

This removes locally stored:

- Saved passwords and password metadata (including Chromium `Login Data` databases)
- Cookies and active website sessions
- Browser sign-in and local sync/profile state
- Browsing and download history
- Autofill data
- Local storage, IndexedDB, service-worker data and other site storage
- Cached browser data
- Extensions and extension data
- Browser profile preferences and settings

**Bookmarks are preserved.** Extensions and browser settings are reset and may need to be configured again. The next browser launch will create a fresh local profile around the preserved bookmarks.

If a browser does not close, macOS LazyLogout skips that browser's data rather than deleting files that may still be in use. The Windows version requests a normal close first and then terminates remaining browser processes before cleanup. If files cannot be removed, the Windows tray notification reports an incomplete cleanup; macOS records warnings in its cleanup log.

## Important security limitations

- This removes local Chrome/Edge profile data for the current operating-system user. It does not delete information stored in Google, Microsoft or other cloud accounts. Cloud-synced information may return if someone signs back into the same account and enables synchronization.
- On macOS, LazyLogout does not delete system Keychain items. It removes the Chromium profile database that stores saved-password entries, but does not erase unrelated credentials or application secrets from Keychain.
- Safari is intentionally excluded. Safari passwords can be tied to Apple's Passwords/iCloud Keychain system; deleting the system Keychain would affect other applications and is not a safe substitute for a Safari-specific cleanup implementation.
- Deleting files is not a certified forensic wipe. SSD wear-levelling, APFS snapshots, backups and cloud synchronization can leave other copies outside the browser profile.
- Only the default Chrome and Edge data locations are covered. A browser configured with a custom `--user-data-dir` or managed profile path may store data elsewhere.

LazyLogout is a best-effort local privacy aid. Do not treat it as a replacement for signing out of cloud accounts or for a managed public-computer kiosk policy.

## macOS

The macOS app is under `macOS/`, requires macOS 13 or later, and builds a universal binary for Apple Silicon and Intel Macs with Xcode Command Line Tools / Swift installed.

Build, run unit tests, and create the app bundle:

```sh
cd macOS
./scripts/build-app.sh
```

The app bundle is created at:

```
macOS/dist/LazyLogout.app
```

Move `LazyLogout.app` to `/Applications` or `~/Applications`, then open it. Use its menu-bar icon to:

- Turn automatic protection on or off (enabled by default).
- Clear Chrome and Edge data immediately after confirming.
- Enable or disable Start at Login.
- Open the cleanup log at `~/Library/Logs/LazyLogout/cleanup.log`.

With protection enabled, the app responds to macOS notifications before a user session switches out and when logout or power-off is requested. It does not trigger merely because the screen is locked.

Run the tests without creating the app bundle:

```sh
cd macOS
swift test
```

## Windows

The existing Windows tray app remains in the repository. Build with the .NET 8 SDK on Windows:

```bat
Build.bat
```

Or run:

```bat
dotnet restore
dotnet publish -c Release -r win-x64 --self-contained true /p:PublishSingleFile=true
```

The Windows project targets `net8.0-windows` and uses Windows Forms. It is not the macOS app.

## Automated checks

GitHub Actions runs the macOS Swift unit tests, builds the universal macOS application bundle, and builds the Windows .NET application on pushes and pull requests.
