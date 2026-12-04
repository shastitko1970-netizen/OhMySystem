#pragma once
#include <windows.h>
#include <uiautomation.h>
#include <wrl/client.h>
#include <atomic>
#include <thread>

namespace oms_tray {
using Microsoft::WRL::ComPtr;

inline bool Visible() {
  return IsWindowVisible(FindWindowW(L"TopLevelWindowForOverflowXamlIsland", nullptr)) ||
         IsWindowVisible(FindWindowW(L"NotifyIconOverflowWindow", nullptr));
}

// Auto-hidden taskbars do not expose the chevron until the tray has focus.
// Use the shell's shortcut, then invoke only a positively identified chevron.
inline bool Show() {
  if (Visible()) return true;
  const auto bar = FindWindowW(L"Shell_TrayWnd", nullptr);
  DWORD pid = 0;
  if (!bar || !GetWindowThreadProcessId(bar, &pid)) return false;
  ComPtr<IUIAutomation2> ui;
  if (FAILED(CoCreateInstance(CLSID_CUIAutomation8, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&ui)))) return false;
  ui->put_ConnectionTimeout(600);
  ui->put_TransactionTimeout(600);
  for (int vk : {VK_MENU, VK_SHIFT, VK_CONTROL, VK_LWIN, VK_RWIN})
    if (GetAsyncKeyState(vk) & 0x8000) return false;
  INPUT keys[4]{};
  for (auto& key : keys) key.type = INPUT_KEYBOARD;
  keys[0].ki.wVk = keys[3].ki.wVk = VK_LWIN;
  keys[1].ki.wVk = keys[2].ki.wVk = 'B';
  keys[0].ki.dwFlags = KEYEVENTF_EXTENDEDKEY;
  keys[2].ki.dwFlags = KEYEVENTF_KEYUP;
  keys[3].ki.dwFlags = KEYEVENTF_EXTENDEDKEY | KEYEVENTF_KEYUP;
  if (SendInput(4, keys, sizeof(INPUT)) != 4) return false;
  for (int i = 0; i < 16; ++i) {
    Sleep(45);
    if (Visible()) return true;
    ComPtr<IUIAutomationElement> button;
    int process = 0;
    if (FAILED(ui->GetFocusedElement(&button)) || !button ||
        FAILED(button->get_CurrentProcessId(&process)) ||
        static_cast<DWORD>(process) != pid) continue;
    BSTR name = nullptr, klass = nullptr;
    button->get_CurrentName(&name);
    button->get_CurrentClassName(&klass);
    const bool match = klass && name && !_wcsicmp(klass, L"SystemTray.AccentButton") &&
        (!_wcsicmp(name, L"Show hidden icons") ||
         !_wcsicmp(name, L"Показать скрытые значки") ||
         !_wcsicmp(name, L"Отображать скрытые значки") ||
         !_wcsicmp(name, L"Показати приховані піктограми") ||
         !_wcsicmp(name, L"Показати приховані значки"));
    SysFreeString(name);
    SysFreeString(klass);
    if (!match) continue;
    ComPtr<IUIAutomationInvokePattern> invoke;
    if (FAILED(button->GetCurrentPatternAs(UIA_InvokePatternId, IID_PPV_ARGS(&invoke))) ||
        !invoke) return false;
    return SUCCEEDED(invoke->Invoke());
  }
  // Leave keyboard focus on the tray for unsupported shell languages.
  return false;
}

inline bool Request() {
  static std::atomic_bool busy{false};
  if (busy.exchange(true)) return false;
  try {
    std::thread([] {
      Sleep(120);  // allow Launcher to finish restoring the previous foreground
      if (SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) {
        Show();
        CoUninitialize();
      }
      busy = false;
    }).detach();
    return true;
  } catch (...) {
    busy = false;
    return false;
  }
}
}  // namespace oms_tray
