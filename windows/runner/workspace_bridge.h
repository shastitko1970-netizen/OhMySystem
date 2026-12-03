#ifndef RUNNER_WORKSPACE_BRIDGE_H_
#define RUNNER_WORKSPACE_BRIDGE_H_

#include <windows.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

class WorkspaceBridge {
 public:
  static constexpr int kHotkey = 0x491;
  WorkspaceBridge(flutter::BinaryMessenger* messenger, HWND owner, HWND view);
  ~WorkspaceBridge();
  void Open();
  bool hotkey_ready() const { return hotkey_; }
  bool busy() const { return busy_; }

 private:
  HWND owner_;
  HWND view_;
  bool hotkey_ = false;
  bool busy_ = false;
  bool owner_registered_ = false;
  bool view_registered_ = false;
  std::shared_ptr<flutter::MethodChannel<>> channel_;
};

#endif  // RUNNER_WORKSPACE_BRIDGE_H_
