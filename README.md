<div align="center">

<img src="docs/pill.png" alt="OMS showing a running Codex task" width="168">

# Oh My System (OMS)

**Dictate offline, follow your AI agents and control Windows from a compact desktop island.**

[![Platform](https://img.shields.io/badge/Windows-x64-91caff?style=flat-square)](#get-started)
[![License](https://img.shields.io/badge/license-GPL--3.0-c7adff?style=flat-square)](LICENSE)

[Windows x64 installer · 0.5.10](https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v0.5.10/OhMySystem-0.5.10-windows-x64-setup.exe) · [Portable ZIP](https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v0.5.10/OhMySystem-0.5.10-windows-x64.zip) · [Release notes](https://github.com/shastitko1970-netizen/OhMySystem/releases/tag/v0.5.10) · [Руководство на русском](docs/guide.ru.md) · [Report an issue](https://github.com/shastitko1970-netizen/OhMySystem/issues/new/choose)

</div>

OMS sits above your work on the primary display. A new update from your selected agent briefly stretches the pill. Open it to read recent steps, switch to music or start a focus session. Leave it alone and it shrinks to a small drop at the edge of the screen.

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

While the island is visible, Windows reports a coarse direction when the pointer is nearby. OMS stores no cursor history. Turning off animation effects in Windows stops animated gestures and idle routines.

## Get started

OMS **0.5.10+18** is a Windows x64 preview. Click the gear and select **EN** or **RU** in the settings header. The language changes immediately and is saved for the next launch. The initial language is Russian.

- **Install** with the [English or Russian setup wizard](https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v0.5.10/OhMySystem-0.5.10-windows-x64-setup.exe). It creates a Start menu shortcut and installs for your Windows account under `%LOCALAPPDATA%\Programs\OhMySystem`. A desktop shortcut is optional.
- **Run portably** by extracting the [entire ZIP](https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v0.5.10/OhMySystem-0.5.10-windows-x64.zip) and opening `OhMySystem.exe`. Keep the DLL and both folders, `data` and `agents`, beside it. If a runtime is missing, install the [Microsoft Visual C++ x64 Redistributable](https://aka.ms/vs/17/release/vc_redist.x64.exe).
- **Update** from **Settings → Updates → Check for updates**. Leave previews enabled for 0.5.x. Save drafts and temporary files, then click **Download and install** and keep the panel open. OMS checks the size and SHA-256 supplied by GitHub and launches the wizard. Your existing portable folder stays in place. The installer is unsigned. See [installation and update details](docs/updates.md) and the [installer checksum](https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v0.5.10/OhMySystem-0.5.10-windows-x64-setup.exe.sha256).

| To do this | Use |
| --- | --- |
| Show a hidden island | Click its tray icon or launch the executable again |
| Open settings | Use the gear in the expanded island or workspace, or right-click the island or tray icon and choose **Settings** |
| Open the workspace | Press **Ctrl+Alt+I**, click the grid next to the palette, or right-click the island or tray icon and select **Workspace** |
| Switch workspace tabs | **Ctrl+1** for sessions, **Ctrl+2** for files, **Ctrl+3** for notes, **Ctrl+4** for clipboard history, **Ctrl+5** for widgets |
| Paste from history | Focus the destination, press **Ctrl+Alt+V**, search and press **Enter**. **Ctrl+Enter** only copies |
| Return to the island | Click **Back to island** or press **Esc** |
| Review a task | Select your agent, use the step arrows and click the counter to follow the latest update |
| Control the current Windows player | Select the music note |
| Browse Spotify | Select the music note, then Spotify. Use **Back to island** or **Esc** to go back without signing out |
| Change the look | Choose **Settings → Island → Appearance**. Pick a theme or edit five colors with RGB or HEX |
| Adjust idle behavior | Pick 15 seconds, 1 minute, 3 minutes or never. The main panel collapses after 20 idle seconds |

### Choose an AI agent

Open **Settings → AI agent** and pick one source. Codex is the default. The pill, activity card and agent widget follow your selection. Check **Last signal** after starting a new task. Switching sources keeps earlier tasks in **Sessions**, where you can search by agent name.

**Claude Code, Cursor, Gemini CLI, Antigravity, OpenCode and Hermes** have experimental adapters. They require manual setup and have not been verified with the real clients. For hook-based tools, use **Copy JSON** and merge the entries with your existing configuration. For OpenCode or Hermes, open **Adapters folder** and copy the plugin to the indicated location. Restart the agent. See the [adapter guide](docs/agents.md).

Adapters report task status and steps, including input requests when supported. Review permissions inside the agent. Clicking an experimental agent alert opens the corresponding task in Sessions. Chat links, final replies and pasting files into a draft remain Codex features.

### Live activities

Follow an agent task while watching your focus countdown and controlling the current Windows media session. The mini-player shows cover art and progress when available. Tap the artwork to open the player. Play, pause and skip depend on what the source app exposes.

### Windows alerts and shortcuts

![Windows alerts with sample device names](docs/events.png)

Open **Settings → Events** and select **Volume**. The slider controls the current Windows output and the speaker button toggles mute. Select **Brightness** to adjust a supported built-in panel, or **Battery** to read the charge and power source. For audio devices, USB and Bluetooth, the panel explicitly labels notification examples. The switches on the right only control notifications.

![Event settings](docs/settings.png)

Click a banner to dismiss it. Alerts appear on the pill and the regular expanded island. They are skipped while the workspace, Spotify, settings or palette is open. Windows notifications remain enabled. Hardware and drivers determine which sources are available. Detection can take a few seconds, and very brief changes can be missed.

Choose a display time of 2, 3, 5 or 8 seconds, hide device names, use one accent or category colors, and decide whether alerts wake the drop. The low-battery threshold defaults to 20% and can be changed to 10, 15 or 30%. There is also a warning when the battery falls to 5% on battery power.

### Act on agent updates

Click the notification text to follow a linked Codex chat. The graph opens the exact session, the pin keeps it in the journal, and × dismisses the banner. A file counter replaces the graph when previews are available. The companion looks over edits and raises a hand when an adapter requests attention. Review permissions in the agent itself.

Sessions show elapsed time and counts for the retained actions and comments (up to 96 steps). Search by filename and expand a row to read added and removed lines. Only completed, structured Codex Desktop edits in the detected OMS checkout qualify. The latest preview per file stays in memory for up to 24 files per task. Shell writes and other workspaces are outside this view. Treat previews as potentially private.

**Settings → Island** lets you choose the original drop or a glance at remaining Codex limits. Each percentage belongs to the window beside it. Only local Codex samples from the project are used. The clock takes over after 20 minutes without a sample or when limits reset.

### Local dictation

1. Focus a text field. Press **Ctrl+Alt+Space**, speak and press again. **Esc** cancels. The indicator shows actual input levels. Record up to five minutes. Settings → Dictation shows the default Windows input and lets you pin a specific microphone. A disconnected pinned device stops recording from starting. Auto language detection stays on by default. Choose **Auto RU + EN** to exclude Ukrainian. TinyASR selects a language per decoding pass, so it can transcribe isolated English terms phonetically. The RU + EN product-name option converts familiar spellings such as «гитхаб» to GitHub. Personal dictionary entries take precedence.
2. Open **Settings → Dictation** to switch to hold-to-talk or assign a shortcut. Click the current binding and press a combination, or select **Mouse 4** or **Mouse 5**. The selected side button replaces Back or Forward while OMS runs. Use the default side button assignment in mouse software. F13–F24 work too. A conflict is shown beside the binding.
3. Auto-paste inserts text into the focused field after recording. You can also choose clipboard only, a new note or a focused Codex draft. OMS never presses Enter. The optional Windows clipboard copy is on by default. Turn it off to type text directly without replacing the clipboard. If focus changes, OMS skips insertion. Refocus the field and repeat the paste. A browser or editor may reuse a focus handle. Check the active field before finishing.
4. Press **Ctrl+Alt+J** to paste the last transcript again. The last phrase lives in memory until you forget it or exit. Clipboard history has a separate voice filter. Opt in to history and persistence in Clipboard settings. Pausing recording also pauses transcript history. Voice notes are ordinary unencrypted notes. The system clipboard may be shared through your Windows clipboard settings.
5. Turn on **Bottom bar** for hover controls. Its recording indicator also appears when the resting bar is hidden. The dictionary accepts one literal phrase per line, e.g. `oh my system = Oh My System`. Rules live in local preferences.

The [TinyASR engine](voice/README.md) runs on the CPU with English, Russian and Ukrainian, automatically or with a fixed language. The release includes the model. OMS does not store audio or upload it. The first use loads the model while capturing speech. The old IslandBot data folder remains in place to preserve settings and encrypted histories.

**Settings → Events → Volume keys · β** optionally handles volume up, down and mute through Core Audio. Enable volume alerts first. Windows keeps control if registration fails. Turning it off or exiting releases the keys. Some devices can still show their own overlay. Brightness now checks the panel reading when a driver returns an ambiguous result.

### Keep widgets beside the island

![Pinned widgets to the right of the main activity](docs/side-widgets.png)

Open **Settings → Pill widgets** and choose up to three widgets in order. **On the right** is the default. The island widens and the widgets scroll horizontally if space runs out. Choose **Below** to put them under the main card. The collapsed pill keeps quick shortcuts. In the widget editor, select a tile and click **Pin to pill**. Unpin a widget to free a slot.

Clicking outside collapses the island by default. Change this in **Settings → Island**. Note drafts survive panel changes in memory. Save before quitting.

### Workspace

![Widget board with sample data](docs/widgets.png)

**Widgets.** Open the grid or press **Ctrl+5** in the workspace. The gallery contains **12 widgets**. Music, Clock, Calendar, Focus, the selected AI agent and Notes are on the starter board. **Add** also offers Files, Clipboard and four Windows widgets.

| Windows widget | What it does |
| --- | --- |
| System | Shows CPU and RAM use and opens Task Manager |
| Battery | Shows charge and power source and opens power settings |
| Volume | Adjusts the default audio output and toggles mute |
| Windows | Launches Calculator, Task Manager, Display or Sound settings |

Select **Customize** to drag tiles or move them with arrows. Click a tile in edit mode to change its size (1×1, 2×1 or 2×2), background, local picture and accent. **Music → Album art** fills the tile with the current artwork when supplied. **Show media subtitle** displays an extra line of metadata below the artist when the player supplies it. Synchronized lyrics are unavailable. The board packs tiles into two to four columns. Your layout and colors survive restarts. Keep local images in place. The workspace and Spotify can expand to 816 logical pixels.

**Sessions.** Search by project, task number, reply or step. Select a task to review its timestamped activity and copy an available answer. Pin tasks you want to keep at the top. Clearing history preserves pinned and running tasks. The journal holds up to 64 tasks, including up to 16 pins, with up to 96 steps and 65,536 characters of reply per task. Use **In memory** in Sessions to opt into encrypted local storage. The launch icon opens a known Codex thread using the registered Windows handler. Entries without a verified thread ID have no link. After 30 minutes of silence, a task is marked as having no updates.

**Files.** Drop files onto the island or click **Add**. The pocket holds up to 100 local files. New items point to their originals until you quit. Click **Save** to keep copies of the selected temporary files across restarts. With no selection, this saves all temporary items. Further actions on a saved row use its copy. Removing a row leaves both the original and any saved copy on disk. Drag a file out to copy it, reveal it in Explorer or copy its path. Select files to create a ZIP, or leave everything unselected to archive the whole pocket. Use a new ZIP filename. Duplicate names get numbered inside the archive. Folders, network paths and reparse points are unsupported.

**Draft a Codex message.** Choose Codex in **Settings → AI agent** to make **To Codex** available. Open the intended chat in Codex for Windows. In the pocket select one or more files, or leave a single file in the list. **To Codex** replaces the Windows clipboard with those file references and attempts a paste into the visible Codex editor. It never presses Enter. If the target is ambiguous, paste manually with Ctrl+V. Check the draft before sending. **Copy** only copies files. The small copy icon on each row copies its path as text.

**Clipboard history.** Enable capture under **Clipboard**. Click the shortcut in the header to change it. Search by content, source app or file name. Filter text, code, links, colors, files and images. Preview links locally without contacting the site. Pin with **Ctrl+P**, pause recording before copying sensitive data and clear entries when done. Filtering cannot catch every secret. History defaults to memory only, with a limit of 150 entries, 20 pins and a 32 MiB payload budget. Long previews load in chunks. Text is limited to 4,194,304 UTF-16 code units per entry. Choose **Save to disk** or click **In memory** to keep entries and pins across restarts. Windows DPAPI protects each history separately for the current user. Save important in-memory entries before closing an older version. Pasting replaces the Windows clipboard. If Windows cannot restore the original target, use **Ctrl+V** yourself.

**Notes.** Save a note or HTTP(S) link with **Ctrl+Enter**. Search, edit, pin, copy or undo a deletion. Links open in your default browser on request. The notebook persists in plain text. Keep sensitive information out of notes.

### Where data lives

The default folder is `%LOCALAPPDATA%\IslandBot`. Open **Settings → Storage → Choose folder** to pick a local parent folder. OMS creates a new `IslandBot` subfolder, adding a number if needed, and copies the notebook (`notebook.json`), saved pocket index (`pocket.json`) and listed copies (`Files`). The original folder stays in place. This is a one-time copy, with no ongoing sync. Keep the new folder accessible. Notes and file copies are **unencrypted**.

Preferences, the folder pointer (`storage.json`) and the two optional encrypted histories (`clipboard.vault`, `codex.vault`) stay in the local Windows profile. Turning off persistence removes the corresponding vault. Turning off clipboard capture also clears the app’s in-memory history. Pause capture if you want to keep it.

### Codex and privacy

Click the active task on the pill, the text of a completed answer in the main card or the arrow next to a task to open its chat. Use the down arrow on the pill to expand the island instead. **Settings → AI agent → Show completion** controls the seven-second completion alert shown on the collapsed pill. Windows must have a registered Codex handler, and the task must include a valid thread ID. If launching fails, open the task details in Sessions and use the copy-link fallback.

The answer card and Sessions render Markdown headings, emphasis, lists, quotes, tables, inline code and scrollable code blocks. Click an HTTP(S) link to open the browser. Remote images stay unloaded. Up to four local PNG or JPEG previews per reply can be displayed from the trusted project folder. Each image must be at most 4 MiB, 16 megapixels and 8,192 pixels per side. Click to zoom inside the island. Replies longer than 65,536 UTF-16 code units fall back to plain text. Network paths, parent traversal and symlinks are excluded.

By default the app reads recent local Codex Desktop session files to show activity, project folder names and general actions. Select **All projects** in the Codex card to switch to hooks only. **Switching off local monitoring clears the entire session journal, including saved entries and pins.** Click **Hook only** to resume monitoring. The local file format can change across Codex versions.

The local reader shows public progress messages and available final answers only for a matching project folder. It looks for an OMS checkout above the executable or uses the folder you explicitly set in `ISLANDBOT_PROJECT_ROOT`. A standalone build outside a checkout shows general actions by default. The compact card keeps up to 24 recent steps. Previews and replies can be visible during screen sharing.

[Optional project hooks](tools/README.md) can also deliver the final response via a short-lived local file. No hooks are installed automatically.

### Spotify

Windows media controls work independently. The Spotify panel adds search, playlists, liked tracks, a queue and device selection. You need Spotify Premium for playback control, your own Spotify app registration and a Spotify Connect player. Follow the [connection guide](docs/spotify.md). Sign-in uses a browser and PKCE. The refresh token is stored in Windows Credential Manager.

## Build from source

Use PowerShell 7, stable Rust (x64 MSVC), Flutter 3.50.1 and Visual Studio 2022 with **Desktop development with C++** and a Windows SDK. Run these commands from the checkout in PowerShell.

```powershell
pwsh -NoProfile -File voice/build.ps1
flutter pub get
dart analyze lib test tools
flutter test --no-test-assets
flutter build windows --release
```

The release bundle is in `build/windows/x64/runner/Release`. Stage the portable ZIP with its guides, licenses and `agents` directory. [Build and test the installer](docs/updates.md) with Inno Setup, then upload the ZIP, setup EXE and both SHA-256 files manually to GitHub Releases. No GitHub Actions workflow publishes builds. The next patch after `0.5.10` is `0.5.10`.

To verify a downloaded ZIP in PowerShell, run the following commands in the download directory alongside the matching [checksum file](https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v0.5.10/OhMySystem-0.5.10-windows-x64.zip.sha256).

```powershell
$zip = "OhMySystem-0.5.10-windows-x64.zip"
$expected = (Get-Content "$zip.sha256" -Raw).Split(" ")[0]
(Get-FileHash $zip -Algorithm SHA256).Hash -eq $expected
```

## Limitations and contributions

- The primary monitor is the only supported display. Focus sessions reset when the app exits.
- If **Ctrl+Alt+V** is taken, automatic mode tries **Ctrl+Alt+Shift+V**, then **Ctrl+Alt+B**. Check the active shortcut in the tray menu. If another program owns **Ctrl+Alt+I**, use the grid or the context menu. The menu displays the shortcut only when Windows registered it successfully.
- Flutter on Windows can crash while an accessibility client reads a changing interface. See [Flutter issue 195399](https://github.com/flutter/flutter/issues/195399). Relaunch OMS if it disappears.
- Please include Windows version, scaling and reproduction steps in bug reports. Remove private messages, account names, local paths and credentials. For UI changes, include a screenshot and a reduced-motion check.

## Inspiration

- [LaunchMe Notch](https://launchmeapp.com/notch/) inspired the expandable widgets and compact activities.
- [Coucou](https://github.com/Louis-CFM/coucou) inspired the event-driven character, its reactions and the session board.
- [Sileo](https://github.com/hiaaryan/sileo) informed the timing of shape and content transitions.
- [Nusa](https://rama2555.github.io/nusa/) is a reference for compact Windows interactions.
- [Grok](https://x.ai/grok) inspired the round silhouette and hands.

OMS is an independent project with an original mascot. It is not affiliated with Spotify, OpenAI or the projects above.

## License

Copyright © 2026 IslandBot contributors. Distributed under the [GNU General Public License v3.0](LICENSE) (GPL-3.0-only).
