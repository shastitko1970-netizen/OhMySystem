# Local speech engine for Windows x64

The native runner owns microphone capture and hotkeys. This DLL accepts signed
16-bit mono PCM at 16 kHz. It never opens a microphone, writes audio to disk or
sends network requests. The recognizer and Silero VAD load once. A dedicated
Rust thread keeps the borrowed session and model on the same stack and returns
each result synchronously to the capture worker. No audio queue grows inside
the DLL.

## Build

Use PowerShell 7, curl.exe, stable Rust for x86_64-pc-windows-msvc (tested with
1.96), and the Visual Studio C++ toolchain. From the repository root, run

```powershell
pwsh -NoProfile -File voice/build.ps1
```

The initial build fetches only the named files of the [pinned TinyASR tree](https://github.com/dkaraush/tinyasr/tree/074a32767c4e9a1088355399156372b38ee09354).
Every source, license and compressed model is checked against its SHA-256 in
`upstream.lock`. After caching, pass `-Offline` to require a fully local build.
Cargo always runs offline. The output in `.tools/voice59/dist` belongs next to
the application executable. Distribute `TinyASR.txt`, the application license
and the corresponding sources with the release.

## Verify without a microphone

The smoke test uses the [public JFK example](https://github.com/ggml-org/whisper.cpp/tree/master/samples)
from whisper.cpp. It checks the WAV digest before decoding, reads partial and
final results, and covers silence, cancellation, missing inputs and invalid
state. Use Python 3 with assertions enabled.

```powershell
curl.exe -fsSL https://raw.githubusercontent.com/ggml-org/whisper.cpp/master/samples/jfk.wav -o .tools/voice59/jfk.wav
python -X utf8 voice/smoke.py
```

To test a packaged DLL, append the package directory to the Python command.

## ABI

All calls use the C calling convention. One owner must serialize calls and
invoke `island_voice_shutdown` before unloading. The directory passed to
`island_voice_init` is NUL-terminated UTF-16. `island_voice_start` takes a UTF-8
code (`en`, `ru`, `uk`), `ru-en` for bilingual detection starting in Russian, `uk-en` for Ukrainian and English, or an empty string for all three languages.
Send 1–16000 samples per `island_voice_push`, up to six minutes per session.
Copy `island_voice_text` immediately after a push or finish. Its UTF-8 pointer
is only valid until the next call. Cancel discards the current result.

| Code | Meaning |
|---|---|
| 0 | Success |
| −1 | Invalid argument |
| −2 | Cannot read model files |
| −3 | Invalid or incompatible model |
| −4 | Wrong session state |
| −5 | Engine failure. Shut down before reinitializing. |
| −6 | Recording too long |
