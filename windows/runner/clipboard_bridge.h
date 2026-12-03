#pragma once

#include <flutter/binary_messenger.h>
#include <windows.h>

#include <memory>
#include <string>

// Lives on the Flutter platform thread. The host owns the hotkey and routes
// WM_CLIPBOARDUPDATE to Changed() and completion messages to HandleMessage().
class ClipboardBridge {
 public:
  ClipboardBridge(flutter::BinaryMessenger* messenger, HWND owner);
  ~ClipboardBridge();

  void Changed();
  void Open();
  void RememberVoiceTarget();
  void RememberTarget(HWND window);
  std::string TargetName() const;
  bool HandleMessage(UINT message, WPARAM wparam);

 private:
  struct State;
  std::unique_ptr<State> state_;
};
