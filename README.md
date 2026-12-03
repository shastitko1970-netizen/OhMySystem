<div align="center">

<img src="docs/pill.png" alt="IslandBot showing a running Codex task" width="168">

# IslandBot

**Codex updates, music and a focus timer at the top of your Windows desktop.**

[![Platform](https://img.shields.io/badge/Windows-x64-91caff?style=flat-square)](#get-started)
[![License](https://img.shields.io/badge/license-GPL--3.0-c7adff?style=flat-square)](LICENSE)

[Download Windows x64 · 0.5.0](https://github.com/shastitko1970-netizen/IslandBot/releases/download/v0.5.0/IslandBot-0.5.0-windows-x64.zip) · [Releases](https://github.com/shastitko1970-netizen/IslandBot/releases) · [Руководство на русском](docs/guide.ru.md) · [Spotify setup](docs/spotify.md) · [Report an issue](https://github.com/shastitko1970-netizen/IslandBot/issues/new/choose)

</div>

IslandBot sits above your work on the primary display. A new Codex update briefly stretches the pill. Open it to read recent steps, switch to music or start a focus session. Leave it alone and it shrinks to a small drop at the edge of the screen.

<table>
<tr><td width="50%" valign="top">
<h3>Focus</h3>
<img src="docs/focus.png" alt="Focus timer with four session lengths" width="380">
<p>Start a 5, 15, 25 or 45 minute session. Tap the character to play with it. Click the clock or arrow to open the island.</p>
</td><td width="50%" valign="top">
<h3>Appearance</h3>
<img src="docs/palette.png" alt="Palette editor with a live preview and contrast check" width="380">
</td></tr>
</table>

## Get started

This is a Windows x64 preview with a Russian interface. Extract the entire release ZIP and run `island_bot.exe`. Keep the DLL and `data` directory alongside it. If Windows reports a missing runtime, install the [Microsoft Visual C++ x64 Redistributable](https://aka.ms/vs/17/release/vc_redist.x64.exe).

| To do this | Use |
| --- | --- |
| Show a hidden island | Click its tray icon or launch the executable again |
| Review a task | Select Codex, use the step arrows and click the counter to follow the latest update |
| Control the current Windows player | Select the music note |
| Browse Spotify | Select the music note, then Spotify. Use **К островку** or **Esc** to go back without signing out |
| Change the look | Open the palette. Pick a theme or edit five colors with RGB or HEX |
| Adjust idle behavior | Pick 15 seconds, 1 minute, 3 minutes or never. The main panel collapses after 20 idle seconds |

### Codex and privacy

By default the app reads recent local Codex Desktop session files to show activity, project folder names and general actions. Select **Все проекты** in the Codex card to switch to hooks only. The local file format can change across Codex versions.

Public progress messages are shown only for a matching project folder. The app detects an enclosing IslandBot checkout or uses the folder you explicitly set in `ISLANDBOT_PROJECT_ROOT`. A standalone build outside a checkout shows general actions by default. Up to 24 recent steps are held in memory. These previews can be visible during screen sharing.

[Optional project hooks](tools/README.md) can also deliver the final response via a short-lived local file. No hooks are installed automatically.

### Spotify

Windows media controls work independently. The Spotify panel adds search, playlists, liked tracks, a queue and device selection. You need Spotify Premium for playback control, your own Spotify app registration and a Spotify Connect player. Follow the [connection guide](docs/spotify.md). Sign-in uses a browser and PKCE. The refresh token is stored in Windows Credential Manager.

## Build from source

Use Flutter 3.50.1 and Visual Studio 2022 with **Desktop development with C++** and a Windows SDK. Run these commands from the checkout in PowerShell.

```powershell
flutter pub get
dart analyze lib test tools
flutter test --no-test-assets
flutter build windows --release
```

The complete bundle is in `build/windows/x64/runner/Release`. Release ZIPs are built and tested locally, then uploaded directly to GitHub Releases with a SHA-256 checksum.

To verify a downloaded ZIP in PowerShell, run the following commands in the download directory alongside the matching [checksum file](https://github.com/shastitko1970-netizen/IslandBot/releases/download/v0.5.0/IslandBot-0.5.0-windows-x64.zip.sha256).

```powershell
$zip = "IslandBot-0.5.0-windows-x64.zip"
$expected = (Get-Content "$zip.sha256" -Raw).Split(" ")[0]
(Get-FileHash $zip -Algorithm SHA256).Hash -eq $expected
```

## Limitations and contributions

- The primary monitor is the only supported display. Focus sessions reset when the app exits.
- Flutter on Windows can crash while an accessibility client reads a changing interface. See [Flutter issue 195399](https://github.com/flutter/flutter/issues/195399). Relaunch IslandBot if it disappears.
- Please include Windows version, scaling and reproduction steps in bug reports. Remove private messages, account names, local paths and credentials. For UI changes, include a screenshot and a reduced-motion check.

## Inspiration

- [LaunchMe Notch](https://launchmeapp.com/notch/) inspired the expandable widgets and compact activities.
- [Coucou](https://github.com/Louis-CFM/coucou) inspired the event-driven character and its reactions.
- [Sileo](https://github.com/hiaaryan/sileo) informed the timing of shape and content transitions.
- [Nusa](https://rama2555.github.io/nusa/) is a reference for compact Windows interactions.
- [Grok](https://x.ai/grok) inspired the round silhouette and hands.

IslandBot is an independent project with an original mascot. It is not affiliated with Spotify, OpenAI or the projects above.

## License

Copyright © 2026 IslandBot contributors. Distributed under the [GNU General Public License v3.0](LICENSE) (GPL-3.0-only).
