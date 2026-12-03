#pragma once

#include <windows.h>
#include <shlobj.h>
#include <oledb.h>
#include <msdasc.h>
#include <wrl/client.h>

#include <algorithm>
#include <atomic>
#include <cstddef>
#include <deque>
#include <memory>
#include <string>
#include <vector>

namespace launcher::shell {
using Microsoft::WRL::ComPtr;

// Only a transient name/path list is retained. Never read file contents.
struct Match {
  std::wstring path;
  bool folder;
  bool openable;
};

constexpr size_t kMaxMatches = 32;
constexpr DWORD kExcluded = FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DEVICE |
                            FILE_ATTRIBUTE_HIDDEN | FILE_ATTRIBUTE_SYSTEM |
                            FILE_ATTRIBUTE_OFFLINE;

inline DWORD LocalAttributes(const std::wstring& path) {
  if (path.size() < 4 || path[1] != L':' || path[2] != L'\\' ||
      path.find_first_of(L":/", 2) != std::wstring::npos ||
      path.find(L'\0') != std::wstring::npos ||
      GetDriveTypeW(path.substr(0, 3).c_str()) != DRIVE_FIXED) return INVALID_FILE_ATTRIBUTES;
  for (size_t start = 3;;) {
    const size_t end = path.find(L'\\', start);
    const auto part = path.substr(start, end - start);
    if (part.empty() || part.back() == L'.' || part.back() == L' ')
      return INVALID_FILE_ATTRIBUTES;
    auto attributes = GetFileAttributesW(path.substr(0, end).c_str());
    if (attributes & kExcluded) return INVALID_FILE_ATTRIBUTES;
    if (end == std::wstring::npos) return attributes;
    if (!(attributes & FILE_ATTRIBUTE_DIRECTORY)) return INVALID_FILE_ATTRIBUTES;
    start = end + 1;
  }
}

inline bool Document(const std::wstring& path) {
  const auto dot = path.rfind(L'.');
  if (dot == std::wstring::npos) return false;
  static constexpr const wchar_t* types[] = {
      L".txt", L".md", L".rtf", L".pdf", L".docx", L".xlsx", L".pptx", L".odt",
      L".ods", L".odp", L".csv", L".png", L".jpg", L".jpeg", L".gif", L".bmp",
      L".webp", L".heic", L".tiff", L".mp3", L".wav", L".m4a", L".flac",
      L".ogg", L".mp4", L".mkv", L".mov", L".webm", L".avi", L".zip"};
  for (const auto* extension : types)
    if (!_wcsicmp(path.c_str() + dot, extension)) return true;
  return false;
}

inline bool Open(HWND owner, const Match& match, bool reveal) {
  const auto flags = LocalAttributes(match.path);
  if (flags == INVALID_FILE_ATTRIBUTES ||
      match.folder != ((flags & FILE_ATTRIBUTE_DIRECTORY) != 0)) return false;
  if (reveal) {
    PIDLIST_ABSOLUTE item = nullptr;
    if (FAILED(SHParseDisplayName(match.path.c_str(), nullptr, &item, 0, nullptr)))
      return false;
    const HRESULT status = SHOpenFolderAndSelectItems(item, 0, nullptr, 0);
    CoTaskMemFree(item);
    return SUCCEEDED(status);
  }
  if (!match.openable || (!match.folder && !Document(match.path))) return false;
  SHELLEXECUTEINFOW action{sizeof(SHELLEXECUTEINFOW)};
  action.fMask = SEE_MASK_FLAG_NO_UI | SEE_MASK_ASYNCOK;
  action.hwnd = owner;
  action.lpVerb = L"open";
  action.lpFile = match.path.c_str();
  action.nShow = SW_SHOWNORMAL;
  return ShellExecuteExW(&action) != FALSE;
}

inline std::vector<std::wstring> Folders() {
  std::vector<std::wstring> roots;
  for (auto id : {&FOLDERID_Desktop, &FOLDERID_Downloads, &FOLDERID_Documents,
                  &FOLDERID_Pictures, &FOLDERID_Videos, &FOLDERID_Music}) {
    PWSTR raw = nullptr;
    if (SUCCEEDED(SHGetKnownFolderPath(*id, KF_FLAG_DONT_VERIFY, nullptr, &raw))) {
      std::wstring path(raw);
      CoTaskMemFree(raw);
      if (LocalAttributes(path) != INVALID_FILE_ATTRIBUTES) roots.push_back(path);
    }
  }
  return roots;
}

inline std::wstring Literal(const std::wstring& text, bool pattern) {
  std::wstring result;
  for (auto ch : text) {
    if (ch == L'\'') result += L"''";
    else if (pattern && (ch == L'%' || ch == L'_' || ch == L'[')) {
      result += L'['; result += ch; result += L']';
    } else result += ch;
  }
  return result;
}

struct Results {
  const std::vector<std::wstring>& roots;
  const std::wstring& query;
  std::vector<Match> matches;
  const std::atomic<unsigned>* latest = nullptr;
  unsigned generation = 0;

  // Superseded work must release the single search worker promptly. Never
  // lock the UI mailbox for each directory entry or call COM from the UI.
  bool Cancelled() const {
    return latest && latest->load(std::memory_order_relaxed) != generation;
  }

  bool NameMatches(const wchar_t* name) const {
    return FindNLSStringEx(LOCALE_NAME_INVARIANT, FIND_FROMSTART | NORM_IGNORECASE,
                           name, -1, query.c_str(), -1, nullptr, nullptr,
                           nullptr, 0) >= 0;
  }

  void Add(const std::wstring& path) {
    if (Cancelled() || matches.size() >= kMaxMatches) return;
    if (NameMatches(path.c_str() + (path.find_last_of(L'\\') + 1))) AddMatched(path);
  }

 private:
  void AddMatched(const std::wstring& path) {
    bool scoped = false;
    for (auto& root : roots) {
      if (path.size() > root.size() && path[root.size()] == L'\\' &&
          !_wcsnicmp(path.c_str(), root.c_str(), root.size())) scoped = true;
    }
    if (!scoped) return;
    for (auto& entry : matches) if (!_wcsicmp(entry.path.c_str(), path.c_str())) return;
    const DWORD flags = LocalAttributes(path);
    if (flags == INVALID_FILE_ATTRIBUTES) return;
    const bool folder = (flags & FILE_ATTRIBUTE_DIRECTORY) != 0;
    matches.push_back({path, folder, folder || Document(path)});
  }

 public:
  // The Windows index can be disabled or stale. Search the same folders
  // breadth-first with a hard limit on directory entries and elapsed time.
  void Shallow() {
    std::deque<std::pair<std::wstring, unsigned>> work;
    for (auto& path : roots) work.emplace_back(path, 0);
    unsigned budget = 5000;
    const auto end = GetTickCount64() + 160;
    while (!Cancelled() && !work.empty() && matches.size() < kMaxMatches && budget && GetTickCount64() < end) {
      auto [path, depth] = std::move(work.front());
      work.pop_front();
      if (LocalAttributes(path) == INVALID_FILE_ATTRIBUTES) continue;
      WIN32_FIND_DATAW result{};
      HANDLE search = FindFirstFileExW((path + L"\\*").c_str(), FindExInfoBasic,
          &result, FindExSearchNameMatch, nullptr, 0);
      if (search == INVALID_HANDLE_VALUE) continue;
      std::unique_ptr<void, decltype(&FindClose)> close(search, FindClose);
      do {
        if (Cancelled() || !budget || matches.size() == kMaxMatches || GetTickCount64() >= end) return;
        --budget;
        if ((result.dwFileAttributes & kExcluded) || !wcscmp(result.cFileName, L".") ||
            !wcscmp(result.cFileName, L"..")) continue;
        const bool descend = depth < 2 && (result.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY);
        const bool match = NameMatches(result.cFileName);
        if (!descend && !match) continue;
        auto full = path + L"\\" + result.cFileName;
        if (match) AddMatched(full);
        if (descend) work.emplace_back(std::move(full), depth + 1);
      } while (FindNextFileW(search, &result));
    }
  }

  // Windows Search SQL is restricted to the file name column. Escape both
  // quoted literals and LIKE wildcards, including Windows folder names.
  bool Indexed() {
    if (Cancelled() || roots.empty()) return false;
    std::wstring sql = L"SELECT TOP 64 System.ItemPathDisplay FROM SYSTEMINDEX WHERE (";
    bool first = true;
    for (auto& path : roots) {
      if (!first) sql += L" OR ";
      sql += L"SCOPE='file:" + Literal(path, false) + L"'";
      first = false;
    }
    sql += L") AND System.FileName LIKE '%" + Literal(query, true) + L"%'";
    ComPtr<IDataInitialize> factory;
    ComPtr<IDBInitialize> source;
    ComPtr<IDBCreateSession> manager;
    ComPtr<IDBCreateCommand> session;
    ComPtr<ICommandText> command;
    ComPtr<IRowset> rows;
    ComPtr<IAccessor> accessor;
    if (FAILED(CoCreateInstance(__uuidof(MSDAINITIALIZE), nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&factory))) ||
        FAILED(factory->GetDataSource(nullptr, CLSCTX_INPROC_SERVER,
            L"Provider=Search.CollatorDSO.1;Extended Properties='Application=Windows';",
            __uuidof(IDBInitialize), reinterpret_cast<IUnknown**>(source.GetAddressOf()))) ||
        Cancelled() || FAILED(source->Initialize()) || FAILED(source.As(&manager)) ||
        FAILED(manager->CreateSession(nullptr, __uuidof(IDBCreateCommand),
            reinterpret_cast<IUnknown**>(session.GetAddressOf()))) ||
        FAILED(session->CreateCommand(nullptr, __uuidof(ICommandText),
            reinterpret_cast<IUnknown**>(command.GetAddressOf()))) ||
        FAILED(command->SetCommandText(DBGUID_DEFAULT, sql.c_str())) ||
        Cancelled() || FAILED(command->Execute(nullptr, __uuidof(IRowset), nullptr, nullptr,
            reinterpret_cast<IUnknown**>(rows.GetAddressOf()))) ||
        !rows || FAILED(rows.As(&accessor))) return false;

    struct Row { DBSTATUS status; wchar_t value[2048]; };
    DBBINDING binding{};
    binding.iOrdinal = 1;
    binding.obStatus = offsetof(Row, status);
    binding.obValue = offsetof(Row, value);
    binding.dwPart = DBPART_VALUE | DBPART_STATUS;
    binding.dwMemOwner = DBMEMOWNER_CLIENTOWNED;
    binding.cbMaxLen = sizeof(Row::value);
    binding.wType = DBTYPE_WSTR;
    HACCESSOR handle{};
    if (FAILED(accessor->CreateAccessor(DBACCESSOR_ROWDATA, 1, &binding,
                                        sizeof(Row), &handle, nullptr))) return false;
    for (unsigned i = 0; !Cancelled() && i < 64 && matches.size() < kMaxMatches; ++i) {
      DBCOUNTITEM count = 0;
      HROW row{};
      HROW* next = &row;
      if (FAILED(rows->GetNextRows(0, 0, 1, &count, &next)) || !count) break;
      Row data{};
      auto hr = rows->GetData(row, handle, &data);
      rows->ReleaseRows(1, &row, nullptr, nullptr, nullptr);
      if (SUCCEEDED(hr) && data.status == DBSTATUS_S_OK) Add(data.value);
    }
    accessor->ReleaseAccessor(handle, nullptr);
    return true;
  }
};

// Capture the foreground app before search takes focus. A recycled HWND or
// a window owned by OMS must never receive an action intended for another app.
struct Target {
  HWND window = nullptr;
  DWORD process = 0;
  DWORD thread = 0;

  void Remember(HWND value) {
    DWORD pid = 0;
    const auto tid = GetWindowThreadProcessId(value, &pid);
    if (pid == GetCurrentProcessId()) return;
    *this = {};
    if (!tid || !pid || !IsWindowVisible(value) || GetShellWindow() == value ||
        GetDesktopWindow() == value || GetAncestor(value, GA_ROOT) != value ||
        GetWindowLongPtrW(value, GWL_EXSTYLE) & WS_EX_TOOLWINDOW) return;
    wchar_t name[96]{};
    GetClassNameW(value, name, 96);
    if (!wcscmp(name, L"Shell_TrayWnd") || !wcscmp(name, L"Shell_SecondaryTrayWnd") ||
        !wcscmp(name, L"WorkerW") || !wcscmp(name, L"Progman")) return;
    *this = {value, pid, tid};
  }

  bool Apply(const std::string& id) const {
    DWORD pid = 0;
    if (!window || GetWindowThreadProcessId(window, &pid) != thread ||
        !process || pid != process || !IsWindowVisible(window) || IsHungAppWindow(window))
      return false;
    const auto style = GetWindowLongPtrW(window, GWL_STYLE);
    if (id == "windowMinimize" || id == "windowMaximize" || id == "windowRestore") {
      if (id == "windowMinimize" && !(style & WS_MINIMIZEBOX)) return false;
      if (id == "windowMaximize" && !(style & WS_MAXIMIZEBOX)) return false;
      return ShowWindowAsync(window, id == "windowMinimize" ? SW_MINIMIZE :
                                 id == "windowMaximize" ? SW_MAXIMIZE : SW_RESTORE) != FALSE;
    }
    if (id != "windowLeft" && id != "windowRight" && id != "windowCenter") return false;
    const bool center = id == "windowCenter";
    if (!center && !(style & WS_THICKFRAME)) return false;
    MONITORINFO monitor{sizeof(MONITORINFO)};
    if (!GetMonitorInfoW(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &monitor))
      return false;
    const auto& area = monitor.rcWork;
    const auto width = area.right - area.left;
    const auto height = area.bottom - area.top;
    WINDOWPLACEMENT placement{sizeof(WINDOWPLACEMENT)};
    if (!GetWindowPlacement(window, &placement)) return false;
    const RECT& bounds = placement.rcNormalPosition;
    const LONG w = center ? std::min(width, bounds.right - bounds.left)
                          : (id == "windowLeft" ? width / 2 : width - width / 2);
    const LONG h = center ? std::min(height, bounds.bottom - bounds.top) : height;
    const LONG x = center ? (width - w) / 2 : id == "windowLeft" ? 0 : width / 2;
    if (w <= 0 || h <= 0) return false;
    // WINDOWPLACEMENT uses workspace coordinates, excluding the taskbar.
    const auto left = monitor.rcMonitor.left + x;
    const auto top = monitor.rcMonitor.top + (height - h) / 2;
    placement.rcNormalPosition = {left, top, left + w, top + h};
    placement.flags = WPF_ASYNCWINDOWPLACEMENT;
    placement.showCmd = SW_SHOWNOACTIVATE;
    return SetWindowPlacement(window, &placement) != FALSE;
  }
};

// Windows exposes no public API for creating or switching virtual desktops.
// Dispatch only its documented Task View shortcuts, never arbitrary keys.
inline bool Desktop(const std::string& id) {
  WORD trigger = 0;
  if (id == "desktopNew") trigger = 'D';
  if (id == "desktopLeft") trigger = VK_LEFT;
  if (id == "desktopRight") trigger = VK_RIGHT;
  if (id == "taskView") trigger = VK_TAB;
  if (!trigger) return false;
  for (int key : {VK_CONTROL, VK_SHIFT, VK_MENU, VK_LWIN, VK_RWIN})
    if (GetAsyncKeyState(key) & 0x8000) return false;
  INPUT inputs[6]{};
  UINT count = 0;
  auto key = [&](WORD vk, bool up) {
    auto& input = inputs[count++];
    input.type = INPUT_KEYBOARD;
    input.ki.wVk = vk;
    input.ki.dwFlags = (up ? KEYEVENTF_KEYUP : 0) |
        (vk == VK_LWIN || vk == VK_LEFT || vk == VK_RIGHT ? KEYEVENTF_EXTENDEDKEY : 0);
  };
  key(VK_LWIN, false);
  if (trigger != VK_TAB) key(VK_LCONTROL, false);
  key(trigger, false);
  key(trigger, true);
  if (trigger != VK_TAB) key(VK_LCONTROL, true);
  key(VK_LWIN, true);
  return SendInput(count, inputs, sizeof(INPUT)) == count;
}
}  // namespace launcher::shell
