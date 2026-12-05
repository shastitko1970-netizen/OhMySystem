#include "system_bridge.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <dbt.h>
#include <endpointvolume.h>
#include <mmdeviceapi.h>
#include <propkeydef.h>
#include <setupapi.h>
#include <shellapi.h>
#include <wbemidl.h>
#include <winrt/Windows.Devices.Bluetooth.h>
#include <winrt/Windows.Devices.Enumeration.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <wrl/client.h>
#include <wrl/implements.h>
#include <initguid.h>
#include <functiondiscoverykeys_devpkey.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstring>
#include <deque>
#include <map>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <vector>

namespace {
using Microsoft::WRL::ComPtr;
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
using Devices = std::map<std::wstring, std::wstring>;
constexpr UINT kReady = WM_APP + 80;
constexpr UINT kVolumeChanged = WM_APP + 82;
constexpr UINT_PTR kTick = WM_APP + 81;
constexpr int kBrightnessKey = 0x4b0;
constexpr int kVolumeKey = 0x4a0;
constexpr std::array<UINT, 3> kKeys{VK_VOLUME_MUTE, VK_VOLUME_DOWN, VK_VOLUME_UP};
enum Kind { Volume, Brightness, Battery, Audio, Usb, Bluetooth, Touchpad, Count };
constexpr const char* kNames[] = {"volume", "brightness", "battery", "audio", "usb", "bluetooth", "touchpad"};
constexpr ULONGLONG kPeriod[] = {180, 4000, 15000, 3000, 15000, 4000, 350};

struct Reading {
  int value = -1;
  bool muted = false;
  bool ac = false;
  bool charging = false;
  Devices devices;
};
using Sample = std::optional<Reading>;

Sample Power() {
  SYSTEM_POWER_STATUS status{};
  if (!GetSystemPowerStatus(&status) || status.BatteryLifePercent > 100 ||
      status.ACLineStatus > 1 || (status.BatteryFlag & 128)) return {};
  Reading result;
  result.value = status.BatteryLifePercent;
  result.ac = status.ACLineStatus == 1;
  result.charging = (status.BatteryFlag & 8) != 0;
  return result;
}

enum class Action { Read, Level, Mute, Step, Toggle };
struct Command {
  Action action = Action::Read;
  int target = 0;
};

Sample Sound(bool volume, Command command = {}) {
  ComPtr<IMMDeviceEnumerator> enumerator;
  if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&enumerator)))) return {};
  Reading result;
  if (volume) {
    ComPtr<IMMDevice> device;
    ComPtr<IAudioEndpointVolume> endpoint;
    float level = 0;
    BOOL mute = FALSE;
    if (FAILED(enumerator->GetDefaultAudioEndpoint(eRender, eMultimedia, &device)) ||
        FAILED(device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr,
                                reinterpret_cast<void**>(endpoint.GetAddressOf()))) ||
        (command.action == Action::Level &&
         FAILED(endpoint->SetMasterVolumeLevelScalar(command.target / 100.0f, nullptr))) ||
        (command.action == Action::Mute &&
         FAILED(endpoint->SetMute(command.target != 0, nullptr))) ||
        (command.action == Action::Toggle &&
         (FAILED(endpoint->GetMute(&mute)) || FAILED(endpoint->SetMute(!mute, nullptr)))) ||
        (command.action == Action::Step &&
         (FAILED(command.target > 0 ? endpoint->VolumeStepUp(nullptr)
                                    : endpoint->VolumeStepDown(nullptr)) ||
          FAILED(endpoint->SetMute(FALSE, nullptr)))) ||
        FAILED(endpoint->GetMasterVolumeLevelScalar(&level)) ||
        FAILED(endpoint->GetMute(&mute)) || !std::isfinite(level)) return {};
    result.value = std::clamp<int>(std::lround(level * 100), 0, 100);
    result.muted = mute != FALSE;
    return result;
  }
  ComPtr<IMMDeviceCollection> endpoints;
  UINT count = 0;
  if (FAILED(enumerator->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE, &endpoints)) ||
      FAILED(endpoints->GetCount(&count)) || count > 256) return {};
  for (UINT i = 0; i < count; ++i) {
    ComPtr<IMMDevice> device;
    ComPtr<IPropertyStore> properties;
    LPWSTR id = nullptr;
    if (FAILED(endpoints->Item(i, &device)) || FAILED(device->GetId(&id))) return {};
    std::wstring key(id);
    CoTaskMemFree(id);
    PROPVARIANT name{};
    if (SUCCEEDED(device->OpenPropertyStore(STGM_READ, &properties)) &&
        SUCCEEDED(properties->GetValue(PKEY_Device_FriendlyName, &name)) &&
        name.vt == VT_LPWSTR && name.pwszVal) result.devices[key] = name.pwszVal;
    else result.devices[key] = L"";
    PropVariantClear(&name);
  }
  return result;
}

// Probe WMI only for an active internal display. Desktop displays without
// this provider do not expose a reliable current brightness through Windows.
bool SetBacklight(IWbemServices* service, int target) {
  // Target the active WMI display only, never adjust system power plans.
  ComPtr<IEnumWbemClassObject> rows;
  ComPtr<IWbemClassObject> row, provider, schema, args, output;
  BSTR language = SysAllocString(L"WQL");
  BSTR query = SysAllocString(L"SELECT * FROM WmiMonitorBrightnessMethods WHERE Active=TRUE");
  HRESULT hr = service->ExecQuery(language, query,
      WBEM_FLAG_RETURN_IMMEDIATELY | WBEM_FLAG_FORWARD_ONLY, nullptr, &rows);
  SysFreeString(query);
  SysFreeString(language);
  ULONG count = 0;
  if (FAILED(hr) || FAILED(rows->Next(450, 1, &row, &count)) || !count) return false;
  BSTR name = SysAllocString(L"WmiMonitorBrightnessMethods");
  hr = service->GetObject(name, 0, nullptr, &provider, nullptr);
  SysFreeString(name);
  if (FAILED(hr) || FAILED(provider->GetMethod(L"WmiSetBrightness", 0, &schema, nullptr)) ||
      FAILED(schema->SpawnInstance(0, &args))) return false;
  VARIANT timeout{}, level{}, path{}, result{};
  timeout.vt = VT_I4;
  timeout.lVal = 0;
  level.vt = VT_UI1;
  level.bVal = static_cast<BYTE>(target);
  if (FAILED(args->Put(L"Timeout", 0, &timeout, 0)) ||
      FAILED(args->Put(L"Brightness", 0, &level, 0)) ||
      FAILED(row->Get(L"__PATH", 0, &path, nullptr, nullptr))) return false;
  BSTR method = SysAllocString(L"WmiSetBrightness");
  hr = path.vt == VT_BSTR
       ? service->ExecMethod(path.bstrVal, method, 0, nullptr, args.Get(), &output, nullptr)
       : E_FAIL;
  VariantClear(&path);
  SysFreeString(method);
  if (FAILED(hr) || !output || FAILED(output->Get(L"ReturnValue", 0, &result, nullptr, nullptr)))
    return false;
  const bool ok = (result.vt == VT_I4 && result.lVal == 0) ||
                  (result.vt == VT_UI4 && result.ulVal == 0);
  VariantClear(&result);
  return ok;
}

Sample Backlight(Command command, bool& accepted) {
  ComPtr<IWbemLocator> locator;
  ComPtr<IWbemServices> service;
  ComPtr<IEnumWbemClassObject> rows;
  ComPtr<IWbemClassObject> row;
  if (FAILED(CoCreateInstance(CLSID_WbemLocator, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&locator)))) return {};
  BSTR space = SysAllocString(L"ROOT\\WMI");
  HRESULT hr = locator->ConnectServer(space, nullptr, nullptr, nullptr,
      WBEM_FLAG_CONNECT_USE_MAX_WAIT, nullptr, nullptr, &service);
  SysFreeString(space);
  if (FAILED(hr) || FAILED(CoSetProxyBlanket(service.Get(), RPC_C_AUTHN_WINNT,
      RPC_C_AUTHZ_NONE, nullptr, RPC_C_AUTHN_LEVEL_CALL,
      RPC_C_IMP_LEVEL_IMPERSONATE, nullptr, EOAC_NONE))) return {};
  // Some providers apply the change without returning a usable ReturnValue.
  // Always read back the display, even when the acknowledgement was missing.
  if (command.action == Action::Level) accepted = SetBacklight(service.Get(), command.target);
  BSTR language = SysAllocString(L"WQL");
  BSTR query = SysAllocString(L"SELECT CurrentBrightness FROM WmiMonitorBrightness WHERE Active=TRUE");
  hr = service->ExecQuery(language, query,
      WBEM_FLAG_RETURN_IMMEDIATELY | WBEM_FLAG_FORWARD_ONLY, nullptr, &rows);
  SysFreeString(query);
  SysFreeString(language);
  ULONG count = 0;
  if (FAILED(hr) || FAILED(rows->Next(450, 1, &row, &count)) || !count) return {};
  VARIANT value{};
  if (FAILED(row->Get(L"CurrentBrightness", 0, &value, nullptr, nullptr))) return {};
  Reading result;
  if (value.vt == VT_UI1) result.value = value.bVal;
  if (value.vt == VT_I4) result.value = value.lVal;
  VariantClear(&value);
  if (result.value < 0 || result.value > 100) return {};
  if (command.action == Action::Level && result.value == command.target) accepted = true;
  return result;
}

Sample UsbDevices() {
  struct DevicesHandle {
    HDEVINFO value = SetupDiGetClassDevsW(nullptr, L"USB", nullptr,
                                          DIGCF_PRESENT | DIGCF_ALLCLASSES);
    ~DevicesHandle() {
      if (value != INVALID_HANDLE_VALUE) SetupDiDestroyDeviceInfoList(value);
    }
  } list;
  if (list.value == INVALID_HANDLE_VALUE) return {};
  Reading result;
  for (DWORD i = 0; i < 1024; ++i) {
    SP_DEVINFO_DATA info{sizeof(SP_DEVINFO_DATA)};
    if (!SetupDiEnumDeviceInfo(list.value, i, &info)) {
      if (GetLastError() == ERROR_NO_MORE_ITEMS) return result;
      return {};
    }
    wchar_t id[1024]{};
    if (!SetupDiGetDeviceInstanceIdW(list.value, &info, id, ARRAYSIZE(id), nullptr))
      return {};
    // Keep physical USB devices, skipping root hubs and composite interfaces.
    if (_wcsnicmp(id, L"USB\\VID_", 8) != 0 || wcsstr(id, L"&MI_")) continue;
    wchar_t name[512]{};
    DWORD type = 0;
    for (const DWORD key : {SPDRP_FRIENDLYNAME, SPDRP_DEVICEDESC}) {
      if (SetupDiGetDeviceRegistryPropertyW(list.value, &info, key, &type,
          reinterpret_cast<BYTE*>(name), sizeof(name) - sizeof(wchar_t), nullptr) &&
          type == REG_SZ && *name) break;
      name[0] = 0;
    }
    result.devices[id] = *name ? name : L"USB";
  }
  return {};
}

Sample RadioDevices() {
  using namespace winrt::Windows::Devices::Bluetooth;
  using winrt::Windows::Devices::Enumeration::DeviceInformation;
  using winrt::Windows::Foundation::AsyncStatus;
  Reading result;
  constexpr auto connected = BluetoothConnectionStatus::Connected;
  // Connected selectors only: no discovery scan, pairing or radio state changes.
  for (const auto& selector : {BluetoothDevice::GetDeviceSelectorFromConnectionStatus(connected),
                               BluetoothLEDevice::GetDeviceSelectorFromConnectionStatus(connected)}) {
    auto request = DeviceInformation::FindAllAsync(selector);
    if (request.wait_for(std::chrono::milliseconds(1200)) != AsyncStatus::Completed) {
      request.Cancel();
      return {};
    }
    const auto devices = request.GetResults();
    if (devices.Size() > 256) return {};
    for (const auto& device : devices) {
      const auto name = device.Name();
      result.devices[device.Id().c_str()] = name.empty() ? L"Bluetooth" : name.c_str();
    }
  }
  return result;
}

Sample Inspect(Kind kind, Command command, bool& accepted) {
  switch (kind) {
    case Volume: return Sound(true, command);
    case Brightness: return Backlight(command, accepted);
    case Battery: return Power();
    case Audio: return Sound(false);
    case Usb: return UsbDevices();
    case Bluetooth: return RadioDevices();
    default: return {};
  }
}

bool BatteryChanged(const Reading& before, const Reading& now, int threshold) {
  const auto crosses = [&](int level) { return before.value > level && now.value <= level; };
  return before.ac != now.ac || before.charging != now.charging ||
         (now.value == 100 && before.value < 100) ||
         (!now.ac && !now.charging && (crosses(threshold) || crosses(5)));
}

// Never expose device instance IDs, serials or Bluetooth addresses to Dart.
std::vector<Map> Changes(Kind kind, const Reading& before, const Reading& now, int threshold) {
  std::vector<Map> events;
  Map event{{Value("kind"), Value(kNames[kind])}};
  if (kind < Audio) {
    if (kind == Battery ? !BatteryChanged(before, now, threshold)
                        : before.value == now.value && before.muted == now.muted) return {};
    event[Value("value")] = Value(now.value);
    if (kind == Volume) event[Value("muted")] = Value(now.muted);
    if (kind == Battery) {
      event[Value("ac")] = Value(now.ac);
      event[Value("charging")] = Value(now.charging);
    }
    events.push_back(std::move(event));
    return events;
  }
  // A composite device may add several identical endpoints at once.
  for (const bool connected : {false, true}) {
    const auto& a = connected ? now.devices : before.devices;
    const auto& b = connected ? before.devices : now.devices;
    for (const auto& [id, name] : a) {
      if (b.contains(id)) continue;
      event[Value("connected")] = Value(connected);
      event[Value("name")] = Value(winrt::to_string(name.substr(0, 128)));
      events.push_back(event);
      break;
    }
  }
  return events;
}

// Restrict externally launched tools to fixed Windows destinations.
bool OpenTool(const std::string& name) {
  std::wstring target;
  if (name == "volume") target = L"ms-settings:sound";
  else if (name == "brightness") target = L"ms-settings:display";
  else if (name == "battery") target = L"ms-settings:powersleep";
  else if (name == "system" || name == "calculator") {
    wchar_t folder[MAX_PATH]{};
    const auto length = GetSystemDirectoryW(folder, ARRAYSIZE(folder));
    if (length == 0 || length >= ARRAYSIZE(folder)) return false;
    target = std::wstring(folder) + (name == "system" ? L"\\Taskmgr.exe" : L"\\calc.exe");
  } else return false;
  return reinterpret_cast<INT_PTR>(ShellExecuteW(nullptr, L"open", target.c_str(), nullptr,
                                                 nullptr, SW_SHOWNORMAL)) > 32;
}

ULONGLONG Ticks(FILETIME time) {
  return (static_cast<ULONGLONG>(time.dwHighDateTime) << 32) | time.dwLowDateTime;
}

struct Result {
  Kind kind;
  unsigned revision;
  Sample sample;
  Action action;
  bool accepted = false;
};

struct Mailbox {
  HWND owner = nullptr;
  std::mutex mutex;
  std::vector<Result> ready;
};

// Core Audio callbacks must not block, unregister or call into Flutter.
// This worker owns both registrations in one MTA for their entire lifetime.
// A notification requests a fresh reading through the normal revision queue,
// keeping writes, media keys and default-device changes in the same order.
struct VolumeWatch final : Microsoft::WRL::RuntimeClass<
    Microsoft::WRL::RuntimeClassFlags<Microsoft::WRL::ClassicCom>,
    IAudioEndpointVolumeCallback, IMMNotificationClient> {
  winrt::handle stop{CreateEventW(nullptr, TRUE, FALSE, nullptr)};
  winrt::handle rebind{CreateEventW(nullptr, FALSE, FALSE, nullptr)};
  winrt::handle changed{CreateEventW(nullptr, FALSE, FALSE, nullptr)};
  std::atomic<bool> subscribed{false};

  HRESULT STDMETHODCALLTYPE OnNotify(PAUDIO_VOLUME_NOTIFICATION_DATA) override {
    SetEvent(changed.get());
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE OnDefaultDeviceChanged(EDataFlow flow, ERole role,
                                                    LPCWSTR) override {
    if (flow == eRender && role == eMultimedia) SetEvent(rebind.get());
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE OnDeviceAdded(LPCWSTR) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE OnDeviceRemoved(LPCWSTR) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE OnDeviceStateChanged(LPCWSTR, DWORD) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE OnPropertyValueChanged(LPCWSTR, const PROPERTYKEY) override {
    return S_OK;
  }

  void Run(const std::shared_ptr<Mailbox>& box) {
    ComPtr<IMMDeviceEnumerator> enumerator;
    if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&enumerator))) ||
        FAILED(enumerator->RegisterEndpointNotificationCallback(this))) return;
    const HANDLE events[] = {stop.get(), rebind.get(), changed.get()};
    DWORD reason = WAIT_OBJECT_0 + 1;
    while (reason == WAIT_OBJECT_0 + 1 || reason == WAIT_TIMEOUT) {
      ComPtr<IMMDevice> device;
      ComPtr<IAudioEndpointVolume> endpoint;
      const bool listening =
          SUCCEEDED(enumerator->GetDefaultAudioEndpoint(eRender, eMultimedia, &device)) &&
          SUCCEEDED(device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr,
                                     reinterpret_cast<void**>(endpoint.GetAddressOf()))) &&
          SUCCEEDED(endpoint->RegisterControlChangeNotify(this));
      subscribed = listening;
      do {
        {
          std::lock_guard lock(box->mutex);
          if (box->owner) PostMessageW(box->owner, kVolumeChanged, 0, 0);
        }
        reason = WaitForMultipleObjects(ARRAYSIZE(events), events, FALSE, listening ? INFINITE : 5000);
      } while (reason == WAIT_OBJECT_0 + 2);
      subscribed = false;
      if (listening) endpoint->UnregisterControlChangeNotify(this);
    }
    enumerator->UnregisterEndpointNotificationCallback(this);
  }
};

// Only one outstanding operation per category. Slow WMI or Bluetooth calls
// cannot accumulate, block the window, or hold back Core Audio changes.
winrt::fire_and_forget Fetch(std::shared_ptr<Mailbox> box, Kind kind, unsigned revision,
                             Command command = {}) {
  Result result{kind, revision, {}, command.action};
  try {
    co_await winrt::resume_background();
    struct Apartment {
      HRESULT hr = RoInitialize(RO_INIT_MULTITHREADED);
      ~Apartment() { if (SUCCEEDED(hr)) RoUninitialize(); }
    } apartment;
    if (SUCCEEDED(apartment.hr)) result.sample = Inspect(kind, command, result.accepted);
  } catch (...) {
    // Unsupported hardware and temporary provider failures are normal.
  }
  std::lock_guard lock(box->mutex);
  if (box->owner) {
    box->ready.push_back(std::move(result));
    PostMessageW(box->owner, kReady, 0, 0);
  }
}

struct Slot {
  bool enabled = false;
  bool alerts = false;
  std::unique_ptr<flutter::MethodResult<Value>> write;
  bool pending = false;
  unsigned revision = 0;
  ULONGLONG next = 0;
  std::optional<bool> supported;
  Sample previous;
};
}  // namespace

struct SystemBridge::State {
  HWND owner;
  flutter::MethodChannel<Value> channel;
  std::shared_ptr<Mailbox> box = std::make_shared<Mailbox>();
  ComPtr<VolumeWatch> volume_watch;
  std::array<Slot, Count> slots;
  int threshold = 20;
  UINT tick_ms = 0;
  bool observing = false;
  bool brightness_keys = false, brightness_pending = false;
  int brightness_delta = 0;
  bool volume_keys = false, key_pending = false;
  std::deque<Command> key_queue;
  std::optional<Command> deferred_slider;
  ULONGLONG previous_idle = 0, previous_total = 0;
  std::optional<int> cpu;
  HPOWERNOTIFY brightness = nullptr;

  State(flutter::BinaryMessenger* messenger, HWND hwnd)
      : owner(hwnd), channel(messenger, "island/system",
                             &flutter::StandardMethodCodec::GetInstance()) {
    box->owner = owner;
    channel.SetMethodCallHandler([this](const auto& call, auto reply) {
      const auto& method = call.method_name();
      if (method == "observe") {
        if (const auto* enabled = std::get_if<bool>(call.arguments())) {
          observing = *enabled;
          if (!observing) {
            previous_idle = previous_total = 0;
            cpu.reset();
          }
          Apply();
        }
        reply->Success();
      } else if (method == "stats") {
        reply->Success(Value(Stats()));
      } else if (method == "openTool") {
        const auto* name = std::get_if<std::string>(call.arguments());
        reply->Success(Value(name && OpenTool(*name)));
      } else if (method == "setVolume" || method == "setMuted" || method == "setBrightness") {
        const auto kind = method == "setBrightness" ? Brightness : Volume;
        auto& slot = slots[kind];
        const auto* level = std::get_if<int>(call.arguments());
        const auto* mute = std::get_if<bool>(call.arguments());
        if ((kind == Brightness && brightness_pending) || slot.write || (method == "setMuted" ? !mute : !level || *level < 0 || *level > 100)) {
          reply->Success(Value(false));
          return;
        }
        slot.write = std::move(reply);
        Command command = mute ? Command{Action::Mute, *mute ? 1 : 0}
                               : Command{Action::Level, *level};
        if (kind == Volume && key_pending) deferred_slider = command;
        else Fetch(box, kind, ++slot.revision, command);
      } else if (method == "available") {
        reply->Success(Value(Status()));
      } else if (call.method_name() == "configure") {
        const auto* options = std::get_if<Map>(call.arguments());
        if (options) Configure(*options);
        reply->Success(Value(options != nullptr));
      } else {
        reply->NotImplemented();
      }
    });
  }

  ~State() {
    BindBrightness(false);
    WatchVolume(false);
    BindKeys(false);
    channel.SetMethodCallHandler(nullptr);
    KillTimer(owner, kTick);
    if (brightness) UnregisterPowerSettingNotification(brightness);
    std::lock_guard lock(box->mutex);
    box->owner = nullptr;
    box->ready.clear();
  }

  Map Stats() {
    Map map;
    // Kernel time includes idle time. The first interval is intentionally blank.
    FILETIME idle{}, kernel{}, user{};
    if (GetSystemTimes(&idle, &kernel, &user)) {
      const auto total = Ticks(kernel) + Ticks(user);
      const auto inactive = Ticks(idle);
      if (previous_total && total > previous_total && inactive >= previous_idle) {
        const auto delta = total - previous_total;
        const auto busy = delta - std::min(delta, inactive - previous_idle);
        cpu = static_cast<int>(std::lround(100.0 * busy / delta));
      }
      previous_total = total;
      previous_idle = inactive;
      if (cpu) map[Value("cpu")] = Value(*cpu);
    }
    MEMORYSTATUSEX memory{};
    memory.dwLength = sizeof(memory);
    if (GlobalMemoryStatusEx(&memory)) map[Value("ram")] = Value(static_cast<int>(memory.dwMemoryLoad));
    for (const auto kind : {Volume, Brightness, Battery}) {
      const auto& slot = slots[kind];
      if (slot.supported) map[Value(std::string(kNames[kind]) + "Available")] = Value(*slot.supported);
      if (!slot.previous) continue;
      const auto& data = *slot.previous;
      map[Value(kNames[kind])] = Value(data.value);
      if (kind == Volume) map[Value("muted")] = Value(data.muted);
      if (kind == Battery) {
        map[Value("ac")] = Value(data.ac);
        map[Value("charging")] = Value(data.charging);
      }
    }
    return map;
  }

  Map Status() const {
    Map map;
    map.emplace(Value("brightnessKeys"), Value(brightness_keys));
    map.emplace(Value("volumeKeys"), Value(volume_keys));
    for (size_t i = 0; i < slots.size(); ++i) {
      if (slots[i].enabled && slots[i].supported)
        map.emplace(Value(kNames[i]), Value(*slots[i].supported));
    }
    return map;
  }

  // Register only the three media keys. A partial registration would produce
  // inconsistent controls, so release all of them on any conflict.
  void BindKeys(bool enabled) {
    if (enabled == volume_keys) return;
    if (enabled) {
      for (int i = 0; i < static_cast<int>(kKeys.size()); ++i) {
        if (!RegisterHotKey(owner, kVolumeKey + i, i == 0 ? MOD_NOREPEAT : 0, kKeys[i])) {
          while (i > 0) UnregisterHotKey(owner, kVolumeKey + --i);
          return;
        }
      }
    } else {
      for (int i = 0; i < static_cast<int>(kKeys.size()); ++i)
        UnregisterHotKey(owner, kVolumeKey + i);
      key_queue.clear();
    }
    volume_keys = enabled;
  }

  void BindBrightness(bool enabled) {
    if (enabled == brightness_keys) return;
    if (enabled) {
      if (!RegisterHotKey(owner, kBrightnessKey, MOD_CONTROL | MOD_ALT, VK_PRIOR)) return;
      if (!RegisterHotKey(owner, kBrightnessKey + 1, MOD_CONTROL | MOD_ALT, VK_NEXT)) {
        UnregisterHotKey(owner, kBrightnessKey);
        return;
      }
    } else {
      UnregisterHotKey(owner, kBrightnessKey);
      UnregisterHotKey(owner, kBrightnessKey + 1);
      brightness_delta = 0;
    }
    brightness_keys = enabled;
  }

  void PumpBrightness() {
    auto& slot = slots[Brightness];
    if (!brightness_keys || brightness_pending || slot.write || !slot.previous ||
        !brightness_delta) return;
    const int target = std::clamp(slot.previous->value + brightness_delta, 0, 100);
    brightness_delta = 0;
    if (target == slot.previous->value) return;
    brightness_pending = true;
    Fetch(box, Brightness, ++slot.revision, Command{Action::Level, target});
  }

  void PumpKeys() {
    auto& slot = slots[Volume];
    if (key_pending) return;
    if (deferred_slider) {
      Fetch(box, Volume, ++slot.revision, *deferred_slider);
      deferred_slider.reset();
    } else if (!slot.write && !key_queue.empty()) {
      key_pending = true;
      Fetch(box, Volume, ++slot.revision, key_queue.front());
      key_queue.pop_front();
    }
  }

  void Configure(const Map& options) {
    if (const auto it = options.find(Value("threshold")); it != options.end()) {
      if (auto* level = std::get_if<int>(&it->second); level && *level >= 5 && *level <= 100)
        threshold = *level;
    }
    for (size_t i = 0; i < slots.size(); ++i) {
      const auto it = options.find(Value(kNames[i]));
      slots[i].alerts = it != options.end() && it->second == Value(true);
    }
    const auto light = options.find(Value("brightnessKeys"));
    BindBrightness(slots[Brightness].alerts && light != options.end() && light->second == Value(true));
    const auto keys = options.find(Value("volumeKeys"));
    BindKeys(slots[Volume].alerts && keys != options.end() && keys->second == Value(true));
    Apply();
  }

  void WatchVolume(bool enabled) {
    if (!enabled) {
      if (volume_watch) SetEvent(volume_watch->stop.get());
      volume_watch.Reset();
      return;
    }
    if (volume_watch) return;
    auto watch = Microsoft::WRL::Make<VolumeWatch>();
    if (!watch || !watch->stop || !watch->changed || !watch->rebind) return;
    try {
      std::thread([watch, mailbox = box] {
        if (FAILED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) return;
        watch->Run(mailbox);
        CoUninitialize();
      }).detach();
      volume_watch = std::move(watch);
    } catch (...) {
      // Resource limits or driver errors leave the fast polling path intact.
    }
  }

  void Apply() {
    bool any = false;
    for (size_t i = 0; i < slots.size(); ++i) {
      const bool on = slots[i].alerts || (observing && i < Audio);
      any |= on;
      auto& slot = slots[i];
      if (slot.enabled == on) continue;
      slot.enabled = on;
      ++slot.revision;
      slot.supported.reset();
      slot.previous.reset();
      slot.next = 0;
    }
    WatchVolume(slots[Volume].enabled);
    if (slots[Brightness].enabled && !brightness) {
      brightness = RegisterPowerSettingNotification(owner,
          &GUID_VIDEO_CURRENT_MONITOR_BRIGHTNESS, DEVICE_NOTIFY_WINDOW_HANDLE);
    } else if (!slots[Brightness].enabled && brightness) {
      UnregisterPowerSettingNotification(brightness);
      brightness = nullptr;
    }
    if (!any) {
      KillTimer(owner, kTick);
      tick_ms = 0;
    }
    Tick();
  }

  void Tick() {
    // Core Audio normally delivers changes immediately. Poll fast only while
    // its subscription is unavailable, including endpoint changes.
    const bool poll = slots[Volume].enabled && !(volume_watch && volume_watch->subscribed);
    const UINT period = poll ? 180 : slots[Touchpad].enabled ? 350 : 850;
    if (period != tick_ms && std::any_of(slots.begin(), slots.end(),
        [](const Slot& slot) { return slot.enabled; })) {
      if (SetTimer(owner, kTick, period, nullptr)) tick_ms = period;
    }
    const auto now = GetTickCount64();
    for (size_t i = 0; i < slots.size(); ++i) {
      auto& slot = slots[i];
      if (!slot.enabled || slot.pending || slot.write || (i == Brightness && brightness_pending) || (i == Volume && key_pending) ||
          now < slot.next) continue;
      if (i == Touchpad) {
        DWORD enabled = 0, size = sizeof(enabled);
        // Read the Precision Touchpad toggle only. No pointer data or input hooks.
        if (RegGetValueW(HKEY_CURRENT_USER,
              L"Software\\Microsoft\\Windows\\CurrentVersion\\PrecisionTouchPad\\Status",
              L"Enabled", RRF_RT_REG_DWORD, nullptr, &enabled, &size) == ERROR_SUCCESS &&
            enabled <= 1) {
          Reading state;
          if (enabled) state.devices[L"precision"] = L"";
          Receive(Touchpad, std::move(state));
          slot.next = now + kPeriod[i];
        } else {
          Receive(Touchpad, {});
        }
        continue;
      }
      slot.pending = true;
      // Keep a watchdog for missed notifications. Fall back to 180 ms on
      // systems without a working Core Audio subscription.
      slot.next = now + (i == Volume && volume_watch && volume_watch->subscribed
                             ? 2500 : kPeriod[i]);
      Fetch(box, static_cast<Kind>(i), slot.revision);
    }
  }

  void Receive(Kind kind, Sample sample) {
    auto& slot = slots[kind];
    if (!slot.enabled) return;
    if (sample.has_value() != slot.supported) {
      slot.supported = sample.has_value();
      channel.InvokeMethod("status", std::make_unique<Value>(Status()));
    }
    if (!sample) {
      slot.previous.reset();
      slot.next = GetTickCount64() + (kind == Brightness ? 60000 : 5000);
      return;
    }
    if (slot.alerts && slot.previous) {
      for (auto& event : Changes(kind, *slot.previous, *sample, threshold))
        channel.InvokeMethod("event", std::make_unique<Value>(std::move(event)));
    }
    slot.previous = std::move(sample);
  }

  void Complete() {
    std::vector<Result> batch;
    {
      std::lock_guard lock(box->mutex);
      batch.swap(box->ready);
    }
    for (auto& result : batch) {
      auto& slot = slots[result.kind];
      if (result.action != Action::Read) {
        if (result.action == Action::Step || result.action == Action::Toggle) {
          key_pending = false;
          if (!result.sample) {
            BindKeys(false);
            channel.InvokeMethod("status", std::make_unique<Value>(Status()));
          }
        } else {
          auto reply = std::move(slot.write);
          if (reply) reply->Success(Value(result.kind == Brightness ? result.accepted
                                                                    : result.sample.has_value()));
        }
        slot.next = 0;
        if (result.sample && result.revision == slot.revision)
          Receive(result.kind, std::move(result.sample));
        if (result.kind == Brightness) {
          brightness_pending = false;
          PumpBrightness();
        }
        if (result.kind == Volume) PumpKeys();
        continue;
      } else {
        slot.pending = false;
      }
      if (result.revision == slot.revision) Receive(result.kind, std::move(result.sample));
    }
  }

  void Reset() {
    if (volume_watch) SetEvent(volume_watch->rebind.get());
    for (auto& slot : slots) {
      ++slot.revision;
      slot.previous.reset();
      slot.next = 0;
    }
    Tick();
  }
};

SystemBridge::SystemBridge(flutter::BinaryMessenger* messenger, HWND owner)
    : state_(std::make_unique<State>(messenger, owner)) {}
SystemBridge::~SystemBridge() = default;

bool SystemBridge::HandleMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  auto& s = *state_;
  if (message == WM_HOTKEY && s.brightness_keys &&
      (wparam == kBrightnessKey || wparam == kBrightnessKey + 1)) {
    if (s.slots[Brightness].previous) {
      s.brightness_delta = std::clamp(s.brightness_delta + (wparam == kBrightnessKey ? 5 : -5), -100, 100);
      s.PumpBrightness();
    }
    return true;
  }
  if (message == WM_HOTKEY && s.volume_keys && wparam >= kVolumeKey &&
      wparam < kVolumeKey + kKeys.size()) {
    // Limit autorepeat backlog if the audio device is being disconnected.
    if (s.key_queue.size() < 8) {
      s.key_queue.push_back(wparam == kVolumeKey ? Command{Action::Toggle, 0}
          : Command{Action::Step, wparam == kVolumeKey + 1 ? -1 : 1});
      s.PumpKeys();
    }
    return true;
  }
  if (message == kVolumeChanged) {
    s.slots[Volume].next = 0;
    s.Tick();
    return true;
  }
  if (message == kReady) {
    s.Complete();
    return true;
  }
  if (message == WM_TIMER && wparam == kTick) {
    s.Tick();
    return true;
  }
  if (message == WM_DEVICECHANGE && wparam == DBT_DEVNODES_CHANGED) {
    for (const auto kind : {Audio, Usb, Bluetooth, Volume}) {
      auto& slot = s.slots[kind];
      slot.next = std::min(slot.next, GetTickCount64() + 300);
    }
  }
  if (message == WM_POWERBROADCAST) {
    if (wparam == PBT_APMRESUMEAUTOMATIC) s.Reset();
    if (wparam == PBT_APMPOWERSTATUSCHANGE) {
      s.slots[Battery].next = 0;
      s.Tick();
    }
    if (wparam == PBT_POWERSETTINGCHANGE && s.brightness && lparam) {
      const auto* change = reinterpret_cast<const POWERBROADCAST_SETTING*>(lparam);
      if (change->PowerSetting == GUID_VIDEO_CURRENT_MONITOR_BRIGHTNESS &&
          change->DataLength == sizeof(DWORD)) {
        DWORD level = 0;
        std::memcpy(&level, change->Data, sizeof(level));
        auto& slot = s.slots[Brightness];
        if (level <= 100 && slot.supported.value_or(false)) {
          ++slot.revision;
          Reading current;
          current.value = static_cast<int>(level);
          s.Receive(Brightness, std::move(current));
        }
      }
    }
  }
  return false;
}
