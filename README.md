<div align="center">

<img src="docs/pill.png" alt="IslandBot showing a running Codex task" width="168">

# IslandBot

**Follow Codex tasks, collect files and jot down notes without leaving your Windows desktop.**

[![Platform](https://img.shields.io/badge/Windows-x64-91caff?style=flat-square)](#get-started)
[![License](https://img.shields.io/badge/license-GPL--3.0-c7adff?style=flat-square)](LICENSE)

[Download Windows x64 · 0.5.6](https://github.com/shastitko1970-netizen/IslandBot/releases/download/v0.5.6/IslandBot-0.5.6-windows-x64.zip) · [Releases](https://github.com/shastitko1970-netizen/IslandBot/releases) · [Руководство на русском](docs/guide.ru.md) · [Spotify setup](docs/spotify.md) · [Report an issue](https://github.com/shastitko1970-netizen/IslandBot/issues/new/choose)

</div>

IslandBot sits above your work on the primary display. A new Codex update briefly stretches the pill. Open it to read recent steps, switch to music or start a focus session. Leave it alone and it shrinks to a small drop at the edge of the screen.

<table>
<tr><td width="50%" valign="top">
<h3>Focus</h3>
<img src="docs/focus.png" alt="Focus timer with four session lengths" width="380">
<p>Start a 5, 15, 25 or 45 minute session. Tap the character to play with it. Click the down arrow to expand the island.</p>
</td><td width="50%" valign="top">
<h3>Appearance</h3>
<img src="docs/palette.png" alt="Palette editor with a live preview and contrast check" width="380">
</td></tr>
</table>

## Meet the little companion

<img src="docs/mascot.gif" alt="Twelve in-app reactions including a high five, a head rub, dancing and celebrating a completed task" width="640">

Tap the face to wave, tap twice for a giggle or three times quickly for a dizzy spin. Try a high five on either hand, pull a paw, rub the forehead or hold the face for a hug. The character also looks around, stretches and dozes off between activities.

While the island is visible, Windows reports a coarse direction when the pointer is nearby. IslandBot stores no cursor history. Turning off animation effects in Windows stops animated gestures and idle routines.

## Get started

IslandBot **0.5.6+14** is a Windows x64 preview with a Russian interface. Extract the entire release ZIP and run `island_bot.exe`. Keep the DLL and `data` directory alongside it. If Windows reports a missing runtime, install the [Microsoft Visual C++ x64 Redistributable](https://aka.ms/vs/17/release/vc_redist.x64.exe).

| To do this | Use |
| --- | --- |
| Show a hidden island | Click its tray icon or launch the executable again |
| Open settings | Use the gear in the expanded island or workspace, or right-click the island or tray icon and choose **Настройки** |
| Open the workspace | Press **Ctrl+Alt+I**, click the grid next to the palette, or right-click the island or tray icon and select **Рабочая панель** |
| Switch workspace tabs | **Ctrl+1** for sessions, **Ctrl+2** for files, **Ctrl+3** for notes, **Ctrl+4** for clipboard history, **Ctrl+5** for widgets |
| Paste from history | Focus the destination, press **Ctrl+Alt+V**, search and press **Enter**. **Ctrl+Enter** only copies |
| Return to the island | Click **К островку** or press **Esc** |
| Review a task | Select Codex, use the step arrows and click the counter to follow the latest update |
| Control the current Windows player | Select the music note |
| Browse Spotify | Select the music note, then Spotify. Use **К островку** or **Esc** to go back without signing out |
| Change the look | Choose **Настройки → Островок → Оформление**. Pick a theme or edit five colors with RGB or HEX |
| Adjust idle behavior | Pick 15 seconds, 1 minute, 3 minutes or never. The main panel collapses after 20 idle seconds |

### Live activities

Follow a Codex turn while watching your focus countdown and controlling the current Windows media session. The mini-player shows cover art and progress when available. Tap the artwork to open the player. Play, pause and skip depend on what the source app exposes.

### Windows alerts and shortcuts

![Windows alerts with sample device names](docs/events.png)

Open **Настройки → События**. Click a category name to preview its banner, then use the switch on the right to enable or disable it. IslandBot can show changes to volume and mute, built-in display brightness, power and charging, audio outputs, USB and Bluetooth connections. It leaves Windows notifications enabled. Click a banner to dismiss it. Alerts appear on the pill and the regular expanded island. They are skipped while the workspace, Spotify, settings or palette is open. Hardware and drivers determine which sources are available. Detection can take a few seconds, and very brief changes can be missed.

Choose a display time of 2, 3, 5 or 8 seconds, hide device names, use one accent or category colors, and decide whether alerts wake the drop. The low-battery threshold defaults to 20% and can be changed to 10, 15 or 30%. There is also a warning when the battery falls to 5% on battery power.

In **Настройки → Таблетка**, choose up to three widgets in the order you want them. They appear as shortcuts on the pill and below the tabs when expanded. You can also select a widget in the board editor and click **В таблетку**. Unpin a widget to free a slot. Clicking outside collapses the island by default. You can disable this in **Настройки → Островок** or adjust the idle delay there. Note drafts survive panel changes in memory. Save before quitting. The other settings pages cover clipboard capture and shortcuts, Codex notifications and storage.

### Workspace

![Widget board with sample data](docs/widgets.png)

**Виджеты · Widgets.** Use the grid button on the island or press **Ctrl+5** inside the workspace. Six widgets appear by default. Add files and clipboard from the gallery. Select **Настроить** to drag tiles or move them with arrows. Click a tile in edit mode to change its size (1×1, 2×1 or 2×2), background, local picture and accent. The board packs tiles into two to four columns. Your layout and colors survive restarts. Images are referenced by local path, so keep the original file in place. The workspace and Spotify can expand to 816 logical pixels.

**Сессии · Sessions.** Search by project, task number, reply or step. Select a task to review its timestamped activity and copy an available answer. Pin tasks you want to keep at the top. Clearing history preserves pinned and running tasks. The journal holds up to 64 tasks, including up to 16 pins, with up to 96 steps and 65,536 characters of reply per task. Use **В памяти** in Sessions to opt into encrypted local storage. The launch icon opens a known Codex thread using the registered Windows handler. Entries without a verified thread ID have no link. After 30 minutes of silence, a task is marked as having no updates.

**Файлы · Files.** Drop files onto the island or click **Добавить**. The pocket holds up to 100 local files. New items point to their originals until you quit. Click **Сохранить** to keep copies of the selected temporary files across restarts. With no selection, this saves all temporary items. Further actions on a saved row use its copy. Removing a row leaves both the original and any saved copy on disk. Drag a file out to copy it, reveal it in Explorer or copy its path. Select files to create a ZIP, or leave everything unselected to archive the whole pocket. Use a new ZIP filename. Duplicate names get numbered inside the archive. Folders, network paths and reparse points are unsupported.

**Draft a Codex message.** Open the intended chat in Codex for Windows. In the pocket select one or more files, or leave a single file in the list. **В Codex** replaces the Windows clipboard with those file references and attempts a paste into the visible Codex editor. It never presses Enter. If the target is ambiguous, paste manually with Ctrl+V. Check the draft before sending. **Копировать** only copies files. The small copy icon on each row copies its path as text.

**Буфер · Clipboard history.** Enable capture under **Буфер**. Click the shortcut in the header to change it. Search by content, source app or file name. Filter text, code, links, colors, files and images. Preview links locally without contacting the site. Pin with **Ctrl+P**, pause recording before copying sensitive data and clear entries when done. Filtering cannot catch every secret. History defaults to memory only, with a limit of 150 entries, 20 pins and a 32 MiB payload budget. Long previews load in chunks. Text is limited to 4,194,304 UTF-16 code units per entry. Choose **Сохранять на диске** or click **В памяти** to keep entries and pins across restarts. Windows DPAPI protects each history separately for the current user. Save important in-memory entries before closing an older version. Pasting replaces the Windows clipboard. If Windows cannot restore the original target, use **Ctrl+V** yourself.

**Заметки · Notes.** Save a note or HTTP(S) link with **Ctrl+Enter**. Search, edit, pin, copy or undo a deletion. Links open in your default browser on request. The notebook persists in plain text. Keep sensitive information out of notes.

### Where data lives

The default folder is `%LOCALAPPDATA%\IslandBot`. Open **Настройки → Хранилище → Выбрать папку** to pick a local parent folder. IslandBot creates a new `IslandBot` subfolder, adding a number if needed, and copies the notebook (`notebook.json`), saved pocket index (`pocket.json`) and listed copies (`Files`). The original folder stays in place. This is a one-time copy, with no ongoing sync. Keep the new folder accessible. Notes and file copies are **unencrypted**.

Preferences, the folder pointer (`storage.json`) and the two optional encrypted histories (`clipboard.vault`, `codex.vault`) stay in the local Windows profile. Turning off persistence removes the corresponding vault. Turning off clipboard capture also clears the app’s in-memory history. Pause capture if you want to keep it.

### Codex and privacy

Click the active task on the pill, the text of a completed answer in the main card or the arrow next to a task to open its chat. Use the down arrow on the pill to expand the island instead. **Настройки → Codex → Показывать завершение** controls the seven-second completion alert shown on the collapsed pill. Windows must have a registered Codex handler, and the task must include a valid thread ID. If launching fails, open the task details in Sessions and use the copy-link fallback.

The answer card and Sessions render Markdown headings, emphasis, lists, quotes, tables, inline code and scrollable code blocks. Click an HTTP(S) link to open the browser. Remote images stay unloaded. Up to four local PNG or JPEG previews per reply can be displayed from the trusted project folder. Each image must be at most 4 MiB, 16 megapixels and 8,192 pixels per side. Click to zoom inside the island. Replies longer than 65,536 UTF-16 code units fall back to plain text. Network paths, parent traversal and symlinks are excluded.

By default the app reads recent local Codex Desktop session files to show activity, project folder names and general actions. Select **Все проекты** in the Codex card to switch to hooks only. **Switching off local monitoring clears the entire session journal, including saved entries and pins.** Click **Только хук** to resume monitoring. The local file format can change across Codex versions.

The local reader shows public progress messages and available final answers only for a matching project folder. It looks for an IslandBot checkout above the executable or uses the folder you explicitly set in `ISLANDBOT_PROJECT_ROOT`. A standalone build outside a checkout shows general actions by default. The compact card keeps up to 24 recent steps. Previews and replies can be visible during screen sharing.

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

The complete bundle is in `build/windows/x64/runner/Release`. Releases are manual. Build and test locally, ZIP the contents of the release directory and upload the archive and its SHA-256 checksum directly to GitHub Releases. No GitHub Actions workflow publishes builds. Increment only the patch number for the next release, from `0.5.6` to `0.5.7`.

To verify a downloaded ZIP in PowerShell, run the following commands in the download directory alongside the matching [checksum file](https://github.com/shastitko1970-netizen/IslandBot/releases/download/v0.5.6/IslandBot-0.5.6-windows-x64.zip.sha256).

```powershell
$zip = "IslandBot-0.5.6-windows-x64.zip"
$expected = (Get-Content "$zip.sha256" -Raw).Split(" ")[0]
(Get-FileHash $zip -Algorithm SHA256).Hash -eq $expected
```

## Limitations and contributions

- The primary monitor is the only supported display. Focus sessions reset when the app exits.
- If **Ctrl+Alt+V** is taken, automatic mode tries **Ctrl+Alt+Shift+V**, then **Ctrl+Alt+B**. Check the active shortcut in the tray menu. If another program owns **Ctrl+Alt+I**, use the grid or the context menu. The menu displays the shortcut only when Windows registered it successfully.
- Flutter on Windows can crash while an accessibility client reads a changing interface. See [Flutter issue 195399](https://github.com/flutter/flutter/issues/195399). Relaunch IslandBot if it disappears.
- Please include Windows version, scaling and reproduction steps in bug reports. Remove private messages, account names, local paths and credentials. For UI changes, include a screenshot and a reduced-motion check.

## Inspiration

- [LaunchMe Notch](https://launchmeapp.com/notch/) inspired the expandable widgets and compact activities.
- [Coucou](https://github.com/Louis-CFM/coucou) inspired the event-driven character, its reactions and the session board.
- [Sileo](https://github.com/hiaaryan/sileo) informed the timing of shape and content transitions.
- [Nusa](https://rama2555.github.io/nusa/) is a reference for compact Windows interactions.
- [Grok](https://x.ai/grok) inspired the round silhouette and hands.

IslandBot is an independent project with an original mascot. It is not affiliated with Spotify, OpenAI or the projects above.

## License

Copyright © 2026 IslandBot contributors. Distributed under the [GNU General Public License v3.0](LICENSE) (GPL-3.0-only).
