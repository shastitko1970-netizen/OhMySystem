#include "voice_keys.h"

#include <algorithm>
#include <charconv>
#include <string_view>
#include <utility>

namespace {
constexpr int kVoice = 0x4b0;
constexpr int kRepeat = 0x4b1;
constexpr int kCancel = 0x4b2;
constexpr UINT_PTR kHeld = WM_APP + 0x4b3;

constexpr UINT kSideButton = WM_APP + 0x4b4;
UINT SideButton(const std::string& text) {
  if (text == "Mouse4") return XBUTTON1;
  if (text == "Mouse5") return XBUTTON2;
  return 0;
}

UINT ParseKey(std::string_view s) {
  if (s.size() == 1 && ((s[0] >= 'A' && s[0] <= 'Z') ||
                        (s[0] >= '0' && s[0] <= '9'))) return s[0];
  if (s == "SPACE") return VK_SPACE;
  if (s == "ENTER") return VK_RETURN;
  if (s == "TAB") return VK_TAB;
  if (s == "INSERT") return VK_INSERT;
  if (s == "HOME") return VK_HOME;
  if (s == "END") return VK_END;
  if (s == "PAGEUP") return VK_PRIOR;
  if (s == "PAGEDOWN") return VK_NEXT;
  if (s == "SCROLLLOCK") return VK_SCROLL;
  if (s == "PAUSE") return VK_PAUSE;
  if (s.size() < 2 || s.front() != 'F') return 0;
  int n = 0;
  const auto end = s.data() + s.size();
  const auto result = std::from_chars(s.data() + 1, end, n);
  if (result.ec != std::errc{} || result.ptr != end ||
      n < 1 || n > 24 || n == 12) return 0;
  return VK_F1 + n - 1;
}

UINT Bind(HWND owner, int id, std::string shortcut) {
  if (shortcut.empty() || shortcut.size() > 64) return 0;
  shortcut.erase(std::remove(shortcut.begin(), shortcut.end(), ' '), shortcut.end());
  for (char& c : shortcut) {
    if (c >= 'a' && c <= 'z') c = static_cast<char>(c - 'a' + 'A');
  }
  UINT mods = 0;
  std::string_view rest(shortcut);
  for (;;) {
    const auto pos = rest.find('+');
    if (pos == rest.npos) break;
    const auto part = rest.substr(0, pos);
    const UINT flag = part == "CTRL" ? MOD_CONTROL :
                      part == "ALT" ? MOD_ALT :
                      part == "WIN" ? MOD_WIN :
                      part == "SHIFT" ? MOD_SHIFT : 0;
    if (!flag || (mods & flag)) return 0;
    mods |= flag;
    rest.remove_prefix(pos + 1);
  }
  const UINT key = ParseKey(rest);
  if (!key || (!mods && !(key >= VK_F13 && key <= VK_F24) &&
               key != VK_PAUSE && key != VK_SCROLL)) return 0;
  return RegisterHotKey(owner, id, MOD_NOREPEAT | mods, key) ? key : 0;
}
}  // namespace

thread_local VoiceKeys* VoiceKeys::mouse_owner_ = nullptr;

// RegisterHotKey does not reliably receive mouse side buttons. Opt in only for
// the assigned XBUTTON. Do no UI or recording work in the mouse callback.
LRESULT CALLBACK VoiceKeys::Mouse(int code, WPARAM wp, LPARAM lp) {
  auto* self = mouse_owner_;
  if (code == HC_ACTION && self && (wp == WM_XBUTTONDOWN || wp == WM_XBUTTONUP)) {
    const auto button = HIWORD(reinterpret_cast<MSLLHOOKSTRUCT*>(lp)->mouseData);
    if (button && (button & self->mouse_buttons_.load(std::memory_order_relaxed))) {
      if (PostMessageW(self->owner_, kSideButton,
                       MAKEWPARAM(button, wp == WM_XBUTTONDOWN), 0)) return 1;
    }
  }
  return CallNextHookEx(nullptr, code, wp, lp);
}

DWORD WINAPI VoiceKeys::MouseLoop(void* context) {
  auto* self = static_cast<VoiceKeys*>(context);
  mouse_owner_ = self;
  MSG message{};
  PeekMessageW(&message, nullptr, WM_USER, WM_USER, PM_NOREMOVE);
  const HHOOK hook = SetWindowsHookExW(WH_MOUSE_LL, Mouse, GetModuleHandleW(nullptr), 0);
  self->mouse_installed_ = hook != nullptr;
  SetEvent(self->mouse_ready_);
  if (hook) {
    // The hook's message pump stays available while Flutter's UI thread is busy.
    while (MsgWaitForMultipleObjectsEx(1, &self->mouse_stop_, INFINITE,
                                        QS_ALLINPUT, MWMO_INPUTAVAILABLE) == WAIT_OBJECT_0 + 1) {
      while (PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) {
        TranslateMessage(&message);
        DispatchMessageW(&message);
      }
    }
    UnhookWindowsHookEx(hook);
  }
  mouse_owner_ = nullptr;
  return 0;
}

void VoiceKeys::StopMouse() {
  if (mouse_thread_) {
    SetEvent(mouse_stop_);
    WaitForSingleObject(mouse_thread_, INFINITE);
    CloseHandle(mouse_thread_);
    mouse_thread_ = nullptr;
  }
  if (mouse_stop_) CloseHandle(mouse_stop_);
  if (mouse_ready_) CloseHandle(mouse_ready_);
  mouse_stop_ = mouse_ready_ = nullptr;
  mouse_installed_ = false;
}

bool VoiceKeys::UpdateMouse() {
  const auto buttons = voice_button_ | repeat_button_;
  mouse_buttons_.store(buttons, std::memory_order_relaxed);
  if (!buttons) {
    StopMouse();
    return true;
  }
  if (mouse_thread_) return true;
  mouse_stop_ = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  mouse_ready_ = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (mouse_stop_ && mouse_ready_) {
    mouse_thread_ = CreateThread(nullptr, 0, MouseLoop, this, 0, nullptr);
  }
  if (mouse_thread_ && WaitForSingleObject(mouse_ready_, INFINITE) == WAIT_OBJECT_0 &&
      mouse_installed_) return true;
  StopMouse();
  return false;
}

VoiceKeys::VoiceKeys(HWND owner, std::function<void(std::string)> action)
    : owner_(owner), action_(std::move(action)) {}

VoiceKeys::~VoiceKeys() {
  voice_button_ = repeat_button_ = 0;
  UpdateMouse();
  EndHold();
  if (key_) UnregisterHotKey(owner_, kVoice);
  if (repeat_) UnregisterHotKey(owner_, kRepeat);
  if (escape_) UnregisterHotKey(owner_, kCancel);
}

bool VoiceKeys::Configure(const std::string& shortcut, bool hold) {
  if (held_) {
    EndHold();
    action_("stop");
  }
  if (key_) UnregisterHotKey(owner_, kVoice);
  hold_ = hold;
  key_ = 0;
  voice_button_ = SideButton(shortcut);
  if ((voice_button_ && voice_button_ == repeat_button_) || !UpdateMouse()) {
    voice_button_ = 0;
    UpdateMouse();
    return false;
  }
  if (voice_button_) return true;
  key_ = Bind(owner_, kVoice, shortcut);
  return shortcut.empty() || key_ != 0;
}

bool VoiceKeys::ConfigureRepeat(const std::string& shortcut) {
  if (repeat_) UnregisterHotKey(owner_, kRepeat);
  repeat_ = false;
  repeat_button_ = SideButton(shortcut);
  if ((repeat_button_ && repeat_button_ == voice_button_) || !UpdateMouse()) {
    repeat_button_ = 0;
    UpdateMouse();
    return false;
  }
  if (repeat_button_) return true;
  repeat_ = Bind(owner_, kRepeat, shortcut) != 0;
  return shortcut.empty() || repeat_;
}

void VoiceKeys::EndHold() {
  if (held_) KillTimer(owner_, kHeld);
  held_ = false;
}

void VoiceKeys::SetActive(bool active) {
  // A synchronous device error can arrive before the first active callback.
  if (!active) EndHold();
  if (active_ == active) return;
  active_ = active;
  SetNavigation(navigating_);
}

void VoiceKeys::SetNavigation(bool navigating) {
  navigating_ = navigating;
  if (escape_ == (active_ && !navigating_)) return;
  if (active_ && !navigating_) {
    escape_ = RegisterHotKey(owner_, kCancel, MOD_NOREPEAT, VK_ESCAPE) != FALSE;
  } else {
    if (escape_) UnregisterHotKey(owner_, kCancel);
    escape_ = false;
  }
}

bool VoiceKeys::HandleMessage(UINT message, WPARAM wparam) {
  if (message == kSideButton) {
    const auto button = LOWORD(wparam);
    const bool down = HIWORD(wparam) != 0;
    if (button && button == repeat_button_) {
      if (down && !active_) action_("repeat");
    } else if (button && button == voice_button_) {
      if (down && !held_) {
        if (!hold_ || active_) {
          action_("toggle");
        } else {
          held_ = true;
          action_("start");
        }
      } else if (!down && held_) {
        EndHold();
        action_("stop");
      }
    }
    return true;
  }
  if (message == WM_TIMER && wparam == kHeld) {
    // RegisterHotKey posts only presses. Check the assigned key until release.
    if (held_ && key_ && !(GetAsyncKeyState(static_cast<int>(key_)) & 0x8000)) {
      EndHold();
      action_("stop");
    }
    return true;
  }
  if (message != WM_HOTKEY) return false;
  if (wparam == kVoice && key_) {
    if (!hold_ || active_) {
      if (!held_) action_("toggle");
    } else if (!held_ && SetTimer(owner_, kHeld, 16, nullptr)) {
      held_ = true;
      action_("start");
    }
    return true;
  }
  if (wparam == kCancel && escape_) {
    action_("escape");
    return true;
  }
  if (wparam == kRepeat && repeat_) {
    if (!active_) action_("repeat");
    return true;
  }
  return false;
}
