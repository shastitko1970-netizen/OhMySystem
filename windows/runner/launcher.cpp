#include "launcher.h"
#include "codex_paste.h"
#include "tray_popup.h"
#include "launcher_keys.h"
#include "launcher_shell.h"
#include "launcher_tray.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <shlobj.h>
#include <powrprof.h>
#include <dwmapi.h>
#include <bluetoothapis.h>
#pragma comment(lib, "Bthprops.lib")

#include <wincodec.h>
#include <winrt/base.h>
#include <wrl/client.h>

#include <deque>
#include <list>
#include <map>
#include <mutex>
#include <string>
#include <thread>
#include <type_traits>
#include <utility>
#include <vector>

namespace {
using Microsoft::WRL::ComPtr;
using Value = flutter::EncodableValue;
using List = flutter::EncodableList;
using Map = flutter::EncodableMap;
using Reply = std::unique_ptr<flutter::MethodResult<Value>>;
constexpr int kShortcut = 0x4c0;
constexpr int kVoiceAction = 0x4c1;
constexpr UINT kLoaded = WM_APP + 101;
constexpr UINT kOpen = WM_APP + 102;
constexpr UINT kIsland = WM_APP + 113;
constexpr UINT kCopilot = WM_APP + 103;
constexpr UINT kIcon = WM_APP + 104;
constexpr UINT kFiles = WM_APP + 105;
constexpr UINT kTrayApps = WM_APP + 106;
constexpr UINT kSelectionReady = WM_APP + 107;
using Bytes = std::vector<uint8_t>;

struct App {
  std::string name;
  // Absolute shell item IDs work for packaged apps and traditional shortcuts.
  // No command line or executable path is accepted from the Dart channel.
  std::shared_ptr<std::remove_pointer_t<PIDLIST_ABSOLUTE>> item;
};
using Catalog = std::map<std::string, App>;

std::string DisplayName(IShellItem* item, SIGDN type) {
  PWSTR value = nullptr;
  if (FAILED(item->GetDisplayName(type, &value)) || !value) return {};
  std::unique_ptr<wchar_t, decltype(&CoTaskMemFree)> name(value, CoTaskMemFree);
  return winrt::to_string(name.get());
}

Catalog Enumerate() {
  Catalog apps;
  ComPtr<IShellItem> root;
  ComPtr<IEnumShellItems> items;
  if (FAILED(SHGetKnownFolderItem(FOLDERID_AppsFolder, KF_FLAG_DEFAULT, nullptr,
                                  IID_PPV_ARGS(&root))) ||
      FAILED(root->BindToHandler(nullptr, BHID_EnumItems, IID_PPV_ARGS(&items)))) return {};
  ComPtr<IShellItem> entry;
  while (items->Next(1, entry.ReleaseAndGetAddressOf(), nullptr) == S_OK && entry) {
    auto id = DisplayName(entry.Get(), SIGDN_PARENTRELATIVEPARSING);
    auto label = DisplayName(entry.Get(), SIGDN_NORMALDISPLAY);
    if (id.empty() || label.empty()) continue;
    PIDLIST_ABSOLUTE item = nullptr;
    if (FAILED(SHGetIDListFromObject(entry.Get(), &item)) || !item) continue;
    apps.try_emplace("app:" + id, App{std::move(label), {item, CoTaskMemFree}});
  }
  return apps;
}

Bytes ReadIcon(const App& app) {
  ComPtr<IShellItemImageFactory> shell;
  HBITMAP raw = nullptr;
  // AppsFolder often has no pre-cached image. Resolve only its application
  // icon on this worker, never a document preview or a URL supplied by Dart.
  if (FAILED(SHCreateItemFromIDList(app.item.get(), IID_PPV_ARGS(&shell))) ||
      FAILED(shell->GetImage({48, 48}, SIIGBF_ICONONLY, &raw)) || !raw) return {};
  std::unique_ptr<std::remove_pointer_t<HBITMAP>, decltype(&DeleteObject)> bitmap(raw, DeleteObject);
  ComPtr<IWICImagingFactory> factory;
  ComPtr<IWICBitmap> source;
  ComPtr<IStream> stream;
  ComPtr<IWICBitmapEncoder> encoder;
  ComPtr<IWICBitmapFrameEncode> frame;
  STATSTG stat{};
  if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&factory))) ||
      FAILED(factory->CreateBitmapFromHBITMAP(raw, nullptr, WICBitmapUsePremultipliedAlpha,
                                             &source)) ||
      FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &stream)) ||
      FAILED(factory->CreateEncoder(GUID_ContainerFormatPng, &GUID_VendorMicrosoft, &encoder)) ||
      FAILED(encoder->Initialize(stream.Get(), WICBitmapEncoderNoCache)) ||
      FAILED(encoder->CreateNewFrame(&frame, nullptr)) ||
      FAILED(frame->Initialize(nullptr)) ||
      FAILED(frame->WriteSource(source.Get(), nullptr)) ||
      FAILED(frame->Commit()) || FAILED(encoder->Commit()) ||
      FAILED(stream->Stat(&stat, STATFLAG_NONAME)) ||
      !stat.cbSize.QuadPart || stat.cbSize.QuadPart > 65536 ||
      FAILED(stream->Seek({}, STREAM_SEEK_SET, nullptr))) return {};
  Bytes result(stat.cbSize.LowPart);
  ULONG read = 0;
  if (FAILED(stream->Read(result.data(), stat.cbSize.LowPart, &read)) ||
      read != stat.cbSize.LowPart) return {};
  return result;
}

// Use a dedicated STA for shell extensions. No shell interfaces, HWND-owned
// state or Flutter replies cross the thread boundary.
struct Mailbox {
  HWND owner = nullptr;
  std::mutex mutex;
  Catalog apps;
  bool icons_busy = false;
  std::deque<std::pair<std::string, App>> icons;
  std::map<std::string, Bytes> ready;
  bool searching = false;
  std::atomic<unsigned> generation{0};
  unsigned completed = 0;
  std::wstring query;
  std::vector<launcher::shell::Match> results;
  struct TrayEntry {
    launcher::tray::App app;
    std::string name;
    Bytes icon;
  };
  std::vector<TrayEntry> tray;
  bool selecting = false;
  HWND selection_origin = nullptr;
  std::string selection;
};

void ReadSelection(std::shared_ptr<Mailbox> box, HWND origin) {
  std::string selection;
  if (SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) {
    selection = ReadSelectedText(origin);
    CoUninitialize();
  }
  std::lock_guard lock(box->mutex);
  if (!box->owner) return;
  box->selection_origin = origin;
  box->selection = std::move(selection);
  if (!PostMessageW(box->owner, kSelectionReady, 0, 0)) box->selecting = false;
}

void ReadTray(std::shared_ptr<Mailbox> box) {
  std::vector<Mailbox::TrayEntry> rows;
  if (SUCCEEDED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED))) {
    try {
      for (auto& app : launcher::tray::Snapshot()) {
        const auto leaf = app.path.substr(app.path.find_last_of(L'\\') + 1);
        const auto label = leaf.substr(0, leaf.size() - 4);
        PIDLIST_ABSOLUTE item = nullptr;
        Bytes icon;
        if (SUCCEEDED(SHParseDisplayName(app.path.c_str(), nullptr, &item, 0, nullptr)) &&
            item) {
          const App file{"", {item, CoTaskMemFree}};
          icon = ReadIcon(file);
        }
        rows.push_back({std::move(app), winrt::to_string(label), std::move(icon)});
      }
    } catch (...) {
      rows.clear();
    }
    CoUninitialize();
  }
  std::lock_guard lock(box->mutex);
  if (!box->owner) return;
  box->tray.swap(rows);
  PostMessageW(box->owner, kTrayApps, 0, 0);
}

// Keep at most one worker and the newest search, even while the Windows
// index provider is starting. An old result must never replace a new one.
void SearchFiles(std::shared_ptr<Mailbox> box) {
  const bool com = SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED));
  for (;;) {
    std::wstring query;
    unsigned generation;
    {
      std::lock_guard lock(box->mutex);
      if (!box->owner || box->query.empty()) {
        box->searching = false;
        break;
      }
      generation = box->generation;
      query.swap(box->query);
    }
    std::vector<launcher::shell::Match> matches;
    try {
      const auto folders = launcher::shell::Folders();
      launcher::shell::Results results{folders, query, {}, &box->generation, generation};
      if (com) results.Indexed();
      if (!results.Cancelled() && results.matches.size() < launcher::shell::kMaxMatches)
        results.Shallow();
      matches = std::move(results.matches);
    } catch (...) {
      matches.clear();
    }
    std::lock_guard lock(box->mutex);
    if (box->owner && generation == box->generation) {
      box->results.swap(matches);
      box->completed = generation;
      PostMessageW(box->owner, kFiles, generation, 0);
    }
  }
  if (com) CoUninitialize();
}

void Icons(std::shared_ptr<Mailbox> box) {
  const bool com = SUCCEEDED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED));
  for (;;) {
    std::pair<std::string, App> job;
    {
      std::lock_guard lock(box->mutex);
      if (!box->owner || box->icons.empty()) {
        box->icons_busy = false;
        break;
      }
      job = std::move(box->icons.front());
      box->icons.pop_front();
    }
    Bytes data;
    try {
      if (com) data = ReadIcon(job.second);
    } catch (...) {
      // A broken icon does not prevent launching the app.
    }
    std::lock_guard lock(box->mutex);
    if (box->owner) {
      box->ready.emplace(std::move(job.first), std::move(data));
      PostMessageW(box->owner, kIcon, 0, 0);
    }
  }
  if (com) CoUninitialize();
}
void Scan(std::shared_ptr<Mailbox> mailbox) {
  Catalog apps;
  if (SUCCEEDED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED))) {
    try {
      apps = Enumerate();
    } catch (...) {
      apps.clear();
    }
    CoUninitialize();
  }
  std::lock_guard lock(mailbox->mutex);
  if (!mailbox->owner) return;
  mailbox->apps.swap(apps);
  PostMessageW(mailbox->owner, kLoaded, 0, 0);
}

// Only normal, visible top-level windows, including minimized windows.
bool NormalWindow(HWND w, DWORD& pid) {
  DWORD cloaked = 0;
  GetWindowThreadProcessId(w, &pid);
  if (!pid || pid == GetCurrentProcessId() || !IsWindowVisible(w) || w == GetShellWindow()) return false;
  const auto style = GetWindowLongPtrW(w, GWL_EXSTYLE);
  if ((style & WS_EX_TOOLWINDOW) || (GetWindow(w, GW_OWNER) && !(style & WS_EX_APPWINDOW))) return false;
  if (SUCCEEDED(DwmGetWindowAttribute(w, DWMWA_CLOAKED, &cloaked, sizeof(cloaked))) && cloaked) return false;
  return true;
}

bool WindowEntry(HWND w, Map* entry) {
  DWORD pid = 0;
  if (!NormalWindow(w, pid)) return false;
  wchar_t title[512]{};
  if (!GetWindowTextW(w,title,512)) return false;
  const auto key = std::to_string(reinterpret_cast<uintptr_t>(w)) + "/" + std::to_string(pid);
  *entry = Map{{Value("key"),Value(key)}, {Value("title"),Value(winrt::to_string(title))},
               {Value("minimized"),Value(IsIconic(w)!=FALSE)}};
  return true;
}

HWND SpotifyWindow() {
  HWND found = nullptr;
  EnumWindows([](HWND window, LPARAM data) -> BOOL {
    DWORD pid = 0;
    if (!NormalWindow(window, pid)) return TRUE;
    const auto process = launcher::tray::Process(pid);
    if (!process) return TRUE;
    const auto name = process->path.find_last_of(L"\\/");
    if (name == std::wstring::npos ||
        _wcsicmp(process->path.c_str() + name + 1, L"Spotify.exe") != 0)
      return TRUE;
    *reinterpret_cast<HWND*>(data) = window;
    return FALSE;
  }, reinterpret_cast<LPARAM>(&found));
  return found;
}

HWND TrayAppWindow(DWORD pid) {
  struct Search {
    DWORD pid;
    HWND found = nullptr;
  } search{pid};
  EnumWindows([](HWND h, LPARAM context) -> BOOL {
    auto& state = *reinterpret_cast<Search*>(context);
    DWORD pid = 0;
    GetWindowThreadProcessId(h, &pid);
    Map entry;
    if (pid != state.pid || !WindowEntry(h, &entry)) return TRUE;
    state.found = h;
    return FALSE;
  }, reinterpret_cast<LPARAM>(&search));
  return search.found;
}
struct WindowQuery {
  List rows;
  std::string wanted;
  HWND match = nullptr;
};
BOOL CALLBACK VisitWindow(HWND w, LPARAM data) {
  auto& q = *reinterpret_cast<WindowQuery*>(data);
  Map row;
  if (!WindowEntry(w, &row)) return TRUE;
  if (q.wanted.empty()) q.rows.emplace_back(row);
  else if (row.at(Value("key")) == Value(q.wanted)) {q.match=w;return FALSE;}
  return TRUE;
}

std::wstring Command(const std::string& id) {
  static const std::map<std::string, std::wstring> uris{
    {"cameraSettings", L"ms-settings:privacy-webcam"}, {"touchpadSettings", L"ms-settings:devices-touchpad"},
    {"traySettings", L"ms-settings:taskbar"},
    {"phoneLink", L"shell:AppsFolder\\Microsoft.YourPhone_8wekyb3d8bbwe!App"},
    {"settings", L"ms-settings:"}, {"sound", L"ms-settings:sound"},
    {"display", L"ms-settings:display"}, {"bluetooth", L"ms-settings:bluetooth"},
    {"network", L"ms-settings:network"}, {"appsSettings", L"ms-settings:appsfeatures"},
    {"clipboardSettings", L"ms-settings:clipboard"},
    {"copilotSettings", L"ms-settings:personalization-textinput-copilot-hardwarekey"},
  };
  if (auto value = uris.find(id); value != uris.end()) return value->second;
  static const std::map<std::string, std::wstring> tools{
    {"explorer", L"explorer.exe"}, {"taskManager", L"Taskmgr.exe"},
    {"calculator", L"calc.exe"}, {"notepad", L"notepad.exe"},
  };
  auto tool = tools.find(id);
  if (tool == tools.end()) return {};
  wchar_t path[MAX_PATH]{};
  const UINT n = id == "explorer" ? GetWindowsDirectoryW(path, MAX_PATH)
                                  : GetSystemDirectoryW(path, MAX_PATH);
  if (!n || n >= MAX_PATH) return {};
  return std::wstring(path, n) + L"\\" + tool->second;
}

bool Launch(HWND owner, const Catalog& apps, const std::string& id) {
  SHELLEXECUTEINFOW action{sizeof(SHELLEXECUTEINFOW)};
  action.fMask = SEE_MASK_FLAG_NO_UI | SEE_MASK_ASYNCOK;
  action.hwnd = owner;
  action.nShow = SW_SHOWNORMAL;
  std::wstring command;
  if (const auto found = apps.find(id); found != apps.end()) {
    action.fMask |= SEE_MASK_INVOKEIDLIST;
    action.lpIDList = found->second.item.get();
  } else {
    command = Command(id);
    if (command.empty()) return false;
    action.lpFile = command.c_str();
  }
  return ShellExecuteExW(&action) != FALSE;
}

// Windows opens Start on a bare Win release. Mark just that tap as a chord
// with an unassigned key, preserving every real modifier press and shortcut.
// If input is blocked (e.g. elevated foreground), pass the original event.
bool MaskStart(DWORD win_up) {
  INPUT inputs[3]{};
  for (auto& key : inputs) key.type = INPUT_KEYBOARD;
  inputs[0].ki.wVk = inputs[1].ki.wVk = 0xe8;
  inputs[1].ki.dwFlags = KEYEVENTF_KEYUP;
  inputs[2].ki.wVk = static_cast<WORD>(win_up);
  inputs[2].ki.dwFlags = KEYEVENTF_KEYUP | KEYEVENTF_EXTENDEDKEY;
  const UINT count = win_up ? 3 : 2;
  return SendInput(count, inputs, sizeof(INPUT)) == count;
}
}  // namespace

struct Launcher::State {
  HWND owner;
  std::function<bool()> prepare;
  flutter::MethodChannel<Value> channel;
  std::shared_ptr<Mailbox> mailbox = std::make_shared<Mailbox>();
  Catalog apps;
  std::vector<Reply> waiting;
  std::vector<Reply> configuring;
  std::map<std::string, std::vector<Reply>> icons;
  // The separate palette process unloads when idle. Keep a small, bounded
  // LRU of its PNGs here to avoid a Shell/WIC round trip on the next launch.
  std::list<std::pair<std::string, Value>> icon_cache;
  launcher::shell::Target target;
  std::map<std::string, launcher::shell::Match> files;
  Reply file_reply;
  Reply tray_reply;
  std::map<std::string, launcher::tray::App> tray_apps;
  bool scanning = false, shortcut = false, voice_action = false, closing = false;
  ULONGLONG loaded = 0;
  bool use_win = false, use_island = false, copilot_ready = false;
  std::string copilot;
  HHOOK hook = nullptr;
  launcher::Keys keys;
  static inline thread_local State* active = nullptr;

  State(flutter::BinaryMessenger* messenger, HWND window, std::function<bool()> callback)
      : owner(window), prepare(std::move(callback)),
        channel(messenger, "island/launcher", &flutter::StandardMethodCodec::GetInstance()) {
    mailbox->owner = owner;
    channel.SetMethodCallHandler([this](const auto& call, Reply result) {
      if (closing) return result->Error("closing");
      const auto& name = call.method_name();
      const auto* arg = call.arguments();
      if (name == "powerConfirm" || name == "powerInfo" || name == "powerLocal") {
        const auto* text = arg ? std::get_if<std::string>(arg) : nullptr;
        if (!text) return result->Success(Value(false));
        if (name == "powerLocal") {
          const bool ok = (*text == "power:lock" && LockWorkStation()) ||
              (*text == "power:sleep" && IsPwrSuspendAllowed() && SetSuspendState(FALSE,FALSE,FALSE));
          return result->Success(Value(ok));
        }
        const bool confirm = name == "powerConfirm";
        const auto message = winrt::to_hstring(*text);
        const int answer = MessageBoxW(nullptr, message.c_str(), L"Oh My System",
            MB_TOPMOST | MB_SETFOREGROUND | (confirm ? MB_OKCANCEL | MB_DEFBUTTON2 | MB_ICONWARNING : MB_OK | MB_ICONINFORMATION));
        return result->Success(Value(answer == IDOK));
      } else if (name == "trayApps") {
        if (tray_reply) return result->Error("busy");
        tray_reply = std::move(result);
        tray_apps.clear();
        try {
          std::thread(ReadTray, mailbox).detach();
        } catch (...) {
          tray_reply->Error("trayScan");
          tray_reply.reset();
        }
      } else if (name == "trayAppOpen") {
        const auto* key = arg ? std::get_if<std::string>(arg) : nullptr;
        if (!key || !tray_apps.contains(*key)) return result->Success(Value(false));
        const auto& app = tray_apps.at(*key);
        const auto live = launcher::tray::Process(app.pid);
        if (!live || live->created != app.created || _wcsicmp(app.path.c_str(), live->path.c_str()))
          return result->Success(Value(false));
        if (const auto window = TrayAppWindow(app.pid)) {
          if (IsIconic(window)) ShowWindowAsync(window, SW_RESTORE);
          if (SetForegroundWindow(window)) return result->Success(Value(true));
          // If Windows declined foreground, leave the existing window intact.
          return result->Success(Value(false));
        }
        const auto directory = app.path.substr(0, app.path.find_last_of(L'\\'));
        SHELLEXECUTEINFOW open{sizeof(SHELLEXECUTEINFOW)};
        open.fMask = SEE_MASK_FLAG_NO_UI;
        open.lpVerb = L"open";
        open.lpFile = app.path.c_str();
        open.lpDirectory = directory.c_str();
        open.nShow = SW_SHOWNORMAL;
        return result->Success(Value(ShellExecuteExW(&open) != FALSE));
      } else if (name == "running") {
        WindowQuery q;
        EnumWindows(VisitWindow,reinterpret_cast<LPARAM>(&q));
        return result->Success(Value(q.rows));
      } else if (name == "windowAction") {
        const auto* args = arg ? std::get_if<List>(arg) : nullptr;
        if (!args || args->size()!=2) return result->Success(Value(false));
        const auto* key = std::get_if<std::string>(&args->at(0));
        if (!key || key->empty()) return result->Success(Value(false));
        WindowQuery q;
        q.wanted=*key;
        EnumWindows(VisitWindow,reinterpret_cast<LPARAM>(&q));
        bool ok=false;
        if(q.match){
          const auto& verb=args->at(1);
          if(verb==Value("focus")){
            if(IsIconic(q.match)) ShowWindowAsync(q.match,SW_RESTORE);
            ok=SetForegroundWindow(q.match)!=FALSE;
          } else if(verb==Value("minimize")) ok=ShowWindowAsync(q.match,SW_MINIMIZE)!=FALSE;
          else if(verb==Value("close")) ok=PostMessageW(q.match,WM_CLOSE,0,0)!=FALSE;
        }
        return result->Success(Value(ok));
      } else if (name == "phoneStatus") {
        BLUETOOTH_DEVICE_SEARCH_PARAMS options{};
        options.dwSize=sizeof(options);
        options.fReturnConnected=TRUE;
        BLUETOOTH_DEVICE_INFO info{};
        info.dwSize=sizeof(info);
        std::string label;
        // Query the OS cache only. Never start a radio inquiry.
        if(auto h=BluetoothFindFirstDevice(&options,&info)){
          do {
            if(info.fConnected && ((info.ulClassofDevice >> 8) & 31)==2){
              label=winrt::to_string(info.szName);
              break;
            }
          }while(BluetoothFindNextDevice(h,&info));
          BluetoothFindDeviceClose(h);
        }
        return result->Success(Value(label));
      } else if (name == "apps") {
        const auto* refresh = arg ? std::get_if<bool>(arg) : nullptr;
        if ((!refresh || !*refresh) && loaded && GetTickCount64() - loaded < 300000) {
          return result->Success(Entries());
        }
        waiting.push_back(std::move(result));
        Refresh();
      } else if (name == "icon") {
        const auto* id = arg ? std::get_if<std::string>(arg) : nullptr;
        if (!id || !apps.contains(*id)) return result->Success();
        for (auto it = icon_cache.begin(); it != icon_cache.end(); ++it) {
          if (it->first != *id) continue;
          icon_cache.splice(icon_cache.begin(), icon_cache, it);
          return result->Success(it->second);
        }
        if (icons.size() >= 24 && !icons.contains(*id)) return result->Success();
        auto& replies = icons[*id];
        replies.push_back(std::move(result));
        if (replies.size() > 1) return;
        std::lock_guard lock(mailbox->mutex);
        mailbox->icons.emplace_back(*id, apps.at(*id));
        if (!mailbox->icons_busy) {
          try {
            std::thread(Icons, mailbox).detach();
            mailbox->icons_busy = true;
          } catch (...) {
            mailbox->icons.pop_back();
            replies.front()->Success();
            icons.erase(*id);
          }
        }
      } else if (name == "configure") {
        const auto* options = arg ? std::get_if<List>(arg) : nullptr;
        if (!options || options->size() != 3) return result->Error("options");
        const auto* win = std::get_if<bool>(&options->at(0));
        const auto* id = std::get_if<std::string>(&options->at(1));
        const auto* island = std::get_if<bool>(&options->at(2));
        if (!win || !id || !island || (!id->empty() && !id->starts_with("app:"))) {
          return result->Error("options");
        }
        if (!shortcut) {
          shortcut = RegisterHotKey(owner, kShortcut, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT,
                                    'L') != FALSE;
        }
        if (!voice_action)
          voice_action = RegisterHotKey(owner, kVoiceAction,
              MOD_CONTROL | MOD_ALT | MOD_SHIFT | MOD_NOREPEAT, VK_SPACE) != FALSE;
        use_win = *win;
        use_island = *island;
        copilot = *id;
        UpdateHook();
        if (!copilot.empty() && !apps.contains(copilot) && !loaded) {
          configuring.push_back(std::move(result));
          Refresh();
        } else {
          result->Success(Status());
        }
      } else if (name == "files") {
        const auto* query = arg ? std::get_if<std::string>(arg) : nullptr;
        FindFiles(query ? *query : "", std::move(result));
      } else if (name == "launch" || name == "reveal") {
        const auto* id = arg ? std::get_if<std::string>(arg) : nullptr;
        if (!id) return result->Success(Value(false));
        if (auto file = files.find(*id); file != files.end())
          return result->Success(Value(launcher::shell::Open(owner, file->second, name == "reveal")));
        if (name == "reveal") return result->Success(Value(false));
        if (*id == "spotifyDesktop") {
          if (const auto window = SpotifyWindow()) {
            if (IsIconic(window)) ShowWindowAsync(window, SW_RESTORE);
            if (GetForegroundWindow() == window || SetForegroundWindow(window))
              return result->Success(Value(true));
          }
          const auto open = [&](const wchar_t* uri) {
            SHELLEXECUTEINFOW action{sizeof(action)};
            action.fMask = SEE_MASK_FLAG_NO_UI;
            action.hwnd = owner;
            action.lpFile = uri;
            action.nShow = SW_SHOWNORMAL;
            return ShellExecuteExW(&action) != FALSE;
          };
          return result->Success(Value(open(L"spotify:") || open(L"https://open.spotify.com/")));
        }
        if (*id == "tray") return result->Success(Value(oms_tray::Request()));
        if (id->starts_with("window")) return result->Success(Value(target.Apply(*id)));
        if (id->starts_with("desktop") || *id == "taskView")
          return result->Success(Value(launcher::shell::Desktop(*id)));
        result->Success(Value(Launch(owner, apps, *id)));
      } else {
        result->NotImplemented();
      }
    });
  }

  void FindFiles(const std::string& text, Reply result) {
    if (auto pending = std::move(file_reply)) pending->Success(Value(List{}));
    files.clear();
    std::wstring query;
    if (text.size() <= 480) query = winrt::to_hstring(text);
    if (query.size() < 2 || query.size() > 120 || query.find(L'\0') != std::wstring::npos)
      query.clear();
    {
      std::lock_guard lock(mailbox->mutex);
      ++mailbox->generation;
      mailbox->results.clear();
      mailbox->query = std::move(query);
      if (!mailbox->query.empty()) {
        if (!mailbox->searching) {
          try {
            std::thread(SearchFiles, mailbox).detach();
            mailbox->searching = true;
          } catch (...) {
            mailbox->query.clear();
          }
        }
        if (mailbox->searching) {
          file_reply = std::move(result);
          return;
        }
      }
    }
    result->Success(Value(List{}));
  }

  void DeliverFiles(WPARAM generation) {
    if (!file_reply) return;
    std::vector<launcher::shell::Match> matches;
    {
      std::lock_guard lock(mailbox->mutex);
      if (generation != mailbox->generation || generation != mailbox->completed) return;
      matches.swap(mailbox->results);
    }
    List rows;
    for (auto& match : matches) {
      const auto id = "file:" + std::to_string(generation) + ":" + std::to_string(rows.size());
      const auto name = match.path.substr(match.path.find_last_of(L'\\') + 1);
      rows.emplace_back(Map{{Value("id"), Value(id)}, {Value("name"), Value(winrt::to_string(name))},
          {Value("path"), Value(winrt::to_string(match.path))}, {Value("folder"), Value(match.folder)},
          {Value("openable"), Value(match.openable)}});
      files.emplace(id, std::move(match));
    }
    auto reply = std::move(file_reply);
    reply->Success(Value(std::move(rows)));
  }

  Value Status() const {
    return Value(List{Value(shortcut), Value(!use_win || hook != nullptr),
                      Value(copilot.empty() || (copilot_ready && hook)),
                      Value(voice_action)});
  }

  void FinishConfiguration() {
    for (auto& reply : configuring) reply->Success(Status());
    configuring.clear();
  }

  void Refresh() {
    if (scanning) return;
    scanning = true;
    try {
      std::thread(Scan, mailbox).detach();
    } catch (...) {
      scanning = false;
      for (auto& reply : waiting) reply->Error("index_failed");
      waiting.clear();
      FinishConfiguration();
    }
  }

  Value Entries() const {
    List rows;
    rows.reserve(apps.size());
    for (const auto& [id, app] : apps) {
      rows.emplace_back(Map{{Value("id"), Value(id)}, {Value("name"), Value(app.name)}});
    }
    return Value(std::move(rows));
  }

  void Loaded() {
    scanning = false;
    Catalog fresh;
    {
      std::lock_guard lock(mailbox->mutex);
      fresh.swap(mailbox->apps);
    }
    // AppsFolder can be unavailable while Explorer is restarting. Keep the
    // last working catalog and let the next request retry the failed scan.
    loaded = 0;
    if (!fresh.empty()) {
      apps.swap(fresh);
      icon_cache.clear();
      loaded = GetTickCount64();
    }
    UpdateHook();
    FinishConfiguration();
    if (!waiting.empty()) {
      const auto rows = Entries();
      for (auto& reply : waiting) reply->Success(rows);
      waiting.clear();
    }
  }

  void DeliverIcons() {
    std::map<std::string, Bytes> ready;
    {
      std::lock_guard lock(mailbox->mutex);
      ready.swap(mailbox->ready);
    }
    for (auto& [id, data] : ready) {
      const auto replies = icons.extract(id);
      if (replies.empty()) continue;
      if (data.empty() || !apps.contains(id)) {
        for (auto& reply : replies.mapped()) reply->Success();
        continue;
      }
      icon_cache.emplace_front(id, Value(std::move(data)));
      if (icon_cache.size() > 64) icon_cache.pop_back();
      for (auto& reply : replies.mapped()) reply->Success(icon_cache.front().second);
    }
  }

  void DeliverTray() {
    if (!tray_reply) return;
    std::vector<Mailbox::TrayEntry> rows;
    {
      std::lock_guard lock(mailbox->mutex);
      rows.swap(mailbox->tray);
    }
    List reply;
    for (auto& entry : rows) {
      const auto key = entry.app.Key();
      tray_apps.try_emplace(key, std::move(entry.app));
      reply.emplace_back(List{Value(key), Value(entry.name), Value(std::move(entry.icon))});
    }
    auto result = std::move(tray_reply);
    result->Success(Value(reply));
  }

  void UpdateHook() {
    copilot_ready = !closing && apps.contains(copilot);
    if (!closing && (use_win || use_island || copilot_ready)) {
      if (!hook && !active) {
        hook = SetWindowsHookExW(WH_KEYBOARD_LL, Keyboard, GetModuleHandleW(nullptr), 0);
        if (hook) active = this;
      }
    } else if (hook) {
      UnhookWindowsHookEx(hook);
      hook = nullptr;
      active = nullptr;
      keys = {};
    }
  }

  static LRESULT CALLBACK Keyboard(int code, WPARAM wp, LPARAM lp) {
    if (code == HC_ACTION && active) {
      auto& s = *active;
      const auto& event = *reinterpret_cast<KBDLLHOOKSTRUCT*>(lp);
      if (!(event.flags & LLKHF_INJECTED)) {
        const bool down = (event.flags & LLKHF_UP) == 0;
        const bool shift = (GetAsyncKeyState(VK_SHIFT) & 0x8000) != 0;
        const bool control = (GetAsyncKeyState(VK_CONTROL) & 0x8000) != 0;
        const bool alt = (GetAsyncKeyState(VK_MENU) & 0x8000) != 0;
        const auto action = s.keys.Update(event.vkCode, down, shift, control || alt,
            s.use_win, s.copilot_ready, s.use_island, control, alt);
        if (action == launcher::Action::consume) return 1;
        if (action == launcher::Action::open && MaskStart(event.vkCode)) {
          PostMessageW(s.owner, kOpen, 0, 0);
          return 1;
        }
        if (action == launcher::Action::island && MaskStart(event.vkCode)) {
          PostMessageW(s.owner, kIsland, 0, 0);
          return 1;
        }
        if (action == launcher::Action::copilot) {
          if (MaskStart(0) && PostMessageW(s.owner, kCopilot, 0, 0)) return 1;
          s.keys.UndoTrigger();
        }
      } else {
        s.keys.CancelTap();
      }
    }
    return CallNextHookEx(nullptr, code, wp, lp);
  }
};

Launcher::Launcher(flutter::BinaryMessenger* messenger, HWND owner, std::function<bool()> prepare)
    : state_(std::make_unique<State>(messenger, owner, std::move(prepare))) {}
Launcher::~Launcher() {
  Shutdown();
  state_->channel.SetMethodCallHandler(nullptr);
}

bool Launcher::shortcut_ready() const { return state_->shortcut; }

void Launcher::RememberTarget(HWND foreground) { state_->target.Remember(foreground); }

void Launcher::Open() {
  RememberTarget(GetForegroundWindow());
  if (!state_->closing && state_->prepare()) state_->channel.InvokeMethod("open", nullptr);
}

void Launcher::Shutdown() {
  auto& s = *state_;
  if (s.closing) return;
  s.closing = true;
  s.UpdateHook();
  if (s.shortcut) UnregisterHotKey(s.owner, kShortcut);
  if (s.voice_action) UnregisterHotKey(s.owner, kVoiceAction);
  {
    std::lock_guard lock(s.mailbox->mutex);
    s.mailbox->owner = nullptr;
    ++s.mailbox->generation;
  }
  for (auto& reply : s.waiting) reply->Error("closing");
  if (s.file_reply) s.file_reply->Success(Value(List{}));
  if (s.tray_reply) s.tray_reply->Error("closing");
  s.tray_reply.reset();
  s.file_reply.reset();
  s.waiting.clear();
  for (auto& reply : s.configuring) reply->Error("closing");
  s.configuring.clear();
  for (auto& [id, replies] : s.icons)
    for (auto& reply : replies) reply->Success();
  s.icons.clear();
}

bool Launcher::HandleMessage(UINT message, WPARAM wparam) {
  auto& s = *state_;
  if (s.closing) return false;
  if (message == kLoaded) {
    s.Loaded();
  } else if (message == kIcon) {
    s.DeliverIcons();
  } else if (message == kFiles) {
    s.DeliverFiles(wparam);
  } else if (message == kTrayApps) {
    s.DeliverTray();
  } else if (message == WM_HOTKEY && wparam == kVoiceAction && s.voice_action) {
    if (!s.prepare()) return true;
    const HWND origin = GetForegroundWindow();
    std::lock_guard lock(s.mailbox->mutex);
    if (s.mailbox->selecting) return true;
    try {
      s.mailbox->selecting = true;
      std::thread(ReadSelection, s.mailbox, origin).detach();
    } catch (...) {
      s.mailbox->selecting = false;
    }
  } else if (message == kSelectionReady) {
    std::string selected;
    HWND origin = nullptr;
    {
      std::lock_guard lock(s.mailbox->mutex);
      s.mailbox->selecting = false;
      origin = s.mailbox->selection_origin;
      selected.swap(s.mailbox->selection);
    }
    if (origin && GetForegroundWindow() == origin && s.prepare())
      s.channel.InvokeMethod("voiceAction", std::make_unique<Value>(selected));
  } else if ((message == WM_HOTKEY && wparam == kShortcut && s.shortcut) ||
             (message == kOpen && s.use_win)) {
    Open();
  } else if (message == kIsland && s.use_island) {
    if (s.prepare()) s.channel.InvokeMethod("island", nullptr);
  } else if (message == kCopilot && s.copilot_ready) {
    Launch(s.owner, s.apps, s.copilot);
  } else {
    return false;
  }
  return true;
}
