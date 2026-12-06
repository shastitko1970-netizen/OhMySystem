#ifndef RUNNER_VOICE_KEYS_H_
#define RUNNER_VOICE_KEYS_H_

#include <windows.h>

#include <atomic>
#include <functional>
#include <string>

// Owns only the two user-assigned chords and a temporary cancel key.
// Only explicit Mouse4/5 assignments enable the side-button listener.
class VoiceKeys {
 public:
  VoiceKeys(HWND owner, std::function<void(std::string)> action);
  ~VoiceKeys();
  VoiceKeys(const VoiceKeys&) = delete;
  VoiceKeys& operator=(const VoiceKeys&) = delete;
  bool Configure(const std::string& shortcut, bool hold);
  bool ConfigureRepeat(const std::string& shortcut);
  void SetActive(bool active);
  void SetNavigation(bool navigating);
  bool HandleMessage(UINT message, WPARAM wparam);

 private:
  void EndHold();
  static LRESULT CALLBACK Mouse(int code, WPARAM wp, LPARAM lp);
  static DWORD WINAPI MouseLoop(void* context);
  bool UpdateMouse();
  void StopMouse();
  static thread_local VoiceKeys* mouse_owner_;
  HANDLE mouse_thread_ = nullptr;
  HANDLE mouse_stop_ = nullptr;
  HANDLE mouse_ready_ = nullptr;
  std::atomic<UINT> mouse_buttons_ = 0;
  std::atomic<bool> mouse_installed_ = false;
  UINT voice_button_ = 0;
  UINT repeat_button_ = 0;
  HWND owner_;
  std::function<void(std::string)> action_;
  UINT key_ = 0;
  bool repeat_ = false;
  bool escape_ = false;
  bool navigating_ = false;
  bool active_ = false;
  bool hold_ = false;
  bool held_ = false;
};

#endif  // RUNNER_VOICE_KEYS_H_
