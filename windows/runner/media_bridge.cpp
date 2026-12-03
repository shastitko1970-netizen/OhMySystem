#include "media_bridge.h"

#include <flutter/standard_method_codec.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.Control.h>

#include <algorithm>
#include <chrono>
#include <string>

namespace {
using namespace winrt::Windows::Media::Control;
using Manager = GlobalSystemMediaTransportControlsSessionManager;
using Session = GlobalSystemMediaTransportControlsSession;
using Status = GlobalSystemMediaTransportControlsSessionPlaybackStatus;
using Value = flutter::EncodableValue;
using Reply = std::unique_ptr<flutter::MethodResult<Value>>;
using Seconds = std::chrono::duration<double>;

// Accessed only by a single background operation at a time.
struct Player {
  Manager manager{nullptr};
  Session displayed{nullptr};
};

bool IsPlaying(const GlobalSystemMediaTransportControlsSessionPlaybackInfo& info) {
  return info.PlaybackStatus() == Status::Playing;
}

winrt::Windows::Foundation::IAsyncOperation<bool> Control(
    Session session, std::string method) {
  const auto info = session.GetPlaybackInfo();
  if (!info || !info.Controls()) co_return false;
  const auto controls = info.Controls();
  if (method == "next" && controls.IsNextEnabled()) {
    co_return co_await session.TrySkipNextAsync();
  }
  if (method == "previous" && controls.IsPreviousEnabled()) {
    co_return co_await session.TrySkipPreviousAsync();
  }
  if (method == "toggle") {
    if (controls.IsPlayPauseToggleEnabled()) {
      co_return co_await session.TryTogglePlayPauseAsync();
    }
    if (IsPlaying(info) && controls.IsPauseEnabled()) {
      co_return co_await session.TryPauseAsync();
    }
    if (!IsPlaying(info) && controls.IsPlayEnabled()) {
      co_return co_await session.TryPlayAsync();
    }
  }
  co_return false;
}

Value Snapshot(const Session& session,
               const GlobalSystemMediaTransportControlsSessionMediaProperties& media) {
  const auto info = session.GetPlaybackInfo();
  if (!info || !info.Controls() || !media) return Value();
  const auto controls = info.Controls();
  const bool playing = IsPlaying(info);
  const bool toggle = controls.IsPlayPauseToggleEnabled() ||
                      (playing ? controls.IsPauseEnabled() : controls.IsPlayEnabled());
  double duration = 0;
  double position = 0;
  if (const auto line = session.GetTimelineProperties()) {
    duration = std::max(0.0, Seconds(line.EndTime() - line.StartTime()).count());
    position = Seconds(line.Position() - line.StartTime()).count();
    const auto updated = line.LastUpdatedTime();
    if (playing && updated.time_since_epoch().count() > 0) {
      const auto rate = info.PlaybackRate();
      position += std::max(0.0, Seconds(winrt::clock::now() - updated).count()) *
                  (rate ? rate.Value() : 1.0);
    }
    position = std::clamp(position, 0.0, duration);
  }
  return Value(flutter::EncodableMap{
      {Value("title"), Value(winrt::to_string(media.Title()))},
      {Value("artist"), Value(winrt::to_string(media.Artist()))},
      {Value("playing"), Value(playing)},
      {Value("canToggle"), Value(toggle)},
      {Value("canNext"), Value(controls.IsNextEnabled())},
      {Value("canPrevious"), Value(controls.IsPreviousEnabled())},
      {Value("position"), Value(position)},
      {Value("duration"), Value(duration)},
  });
}
}  // namespace

struct MediaBridge::State {
  // The Flutter reply stays on the platform thread and dies with the engine.
  Reply pending;
  std::shared_ptr<Player> player = std::make_shared<Player>();

  static winrt::fire_and_forget Run(std::weak_ptr<State> owner,
                                    std::shared_ptr<Player> player,
                                    std::string method) {
    winrt::apartment_context platform;
    Value value;
    const bool command = method != "current";
    bool accepted = false;
    try {
      co_await winrt::resume_background();
      if (!player->manager) player->manager = co_await Manager::RequestAsync();
      auto session = player->manager ? player->manager.GetCurrentSession() : nullptr;
      if (command) {
        // Never redirect a click to a different app or another browser tab.
        if (session && player->displayed && session == player->displayed &&
            !owner.expired()) {
          accepted = co_await Control(session, method);
        }
      }
      if (session && (!command || accepted)) {
        const auto media = co_await session.TryGetMediaPropertiesAsync();
        value = Snapshot(session, media);
      }
      player->displayed = value.IsNull() ? nullptr : session;
    } catch (...) {
      // Players disappear and Windows may deny media access. Reconnect on poll.
      player->displayed = nullptr;
      player->manager = nullptr;
    }

    try {
      co_await platform;
    } catch (...) {
      // The STA can already be gone during shutdown.
      co_return;
    }
    if (auto state = owner.lock()) {
      auto reply = std::move(state->pending);
      if (command && !accepted) {
        reply->Error("media_command_failed", "Player changed or rejected the command.");
      } else {
        reply->Success(value);
      }
    }
  }
};

MediaBridge::MediaBridge(flutter::BinaryMessenger* messenger)
    : state_(std::make_shared<State>()),
      channel_(messenger, "island/media", &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler([this](const auto& call, Reply reply) {
    const auto& method = call.method_name();
    if (method != "current" && method != "toggle" && method != "next" &&
        method != "previous") {
      reply->NotImplemented();
    } else if (state_->pending) {
      reply->Error("media_busy", "A media request is already in progress.");
    } else {
      state_->pending = std::move(reply);
      State::Run(state_, state_->player, method);
    }
  });
}

MediaBridge::~MediaBridge() {
  channel_.SetMethodCallHandler(nullptr);
  if (state_->pending) state_->pending->Error("media_closed", "Window closed.");
}
