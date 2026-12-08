// Run from a Visual Studio developer prompt:
// cl /std:c++20 /EHsc /W4 /WX windows\tests\launcher_keys_test.cpp && launcher_keys_test
// No hooks, real key events, app activation or changes to OS settings.
#include "../runner/launcher_keys.h"
#include <cassert>
#include <initializer_list>

using launcher::Action;
using launcher::Keys;

int main() {
  for (const DWORD win : {VK_LWIN, VK_RWIN}) {
    Keys keys;
    auto press = [&](DWORD key, bool down, bool shift = false, bool ctrl = false) {
      return keys.Update(key, down, shift, ctrl, true, true);
    };
    assert(press(win, false) == Action::pass);
    auto island = [&](DWORD key, bool down, bool ctrl = true) {
      return keys.Update(key, down, false, ctrl, true, true, true, ctrl, false);
    };
    assert(island(win, true) == Action::pass);
    assert(island(win, false) == Action::island);
    assert(island(win, true) == Action::pass);
    assert(island(VK_LCONTROL, false) == Action::pass);
    assert(island(win, false, false) == Action::island);
    for (const DWORD arrow : {VK_LEFT, VK_RIGHT, VK_UP, VK_DOWN}) {
      assert(island(win, true) == Action::pass);
      assert(island(arrow, true) == Action::pass);
      assert(island(arrow, false) == Action::pass);
      assert(island(win, false) == Action::pass);
    }
    assert(press(win, true) == Action::pass);
    assert(press(win, true) == Action::pass);
    assert(press(win, false) == Action::open);
    assert(press(win, false) == Action::pass);
    for (const DWORD chord : {'E', 'L', 'R', 'V', 'D', 'K', 'I'}) {
      assert(press(win, true) == Action::pass);
      assert(press(chord, true) == Action::pass);
      assert(press(chord, false) == Action::pass);
      assert(press(win, false) == Action::pass);
    }
    assert(press(win, true, false, true) == Action::pass);
    assert(press('C', true, false, true) == Action::pass);
    assert(press(win, false) == Action::pass);
    assert(press(win, true) == Action::pass);
    assert(press(VK_F23, true) == Action::pass);
    assert(press(win, false) == Action::pass);

    for (bool shift : {false, true}) {
      const DWORD key = shift ? VK_F23 : 'C';
      assert(press(win, true, shift) == Action::pass);
      assert(press(key, true, shift) == Action::copilot);
      assert(press(key, true, shift) == Action::consume);
      assert(press(win, false) == Action::pass);
      assert(press(key, false) == Action::consume);
      assert(press(key, true) == Action::pass);
    }
    assert(press(win, true) == Action::pass);
    assert(press(VK_LSHIFT, true) == Action::pass);
    assert(press(VK_F23, true, true) == Action::copilot);
    keys.UndoTrigger();
    assert(press(VK_F23, false) == Action::pass);
    assert(press(win, false) == Action::pass);

    assert(keys.Update(win, true, false, false, false, false) == Action::pass);
    assert(keys.Update('C', true, false, false, false, false) == Action::pass);
    assert(keys.Update(win, false, false, false, false, false) == Action::pass);
    assert(press(win, true) == Action::pass);
    keys.CancelTap();
    assert(press(win, false) == Action::pass);
  }
}
