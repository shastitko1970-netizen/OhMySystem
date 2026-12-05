#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <shellapi.h>

#include <memory>

#include "win32_window.h"

class MediaBridge;
class WorkspaceBridge;
class ClipboardBridge;
class VaultBridge;
class SystemBridge;
class VoiceBridge;
class Launcher;

// Windows shell for the Flutter island.
class FlutterWindow : public Win32Window {
 public:
  // All visible shapes share this fixed, DPI-scaled Flutter surface.
  static constexpr int kWidth = 816;
  static constexpr int kHeight = 552;

  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();
  void RestoreIsland();
  bool WorkspaceKey(const MSG& msg);

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void PositionIsland();
  void ClipIsland();
  void LookNearby();
  void SyncPointerTimer(bool visible);
  bool pointer_timer_ = false;
  int gaze_x_ = 0;
  int gaze_y_ = 0;
  void AddTrayIcon();
  void ToggleVisibility();
  void OpenWorkspace();
  void OpenClipboardHistory();
  bool BindClipboardHotkey(int binding);
  void UseDefaultClipboardHotkey();
  int clipboard_hotkey_ = -1;
  bool automatic_hotkey_ = true;
  HWND palette_origin_ = nullptr;
  bool closing_ = false;
  bool watching_outside_ = false;
  bool button_down_ = false;
  bool own_dialog_ = false;
  std::string language_ = "en";
  void CheckOutsideClick();
  void ShowMenu();

  double width_ = 156;
  double height_ = 48;
  int drop_style_ = 0;
  double drop_ = 0;
  double scale_ = 1;
  RECT clip_bounds_{};
  double clip_drop_ = -1;
  NOTIFYICONDATAW tray_{};
  const UINT taskbar_created_ = RegisterWindowMessageW(L"TaskbarCreated");

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> spotify_storage_;
  std::unique_ptr<MediaBridge> media_;
  std::unique_ptr<WorkspaceBridge> workspace_;
  std::unique_ptr<ClipboardBridge> clipboard_;
  std::unique_ptr<VaultBridge> vault_;
  std::unique_ptr<SystemBridge> system_;
  std::unique_ptr<VoiceBridge> voice_;
  std::unique_ptr<Launcher> launcher_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
