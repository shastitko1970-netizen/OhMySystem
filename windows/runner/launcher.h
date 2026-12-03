#pragma once

#include <flutter/binary_messenger.h>
#include <windows.h>

#include <functional>
#include <memory>

class Launcher {
 public:
  Launcher(flutter::BinaryMessenger* messenger, HWND owner, std::function<bool()> prepare);
  ~Launcher();

  bool HandleMessage(UINT message, WPARAM wparam);
  bool shortcut_ready() const;
  void RememberTarget(HWND foreground);
  void Open();
  void Shutdown();

 private:
  struct State;
  std::unique_ptr<State> state_;
};
