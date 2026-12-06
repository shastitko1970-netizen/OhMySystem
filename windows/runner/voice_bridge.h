#pragma once
#include <string>
#include <flutter/binary_messenger.h>
#include <windows.h>
#include <functional>
#include <memory>

class ClipboardBridge;
class VoiceBridge {
 public:
  VoiceBridge(flutter::BinaryMessenger* messenger, HWND owner, ClipboardBridge* clips,
              std::function<void(bool)> open);
  ~VoiceBridge();
  bool HandleMessage(UINT message, WPARAM wp, LPARAM lp);
  void Show(bool visible);
  void SetLanguage(const std::string& language);
  void Shutdown();
  bool Busy() const;
 private:
  struct State;
  std::unique_ptr<State> state_;
};
