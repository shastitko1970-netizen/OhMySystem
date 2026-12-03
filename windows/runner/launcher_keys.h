#pragma once
#include <windows.h>

namespace launcher {
enum class Action { pass, consume, open, copilot };

// Keep only the pending Windows modifier and, if assigned, the Copilot
// trigger until release. All other keys, including Win+L, go straight through.
class Keys {
 public:
  Action Update(DWORD key, bool down, bool shift, bool ctrl_or_alt,
                bool switch_win, bool bind_copilot) {
    if (key == VK_LWIN || key == VK_RWIN) {
      if (down) {
        if (!win_) {
          win_ = key;
          alone_ = switch_win && !shift && !ctrl_or_alt;
        } else if (win_ != key) {
          alone_ = false;
        }
      } else if (key == win_) {
        win_ = 0;
        if (alone_ && switch_win && !shift && !ctrl_or_alt) return Action::open;
      }
      return Action::pass;
    }
    alone_ = false;
    if (trigger_ && key == trigger_) {
      if (!down) trigger_ = 0;
      return Action::consume;
    }
    if (bind_copilot && win_ && down && !ctrl_or_alt && !trigger_ &&
        ((key == VK_F23 && shift) || (key == 'C' && !shift))) {
      trigger_ = key;
      return Action::copilot;
    }
    return Action::pass;
  }

  void CancelTap() { alone_ = false; }
  void UndoTrigger() { trigger_ = 0; }

 private:
  DWORD win_ = 0;
  DWORD trigger_ = 0;
  bool alone_ = false;
};
}  // namespace launcher
