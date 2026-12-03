#pragma once

#include <flutter/binary_messenger.h>
#include <windows.h>

#include <memory>

class SystemBridge {
 public:
  SystemBridge(flutter::BinaryMessenger* messenger, HWND owner);
  ~SystemBridge();
  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  struct State;
  std::unique_ptr<State> state_;
};
