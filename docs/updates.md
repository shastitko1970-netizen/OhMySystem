# Windows installation and updates

## Install

Download the **windows-x64-setup.exe** and its matching **.sha256** file from [OMS releases](https://github.com/shastitko1970-netizen/OhMySystem/releases). The wizard supports English, Ukrainian and Russian. Installation is per user, under `%LOCALAPPDATA%\Programs\OhMySystem`. A Start menu shortcut is created. The desktop shortcut is optional. Settings, saved files, notes and histories are outside the install directory.

Before updating, save drafts and temporary files. Setup asks before closing a running OMS. Finish dictation and let pending file operations complete before retrying. A ZIP copy remains in its own folder. Use the new Start menu shortcut after installing. Windows **Settings → Apps → Installed apps** can remove the installed version after OMS exits. Uninstall leaves the user data in place.

The optional sign-in setting uses a Windows Task Scheduler logon trigger under your account. Setup migrates an enabled OMS Run entry and preserves a disabled setting. If task registration is unavailable, OMS can still use the per-user Run key.

The installer is unsigned. Compare the installer SHA-256 with the matching checksum in the release. A hash detects corruption and mismatched files. It does not certify a publisher. If Windows reports a missing Visual C++ runtime, use [Microsoft's x64 redistributable](https://aka.ms/vs/17/release/vc_redist.x64.exe).

## Check from the island

Open **Settings → Updates → Check for updates**. The preview option includes GitHub prereleases and starts disabled each time this panel opens. The check requests up to 100 public releases from GitHub on demand. It accepts stable versions and `alpha.N`, `beta.N`, and `rc.N` suffixes. At the same major, minor and patch, stable comes after RC, beta and alpha. Use the GitHub release page to install the first alpha from 0.6.16 or earlier.

**Download and install** fetches the Windows x64 setup for the selected version and opens the interactive wizard after its size and SHA-256 match the GitHub asset metadata. Keep the panel open during download. Incomplete or invalid downloads are discarded. The installer may remain in a temporary Windows folder after launch. When a release lacks a verifiable setup file, the panel offers its GitHub page for manual installation. The checker never silently installs an update.

## Manual release procedure

1. Update `pubspec.yaml` and `islandVersion` in `lib/updates.dart`. Keep the display version in the tag and both filenames, for example `v0.7.0-alpha.1`. Mark the release as a GitHub prerelease. Increment the numeric build number separately for Windows file properties.
2. Run `pwsh -NoProfile -File voice/build.ps1` with stable Rust (x64 MSVC). Build Windows x64 and prepare the reviewed portable `dist` folder and corresponding `OhMySystem-MAJOR.MINOR.PATCH-windows-x64.zip`. Include the correct source link, licenses, guides and agent adapters.
3. Install [Inno Setup 6.3 or later](https://jrsoftware.org/isdl.php) with the Russian language file. Run these commands from the repository with PowerShell 7.

```powershell
pwsh -NoProfile -File tools/build-installer.ps1 -SmokeTest
pwsh -NoProfile -File tools/build-installer.ps1
```

The first command builds a separate test variant and compares the installed files with the payload in a unique directory under `.tools`. The test variant skips shortcuts, application launch, application close requests, uninstaller and registry registration. The second command compares the version and every file in the portable ZIP with `dist` before compiling a production installer. Pass `-Compiler C:\path\to\ISCC.exe` for a custom compiler location.

4. Upload the ZIP and its checksum together with `.tools/OhMySystem-MAJOR.MINOR.PATCH-windows-x64-setup.exe` and its `.sha256` file to the same GitHub release. Verify the public files. No GitHub Actions workflow is needed.

References include the [GitHub Releases API](https://docs.github.com/en/rest/releases/releases), [Inno Setup per-user installs](https://jrsoftware.org/ishelp/topic_setup_privilegesrequired.htm) and [Inno Setup event functions](https://jrsoftware.org/ishelp/topic_scriptevents.htm).
