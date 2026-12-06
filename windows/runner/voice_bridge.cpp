#include "voice_bridge.h"
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include "clipboard_bridge.h"
#include <windows.h>
#include <string>
#include "voice_capture.h"
#include "voice_keys.h"

namespace {
using Value = flutter::EncodableValue;
using List = flutter::EncodableList;
using Channel = flutter::MethodChannel<Value>;
}
struct VoiceBridge::State {
  HWND owner;
  ClipboardBridge* clips;
  std::function<void(bool)> open;
  Channel channel;

  VoiceKeys keys;
  VoiceCapture capture;
  bool ready = false, closing = false;
  std::string ui_language = "en";
  bool delivering = false;
  std::string language, microphone, last_state, last_text;

  State(flutter::BinaryMessenger* messenger, HWND window, ClipboardBridge* clipboard,
        std::function<void(bool)> panel)
      : owner(window), clips(clipboard), open(std::move(panel)),
        channel(messenger, "island/voice", &flutter::StandardMethodCodec::GetInstance()),
        keys(owner, [this](auto action) { Action(action); }),
        capture(owner, [this](auto phase, double level, const auto& text) {
          Update(phase, level, text);
        }) {
    channel.SetMethodCallHandler([this](const auto& call, auto reply) {
      const auto& method = call.method_name();
      const auto* arg = call.arguments();
      const auto* data = arg ? std::get_if<List>(arg) : nullptr;
      const auto* str = arg ? std::get_if<std::string>(arg) : nullptr;
      if (method == "devices" && !closing) {
        List devices;
        for (const auto& device : VoiceCapture::Devices()) {
          devices.emplace_back(List{Value(device.id), Value(device.name), Value(device.is_default)});
        }
        reply->Success(Value(devices));
      } else if (method == "configure" && data && data->size() == 6 && !closing) {
        const auto* key = std::get_if<std::string>(&data->at(0));
        const auto* repeat = std::get_if<std::string>(&data->at(1));
        const auto* hold = std::get_if<bool>(&data->at(2));
        const auto* show = std::get_if<bool>(&data->at(3));
        const auto* lang = std::get_if<std::string>(&data->at(4));
        const auto* mic = std::get_if<std::string>(&data->at(5));
        if (!mic || !key || !repeat || !hold || !show || !lang || capture.Active()) {
          reply->Error("busy"); return;
        }
        ready = true;
        language = *lang;
        microphone = *mic;
        keys.ConfigureRepeat("");
        const bool bound = ready && keys.Configure(*key, *hold);
        const bool again = ready && keys.ConfigureRepeat(*repeat);
        reply->Success(Value(List{Value(ready),Value(bound),Value(again)}));
      } else if (method == "finish" && str && delivering) {
        delivering = false;

        reply->Success();
      } else if (method == "query") {
        if (closing || !ready || delivering || capture.Active()) { reply->Success(Value(false)); return; }
        last_state.clear();
        last_text.clear();
        const bool started = capture.Start(language, microphone);
        if (started) { keys.SetActive(true); Update("recording",0,""); }
        reply->Success(Value(started));
      } else if (method == "action" && str) {
        Action(*str);
        reply->Success();
      } else {
        reply->NotImplemented();
      }
    });
  }

  void Emit(const std::string& phase, const std::string& text = {}) {
    channel.InvokeMethod("event", std::make_unique<Value>(List{Value(phase), Value(text)}));
  }
  void Action(const std::string& action) {
    if (closing) return;
    if (action == "navigate" || action == "resumeKeys") {
      keys.SetNavigation(action == "navigate");
    } else if (!ready) {
      return;
    } else if (action == "escape") {
      channel.InvokeMethod("escape", nullptr);
    } else if (action == "cancel") {
      capture.Cancel();
    } else if (action == "stop" || (action == "toggle" && capture.Active())) {
      capture.Stop();
    } else if (!capture.Active() && !delivering) {
      if (action == "notes" || action == "clipboard") {
        open(action == "notes");
      } else if (action == "repeat") {
        clips->RememberVoiceTarget();
        delivering = true;
        Emit("repeat");
      } else if (action == "toggle" || action == "start") {
        clips->RememberVoiceTarget();
        // The foreground executable is a display hint only. Never read window titles.
        DWORD pid=0;
        GetWindowThreadProcessId(GetForegroundWindow(), &pid);
        HANDLE app=OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,pid);
        std::string name;
        if (app) {
          wchar_t path[MAX_PATH]{};
          DWORD length=MAX_PATH;
          if(QueryFullProcessImageNameW(app,0,path,&length)){
            std::wstring base(path,length);
            base=base.substr(base.find_last_of(L"\\")+1);
            base=base.substr(0,base.find_last_of(L'.'));
            char utf[256]{};
            if(WideCharToMultiByte(CP_UTF8,0,base.c_str(),-1,utf,256,nullptr,nullptr))name=utf;
          }
          CloseHandle(app);
        }
        channel.InvokeMethod("target",std::make_unique<Value>(name));
        last_state.clear();
        last_text.clear();
        if (capture.Start(language, microphone)) {
          keys.SetActive(true);
          Update("recording", 0, "");
        }
      }
    }
  }
  void Update(const std::string& phase, double level, const std::string& text) {
    if (closing) return;
    if (phase == "result" || phase == "error" || phase == "cancelled")
      keys.SetActive(false);
    if (phase == "result") delivering = true;
    if (phase=="recording") channel.InvokeMethod("level",std::make_unique<Value>(level));
    if (phase != last_state || text != last_text) {
      last_state = phase;
      last_text = text;
      Emit(phase, text);
      if (phase == "result") last_text.clear();
    }
  }
};

VoiceBridge::VoiceBridge(flutter::BinaryMessenger* messenger, HWND owner,
                         ClipboardBridge* clips, std::function<void(bool)> open)
    : state_(std::make_unique<State>(messenger, owner, clips, std::move(open))) {}
VoiceBridge::~VoiceBridge() {
  Shutdown();
  state_->channel.SetMethodCallHandler(nullptr);
}
bool VoiceBridge::Busy() const {
  return state_->capture.Active() || state_->delivering;
}
void VoiceBridge::Shutdown() {
  state_->closing = true;
  state_->capture.Cancel();
  state_->keys.SetActive(false);
  state_->keys.Configure("", false);
  state_->keys.ConfigureRepeat("");
}
bool VoiceBridge::HandleMessage(UINT m, WPARAM w, LPARAM l) {
  return state_->keys.HandleMessage(m,w) || state_->capture.HandleMessage(m,w,l);
}
void VoiceBridge::Show(bool) {}
void VoiceBridge::SetLanguage(const std::string& language) {
  state_->ui_language = language;

}
