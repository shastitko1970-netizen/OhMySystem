#pragma once

#include <flutter/binary_messenger.h>
#include <windows.h>

#include <memory>

class VaultBridge {
 public:
  VaultBridge(flutter::BinaryMessenger* messenger, HWND owner);
  ~VaultBridge();
  bool HandleMessage(UINT message);

 private:
  struct State;
  std::unique_ptr<State> state_;
};
