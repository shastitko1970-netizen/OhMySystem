#include "system_bridge.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <dbt.h>
#include <endpointvolume.h>
#include <mmdeviceapi.h>
#include <propkeydef.h>
#include <setupapi.h>
#include <wbemidl.h>
#include <winrt/Windows.Devices.Bluetooth.h>
#include <winrt/Windows.Devices.Enumeration.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <wrl/client.h>
#include <initguid.h>
#include <functiondiscoverykeys_devpkey.h>

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstring>
#include <map>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

namespace {
using Microsoft::WRL::ComPtr;
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
using Devices = std::map<std::wstring, std::wstring>;
constexpr UINT kReady = WM_APP + 80;
constexpr UINT_PTR kTick = WM_APP + 81;
enum Kind { Volume, Brightness, Battery, Audio, Usb, Bluetooth, Count };
constexpr const char* kNames[] = {"volume", "brightness", "battery", "audio", "usb", "bluetooth"};
constexpr ULONGLONG kPeriod[] = {180, 4000, 15000, 3000, 15000, 4000};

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

Sample Sound(bool volume) {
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
    else result.devices[key] = L"Аудиоустройство";
    PropVariantClear(&name);
  }
  return result;
}

// Probe WMI only for an active internal display. Desktop displays without
// this provider do not expose a reliable current brightness through Windows.
Sample Backlight() {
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

Sample Inspect(Kind kind) {
  switch (kind) {
    case Volume: return Sound(true);
    case Brightness: return Backlight();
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

struct Result {
  Kind kind;
  unsigned revision;
  Sample sample;
};

struct Mailbox {
  HWND owner = nullptr;
  std::mutex mutex;
  std::vector<Result> ready;
};

// Only one outstanding operation per category. Slow WMI or Bluetooth calls
// cannot accumulate, block the window, or hold back Core Audio changes.
winrt::fire_and_forget Fetch(std::shared_ptr<Mailbox> box, Kind kind, unsigned revision) {
  Result result{kind, revision, {}};
  try {
    co_await winrt::resume_background();
    struct Apartment {
      HRESULT hr = RoInitialize(RO_INIT_MULTITHREADED);
      ~Apartment() { if (SUCCEEDED(hr)) RoUninitialize(); }
    } apartment;
    if (SUCCEEDED(apartment.hr)) result.sample = Inspect(kind);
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
  std::array<Slot, Count> slots;
  int threshold = 20;
  HPOWERNOTIFY brightness = nullptr;

  State(flutter::BinaryMessenger* messenger, HWND hwnd)
      : owner(hwnd), channel(messenger, "island/system",
                             &flutter::StandardMethodCodec::GetInstance()) {
    box->owner = owner;
    channel.SetMethodCallHandler([this](const auto& call, auto reply) {
      if (call.method_name() == "available") {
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
    channel.SetMethodCallHandler(nullptr);
    KillTimer(owner, kTick);
    if (brightness) UnregisterPowerSettingNotification(brightness);
    std::lock_guard lock(box->mutex);
    box->owner = nullptr;
    box->ready.clear();
  }

  Map Status() const {
    Map map;
    for (size_t i = 0; i < slots.size(); ++i) {
      if (slots[i].enabled && slots[i].supported)
        map.emplace(Value(kNames[i]), Value(*slots[i].supported));
    }
    return map;
  }

  void Configure(const Map& options) {
    if (const auto it = options.find(Value("threshold")); it != options.end()) {
      if (auto* level = std::get_if<int>(&it->second); level && *level >= 5 && *level <= 100)
        threshold = *level;
    }
    bool any = false;
    for (size_t i = 0; i < slots.size(); ++i) {
      const auto it = options.find(Value(kNames[i]));
      const bool on = it != options.end() && it->second == Value(true);
      any |= on;
      auto& slot = slots[i];
      if (slot.enabled == on) continue;
      slot.enabled = on;
      ++slot.revision;
      slot.supported.reset();
      slot.previous.reset();
      slot.next = 0;
    }
    if (slots[Brightness].enabled && !brightness) {
      brightness = RegisterPowerSettingNotification(owner,
          &GUID_VIDEO_CURRENT_MONITOR_BRIGHTNESS, DEVICE_NOTIFY_WINDOW_HANDLE);
    } else if (!slots[Brightness].enabled && brightness) {
      UnregisterPowerSettingNotification(brightness);
      brightness = nullptr;
    }
    if (any) SetTimer(owner, kTick, slots[Volume].enabled ? 180 : 900, nullptr);
    else KillTimer(owner, kTick);
    Tick();
  }

  void Tick() {
    const auto now = GetTickCount64();
    for (size_t i = 0; i < slots.size(); ++i) {
      auto& slot = slots[i];
      if (!slot.enabled || slot.pending || now < slot.next) continue;
      slot.pending = true;
      slot.next = now + kPeriod[i];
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
    if (slot.previous) {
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
      slot.pending = false;
      if (result.revision == slot.revision) Receive(result.kind, std::move(result.sample));
    }
  }

  void Reset() {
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
