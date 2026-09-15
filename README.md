# LazyLogout

Windows tray app that attempts to protect against forgotten browser sessions.

## What it does

- Shows a tray icon with ON/OFF state.
- Starts with Windows when you enable that menu item.
- On Windows logoff/shutdown, closes Chrome and Edge and removes their cookie databases.
- The manual `Log out browser sessions now` command does the same immediately.

## Important

This is a local browser-session cleanup tool, not a Google Account API logout tool.
It clears Chrome/Edge cookies for all profiles, so it can sign you out of other websites too.
It does not delete saved passwords, bookmarks, or browser profiles.

## Build

Install the .NET 8 SDK, then open CMD in this folder:

    dotnet restore
    dotnet publish -c Release -r win-x64 --self-contained true /p:PublishSingleFile=true

The EXE will be in:

    bin\Release\net8.0-windows\win-x64\publish\LazyLogout.exe

Copy `lazylogout.ico` beside the project before building.

## Use

Run the EXE. Its shield icon appears in the Windows notification area.
Right-click it to enable/disable protection or perform an immediate cleanup.

## Build by ai to make sure my accout always logout in public use computer or school pc

