<div align="center">

<img src="docs/icon.png" alt="" width="104" height="104">

# Oh My System

**Launch apps, dictate offline and follow your AI agents on Windows.**

[Launcher](#oms-launcher) &nbsp;·&nbsp; [Island](#oms-island) &nbsp;·&nbsp; [Voice](#oms-voice) &nbsp;·&nbsp; [Workspace](#workspace) &nbsp;·&nbsp; [Extensions](docs/extensions.md)

<a href="https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v0.6.0/OhMySystem-0.6.0-windows-x64-setup.exe"><img src="docs/badges/setup.svg" alt="Install for Windows x64"></a>&nbsp;
<a href="https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v0.6.0/OhMySystem-0.6.0-windows-x64.zip"><img src="docs/badges/portable.svg" alt="Download portable ZIP"></a>&nbsp;
<a href="https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v0.6.0/OMS-Launcher.mp4"><img src="docs/badges/watch.svg" alt="Watch the Launcher demo (MP4)"></a>

<a href="https://github.com/shastitko1970-netizen/OhMySystem/releases/tag/v0.6.0"><img src="docs/badges/release.svg" alt="Release v0.6.0"></a>
<a href="#get-started"><img src="docs/badges/platform.svg" alt="Windows x64"></a>
<a href="LICENSE"><img src="docs/badges/license.svg" alt="AGPL-3.0-only"></a>

English &nbsp;·&nbsp; [Українська](docs/guide.uk.md) &nbsp;·&nbsp; [Русский](docs/guide.ru.md)

</div>

<p align="center">
  <a href="https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v0.6.0/OMS-Launcher.mp4"><img src="docs/launcher.gif" alt="OMS Launcher keyboard walkthrough. Open the MP4 demo." width="720"></a>
</p>

| Start here | What happens |
| --- | --- |
| <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>L</kbd> | **Launcher** opens a translucent search window in the middle of the screen. The top island stays in place. |
| <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>Space</kbd> | **Voice** starts listening. Press again to insert your words into the active field. |
| Hover over the drop | **Island** expands at the top of your screen. Check an agent update, pause a track or start a focus session. |
| <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>I</kbd> | **Workspace** brings up your widgets, sessions, files, notes and clipboard history. |

## OMS Launcher

**0.7.0-rc.1 · Preview**

- **Settings → OMS Launcher** gives the top-edge and center layouts separate sizes. The larger top-edge layouts show the same Desktop rail as the center. Press **F6** to move the open Launcher and keep the query.
- Hold **Ctrl** and tap **Win** to toggle Island. Launcher has an Island button, and Island opens the same OMS tray as Launcher. When dictation is active, attached Launcher sits below the recording strip.
- **Settings → Island** offers light palettes. **Pill widgets** can be placed on either side or below and reordered from Settings.
- **Open Spotify app** opens the desktop app, with Spotify Web Player as a fallback. The Spotify panel shows the active repeat mode. **Start new lists without repeat** resets repeat for new selections.
- **Settings → Dictation** shows recent formatting attempts with outcomes and timing. The optional log uses the same history permission as dictation and stores metadata without audio or transcript text.

**0.7.0-beta.1 · Preview**

- **Projects** discovers recent projects from the local session journal. Search by name or folder, pin a project and open the latest session for each agent. Notes and local preview are under **Notes and preview**.
- **Settings → Services → ChatGPT** connects an eligible ChatGPT plan directly to OMS. AI Actions, context commands and the command builder share that connection. Connecting to OMS requires its own consent.
- Optional **Settings → Dictation → Proofread with ChatGPT** uses GPT‑6 Luna at low reasoning after TinyASR recognizes speech locally. Build 48 adds formatting time limits of Auto, 30, 60, 90 or 120 seconds. Auto scales with transcript length. Luna adds paragraphs, lists and punctuation. You can skip formatting to insert the local transcript. Multiline text uses clipboard paste and stays in Review when clipboard paste is unavailable.

**0.7.0-alpha.5 · Preview**

- **Game mode** offers Off, Full screen and Always in Settings. The small drop opens on click while game mode is active. The automatic setting follows Windows full-screen apps. Regular maximized windows keep the normal drop.
- **Island pop-ups** let you choose agent updates, Telegram messages and track changes separately. Media and the Telegram count have independent drop controls.
- **Little One** listens during dictation, celebrates a saved result and points out a transcript that needs review. Add **Dictation** or **Projects** from the widget picker and pin either to the island.

**0.7.0-alpha.4 · Preview**

- Select text and press **Ctrl+Alt+Shift+Space** to dictate a context action. Use **Stop and run** to see the result in Launcher, or stop and edit the recognized command first. Choose **Copy result** when you want to use it elsewhere.
- Use local commands such as **uppercase**, **lowercase** and **make a list**, or send a text task through the ChatGPT account connected to OMS. If an app does not expose a selection, paste the source into **Context action**.
- Choose **Web · Aside** or **History · Aside** to search through the installed CLI. These modes use the query field. They require a working Aside connection and history search uses its configured history access.

**0.7.0-alpha.3 · Preview**

- Pin apps from search results with **Ctrl+K**. On the home screen, drag a pin by its handle or use **Ctrl+K → Move up / Move down**. The order is shared by both Launcher layouts.
- Open **Filters and search → Customize home** to show, hide and reorder sections. The desktop panel and connected services have their own switches.
- Search for **System tray** to see running apps with known notification icons, battery status and quick links to sound, network settings, Bluetooth and Task Manager. Use **Open Windows tray** for app-specific menus and icons OMS cannot identify.

**0.7.0-alpha.2 · Preview**

- A shared black theme brings consistent surfaces, fields, buttons and selection states to the island, Launcher, settings and workspaces.
- The mouse side-button listener runs on a dedicated Windows message thread, so the UI thread is no longer responsible for handling system mouse events.

**0.7.0-alpha.1 · Preview**

- Esc and the trash button share a confirmation before discarding dictation. If delivery fails, open **Review last dictation** in Launcher to recover the original or processed text.
- Choose a minimum drop width, always-visible clock, battery and hover behavior in **Settings → Island**. Game mode keeps the drop small and opens it on click.
- Windows installations can move enabled startup to a per-user logon task. The update checker recognizes alpha, beta and release candidate tags, with previews opt-in.

**0.6.16 Experimental · Usability and stability**

- Click the destination, waveform or timer to use the island while recording. The red button finishes dictation. The bin asks before discarding. Escape closes the focused Launcher first. If the destination loses focus, check the recovery prompt.
- Open AI Actions from the Launcher header, type `AI Actions` or press **Ctrl+J**. Going back restores compact search and the previous query. Active rows in the full window have explicit Pin and Unpin actions.
- The idle island is narrower. Interrupted tasks show a brief message instead of a persistent stop symbol. The Launcher shows focus timer status.
- **Phone in Launcher** reads the local Phone Link device name and last contact when available. Windows can retain old timestamps. Only a current Bluetooth connection is described as connected. No messages, contacts or photos are requested. This optional cache format can change with Windows updates.

**0.6.15 Experimental · Quiet edges**

- Hovering the compact island highlights the chevron without drawing a second rounded background. System alerts share the island surface.
- The voice waveform advances every 40 ms while recording. Silence and missing samples clear the previous speech within the visible 1.2-second window. Only the meter repaints at this rate.

**0.6.14 Experimental · OMS Black**

The island stays flush with the top edge. Track and agent alerts briefly expand it for six seconds. Open it manually to keep it visible. Custom colors and the option to keep agent activity visible still work.

- Click the magnifier on the island for a compact search. Press **Ctrl+Alt+L** for the configured layout. Use **F6** or the position button to move the same search between the edge and the center. Search options include filters, previews and AI Actions.
- Click the Launcher microphone to dictate a query. Stop to search. The transcript stays in the search field and skips dictation history and clipboard delivery.
- Regular dictation now shows the destination, input level and elapsed time at the top. If insertion fails, use **Review** to recover the original transcript.

**0.6.12 Experimental · System tray and laptop controls** — [Download the preview](https://github.com/shastitko1970-netizen/OhMySystem/releases/tag/v0.6.12)

- Search for **tray** or use the dot grid on the island to open Windows’ own hidden icons. Right-click an icon for its app menu. On unsupported shell layouts or languages, Windows may focus the tray instead. Use the arrow keys and Enter.
- Enable **Brightness keys** under System events to adjust a supported built-in display by 5 percentage points with **Ctrl+Alt+PgUp / PgDn**. OEM function keys and their overlays stay intact.
- OMS can show changes to the Windows Precision Touchpad toggle where available. Search for **touchpad**, **camera privacy** or **taskbar settings** to open the corresponding Windows page.

**0.6.11 Experimental · Desktop and Launcher** — [Download the preview](https://github.com/shastitko1970-netizen/OhMySystem/releases/tag/v0.6.11)

- Type **settings** to open Windows Settings. Pin an app or command with the pin icon or **Ctrl+K**. Up to 24 pins appear before recent items.
- Open **Open windows** from Launcher or the island to switch, minimize or request closure with confirmation. Use Task Manager for background processes.
- Choose a Launcher size in settings. The optional phone shortcut opens Phone Link and shows the last known contact or Bluetooth connection. It does not read messages or battery data.
- Press **Ctrl+G** to explicitly send the current query to Google through the local Aside CLI. Ordinary local search stays separate.
- Choose tight corners, a wider curve or a centered camera gap in Island settings. The camera layout is a Windows preview.
- Use the installer to register OMS in Windows Installed apps. Portable copies remain independent.

**0.6.10 Experimental · Command builder and live drop** — [Download the preview](https://github.com/shastitko1970-netizen/OhMySystem/releases/tag/v0.6.10)

- Press **Ctrl+B** inside Launcher, name your command and choose its input and destination. For example, choose Launcher text → Create note and enter “Extract decisions and tasks with owners”. Save, search by name, review the exact request and send it. Only **Create note** saves the returned draft. **Ctrl+Enter** saves the editor or opens review. **Esc** goes back.
- **Ctrl+K → My commands** uses a selected search result. The sparkle button in a Google preview passes the visible excerpt or loaded message. Clipboard and dictation are imported only on click. Command names, instructions, preferences and the last handoff ID are stored locally in search-actions.json. Keep secrets out of templates. Text submitted to ChatGPT uses your plan.
- Choose **ChatGPT Dots** or an agent as a manual destination. Review, copy, paste and send yourself. Dots opens its website. Codex can open the latest linked thread. Other agents use a clipboard handoff. To bring a reply back, copy it including its initial OMS ID, reopen the command and import it. Only the last ID per command matches. The ID correlates replies and does not verify their author. OMS has no access to your Dot inbox or task status.
- **Settings → AI agent** adds optional background feeds to Sessions and Projects. Each project shows the latest session per agent. **Settings → Island** controls quiet work and optional track announcements. The live drop shows task count, focus, audio, watched Telegram counts and rounded time until quota reset. Add Gmail, Calendar, Drive or Telegram in the widget editor.

**0.6.9 Experimental · Telegram and Little One** — [Download the preview](https://github.com/shastitko1970-netizen/OhMySystem/releases/tag/v0.6.9)

Open Telegram in the island or Launcher to browse chats and review a text reply before sending. Choose which chats can wake the island. Message previews start hidden. [Set up your own Telegram application](docs/connections.md#telegram-desktop-setup).

Music now plays through idle mode. The drop shows a small animated equalizer and stays compact when the track changes. Little One has more room on the left. Scroll over the character or click the middle mouse button to try the new gestures.

**0.6.8 Experimental · Notion sync and Google search** — [Download the preview](https://github.com/shastitko1970-netizen/OhMySystem/releases/tag/v0.6.8)

Press **Ctrl+Alt+L**, then choose Gmail, Calendar or Drive. Search inside that service, move with ↑/↓ and press Enter to read a thread or open an event or file. **Ctrl+1/2/3** switch services. Esc restores the previous local query.

In **Notes → ↻ Notion**, connect a dedicated parent page. Preview a note before publishing or import a page by URL. Changes sync both ways. Compare conflicting edits and keep both copies. [Setup and limits](docs/connections.md#notion-sync)

**0.6.7 Experimental · Google and keyboard navigation** — [Download the preview](https://github.com/shastitko1970-netizen/OhMySystem/releases/tag/v0.6.7)

Open **Settings → Services** for Google. Each user supplies their own [Desktop OAuth client](docs/connections.md) and selects the services to connect. With the island panel in focus, Ctrl+1 through Ctrl+6 select Sessions, Files, Notes, Clipboard, Widgets and Projects. Both number rows and numpad digits work with Num Lock on.

**0.6.6 Experimental · Projects** — [Download the preview](https://github.com/shastitko1970-netizen/OhMySystem/releases/tag/v0.6.6)

Search for **Projects** in Launcher or press Ctrl+6 inside the workspace. Select **Add folder**, write project notes, enter an optional local URL such as http://localhost:3000 and save. OMS checks whether the local port accepts connections. Start your own server before opening the preview. No build or server is started automatically. Removing a card removes its notes, leaving the project folder untouched. Cards are local JSON in your chosen storage folder. The latest agent session matches by folder name. Duplicate names in the project list disable matching.

To start OMS at sign-in, open Settings → Island. The Windows installer also offers this option on first install.

**0.6.5 Experimental · AI Actions and voice tools** — [Download the preview](https://github.com/shastitko1970-netizen/OhMySystem/releases/tag/v0.6.5)

- Filter results using the sliders beside the search field. Press **Ctrl+D** to save a named query with its scope. Type a saved name prefix and press Enter to recall the first match. Queries and action settings are stored locally as plain text in `%LOCALAPPDATA%/IslandBot/search-actions.json`. Avoid saving secrets.
- **Ctrl+P** shows the selected path, calculation details or up to 1,200 characters of a permitted note or clipboard match. Esc returns to results. File contents are never read by this preview.
- **Ctrl+J** starts with your query. **Ctrl+K → AI Actions** starts with the selected preview. Review the input, open the sliders to pick a model from your ChatGPT catalog, set reasoning effort and edit the instruction, then allow plan usage and click Send. Leaving the panel cancels local processing. A submitted request can still count against your plan.
- In the voice dictionary, add `@report = Summary\nPlans` and dictate “report” by itself. In AI Actions, the mic button imports your last raw dictation for review. If you select text in the OMS editor first, a last dictation of “uppercase”, “lowercase” or “make a list” previews a local edit. Copy the result or return to the original. No global selection capture. The last raw transcript stays in memory until forgotten or exit.
- Connect ChatGPT under **Settings → Services**. Windows DPAPI encrypts the OMS connection for the current Windows user. AI Actions sends the instruction and editable input with response storage disabled. AI search suggests a phrase for you to run locally. Copy the answer to use it.

**0.6.3 Experimental** reduced duplicate ranking work and limited decoded image caches.

**0.6.2 Experimental · Windows power commands.** Search for `shutdown`, `restart`, `sleep`, `hibernate`, `lock` or `logout`. Confirm in Windows or press Esc to cancel. Try `shutdown 30m` or `shutdown 2h`. The timer runs in OMS for up to 24 hours. Cancel with the × on the pill or `cancel shutdown`. Quitting OMS cancels it. Save work before confirming.

**[Services](docs/connections.md)** includes Google and Telegram panels and web shortcuts for ChatGPT, Dots and Notion. In Notes, choose **Copy and open** to prepare a handoff, then paste and review it yourself.

Open the launcher from the magnifying glass, tray menu or **Ctrl+Alt+L**. Start typing immediately. Move with **↑** and **↓**, press **Enter** to run the highlighted result and **Esc** to go back. **Ctrl+K** opens actions for the selected item. **Ctrl+,** opens **Customize launcher**.

Press **Ctrl+Shift+F** to switch between **All** and **Files** without retyping the query. The Files view searches filenames only and skips private sources. Use **Page Up** and **Page Down** to move through longer lists. Matches are highlighted as you type. If you open search frequently, turn on **Settings → OMS Launcher → Keep Launcher ready**. This loads the search window in the background and uses more memory. With the option off (the default), OMS releases the search process 15 seconds after you close it.

<p align="center">
  <img src="docs/launcher.png" alt="The standalone OMS search window with the selected command and its keyboard hints" width="690">
</p>

<details>
<summary>See the seven web shortcuts in Settings</summary>

<img src="docs/services.png" width="680" alt="Settings with Gmail, Google Drive, Calendar, ChatGPT, Dots, Notion and Telegram destinations">

</details>

### Try these searches

| Type | Result |
| --- | --- |
| `sound` or `звук` | Open Windows sound settings. Built-in commands accept English, Ukrainian and Russian in any interface language. |
| `25` | Start a 25-minute focus session on the island. |
| `20% of 150` or `sqrt(81) + 5` | Get **30** or **14**. Use Enter to copy the answer. |
| `1 GiB to MiB` or `32°F to C` | Convert data sizes or temperatures. Distance, area, weight, volume, time and speed also work. |
| `50 USD to EUR` | See a reference conversion and the rate date. [Frankfurter](https://frankfurter.dev/) supplies the rate table. OMS sends the same request for every pair, without your amount or search text. The cache refreshes on demand after six hours. |
| `file invoice` | Find files and folders by name. Press **Ctrl+K** to copy a path or show the item in Explorer. |
| `move window left` or `center window` | Position the app that had focus before you opened Launcher. You can also move it right, maximize, restore or minimize it. |
| `new desktop`, `next desktop`, `previous desktop` or `task view` | Use the corresponding Windows virtual desktop controls. |
| `spotify`, `notes` or `sessions` | Jump straight into a module. |

<table>
<tr>
<td width="50%" valign="top"><img src="docs/calculator.png" alt="A calculation in the search field with its result" width="420"><br><strong>Calculate in place</strong><br>Use decimal points or commas. Calculations and unit conversions work offline.</td>
<td width="50%" valign="top"><img src="docs/actions.png" alt="Actions for a selected search result" width="420"><br><strong>Choose an action</strong><br>Press Ctrl+K to see what you can do with the selected result.</td>
</tr>
</table>

If nothing matches, OMS tries the same keys on the other two keyboard layouts. For example, `срфепзе` finds ChatGPT when it is installed. Windows keeps your current layout.

**Local files.** Name search starts at two characters. Add `file ` to narrow the search. OMS checks Desktop, Downloads, Documents, Pictures, Videos and Music on local fixed drives. Windows Search provides indexed matches. A short scan of the same folders also catches some recent or unindexed items. Results are limited to 32. Hidden items, system files, offline placeholders and junctions are skipped. Common documents and media open directly. For other types, use Explorer. OMS reads names and paths only.

### Make it yours

Open **Customize launcher** with the sliders button or **Ctrl+,**.

- **Quicklink** gives a web address a short name. Save your team's project board as `board`.
- **Custom command** gives an installed app or OMS action an alias. Map `write` to Quick notes.
- **Extension** imports a JSON collection of commands and links. Review its destinations before enabling it. [Build your first extension](docs/extensions.md).
- **Note contents** and **Clipboard history** are separate opt-ins. Enter copies a matching private result to the Windows clipboard. Keep both off when sharing your screen. If you use Windows clipboard sync, copied text may reach your other devices.

Links, commands, extension definitions and search permissions live in `%LOCALAPPDATA%\IslandBot\launcher.json` as plain text. Avoid URLs with private tokens.

Under **Settings → OMS Launcher**, you can use a single press of **Win** to open the launcher. Shortcuts such as **Win+E** still work. You can also assign the **Copilot** key to an installed app such as ChatGPT. This binding covers **Win+Shift+F23** and **Win+C** while OMS runs. Both options start off and depend on your keyboard and other shortcut handlers.

## Meet Little One

<p align="center">
  <img src="docs/mascot.gif" alt="Little One waves, high-fives, dances, celebrates completed tasks and reacts to new files" width="720">
</p>

<p align="center">
  <img src="docs/juggle.gif" width="468" alt="Little One juggling a token beside the focus timer">
</p>

Expand the pill to bring Little One to the left of your controls. Flick the face upward to toss a token between the paws. Click Little One’s face once to wave, twice for a giggle or three times for a dizzy spin. Try a high five, rub the forehead or hold for a hug. A raised hand signals that an agent needs your attention.

Windows supplies a rough direction while the pointer is nearby. OMS keeps no cursor history. Turn off animation effects in Windows to stop animated gestures and idle routines.

## Get started

**0.6.0+23** is a stable Windows x64 release. New installations start in English. Choose **EN**, **UK** or **RU** in Settings to switch languages immediately. Updates keep your saved choice.

- **Install** with the [setup wizard](https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v0.6.0/OhMySystem-0.6.0-windows-x64-setup.exe). Choose English, Ukrainian or Russian in the installer. It creates a Start menu shortcut and installs for your Windows account under `%LOCALAPPDATA%\Programs\OhMySystem`. A desktop shortcut is optional.
- **Run portably** by extracting the [entire ZIP](https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v0.6.0/OhMySystem-0.6.0-windows-x64.zip) and opening `OhMySystem.exe`. Keep the libraries, voice models, `data` and `agents` folders together. If a runtime is missing, install the [Microsoft Visual C++ x64 Redistributable](https://aka.ms/vs/17/release/vc_redist.x64.exe).
- **Update** from **Settings → Updates → Check for updates**. Stable releases are selected by default. Save drafts and temporary files, then click **Download and install** and keep the panel open. OMS checks the size and SHA-256 supplied by GitHub and launches the wizard. Your existing portable folder stays in place. The installer is unsigned. See [installation and update details](docs/updates.md) and the [installer checksum](https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v0.6.0/OhMySystem-0.6.0-windows-x64-setup.exe.sha256).

| To do this | Use |
| --- | --- |
| Open the launcher | **Ctrl+Alt+L** |
| Dictate at the cursor | **Ctrl+Alt+Space** to start and stop, **Ctrl+Alt+J** to repeat the last phrase |
| Show a hidden island | Click its tray icon or launch the executable again |
| Open settings | Click the gear in the expanded island or workspace. You can also right-click the tray icon and choose **Settings** |
| Open the workspace | Press **Ctrl+Alt+I**, click the grid next to the palette, or right-click the island or tray icon and select **Workspace** |
| Switch workspace tabs | **Ctrl+1** for sessions, **Ctrl+2** for files, **Ctrl+3** for notes, **Ctrl+4** for clipboard history, **Ctrl+5** for widgets |
| Paste from history | Focus the destination, press **Ctrl+Alt+V**, search and press **Enter**. **Ctrl+Enter** only copies |
| Return to the island | Click **Back to island** or press **Esc** |
| Review a task | Select your agent, use the step arrows and click the counter to follow the latest update |
| Control the current Windows player | Select the music note |
| Browse Spotify | Select the music note, then Spotify. Use **Back to island** or **Esc** to go back without signing out |
| Change the look | Choose **Settings → Island → Appearance**. Pick a theme or edit five colors with RGB or HEX |
| Adjust idle behavior | Pick 15 seconds, 1 minute, 3 minutes or never. The main panel collapses after 20 idle seconds |

## OMS Voice

Place the cursor in a text field. Press **Ctrl+Alt+Space**, speak, then press it again to insert the text. **Esc** cancels. If you switched windows, refocus the field and press **Ctrl+Alt+J** to paste the last phrase. OMS never presses Enter.

The included [TinyASR engine](voice/README.md) runs on your CPU. OMS keeps audio in memory and never uploads it. The top island shows input levels while recording. A recording can last up to five minutes.

| In Settings → Dictation | What to choose |
| --- | --- |
| Language | **Auto UK + EN** or **Auto RU + EN** for bilingual speech, **Auto · all** for all three languages, or a fixed language |
| Microphone | Follow the Windows default or pin an input. Recording stops working if that device disconnects |
| Shortcut | Toggle or hold to talk. Assign a keyboard shortcut, F13–F24 or **Mouse 4** / **Mouse 5**. A bound mouse button replaces Back or Forward while OMS runs |
| Destination | Insert at the cursor, copy only, save a note or paste into a focused Codex draft |
| Clipboard copy | Enabled by default. Disable it to type directly and keep the previous clipboard content |
| Dictionary | Enter one replacement per line, such as `oh my system = Oh My System`. Personal rules take priority over built-in product names |

TinyASR picks a language for each decoding pass. Mixed-language sentences can lose words or spell names phonetically. Check the destination before finishing, especially in browsers where different fields may share a focus handle.

The last phrase stays available until you forget it or quit. The voice filter in **Clipboard** shows earlier phrases when history is enabled. Pausing history also pauses transcript storage. Notes are unencrypted, and Windows can sync clipboard contents across devices.

## OMS Island

The island stays at the top of the primary display. An agent update briefly stretches the pill. Click the message to open the linked chat or expand the island to read the steps. When idle, it shrinks back to a drop.

<p align="center">
  <img src="docs/side-widgets.png" alt="An agent update with a clock, CPU and RAM usage, and volume controls pinned alongside it" width="816">
</p>

### Focus and appearance

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/focus.png" alt="Focus timer with 5, 15, 25 and 45 minute presets" width="380">
<p>Start a timer from the island or the launcher. The countdown stays visible while you switch to another activity.</p>
</td>
<td width="50%" valign="top">
<img src="docs/palette.png" alt="Appearance editor with a live color preview, RGB sliders and a contrast check" width="380">
</td>
</tr>
</table>

### Choose an AI agent

Open **Settings → AI agent** and pick one source. Codex is the default. The pill, activity card and agent widget follow your selection. Check **Last signal** after starting a new task. Switching sources keeps earlier tasks in **Sessions**, where you can search by agent name.

**Claude Code, Cursor, Gemini CLI, Antigravity, OpenCode and Hermes** have experimental adapters. They require manual setup and have not been verified with the real clients. For hook-based tools, use **Copy JSON** and merge the entries with your existing configuration. For OpenCode or Hermes, open **Adapters folder** and copy the plugin to the indicated location. Restart the agent. See the [adapter guide](docs/agents.md).

Adapters report task status and steps, including input requests when supported. Review permissions inside the agent. Clicking an experimental agent alert opens the corresponding task in Sessions. Chat links, final replies and pasting files into a draft remain Codex features.

<img src="docs/agents.png" alt="Agent selection and monitoring settings" width="560">

### Live activities

Follow an agent task while watching your focus countdown and controlling the current Windows media session. The mini-player shows cover art and progress when available. Tap the artwork to open the player. Play, pause and skip depend on what the source app exposes.

### Windows alerts and shortcuts

<img src="docs/events.png" alt="Volume, brightness, charging, audio, USB and Bluetooth alerts using sample devices" width="364">

Open **Settings → Events** and select **Volume**. The slider controls the current Windows output and the speaker button toggles mute. Select **Brightness** to adjust a supported built-in panel, or **Battery** to read the charge and power source. For audio devices, USB and Bluetooth, the panel explicitly labels notification examples. The switches on the right only control notifications.

![Event settings](docs/settings.png)

Click a banner to dismiss it. Alerts appear on the pill and the regular expanded island. They are skipped while the workspace, Spotify, settings or palette is open. Windows notifications remain enabled. Hardware and drivers determine which sources are available. Detection can take a few seconds, and very brief changes can be missed.

Choose a display time of 2, 3, 5 or 8 seconds, hide device names, use one accent or category colors, and decide whether alerts wake the drop. The low-battery threshold defaults to 20% and can be changed to 10, 15 or 30%. There is also a warning when the battery falls to 5% on battery power.

**Settings → Events → Volume keys · β** optionally handles volume up, down and mute through Core Audio. Enable volume alerts first. Windows keeps control if registration fails. Turning it off or exiting releases the keys. Some devices can still show their own overlay. Brightness now checks the panel reading when a driver returns an ambiguous result.

### Act on agent updates

Click the notification text to follow a linked Codex chat. The graph opens the exact session, the pin keeps it in the journal, and × dismisses the banner. A file counter replaces the graph when previews are available. Little One looks over edits and raises a hand when an adapter requests attention. Review permissions in the agent itself.

Sessions show elapsed time and counts for the retained actions and comments (up to 96 steps). Search by filename and expand a row to read added and removed lines. Only completed, structured Codex Desktop edits in the detected OMS checkout qualify. The latest preview per file stays in memory for up to 24 files per task. Shell writes and other workspaces are outside this view. Treat previews as potentially private.

**Settings → Island** lets you choose the original drop or a glance at remaining Codex limits. Each percentage belongs to the window beside it. Only local Codex samples from the project are used. The clock takes over after 20 minutes without a sample or when limits reset.

### Keep widgets beside the island

Open **Settings → Pill widgets** and choose up to three widgets in order. **On the right** is the default. The island widens and the widgets scroll horizontally if space runs out. Choose **Below** to put them under the main card. The collapsed pill keeps quick shortcuts. In the widget editor, select a tile and click **Pin to pill**. Unpin a widget to free a slot.

Clicking outside collapses the island by default. Change this in **Settings → Island**. Note drafts survive panel changes in memory. Save before quitting.

## Workspace

![Widget board with sample data](docs/widgets.png)

**Widgets.** Open the grid or press **Ctrl+5** in the workspace. The gallery contains **12 widgets**. Music, Clock, Calendar, Focus, the selected AI agent and Notes are on the starter board. **Add** also offers Files, Clipboard and four Windows widgets.

| Windows widget | What it does |
| --- | --- |
| System | Shows CPU and RAM use and opens Task Manager |
| Battery | Shows charge and power source and opens power settings |
| Volume | Adjusts the default audio output and toggles mute |
| Windows | Launches Calculator, Task Manager, Display or Sound settings |

Select **Customize** to drag tiles or move them with arrows. Click a tile in edit mode to change its size (1×1, 2×1, 1×2 or 2×2), background, local picture and accent. **Music → Album art** fills the tile with the current artwork when supplied. **Show media subtitle** displays an extra line of metadata below the artist when the player supplies it. Synchronized lyrics are unavailable. The board packs tiles into two to four columns. Your layout and colors survive restarts. Keep local images in place. The workspace and Spotify can expand to 816 logical pixels.

<img src="docs/widget-editor.png" alt="Customize a widget with a different size, background and accent" width="620">

**Sessions.** Search by project, task number, reply or step. Select a task to review its timestamped activity and copy an available answer. Pin tasks you want to keep at the top. Clearing history preserves pinned and running tasks. The journal holds up to 64 tasks, including up to 16 pins, with up to 96 steps and 65,536 characters of reply per task. Use **In memory** in Sessions to opt into encrypted local storage. The launch icon opens a known Codex thread using the registered Windows handler. Entries without a verified thread ID have no link. After 30 minutes of silence, a task is marked as having no updates.

**Files.** Drop files onto the island or click **Add**. The pocket holds up to 100 local files. New items point to their originals until you quit. Click **Save** to keep copies of the selected temporary files across restarts. With no selection, this saves all temporary items. Further actions on a saved row use its copy. Removing a row leaves both the original and any saved copy on disk. Drag a file out to copy it, reveal it in Explorer or copy its path. Select files to create a ZIP, or leave everything unselected to archive the whole pocket. Use a new ZIP filename. Duplicate names get numbered inside the archive. Folders, network paths and reparse points are unsupported.

**Draft a Codex message.** Choose Codex in **Settings → AI agent** to make **To Codex** available. Open the intended chat in Codex for Windows. In the pocket select one or more files, or leave a single file in the list. **To Codex** replaces the Windows clipboard with those file references and attempts a paste into the visible Codex editor. It never presses Enter. If the target is ambiguous, paste manually with Ctrl+V. Check the draft before sending. **Copy** only copies files. The small copy icon on each row copies its path as text.

**Clipboard history.** Enable capture under **Clipboard**. Click the shortcut in the header to change it. Search by content, source app or file name. Filter text, code, links, colors, files and images. Preview links locally without contacting the site. Pin with **Ctrl+P**, pause recording before copying sensitive data and clear entries when done. Filtering cannot catch every secret. History defaults to memory only, with a limit of 150 entries, 20 pins and a 32 MiB payload budget. Long previews load in chunks. Text is limited to 4,194,304 UTF-16 code units per entry. Choose **Save to disk** or click **In memory** to keep entries and pins across restarts. Windows DPAPI protects each history separately for the current user. Save important in-memory entries before closing an older version. Pasting replaces the Windows clipboard. If Windows cannot restore the original target, use **Ctrl+V** yourself.

**Notes.** Save a note or HTTP(S) link with **Ctrl+Enter**. Search, edit, pin, copy or undo a deletion. Links open in your default browser on request. The notebook persists in plain text. Keep sensitive information out of notes.

## Privacy and storage

The default folder is `%LOCALAPPDATA%\IslandBot`. Open **Settings → Storage → Choose folder** to pick a local parent folder. OMS creates a new `IslandBot` subfolder, adding a number if needed, and copies the notebook (`notebook.json`), saved pocket index (`pocket.json`) and listed copies (`Files`). The original folder stays in place. This is a one-time copy, with no ongoing sync. Keep the new folder accessible. Notes and file copies are **unencrypted**.

Preferences, the folder pointer (`storage.json`) and the two optional encrypted histories (`clipboard.vault`, `codex.vault`) stay in the local Windows profile. Turning off persistence removes the corresponding vault. Turning off clipboard capture also clears the app’s in-memory history. Pause capture if you want to keep it.

### Codex and privacy

Click the active task on the pill, the text of a completed answer in the main card or the arrow next to a task to open its chat. Use the down arrow on the pill to expand the island instead. **Settings → AI agent → Show completion** controls the brief completion alert shown on the collapsed pill. Windows must have a registered Codex handler, and the task must include a valid thread ID. If launching fails, open the task details in Sessions and use the copy-link fallback.

The answer card and Sessions render Markdown headings, emphasis, lists, quotes, tables, inline code and scrollable code blocks. Click an HTTP(S) link to open the browser. Remote images stay unloaded. Up to four local PNG or JPEG previews per reply can be displayed from the trusted project folder. Each image must be at most 4 MiB, 16 megapixels and 8,192 pixels per side. Click to zoom inside the island. Replies longer than 65,536 UTF-16 code units fall back to plain text. Network paths, parent traversal and symlinks are excluded.

By default the app reads recent local Codex Desktop session files to show activity, project folder names and general actions. Select **All projects** in the Codex card to switch to hooks only. **Switching off local monitoring clears the entire session journal, including saved entries and pins.** Click **Hook only** to resume monitoring. The local file format can change across Codex versions.

The local reader shows public progress messages and available final answers only for a matching project folder. It looks for an OMS checkout above the executable or uses the folder you explicitly set in `ISLANDBOT_PROJECT_ROOT`. A standalone build outside a checkout shows general actions by default. The compact card keeps up to 24 recent steps. Previews and replies can be visible during screen sharing.

[Optional project hooks](tools/README.md) can also deliver the final response via a short-lived local file. No hooks are installed automatically.

## Spotify

**0.6.1 Experimental** · Liked songs and search now start a list at the selected row (up to 100 available tracks). Open the arrow next to Repeat to choose Off, List or One track, or turn on **Start new lists without repeat**. Tap the active repeat icon to turn it off. Choosing a later queue entry asks before starting a new list. See [preview releases](https://github.com/shastitko1970-netizen/OhMySystem/releases) for the experimental build.

Windows media controls work independently. The Spotify panel adds search, playlists, liked tracks, a queue and device selection. You need Spotify Premium for playback control, your own Spotify app registration and a Spotify Connect player. Follow the [connection guide](docs/spotify.md). Sign-in uses a browser and PKCE. The refresh token is stored in Windows Credential Manager.

## Build from source

Use PowerShell 7, stable Rust (x64 MSVC), Flutter 3.50.1 and Visual Studio 2022 with **Desktop development with C++** and a Windows SDK. Run these commands from the checkout in PowerShell.

```powershell
pwsh -NoProfile -File voice/build.ps1
pwsh -NoProfile -File tools/telegram.ps1
flutter pub get
dart analyze lib test tools
flutter test --no-test-assets
flutter build windows --release
```

The release bundle is in `build/windows/x64/runner/Release`. Stage the portable ZIP with its guides, licenses and `agents` directory. [Build and test the installer](docs/updates.md) with Inno Setup, then upload the ZIP, setup EXE and both SHA-256 files manually to GitHub Releases.

To verify a downloaded ZIP in PowerShell, run the following commands in the download directory alongside the matching [checksum file](https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v0.6.0/OhMySystem-0.6.0-windows-x64.zip.sha256).

```powershell
$zip = "OhMySystem-0.6.0-windows-x64.zip"
$expected = (Get-Content "$zip.sha256" -Raw).Split(" ")[0]
(Get-FileHash $zip -Algorithm SHA256).Hash -eq $expected
```

### Regenerate the screenshots

On Windows, run these commands from the repository root with Flutter and FFmpeg on the path. The renderers use the app’s widgets, sample events and simulated gestures. They do not need a live agent, Spotify account or microphone.

```powershell
flutter test --no-pub --no-test-assets tools/render_docs.dart
ffmpeg -y -framerate 10 -i .tools/omsfilm/frame%04d.png -pix_fmt yuv420p -vcodec libx264 -crf 17 -movflags +faststart .tools/OMS-Launcher.mp4
ffmpeg -y -framerate 10 -i .tools/omsfilm/frame%04d.png -filter_complex '[0:v]scale=720:-1:flags=lanczos,format=rgb24,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=none:diff_mode=rectangle' -loop 0 docs/launcher.gif
ffmpeg -y -framerate 20 -i .tools/juggle/frame%03d.png -filter_complex '[0:v]split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle' -loop 0 docs/juggle.gif
flutter test --no-pub --no-test-assets tools/render_gallery.dart
ffmpeg -y -framerate 20 -i .tools/little-one/frame%03d.png -filter_complex '[0:v]split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle' -loop 0 docs/mascot.gif
```

## Limitations and contributions

[Report an issue](https://github.com/shastitko1970-netizen/OhMySystem/issues/new/choose) · [Contributing](CONTRIBUTING.md) · [Code of conduct](CODE_OF_CONDUCT.md) · [Security](SECURITY.md)

- The island stays on the primary monitor. Launcher uses the monitor under your pointer. Focus sessions reset when the app exits.
- If **Ctrl+Alt+V** is taken, automatic mode tries **Ctrl+Alt+Shift+V**, then **Ctrl+Alt+B**. Check the active shortcut in the tray menu. If another program owns **Ctrl+Alt+I**, use the grid or the context menu. The menu displays the shortcut only when Windows registered it successfully.
- Flutter on Windows can crash while an accessibility client reads a changing interface. See [Flutter issue 195399](https://github.com/flutter/flutter/issues/195399). Relaunch OMS if it disappears.
- Please include Windows version, scaling and reproduction steps in bug reports. Remove private messages, account names, local paths and credentials. For UI changes, include a screenshot and a reduced-motion check.

## Inspiration

- [Tinycast](https://github.com/abue-ammar/tinycast) inspired the keyboard launcher.
- [LaunchMe Notch](https://launchmeapp.com/notch/) inspired the expandable widgets and compact activities.
- [Coucou](https://github.com/Louis-CFM/coucou) inspired the event-driven character, its reactions and the session board.
- [Sileo](https://github.com/hiaaryan/sileo) informed the timing of shape and content transitions.
- [Nusa](https://rama2555.github.io/nusa/) is a reference for compact Windows interactions.
- [Grok](https://x.ai/grok) inspired the round silhouette and hands.

OMS is an independent project with an original mascot. It is not affiliated with Spotify, OpenAI or the projects above.

## License

Copyright © 2026 IslandBot contributors. Since 0.5.12, OMS uses the [GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0-only). Earlier releases retain their original terms.

TinyASR and its model retain [GPL-3.0-or-later](voice/GPL-3.0.txt). See the [voice component notices](voice/TinyASR.txt) for upstream sources and other licenses.
