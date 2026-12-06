#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <ole2.h>

#include "flutter_window.h"
#include "palette_window.h"
#include "startup.h"
#include "utils.h"

namespace {
// Creating the event elects a single owner in the current Windows session.
// An early second launch can signal it even before the first HWND exists.
constexpr wchar_t kRestoreEvent[] = L"Local\\IslandBot.Restore.v1";

int RunWindowLoop(FlutterWindow& window, HANDLE restore) {
  for (;;) {
    const DWORD ready = MsgWaitForMultipleObjectsEx(
        1, &restore, INFINITE, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
    if (ready == WAIT_FAILED) return EXIT_FAILURE;
    if (ready == WAIT_OBJECT_0) {
      if (window.GetHandle()) window.RestoreIsland();
      continue;
    }
    MSG msg{};
    while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
      if (msg.message == WM_QUIT) return static_cast<int>(msg.wParam);
      if (window.WorkspaceKey(msg)) continue;
      TranslateMessage(&msg);
      DispatchMessageW(&msg);
    }
  }
}
}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  const auto args = GetCommandLineArguments();
  if (args.size() == 1 &&
      (args.front() == "--migrate-startup" || args.front() == "--remove-startup")) {
    if (FAILED(OleInitialize(nullptr))) return EXIT_FAILURE;
    int status = EXIT_SUCCESS;
    if (args.front() == "--migrate-startup") {
      MigrateStartupAtLogin();
    } else if (StartupAtLogin(false) != false) {
      status = EXIT_FAILURE;
    }
    OleUninitialize();
    return status;
  }
  if (args.size() == 1 && args.front() == "--oms-palette") {
    if (GetFileType(GetStdHandle(STD_INPUT_HANDLE)) != FILE_TYPE_PIPE ||
        GetFileType(GetStdHandle(STD_OUTPUT_HANDLE)) != FILE_TYPE_PIPE ||
        FAILED(OleInitialize(nullptr))) return EXIT_FAILURE;
    {
      PaletteWindow popup;
      if (!popup.Create()) return EXIT_FAILURE;
      MSG msg{};
      while (GetMessage(&msg,nullptr,0,0)>0) {
        TranslateMessage(&msg);
        DispatchMessage(&msg);
      }
    }
    OleUninitialize();
    return 0;
  }
  HANDLE restore = CreateEventW(nullptr, FALSE, FALSE, kRestoreEvent);
  if (!restore) return EXIT_FAILURE;
  if (GetLastError() == ERROR_ALREADY_EXISTS) {
    const BOOL signaled = SetEvent(restore);
    CloseHandle(restore);
    return signaled ? EXIT_SUCCESS : EXIT_FAILURE;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // RegisterDragDrop requires OLE on the UI thread, not just an STA.
  if (FAILED(OleInitialize(nullptr))) {
    CloseHandle(restore);
    return EXIT_FAILURE;
  }

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  if (!window.Create(L"Oh My System", {0, 0},
                     {FlutterWindow::kWidth, FlutterWindow::kHeight})) {
    CloseHandle(restore);
    OleUninitialize();
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  // Windows may offer recovery from a crash once the process has been alive
  // for 60 seconds. Let WER enforce that limit and never replay launch args.
  const HRESULT restart = RegisterApplicationRestart(
      L"", RESTART_NO_HANG | RESTART_NO_PATCH | RESTART_NO_REBOOT);
  const int status = RunWindowLoop(window, restore);
  if (SUCCEEDED(restart)) UnregisterApplicationRestart();
  CloseHandle(restore);
  OleUninitialize();
  return status;
}
