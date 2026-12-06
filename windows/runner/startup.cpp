#include "startup.h"

#include <windows.h>
#include <oleauto.h>
#include <sddl.h>
#include <taskschd.h>
#include <wrl/client.h>

#include <iterator>
#include <string>
#include <vector>

namespace {
using Microsoft::WRL::ComPtr;
constexpr auto kRun = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr auto kApproval =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\StartupApproved\\Run";
constexpr auto kValue = L"OhMySystem";

struct Bstr {
  explicit Bstr(const wchar_t* value) : value(SysAllocString(value)) {}
  ~Bstr() { SysFreeString(value); }
  Bstr(const Bstr&) = delete;
  Bstr& operator=(const Bstr&) = delete;
  operator BSTR() const { return value; }
  BSTR value;
};

std::wstring UserSid() {
  HANDLE token;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return {};
  DWORD size = 0;
  GetTokenInformation(token, TokenUser, nullptr, 0, &size);
  std::vector<BYTE> data(size);
  const BOOL read = size && GetTokenInformation(token, TokenUser, data.data(), size, &size);
  CloseHandle(token);
  if (!read) return {};
  LPWSTR text = nullptr;
  if (!ConvertSidToStringSidW(reinterpret_cast<TOKEN_USER*>(data.data())->User.Sid, &text))
    return {};
  std::wstring sid(text);
  LocalFree(text);
  return sid;
}

std::wstring ModulePath() {
  wchar_t path[MAX_PATH]{};
  const DWORD length = GetModuleFileNameW(nullptr, path, static_cast<DWORD>(std::size(path)));
  return length && length < std::size(path) ? std::wstring(path, length) : std::wstring{};
}

bool LegacyEnabled(const std::wstring& path) {
  wchar_t value[MAX_PATH + 3]{};
  DWORD size = sizeof(value);
  if (RegGetValueW(HKEY_CURRENT_USER, kRun, kValue, RRF_RT_REG_SZ, nullptr, value, &size) !=
          ERROR_SUCCESS ||
      _wcsicmp(value, (L"\"" + path + L"\"").c_str()) != 0) return false;
  BYTE approval[32]{};
  size = sizeof(approval);
  // Windows Startup Apps can keep a registration present but disabled.
  return RegGetValueW(HKEY_CURRENT_USER, kApproval, kValue, RRF_RT_REG_BINARY,
                      nullptr, approval, &size) != ERROR_SUCCESS ||
         size == 0 || (approval[0] & 1) == 0;
}

struct Scheduler {
  std::wstring path = ModulePath();
  std::wstring sid = UserSid();
  Bstr name{(L"Oh My System " + sid).c_str()};
  ComPtr<ITaskService> service;
  ComPtr<ITaskFolder> root;
  bool Connect() {
    const VARIANT empty{};
    return !path.empty() && !sid.empty() &&
        SUCCEEDED(CoCreateInstance(CLSID_TaskScheduler, nullptr, CLSCTX_INPROC_SERVER,
                                   IID_PPV_ARGS(&service))) &&
        SUCCEEDED(service->Connect(empty, empty, empty, empty)) &&
        SUCCEEDED(service->GetFolder(Bstr(L"\\"), &root));
  }
  std::optional<bool> Status() {
    ComPtr<IRegisteredTask> task;
    const HRESULT found = root->GetTask(name, &task);
    if (found == HRESULT_FROM_WIN32(ERROR_FILE_NOT_FOUND)) return false;
    if (FAILED(found)) return std::nullopt;
    VARIANT_BOOL enabled = VARIANT_FALSE;
    if (FAILED(task->get_Enabled(&enabled))) return std::nullopt;
    return enabled == VARIANT_TRUE;
  }
  bool Register() {
    ComPtr<ITaskDefinition> definition;
    ComPtr<IPrincipal> principal;
    ComPtr<ITaskSettings> settings;
    ComPtr<ITriggerCollection> triggers;
    ComPtr<ITrigger> trigger;
    ComPtr<ILogonTrigger> logon;
    ComPtr<IActionCollection> actions;
    ComPtr<IAction> action;
    ComPtr<IExecAction> launch;
    const Bstr user(sid.c_str());
    const auto directory = path.substr(0, path.find_last_of(L'\\'));
    if (FAILED(service->NewTask(0, &definition)) ||
        FAILED(definition->get_Principal(&principal)) ||
        FAILED(principal->put_UserId(user)) ||
        FAILED(principal->put_LogonType(TASK_LOGON_INTERACTIVE_TOKEN)) ||
        FAILED(principal->put_RunLevel(TASK_RUNLEVEL_LUA)) ||
        FAILED(definition->get_Settings(&settings)) ||
        FAILED(settings->put_DisallowStartIfOnBatteries(VARIANT_FALSE)) ||
        FAILED(settings->put_StopIfGoingOnBatteries(VARIANT_FALSE)) ||
        FAILED(settings->put_ExecutionTimeLimit(Bstr(L"PT0S"))) ||
        FAILED(settings->put_MultipleInstances(TASK_INSTANCES_IGNORE_NEW)) ||
        FAILED(definition->get_Triggers(&triggers)) ||
        FAILED(triggers->Create(TASK_TRIGGER_LOGON, &trigger)) ||
        FAILED(trigger.As(&logon)) || FAILED(logon->put_UserId(user)) ||
        FAILED(definition->get_Actions(&actions)) ||
        FAILED(actions->Create(TASK_ACTION_EXEC, &action)) ||
        FAILED(action.As(&launch)) ||
        FAILED(launch->put_Path(Bstr(path.c_str()))) ||
        FAILED(launch->put_WorkingDirectory(Bstr(directory.c_str())))) return false;

    VARIANT identity{};
    identity.vt = VT_BSTR;
    identity.bstrVal = user;
    const VARIANT empty{};
    ComPtr<IRegisteredTask> task;
    return SUCCEEDED(root->RegisterTaskDefinition(
        name, definition.Get(), TASK_CREATE_OR_UPDATE, identity, empty,
        TASK_LOGON_INTERACTIVE_TOKEN, empty, &task));
  }
};
}  // namespace

std::optional<bool> StartupAtLogin(std::optional<bool> enable) {
  Scheduler scheduler;
  if (scheduler.path.empty()) return std::nullopt;
  const bool connected = scheduler.Connect();
  if (enable == true) {
    if (!connected || !scheduler.Register()) {
      const auto command = L"\"" + scheduler.path + L"\"";
      if (RegSetKeyValueW(HKEY_CURRENT_USER, kRun, kValue, REG_SZ, command.c_str(),
                          static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t))) != ERROR_SUCCESS)
        return std::nullopt;
      // An explicit enable in OMS also clears an earlier Windows disable.
      RegDeleteKeyValueW(HKEY_CURRENT_USER, kApproval, kValue);
      return LegacyEnabled(scheduler.path);
    }
    RegDeleteKeyValueW(HKEY_CURRENT_USER, kRun, kValue);
    return true;
  }
  if (enable == false) {
    if (!connected) return std::nullopt;
    const auto task = scheduler.root->DeleteTask(scheduler.name, 0);
    const auto legacy = RegDeleteKeyValueW(HKEY_CURRENT_USER, kRun, kValue);
    if ((FAILED(task) && task != HRESULT_FROM_WIN32(ERROR_FILE_NOT_FOUND)) ||
        (legacy != ERROR_SUCCESS && legacy != ERROR_FILE_NOT_FOUND))
      return std::nullopt;
    return false;
  }
  return (connected && scheduler.Status() == true) || LegacyEnabled(scheduler.path);
}

void MigrateStartupAtLogin() {
  const auto path = ModulePath();
  if (!path.empty() && LegacyEnabled(path)) StartupAtLogin(true);
}
