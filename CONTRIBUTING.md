# Contributing to Oh My System

OMS is a Windows desktop project built with Flutter, a C++ runner and a Rust voice bridge. A small improvement to a keyboard workflow, a translation correction or a reproducible bug report is welcome.

## Report a problem

Use the [bug report or feature request form](https://github.com/shastitko1970-netizen/OhMySystem/issues/new/choose). Include your OMS build, Windows version, display scale, interface language, exact steps and what happened. For a shortcut problem, note the keyboard layout and any competing shortcut manager.

Use sample data in screenshots. Remove private file paths, account names, clipboard entries, transcripts and agent messages. For sensitive reports, follow the [security policy](SECURITY.md).

## Make a change

1. Follow the [build instructions](README.md#build-from-source). Start from the current `main` branch.
2. Keep a pull request focused on one workflow. Describe the effect on a user, including any new permission or network request.
3. Add a regression test. Keep English, Ukrainian and Russian labels in sync. Exercise the keyboard path without first clicking a field.
4. Run the relevant checks locally. In the pull request, list what passed and what still needs a real device.

```powershell
dart analyze lib test tools
flutter test --no-test-assets
flutter build windows --release
```

For UI work, include a screenshot or short clip with fictional data. Check high display scaling, reduced motion, Escape, focus return and small screens. For voice work, use the [public test audio](voice/README.md) or a recording you have permission to use. Keep personal recordings out of the repository.

## Project boundaries

- Keep microphone capture explicit. New sources of private search results should have their own opt-in control.
- Keep shell and hardware work off the UI thread. Release hooks and timers when the feature stops.
- Document external dependencies, their upstream source and their licenses. See the [project license](LICENSE) and [component notices](voice/TinyASR.txt).
- Do not include local builds, user preferences, tokens or signing material. Releases are assembled manually by the maintainer.

Please follow our [code of conduct](CODE_OF_CONDUCT.md).
