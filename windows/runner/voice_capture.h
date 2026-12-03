#pragma once

#include <windows.h>

#include <functional>
#include <memory>
#include <string>
#include <vector>

// UI-thread interface. Recording and inference never call Flutter directly.
// No audio is captured until Start. Empty language enables auto detection.
class VoiceCapture {
 public:
  using Callback = std::function<void(const std::string& state, double level,
                                      const std::string& text)>;
  VoiceCapture(HWND owner, Callback callback);
  ~VoiceCapture();

  struct Device {
    std::string id;
    std::string name;
    bool is_default;
  };
  // Returns active recording endpoints without opening any audio streams.
  static std::vector<Device> Devices();
  // An empty ID follows the Windows recording default on every new session.
  bool Start(std::string language = "", std::string device_id = "");
  void Stop();
  void Cancel();
  bool Recording() const;
  bool Active() const;
  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  struct State;
  std::unique_ptr<State> state_;
};
