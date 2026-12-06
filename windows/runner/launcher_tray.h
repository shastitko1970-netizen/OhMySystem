#pragma once

#include <windows.h>
#include <shlobj.h>
#include <tlhelp32.h>

#include <array>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <vector>

// Match Explorer's notification-area registry to live processes. Registry
// values are used only for matching. The live process supplies each path.
namespace launcher::tray {

struct App {
  DWORD pid;
  ULONGLONG created;
  std::wstring path;

  std::string Key() const {
    return std::to_string(pid) + "/" + std::to_string(created);
  }
};

inline std::optional<App> Process(DWORD pid) {
  if (!pid || pid == GetCurrentProcessId()) return {};
  HANDLE handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!handle) return {};
  wchar_t file[1024]{};
  DWORD length = static_cast<DWORD>(std::size(file));
  FILETIME created{}, exit{}, kernel{}, user{};
  const bool read = QueryFullProcessImageNameW(handle, 0, file, &length) &&
      GetProcessTimes(handle, &created, &exit, &kernel, &user) && !exit.dwLowDateTime &&
      !exit.dwHighDateTime;
  CloseHandle(handle);
  if (!read) return {};
  return App{pid, (static_cast<ULONGLONG>(created.dwHighDateTime) << 32) |
                         created.dwLowDateTime, std::wstring(file, length)};
}

inline std::wstring Lower(std::wstring value) {
  CharLowerBuffW(value.data(), static_cast<DWORD>(value.size()));
  return value;
}

inline std::wstring LocalExe(std::wstring path) {
  if (path.size() > 2 && path.front() == L'"' && path.back() == L'"')
    path = path.substr(1, path.size() - 2);
  if (path.size() > 39 && path[0] == L'{' && path[37] == L'}' && path[38] == L'\\') {
    GUID folder{};
    PWSTR prefix = nullptr;
    if (FAILED(CLSIDFromString(path.substr(0, 38).c_str(), &folder)) ||
        FAILED(SHGetKnownFolderPath(folder, KF_FLAG_DONT_VERIFY, nullptr, &prefix))) return {};
    const std::wstring resolved = std::wstring(prefix) + path.substr(38);
    CoTaskMemFree(prefix);
    path = resolved;
  }
  if (path.size() < 8 || path.size() >= 1024 || path[1] != L':' || path[2] != L'\\' ||
      path.find_first_of(L"\":/", 2) != std::wstring::npos ||
      _wcsicmp(path.c_str() + path.size() - 4, L".exe")) return {};
  if (GetDriveTypeW(path.substr(0, 3).c_str()) != DRIVE_FIXED) return {};
  return Lower(std::move(path));
}

inline std::vector<App> Snapshot() {
  std::set<std::wstring> paths;
  HKEY cache = nullptr;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, L"Control Panel\\NotifyIconSettings", 0,
                    KEY_READ, &cache) != ERROR_SUCCESS) return {};
  for (DWORD index = 0; index < 1024; ++index) {
    wchar_t name[256]{};
    DWORD count = static_cast<DWORD>(std::size(name));
    const auto status = RegEnumKeyExW(cache, index, name, &count, nullptr, nullptr, nullptr, nullptr);
    if (status == ERROR_NO_MORE_ITEMS) break;
    if (status != ERROR_SUCCESS) continue;
    wchar_t value[1024]{};
    DWORD bytes = sizeof(value);
    if (RegGetValueW(cache, name, L"ExecutablePath", RRF_RT_REG_SZ | RRF_RT_REG_EXPAND_SZ,
                     nullptr, value, &bytes) != ERROR_SUCCESS) continue;
    auto path = LocalExe(value);
    if (!path.empty()) paths.insert(std::move(path));
  }
  RegCloseKey(cache);

  std::vector<App> result;
  if (paths.empty()) return result;
  const HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snapshot == INVALID_HANDLE_VALUE) return result;
  DWORD session = 0;
  ProcessIdToSessionId(GetCurrentProcessId(), &session);
  PROCESSENTRY32W proc{sizeof(PROCESSENTRY32W)};
  std::set<std::wstring> filenames;
  for (const auto& path : paths) filenames.insert(path.substr(path.find_last_of(L'\\') + 1));
  if (Process32FirstW(snapshot, &proc)) {
    do {
      if (!filenames.contains(Lower(proc.szExeFile))) continue;
      DWORD owner_session = 0;
      if (!ProcessIdToSessionId(proc.th32ProcessID, &owner_session) || owner_session != session)
        continue;
      auto app = Process(proc.th32ProcessID);
      if (app && paths.erase(Lower(app->path))) result.push_back(std::move(*app));
    } while (result.size() < 32 && Process32NextW(snapshot, &proc));
  }
  CloseHandle(snapshot);
  return result;
}
}  // namespace launcher::tray
