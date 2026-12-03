#include "voice_capture.h"
#include "utils.h"

#include <mmsystem.h>
#include <mmddk.h>
#include <mmdeviceapi.h>
#include <wrl/client.h>
#include <initguid.h>
#include <functiondiscoverykeys_devpkey.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <bit>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <mutex>
#include <thread>
#include <utility>

namespace {
constexpr UINT kVoiceUpdate = WM_APP + 90;
constexpr size_t kRate = 16000;
constexpr size_t kFrame = kRate / 25;  // 40 ms per meter update
constexpr size_t kBatch = kFrame * 3;
constexpr size_t kSeconds = 300;
constexpr size_t kMaxSamples = kRate * kSeconds;
using Frame = std::array<int16_t, kFrame>;
using Microsoft::WRL::ComPtr;

// A WinMM index can point to a different microphone after a reconnect.
// Resolve it from the Core Audio endpoint ID for each recording.
std::wstring EndpointId(UINT index) {
  const auto handle = reinterpret_cast<HWAVEIN>(static_cast<UINT_PTR>(index));
  DWORD bytes = 0;
  if (waveInMessage(handle, DRV_QUERYFUNCTIONINSTANCEIDSIZE,
                    reinterpret_cast<DWORD_PTR>(&bytes), 0) != MMSYSERR_NOERROR ||
      bytes < sizeof(wchar_t) || bytes > 65536 || bytes % sizeof(wchar_t)) return {};
  std::wstring id(bytes / sizeof(wchar_t), L'\0');
  if (waveInMessage(handle, DRV_QUERYFUNCTIONINSTANCEID,
                    reinterpret_cast<DWORD_PTR>(id.data()), bytes) != MMSYSERR_NOERROR ||
      id.back() != L'\0') return {};
  id.resize(wcslen(id.c_str()));
  return id;
}

ComPtr<IMMDeviceEnumerator> AudioDevices() {
  ComPtr<IMMDeviceEnumerator> devices;
  if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                              CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&devices)))) return {};
  return devices;
}

std::wstring DefaultInput(IMMDeviceEnumerator* devices) {
  ComPtr<IMMDevice> device;
  LPWSTR raw = nullptr;
  if (!devices || FAILED(devices->GetDefaultAudioEndpoint(eCapture, eConsole, &device)) ||
      FAILED(device->GetId(&raw))) return {};
  const std::wstring id(raw);
  CoTaskMemFree(raw);
  return id;
}

bool FindInput(const std::string& requested, UINT& index) {
  std::wstring preferred;
  if (requested.empty()) {
    const HRESULT hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    preferred = DefaultInput(AudioDevices().Get());
    if (SUCCEEDED(hr)) CoUninitialize();
  }
  const UINT count = waveInGetNumDevs();
  for (UINT i = 0; i < count; ++i) {
    const auto id = EndpointId(i);
    if (id.empty()) continue;
    if (requested.empty() ? id == preferred : Utf8FromUtf16(id.c_str()) == requested) {
      index = i;
      return true;
    }
  }
  // Older drivers may not support the endpoint query. Never fall back
  // to an unrelated input when the user explicitly selected a microphone.
  index = WAVE_MAPPER;
  return requested.empty();
}

// The DLL has a single engine owner. Resolve it from the installed bundle,
// then initialize, stream, finalize and destroy it on one dedicated thread.
struct Engine {
  HMODULE dll = nullptr;
  std::wstring directory;
  bool ready = false;
  int(__cdecl* init)(const wchar_t*) = nullptr;
  int(__cdecl* start)(const char*) = nullptr;
  int(__cdecl* push)(const int16_t*, size_t) = nullptr;
  int(__cdecl* finish)() = nullptr;
  int(__cdecl* cancel)() = nullptr;
  const char*(__cdecl* text)() = nullptr;
  int(__cdecl* shutdown)() = nullptr;

  template <typename Function>
  bool Bind(Function& fn, const char* name) {
    fn = std::bit_cast<Function>(GetProcAddress(dll, name));
    return fn != nullptr;
  }

  bool Load() {
    if (dll) return true;
    std::wstring path(32768, L'\0');
    const auto n = GetModuleFileNameW(nullptr, path.data(), static_cast<DWORD>(path.size()));
    if (!n || n >= path.size()) return false;
    path.resize(n);
    directory = path.substr(0, path.find_last_of(L'\\'));
    const auto file = directory + L"\\island_voice.dll";
    dll = LoadLibraryExW(file.c_str(), nullptr,
                         LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!dll) return false;
    if (Bind(init, "island_voice_init") && Bind(start, "island_voice_start") &&
        Bind(push, "island_voice_push") && Bind(finish, "island_voice_finish") &&
        Bind(cancel, "island_voice_cancel") && Bind(text, "island_voice_text") &&
        Bind(shutdown, "island_voice_shutdown")) return true;
    FreeLibrary(dll);
    dll = nullptr;
    return false;
  }

  bool Begin(const std::string& language) {
    if (!ready) ready = init(directory.c_str()) == 0;
    return ready && start(language.c_str()) == 0;
  }

  ~Engine() {
    if (dll) {
      if (ready) shutdown();
      FreeLibrary(dll);
    }
  }
};

// Event-based WinMM capture keeps the shell responsive even during first
// model load. The ring remains at fixed addresses until waveInReset returns.
struct Input {
  HANDLE data = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  HWAVEIN device = nullptr;
  std::array<Frame, 12> frames{};
  std::array<WAVEHDR, 12> headers{};

  bool Open(const std::string& device_id) {
    UINT index = WAVE_MAPPER;
    WAVEFORMATEX format{WAVE_FORMAT_PCM, 1, kRate, kRate * 2, 2, 16, 0};
    if (!data || !FindInput(device_id, index) || waveInOpen(&device, index, &format,
                            reinterpret_cast<DWORD_PTR>(data), 0, CALLBACK_EVENT) !=
                     MMSYSERR_NOERROR) return false;
    // Verify the actual stream before starting, even during a hot-plug.
    if (!device_id.empty()) {
      UINT actual = 0;
      if (waveInGetID(device, &actual) != MMSYSERR_NOERROR ||
          Utf8FromUtf16(EndpointId(actual).c_str()) != device_id) return false;
    }
    for (size_t i = 0; i < headers.size(); ++i) {
      auto& h = headers[i];
      h.lpData = reinterpret_cast<LPSTR>(frames[i].data());
      h.dwBufferLength = sizeof(Frame);
      if (waveInPrepareHeader(device, &h, sizeof(h)) != MMSYSERR_NOERROR ||
          waveInAddBuffer(device, &h, sizeof(h)) != MMSYSERR_NOERROR) return false;
    }
    return true;
  }

  ~Input() {
    if (device) {
      waveInReset(device);
      for (auto& h : headers) {
        if ((h.dwFlags & WHDR_PREPARED) != 0) waveInUnprepareHeader(device, &h, sizeof(h));
      }
      waveInClose(device);
    }
    if (data) CloseHandle(data);
  }
};

struct Packet {
  Frame pcm;
  size_t size;
};

struct Update {
  std::string phase;
  double level = 0;
  std::string text;
  bool terminal = false;
};

struct Session {
  const HWND owner;
  const std::string language;
  const std::string device_id;
  HANDLE stop = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  std::atomic<bool> cancelled = false;
  std::mutex mutex;
  std::condition_variable incoming;
  std::deque<Packet> queue;
  bool closed = false;
  bool failed = false;
  bool pending = false;
  Update latest;

  Session(HWND hwnd, std::string lang, std::string id)
      : owner(hwnd), language(std::move(lang)), device_id(std::move(id)) {}
  ~Session() { if (stop) CloseHandle(stop); }

  // All updates share one posted message. A busy UI never accumulates a
  // backlog of stale sound levels or receives a borrowed buffer pointer.
  void Notify() {
    if (!pending) pending = PostMessageW(owner, kVoiceUpdate, 0, 0) != FALSE;
  }

  void Publish(Update update) {
    std::lock_guard lock(mutex);
    latest = std::move(update);
    Notify();
  }

  void End(bool discard) {
    if (discard) cancelled = true;
    SetEvent(stop);
    incoming.notify_one();
  }

  bool Recording() const { return WaitForSingleObject(stop, 0) == WAIT_TIMEOUT; }

  void Queue(const Frame& pcm, size_t size) {
    double power = 0;
    for (size_t i = 0; i < size; ++i) power += static_cast<double>(pcm[i]) * pcm[i];
    const double rms = std::sqrt(power / static_cast<double>(size));
    const double level = std::clamp((20 * std::log10(std::max(1., rms) / 32768.) + 58) / 48,
                                    0., 1.);
    {
      std::lock_guard lock(mutex);
      queue.push_back({pcm, size});
      if (Recording()) {
        latest.level = level;
        Notify();
      }
    }
    incoming.notify_one();
  }

  bool Read() {
    Input input;
    if (!Recording()) return true;
    if (!input.Open(device_id)) return false;
    if (!Recording()) return true;
    if (waveInStart(input.device) != MMSYSERR_NOERROR) return false;
    const auto deadline = GetTickCount64() + kSeconds * 1000;
    const HANDLE handles[] = {stop, input.data};
    size_t next = 0, samples = 0;
    while (samples < kMaxSamples) {
      const auto wait = WaitForMultipleObjects(2, handles, FALSE, 3000);
      if (wait != WAIT_OBJECT_0 && wait != WAIT_OBJECT_0 + 1) return false;
      const bool drain = wait == WAIT_OBJECT_0 || GetTickCount64() >= deadline;
      if (drain) {
        // Return a final partial buffer as well as completed ones.
        if (waveInReset(input.device) != MMSYSERR_NOERROR) return false;
        if (cancelled) return true;
      }
      ResetEvent(input.data);
      for (size_t i = 0; i < input.headers.size(); ++i) {
        auto& h = input.headers[next];
        if (!(h.dwFlags & WHDR_DONE)) break;
        const size_t count = std::min({static_cast<size_t>(h.dwBytesRecorded / 2),
                                       kFrame, kMaxSamples - samples});
        if (count) Queue(input.frames[next], count);
        samples += count;
        if (samples >= kMaxSamples || cancelled) return true;
        h.dwBytesRecorded = 0;
        if (!drain && waveInAddBuffer(input.device, &h, sizeof(h)) != MMSYSERR_NOERROR)
          return false;
        next = (next + 1) % input.headers.size();
      }
      if (drain) break;
    }
    return true;
  }

  void Capture() {
    // Keep the ring serviced when CPU inference saturates the machine.
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_ABOVE_NORMAL);
    const bool ok = Read();
    SetEvent(stop);
    {
      std::lock_guard lock(mutex);
      closed = true;
      failed = !ok;
      if (!cancelled) {
        latest = {"processing", 0, {}};
        Notify();
      }
    }
    incoming.notify_one();
  }

  Update Decode(Engine& engine) {
    constexpr auto error = "error";
    if (!engine.Load()) return {error, 0, "engine"};
    // Capture the first word while TinyASR is loading. Even if inference falls
    // behind, queued PCM is bounded by kMaxSamples (under 10 MiB).
    std::thread mic([this] { Capture(); });
    const bool started = engine.Begin(language);
    bool valid = started;
    size_t audible = 0;
    std::array<int16_t, kBatch> batch{};
    while (valid && !cancelled) {
      size_t count = 0;
      {
        std::unique_lock lock(mutex);
        incoming.wait(lock, [this] { return cancelled || closed || queue.size() >= 3; });
        if (cancelled || failed || queue.empty()) break;
        while (!queue.empty() && kBatch - count >= kFrame) {
          const auto& part = queue.front();
          std::copy_n(part.pcm.data(), part.size, batch.data() + count);
          count += part.size;
          queue.pop_front();
        }
      }
      for (size_t i = 0; i < count; ++i) {
        if (std::abs(static_cast<int>(batch[i])) > 32) ++audible;
      }
      valid = engine.push(batch.data(), count) == 0;
      if (valid && Recording()) {
        const auto* partial = engine.text();
        std::lock_guard lock(mutex);
        if (!closed && partial && latest.text != partial) {
          latest.text = partial;
          Notify();
        }
      }
    }
    End(false);
    mic.join();
    if (!started) return {error, 0, "engine"};
    if (cancelled || !valid || failed || audible < 160) {
      engine.cancel();
      return {error, 0, failed ? "microphone" : valid ? "silence" : "recognition"};
    }
    if (engine.finish() != 0) {
      engine.cancel();
      return {error, 0, "recognition"};
    }
    const auto* text = engine.text();
    if (!text || !*text) return {error, 0, "silence"};
    return {"result", 0, text};
  }
};
}  // namespace

struct VoiceCapture::State {
  HWND owner;
  Callback callback;
  std::shared_ptr<Session> active;
  std::mutex mutex;
  std::condition_variable work;
  std::shared_ptr<Session> request;
  bool quitting = false;
  std::thread worker;

  State(HWND hwnd, Callback fn)
      : owner(hwnd), callback(std::move(fn)), worker([this] {
          Engine engine;
          for (;;) {
            std::shared_ptr<Session> job;
            {
              std::unique_lock lock(mutex);
              work.wait(lock, [this] { return quitting || request; });
              if (quitting) return;
              job = std::move(request);
            }
            auto result = job->Decode(engine);
            result.terminal = true;
            job->Publish(std::move(result));
          }
        }) {}

  ~State() {
    if (active) active->End(true);
    {
      std::lock_guard lock(mutex);
      quitting = true;
    }
    work.notify_one();
    worker.join();
  }
};

VoiceCapture::VoiceCapture(HWND owner, Callback callback)
    : state_(std::make_unique<State>(owner, std::move(callback))) {}

VoiceCapture::~VoiceCapture() = default;

std::vector<VoiceCapture::Device> VoiceCapture::Devices() {
  std::vector<Device> result;
  const auto devices = AudioDevices();
  const auto preferred = DefaultInput(devices.Get());
  const UINT count = waveInGetNumDevs();
  for (UINT i = 0; i < count; ++i) {
    const auto id = EndpointId(i);
    if (id.empty()) continue;
    ComPtr<IMMDevice> endpoint;
    ComPtr<IPropertyStore> properties;
    PROPVARIANT label{};
    std::string name;
    if (devices && SUCCEEDED(devices->GetDevice(id.c_str(), &endpoint)) &&
        SUCCEEDED(endpoint->OpenPropertyStore(STGM_READ, &properties)) &&
        SUCCEEDED(properties->GetValue(PKEY_Device_FriendlyName, &label)) &&
        label.vt == VT_LPWSTR) name = Utf8FromUtf16(label.pwszVal);
    PropVariantClear(&label);
    if (name.empty()) {
      WAVEINCAPSW caps{};
      if (waveInGetDevCapsW(i, &caps, sizeof(caps)) != MMSYSERR_NOERROR) continue;
      name = Utf8FromUtf16(caps.szPname);
    }
    result.push_back({Utf8FromUtf16(id.c_str()), std::move(name), id == preferred});
  }
  return result;
}

bool VoiceCapture::Start(std::string language, std::string device_id) {
  if (Active()) return false;
  auto session = std::make_shared<Session>(state_->owner, std::move(language),
                                           std::move(device_id));
  if (!session->stop) {
    state_->callback("error", 0, "microphone");
    return false;
  }
  state_->active = session;
  session->Publish({"recording", 0, {}});
  {
    std::lock_guard lock(state_->mutex);
    state_->request = std::move(session);
  }
  state_->work.notify_one();
  return true;
}

void VoiceCapture::Stop() {
  if (Active()) state_->active->End(false);
}

void VoiceCapture::Cancel() {
  if (Active()) state_->active->End(true);
}

bool VoiceCapture::Active() const { return state_->active != nullptr; }

bool VoiceCapture::Recording() const { return Active() && state_->active->Recording(); }

bool VoiceCapture::HandleMessage(UINT message, WPARAM, LPARAM) {
  if (message != kVoiceUpdate) return false;
  auto session = state_->active;
  if (!session) return true;
  Update update;
  {
    std::lock_guard lock(session->mutex);
    if (!session->pending) return true;
    session->pending = false;
    update = session->latest;
  }
  if (update.terminal) state_->active.reset();
  if (session->cancelled) {
    if (update.terminal) state_->callback("cancelled", 0, "");
  } else {
    state_->callback(update.phase, update.level, update.text);
  }
  return true;
}
