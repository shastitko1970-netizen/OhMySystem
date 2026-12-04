#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <flutter/method_result_functions.h>
#include <shobjidl.h>
#include <winrt/base.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>
#include <optional>
#include <vector>

#include "flutter/generated_plugin_registrant.h"
#include "media_bridge.h"
#include "spotify_storage.h"
#include "workspace_bridge.h"
#include "clipboard_bridge.h"
#include "vault_bridge.h"
#include "system_bridge.h"
#include "voice_bridge.h"
#include "launcher.h"
#include "resource.h"

namespace {
constexpr UINT kTrayMessage = WM_APP + 1;
constexpr UINT kMenuMessage = WM_APP + 2;
constexpr UINT_PTR kNearbyCursor = WM_APP + 4;
constexpr UINT_PTR kRetryTray = WM_APP + 3;
constexpr UINT_PTR kRetryHotkey = WM_APP + 5;
constexpr UINT_PTR kCloseDeadline = WM_APP + 6;
constexpr UINT kFinishClose = WM_APP + 7;
constexpr UINT_PTR kOutsideClick = WM_APP + 8;
constexpr UINT kToggle = 1;
constexpr UINT kExit = 2;
constexpr UINT kWorkspace = 3;
constexpr UINT kClipboard = 4;
constexpr UINT kSettings = 5;
constexpr UINT kLauncher = 6;
constexpr int kClipboardHotkey = 0x492;
constexpr int kTopGap = 10;

struct Shortcut {
  const char* title;
  UINT modifiers;
  UINT key;
};
constexpr Shortcut kShortcuts[] = {
    {"Ctrl + Alt + V", MOD_CONTROL | MOD_ALT, 'V'},
    {"Ctrl + Alt + Shift + V", MOD_CONTROL | MOD_ALT | MOD_SHIFT, 'V'},
    {"Ctrl + Alt + B", MOD_CONTROL | MOD_ALT, 'B'},
    {"Ctrl + Shift + V", MOD_CONTROL | MOD_SHIFT, 'V'},
};

std::string ShortcutName(int index) {
  return index < 0 ? "" : kShortcuts[index].title;
}

std::string Compact(std::string text) {
  std::erase(text, ' ');
  return text;
}

int ShortcutIndex(const std::string& name) {
  const auto compact = Compact(name);
  if (compact == "auto") return 0;
  for (int i = 0; i < static_cast<int>(std::size(kShortcuts)); ++i)
    if (Compact(kShortcuts[i].title) == compact) return i;
  return -1;
}

std::string PickLocalItem(HWND owner, bool folder, const std::string& language) {
  using Microsoft::WRL::ComPtr;
  ComPtr<IFileOpenDialog> dialog;
  if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&dialog)))) return {};
  const COMDLG_FILTERSPEC files[] = {{language == "uk" ? L"Зображення" : language == "ru" ? L"Изображения" : L"Images", L"*.jpg;*.jpeg;*.png;*.webp"}};
  FILEOPENDIALOGOPTIONS options{};
  if (FAILED(dialog->GetOptions(&options)) ||
      FAILED(dialog->SetOptions(options | FOS_FORCEFILESYSTEM |
                                (folder ? FOS_PICKFOLDERS : FOS_FILEMUSTEXIST) |
                                FOS_PATHMUSTEXIST | FOS_NOCHANGEDIR | FOS_DONTADDTORECENT)) ||
      (!folder && FAILED(dialog->SetFileTypes(1, files))) ||
      FAILED(dialog->SetTitle(folder
          ? (language == "uk" ? L"Виберіть папку для даних OMS" : language == "ru" ? L"Выберите папку для хранения данных OMS" : L"Choose a folder for OMS data")
          : (language == "uk" ? L"Виберіть фото для острівця" : language == "ru" ? L"Выберите фотографию для островка" : L"Choose an island photo"))) ||
      FAILED(dialog->Show(owner))) return {};
  ComPtr<IShellItem> item;
  PWSTR raw = nullptr;
  if (FAILED(dialog->GetResult(&item)) ||
      FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &raw))) return {};
  const std::wstring path(raw);
  CoTaskMemFree(raw);
  if (path.size() < 3 || path[1] != L':' || path[2] != L'\\') return {};
  const auto drive = GetDriveTypeW(path.substr(0, 3).c_str());
  if (drive != DRIVE_FIXED && drive != DRIVE_REMOVABLE && drive != DRIVE_RAMDISK)
    return {};
  if (folder) return winrt::to_string(path);
  const auto* ext = wcsrchr(path.c_str(), L'.');
  if (!ext || (_wcsicmp(ext, L".jpg") && _wcsicmp(ext, L".jpeg") &&
               _wcsicmp(ext, L".png") && _wcsicmp(ext, L".webp"))) return {};
  return winrt::to_string(path);
}

bool MouseButtonDown() {
  return ((GetAsyncKeyState(VK_LBUTTON) | GetAsyncKeyState(VK_RBUTTON) |
           GetAsyncKeyState(VK_MBUTTON)) & 0x8000) != 0;
}

// Blend the horizontal outline at each row. The inverse cosine describes
// a raised-cosine bead with horizontal tangents at the lip and at its tip.
HRGN DropletRegion(int x, int top, int width, int height, int diameter,
                   double drop, int style) {
  constexpr double pi = 3.141592653589793;
  const double half = width * 0.5;
  const double radius = std::min({half, height * 0.5, diameter * 0.5});
  std::vector<POINT> points(2 * (height + 1));
  for (int y = 0; y <= height; ++y) {
    const double dy = std::max(0.0, radius - std::min(y, height - y));
    const double pill = radius - std::sqrt(radius * radius - dy * dy);
    // Keep a flat, full-width reading area. Only curve the outer shoulders.
    const double curve = std::acos(1.0 - 2.0 * y / height) / pi;
    const double margin = style == 1 ? 1.65 : 0.48;
    const double bead = width < height * 4 ? half * curve
        : height * margin * (style == 1 ? curve : curve * curve);
    const int inset = std::lround(pill + (bead - pill) * drop);
    points[y] = {x + inset, top + y};
    points[points.size() - 1 - y] = {x + width - inset, top + y};
  }
  return CreatePolygonRgn(points.data(), static_cast<int>(points.size()), WINDING);
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

void FlutterWindow::PositionIsland() {
  HMONITOR primary = MonitorFromPoint({0, 0}, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  if (!GetMonitorInfo(primary, &monitor)) return;
  const double scale = FlutterDesktopGetDpiForMonitor(primary) / 96.0;
  if (scale != scale_) clip_drop_ = -1;
  scale_ = scale;
  const RECT& work = monitor.rcWork;
  const int width = std::min<int>(work.right - work.left, std::lround(kWidth * scale_));
  const int height = std::lround(kHeight * scale_);
  SetWindowPos(GetHandle(), HWND_TOPMOST,
               work.left + (work.right - work.left - width) / 2,
               work.top, width, height, SWP_NOACTIVATE);
  ClipIsland();
}

void FlutterWindow::SyncPointerTimer(bool visible) {
  const bool needed = visible && !closing_ && drop_ == 0 && height_ <= 250;
  if (pointer_timer_ == needed) return;
  if (needed) {
    pointer_timer_ = SetTimer(GetHandle(), kNearbyCursor, 65, nullptr) != 0;
  } else {
    KillTimer(GetHandle(), kNearbyCursor);
    pointer_timer_ = false;
    gaze_x_ = gaze_y_ = 0;
  }
}

void FlutterWindow::ClipIsland() {
  SyncPointerTimer(IsWindowVisible(GetHandle()) && !IsIconic(GetHandle()));
  const int width = std::min<int>(GetClientArea().right, std::lround(width_ * scale_));
  const int height = std::lround(height_ * scale_);
  const int x = (GetClientArea().right - width) / 2;
  const int top = std::lround(kTopGap * (1 - drop_) * scale_);
  const RECT bounds{x, top, x + width, top + height};
  const bool same_bounds = EqualRect(&bounds, &clip_bounds_) != FALSE;
  if (same_bounds && clip_drop_ == drop_) return;
  const int diameter = std::lround(48 * scale_);
  // An HWND region clips both rendering and input. The unseen part of the
  // fixed Flutter surface must not intercept clicks intended for other apps.
  HRGN region = drop_ > 0 && height > 0
                    ? DropletRegion(x, top, width, height, diameter, drop_, drop_style_)
                    : CreateRoundRectRgn(x, top, bounds.right + 1, bounds.bottom + 1,
                                         diameter, diameter);
  if (!region) return;
  // Eased motion can advance without changing a single physical pixel.
  if (same_bounds && clip_drop_ >= 0) {
    HRGN current = CreateRectRgn(0, 0, 0, 0);
    if (current) {
      const bool unchanged = GetWindowRgn(GetHandle(), current) != ERROR &&
                             EqualRgn(current, region);
      DeleteObject(current);
      if (unchanged) {
        DeleteObject(region);
        clip_drop_ = drop_;
        return;
      }
    }
  }
  // Let Windows expose newly uncovered parts of the desktop when shrinking.
  // The fixed-size Flutter child never moves or gets resized by the animation.
  if (!SetWindowRgn(GetHandle(), region, IsWindowVisible(GetHandle()))) {
    DeleteObject(region);  // Windows owns it only on success.
    return;
  }
  clip_bounds_ = bounds;
  clip_drop_ = drop_;
}

// Send only a quantized direction near the face. No global input hook,
// coordinates outside the vicinity, history or wake-up from the droplet.
void FlutterWindow::LookNearby() {
  if (!channel_ || !IsWindowVisible(GetHandle()) || drop_ > 0 ||
      height_ > 250 || IsIconic(GetHandle())) {
    gaze_x_ = gaze_y_ = 0;
    return;
  }
  POINT point{};
  if (!GetCursorPos(&point) || !ScreenToClient(GetHandle(), &point)) return;
  const double dx = (point.x - clip_bounds_.left) / scale_ - (height_ >= 198 ? 48.0 : 38.0);
  const double dy = point.y / scale_ - (height_ >= 198 ? 110.0 : 35.0);
  const double distance = std::hypot(dx, dy);
  const double weight = std::clamp((275.0 - distance) / 85.0, 0.0, 1.0);
  const int x = static_cast<int>(std::lround(16 * weight * dx / std::max(distance, 65.0)));
  const int y = static_cast<int>(std::lround(16 * weight * dy / std::max(distance, 35.0)));
  if (x == gaze_x_ && y == gaze_y_) return;
  gaze_x_ = x;
  gaze_y_ = y;
  using Value = flutter::EncodableValue;
  channel_->InvokeMethod("nearby", std::make_unique<Value>(
      flutter::EncodableList{Value(x), Value(y)}));
}

void FlutterWindow::AddTrayIcon() {
  tray_.cbSize = sizeof(tray_);
  tray_.hWnd = GetHandle();
  tray_.uID = 1;
  tray_.uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE;
  tray_.uCallbackMessage = kTrayMessage;
  tray_.hIcon = LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcscpy_s(tray_.szTip, L"Oh My System · OMS");
  // TaskbarCreated can also fire on a DPI change, when our icon still exists.
  if (Shell_NotifyIconW(NIM_MODIFY, &tray_) ||
      Shell_NotifyIconW(NIM_ADD, &tray_)) {
    KillTimer(GetHandle(), kRetryTray);
    return;
  }
  // Explorer may broadcast before its notification area is ready. Do not
  // strand the user with a hidden window and no way to toggle it back.
  tray_.hWnd = nullptr;
  SetTimer(GetHandle(), kRetryTray, 3000, nullptr);
  if (!IsWindowVisible(GetHandle())) Show();
}

void FlutterWindow::RestoreIsland() {
  if (IsIconic(GetHandle())) ShowWindow(GetHandle(), SW_SHOWNOACTIVATE);
  clip_drop_ = -1;  // Reapply the region even if the dimensions are unchanged.
  PositionIsland();
  Show();
  if (channel_) channel_->InvokeMethod("wake", nullptr);
  if (flutter_controller_) flutter_controller_->ForceRedraw();
  AddTrayIcon();
}

void FlutterWindow::ToggleVisibility() {
  if (IsWindowVisible(GetHandle()) && !IsIconic(GetHandle())) {
    AddTrayIcon();
    if (tray_.hWnd) ShowWindow(GetHandle(), SW_HIDE);
  } else {
    RestoreIsland();
  }
}

void FlutterWindow::OpenWorkspace() {
  if (!workspace_ || workspace_->busy()) return;
  RestoreIsland();
  workspace_->Open();
}

void FlutterWindow::OpenClipboardHistory() {
  if (!clipboard_ || (workspace_ && workspace_->busy())) return;
  RestoreIsland();
  clipboard_->Open();
}

// NOACTIVATE windows receive no reliable focus-loss notification. While a
// panel is open, sample only mouse button edges. Keep hit testing in Win32.
void FlutterWindow::CheckOutsideClick() {
  if (!watching_outside_) return;
  const bool down = MouseButtonDown();
  const bool pressed = down && !button_down_;
  button_down_ = down;
  if (!pressed || !channel_ || own_dialog_ || closing_ || !IsWindowEnabled(GetHandle()) ||
      !IsWindowVisible(GetHandle()) || IsIconic(GetHandle()) ||
      GetCapture() || (workspace_ && workspace_->busy())) return;
  POINT cursor{};
  if (!GetCursorPos(&cursor)) return;
  if (tray_.hWnd) {
    NOTIFYICONIDENTIFIER icon{};
    icon.cbSize = sizeof(icon);
    icon.hWnd = tray_.hWnd;
    icon.uID = tray_.uID;
    RECT bounds{};
    if (SUCCEEDED(Shell_NotifyIconGetRect(&icon, &bounds)) && PtInRect(&bounds, cursor))
      return;
  }
  const HWND target = WindowFromPoint(cursor);
  DWORD process = 0;
  if (!target || !GetWindowThreadProcessId(target, &process) ||
      process == GetCurrentProcessId() || GetAncestor(target, GA_ROOTOWNER) == GetHandle())
    return;
  channel_->InvokeMethod("outsideClick", nullptr);
}

bool FlutterWindow::BindClipboardHotkey(int binding) {
  if (clipboard_hotkey_ == binding) return true;
  const auto& shortcut = kShortcuts[binding];
  // Acquire the replacement first, retaining the working shortcut on conflict.
  if (!RegisterHotKey(GetHandle(), kClipboardHotkey + binding,
                      shortcut.modifiers | MOD_NOREPEAT, shortcut.key)) return false;
  if (clipboard_hotkey_ >= 0)
    UnregisterHotKey(GetHandle(), kClipboardHotkey + clipboard_hotkey_);
  clipboard_hotkey_ = binding;
  return true;
}

void FlutterWindow::UseDefaultClipboardHotkey() {
  automatic_hotkey_ = true;
  if (BindClipboardHotkey(0)) {
    KillTimer(GetHandle(), kRetryHotkey);
    return;
  }
  // Ctrl+Shift+V is commonly paste-as-plain-text. Never claim it automatically.
  if (!BindClipboardHotkey(1) && !BindClipboardHotkey(2) && clipboard_hotkey_ == 3) {
    UnregisterHotKey(GetHandle(), kClipboardHotkey + clipboard_hotkey_);
    clipboard_hotkey_ = -1;
  }
  SetTimer(GetHandle(), kRetryHotkey, 5000, nullptr);
}

void FlutterWindow::ShowMenu() {
  POINT cursor{};
  GetCursorPos(&cursor);
  HMENU menu = CreatePopupMenu();
  if (!menu) return;
  AppendMenuW(menu, MF_STRING, kLauncher, launcher_ && launcher_->shortcut_ready()
      ? L"OMS Launcher\tCtrl+Alt+L" : L"OMS Launcher");
  std::wstring workspace = language_ == "uk" ? L"Робоча панель" : language_ == "ru" ? L"Рабочая панель" : L"Workspace";
  if (workspace_ && workspace_->hotkey_ready()) workspace += L"\tCtrl+Alt+I";
  AppendMenuW(menu, MF_STRING, kWorkspace, workspace.c_str());
  std::wstring label = language_ == "uk" ? L"Історія буфера обміну" : language_ == "ru" ? L"История буфера обмена" : L"Clipboard history";
  const auto keys = Compact(ShortcutName(clipboard_hotkey_));
  if (!keys.empty()) label += L"\t" + std::wstring(keys.begin(), keys.end());
  AppendMenuW(menu, MF_STRING, kClipboard, label.c_str());
  AppendMenuW(menu, MF_STRING, kSettings, language_ == "uk" ? L"Налаштування" : language_ == "ru" ? L"Настройки" : L"Settings");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING | (tray_.hWnd ? MF_ENABLED : MF_GRAYED), kToggle,
              IsWindowVisible(GetHandle()) ? (language_ == "uk" ? L"Приховати" : language_ == "ru" ? L"Скрыть" : L"Hide")
                                          : (language_ == "uk" ? L"Показати" : language_ == "ru" ? L"Показать" : L"Show"));
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kExit, language_ == "uk" ? L"Вийти" : language_ == "ru" ? L"Выход" : L"Quit");
  own_dialog_ = true;
  const int selection = TrackPopupMenuEx(
      menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, cursor.x,
      cursor.y, GetHandle(), nullptr);
  own_dialog_ = false;
  button_down_ = MouseButtonDown();
  DestroyMenu(menu);
  PostMessage(GetHandle(), WM_NULL, 0, 0);
  if (selection == kLauncher && launcher_) launcher_->Open();
  if (selection == kClipboard) OpenClipboardHistory();
  if (selection == kWorkspace) OpenWorkspace();
  if (selection == kSettings && channel_) {
    RestoreIsland();
    channel_->InvokeMethod("openSettings", nullptr);
  }
  if (selection == kToggle) ToggleVisibility();
  if (selection == kExit) PostMessage(GetHandle(), WM_CLOSE, 0, 0);
}

bool FlutterWindow::WorkspaceKey(const MSG& msg) {
  if (msg.message != WM_KEYDOWN || !channel_ || closing_ || own_dialog_ ||
      GetForegroundWindow() != GetHandle() ||
      (msg.hwnd != GetHandle() && !IsChild(GetHandle(), msg.hwnd)) ||
      !(GetKeyState(VK_CONTROL) & 0x8000) ||
      ((GetKeyState(VK_MENU) | GetKeyState(VK_SHIFT) | GetKeyState(VK_LWIN) |
        GetKeyState(VK_RWIN)) & 0x8000)) return false;
  const auto vk = msg.wParam;
  const int digit = vk >= '1' && vk <= '6' ? static_cast<int>(vk - '1') :
      vk >= VK_NUMPAD1 && vk <= VK_NUMPAD6 ? static_cast<int>(vk - VK_NUMPAD1) : -1;
  if (digit < 0) return false;
  if (!(msg.lParam & (1L << 30))) {
    channel_->InvokeMethod("workspaceSection",
        std::make_unique<flutter::EncodableValue>(digit));
  }
  return true;
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  PositionIsland();
  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  workspace_ = std::make_unique<WorkspaceBridge>(
      flutter_controller_->engine()->messenger(), GetHandle(),
      flutter_controller_->view()->GetNativeWindow());
  clipboard_ = std::make_unique<ClipboardBridge>(
      flutter_controller_->engine()->messenger(), GetHandle());
  launcher_ = std::make_unique<Launcher>(
      flutter_controller_->engine()->messenger(), GetHandle(), [this]() {
        if (closing_ || own_dialog_ || !channel_ || (workspace_ && workspace_->busy()))
          return false;
        if (clipboard_ && GetForegroundWindow() != GetHandle())
          clipboard_->RememberTarget(GetForegroundWindow());
        return true;
      });
  vault_ = std::make_unique<VaultBridge>(
      flutter_controller_->engine()->messenger(), GetHandle());
  system_ = std::make_unique<SystemBridge>(
      flutter_controller_->engine()->messenger(), GetHandle());
  voice_ = std::make_unique<VoiceBridge>(
      flutter_controller_->engine()->messenger(), GetHandle(), clipboard_.get(),
      [this](bool notes) {
        if (closing_ || own_dialog_ || !channel_ || (workspace_ && workspace_->busy())) return;
        if (notes) {
          RestoreIsland();
          channel_->InvokeMethod("openNotes", nullptr);
        } else {
          OpenClipboardHistory();
        }
      });
  UseDefaultClipboardHotkey();
  media_ = std::make_unique<MediaBridge>(flutter_controller_->engine()->messenger());
  spotify_storage_ = std::make_unique<flutter::MethodChannel<>>(
      flutter_controller_->engine()->messenger(), "island/spotify-storage",
      &flutter::StandardMethodCodec::GetInstance());
  spotify_storage_->SetMethodCallHandler(HandleSpotifyStorage);

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "island/desktop",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "launchAtLogin") {
      constexpr auto key = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
      constexpr auto name = L"OhMySystem";
      wchar_t path[MAX_PATH]{};
      const DWORD length = GetModuleFileNameW(nullptr, path, MAX_PATH);
      if (!length || length >= MAX_PATH) {
        result->Error("path", "Invalid startup path");
        return;
      }
      const std::wstring command = std::wstring(L"\"") + path + L"\"";
      if (const auto* enable = call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr) {
        const auto code = *enable
            ? RegSetKeyValueW(HKEY_CURRENT_USER, key, name, REG_SZ, command.c_str(),
                              static_cast<DWORD>((command.size()+1)*sizeof(wchar_t)))
            : RegDeleteKeyValueW(HKEY_CURRENT_USER, key, name);
        if (code != ERROR_SUCCESS && !(!*enable && code == ERROR_FILE_NOT_FOUND)) {
          result->Error("startup", "Cannot update startup");
          return;
        }
      }
      wchar_t value[MAX_PATH + 3]{};
      DWORD bytes = sizeof(value);
      const auto status = RegGetValueW(HKEY_CURRENT_USER, key, name, RRF_RT_REG_SZ,
                                       nullptr, value, &bytes);
      if (status != ERROR_SUCCESS && status != ERROR_FILE_NOT_FOUND) {
        result->Error("startup", "Cannot read startup");
        return;
      }
      result->Success(flutter::EncodableValue(status == ERROR_SUCCESS &&
                                              _wcsicmp(value, command.c_str()) == 0));
      return;
    }
    if (call.method_name() == "activatePalette" && call.arguments() && !closing_) {
      // A cold start can outlast the foreground grant. Only help our child
      // while the window that invoked search is still in front.
      bool ok = false;
      if (auto pid = std::get_if<int32_t>(call.arguments()); pid && *pid > 0) {
        HWND popup = nullptr;
        while ((popup = FindWindowExW(nullptr, popup, L"OMS_LAUNCHER_WINDOW", nullptr))) {
          DWORD owner = 0;
          GetWindowThreadProcessId(popup, &owner);
          if (owner != static_cast<DWORD>(*pid) || !IsWindowVisible(popup)) continue;
          const auto current = GetForegroundWindow();
          ok = current == popup || (current == palette_origin_ && SetForegroundWindow(popup));
          break;
        }
      }
      result->Success(flutter::EncodableValue(ok));
      return;
    }
    if (call.method_name() == "palette" && call.arguments() && !closing_) {
      if(auto pid=std::get_if<int32_t>(call.arguments()); pid && *pid>0) {
        AllowSetForegroundWindow(static_cast<DWORD>(*pid));
      } else {
        HWND previous = GetForegroundWindow();
        palette_origin_ = previous;
        launcher_->RememberTarget(previous);
        if (clipboard_ && previous != GetHandle()) clipboard_->RememberTarget(previous);
      }
      result->Success(flutter::EncodableValue(true));
      return;
    }
    if (call.method_name() == "restoreModule") {
      RestoreIsland();
      result->Success();
      return;
    }
    if (call.method_name() == "shape") {
      const auto* args = std::get_if<flutter::EncodableList>(call.arguments());
      if (args && (args->size() >= 2 && args->size() <= 4)) {
        const auto* width = std::get_if<double>(&args->at(0));
        const auto* height = std::get_if<double>(&args->at(1));
        const double normal = 0;
        const auto* drop = args->size() >= 3
                               ? std::get_if<double>(&args->at(2))
                               : &normal;
        if (width && height && drop && *drop >= 0 && *drop <= 1 &&
            *width > 0 && *width <= kWidth &&
            *height > 0 && *height <= kHeight - kTopGap) {
          width_ = *width;
          height_ = *height;
          const auto* style = args->size() == 4 ? std::get_if<int>(&args->at(3)) : nullptr;
          const int selected = style && *style >= 0 && *style <= 2 ? *style : 0;
          if (selected != drop_style_) clip_drop_ = -1;
          drop_style_ = selected;
          drop_ = *drop;
          ClipIsland();
          result->Success();
          return;
        }
      }
      result->Error("invalid_shape", "Expected width and height in DIPs.");
    } else if (call.method_name() == "clipboardHotkey") {
      result->Success(flutter::EncodableValue(ShortcutName(clipboard_hotkey_)));
    } else if (call.method_name() == "setClipboardHotkey") {
      const auto* value = std::get_if<std::string>(call.arguments());
      const int index = value ? ShortcutIndex(*value) : -1;
      if (index == -1) {
        result->Error("invalid_hotkey", "Unsupported clipboard shortcut.");
        return;
      }
      if (index == 0) {
        UseDefaultClipboardHotkey();
      } else if (BindClipboardHotkey(index)) {
        automatic_hotkey_ = false;
        KillTimer(GetHandle(), kRetryHotkey);
      }
      result->Success(flutter::EncodableValue(ShortcutName(clipboard_hotkey_)));
    } else if (call.method_name() == "setLanguage") {
      if (const auto* value = std::get_if<std::string>(call.arguments())) {
        language_ = *value == "uk" ? "uk" : *value == "ru" ? "ru" : "en";
      }
      if (voice_) voice_->SetLanguage(language_);
      result->Success();
    } else if (call.method_name() == "watchOutside") {
      const auto* enabled = std::get_if<bool>(call.arguments());
      if (!enabled) {
        result->Error("invalid_mode", "Expected a boolean.");
        return;
      }
      if (*enabled != watching_outside_) {
        watching_outside_ = *enabled;
        if (*enabled) {
          button_down_ = MouseButtonDown();
          SetTimer(GetHandle(), kOutsideClick, 18, nullptr);
        } else {
          KillTimer(GetHandle(), kOutsideClick);
        }
      }
      result->Success();
    } else if (call.method_name() == "pickWidgetPhoto" ||
               call.method_name() == "pickStorageFolder") {
      if (own_dialog_) {
        result->Success();
        return;
      }
      own_dialog_ = true;
      const auto path = PickLocalItem(GetHandle(), call.method_name() == "pickStorageFolder", language_);
      own_dialog_ = false;
      button_down_ = MouseButtonDown();
      if (path.empty()) result->Success();
      else result->Success(flutter::EncodableValue(path));
    } else if (call.method_name() == "interactive") {
      if (const auto* enabled = std::get_if<bool>(call.arguments())) {
        if (*enabled && clipboard_ && GetForegroundWindow() != GetHandle()) {
          clipboard_->RememberTarget(GetForegroundWindow());
        }
        SetInteractive(*enabled);
        result->Success();
      } else {
        result->Error("invalid_mode", "Expected a boolean.");
      }
    } else if (call.method_name() == "menu") {
      PostMessage(GetHandle(), kMenuMessage, 0, 0);
      result->Success();
    } else {
      result->NotImplemented();
    }
  });

  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    AddTrayIcon();
    this->Show();
    SyncPointerTimer(true);
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  launcher_.reset();
  voice_.reset();
  KillTimer(GetHandle(), kOutsideClick);
  system_.reset();
  KillTimer(GetHandle(), kNearbyCursor);
  KillTimer(GetHandle(), kRetryHotkey);
  KillTimer(GetHandle(), kCloseDeadline);
  if (clipboard_hotkey_ >= 0)
    UnregisterHotKey(GetHandle(), kClipboardHotkey + clipboard_hotkey_);
  clipboard_hotkey_ = -1;
  vault_.reset();
  clipboard_.reset();
  workspace_.reset();
  if (spotify_storage_) {
    spotify_storage_->SetMethodCallHandler(nullptr);
    spotify_storage_.reset();
  }
  media_.reset();
  if (tray_.hWnd) {
    Shell_NotifyIconW(NIM_DELETE, &tray_);
    tray_.hWnd = nullptr;
  }
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (launcher_ && launcher_->HandleMessage(message, wparam)) return 0;
  if (voice_ && voice_->HandleMessage(message, wparam, lparam)) return 0;
  if (clipboard_ && clipboard_->HandleMessage(message, wparam)) return 0;
  if (vault_ && vault_->HandleMessage(message)) return 0;
  if (system_ && system_->HandleMessage(message, wparam, lparam)) return 0;
  if (message == taskbar_created_ && taskbar_created_ && flutter_controller_) {
    PositionIsland();
    AddTrayIcon();
    return 0;
  }
  switch (message) {
    case WM_WINDOWPOSCHANGED: {
      const auto flags = reinterpret_cast<const WINDOWPOS*>(lparam)->flags;
      if (flags & (SWP_SHOWWINDOW | SWP_HIDEWINDOW)) SyncPointerTimer(!(flags & SWP_HIDEWINDOW));
      if (voice_ && (flags & (SWP_SHOWWINDOW | SWP_HIDEWINDOW)))
        voice_->Show((flags & SWP_HIDEWINDOW) == 0);
      break;
    }
    case WM_CLIPBOARDUPDATE:
      if (clipboard_) clipboard_->Changed();
      return 0;
    case WM_HOTKEY:
      if (clipboard_hotkey_ >= 0 &&
          wparam == static_cast<WPARAM>(kClipboardHotkey + clipboard_hotkey_)) {
        OpenClipboardHistory();
        return 0;
      }
      if (wparam == WorkspaceBridge::kHotkey) {
        OpenWorkspace();
        return 0;
      }
      break;
    case WM_CLOSE:
      if (workspace_ && workspace_->busy()) return 0;
      if (closing_) return 0;
      if (channel_ && SetTimer(hwnd, kCloseDeadline, 5000, nullptr)) {
        closing_ = true;
        if (launcher_) launcher_->Shutdown();
        if (voice_) voice_->Shutdown();
        // Dart flushes pending encrypted writes. Post the actual close to
        // avoid destroying the engine from inside its own reply callback.
        const auto finish = [hwnd]() { PostMessageW(hwnd, kFinishClose, 0, 0); };
        channel_->InvokeMethod("willClose", nullptr,
            std::make_unique<flutter::MethodResultFunctions<>>(
                [finish](const auto*) { finish(); },
                [finish](const auto&, const auto&, const auto*) { finish(); }, finish));
        return 0;
      }
      break;
    case kFinishClose:
      if (closing_) DestroyWindow(hwnd);
      return 0;
    case WM_TIMER:
      if (wparam == kOutsideClick) {
        CheckOutsideClick();
        return 0;
      }
      if (wparam == kCloseDeadline && closing_) {
        DestroyWindow(hwnd);
        return 0;
      }
      if (wparam == kRetryHotkey) {
        // KillTimer does not remove a WM_TIMER already in the message queue.
        if (!automatic_hotkey_) return 0;
        const int previous = clipboard_hotkey_;
        UseDefaultClipboardHotkey();
        if (channel_ && previous != clipboard_hotkey_) {
          channel_->InvokeMethod("clipboardHotkeyChanged",
              std::make_unique<flutter::EncodableValue>(ShortcutName(clipboard_hotkey_)));
        }
        return 0;
      }
      if (wparam == kNearbyCursor) {
        LookNearby();
        return 0;
      }
      if (wparam == kRetryTray) {
        if (flutter_controller_) AddTrayIcon();
        return 0;
      }
      break;
    case kTrayMessage:
      if (lparam == WM_LBUTTONUP) {
        if (drop_ > 0) {
          RestoreIsland();
        } else {
          ToggleVisibility();
        }
      }
      if (lparam == WM_RBUTTONUP) PostMessage(hwnd, kMenuMessage, 0, 0);
      return 0;
    case kMenuMessage:
      ShowMenu();
      return 0;
    case WM_SETTINGCHANGE:
      if (wparam == SPI_SETWORKAREA) PositionIsland();
      break;
    case WM_DISPLAYCHANGE:
    case WM_DPICHANGED:
      PositionIsland();
      break;
  }
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (flutter_controller_) flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
