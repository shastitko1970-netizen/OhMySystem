#include "media_bridge.h"

#include <flutter/standard_method_codec.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.Control.h>
#include <winrt/Windows.Storage.Streams.h>

#include <algorithm>
#include <chrono>
#include <mutex>
#include <string>
#include <vector>

namespace {
using namespace winrt::Windows::Media::Control;
using Manager = GlobalSystemMediaTransportControlsSessionManager;
using Session = GlobalSystemMediaTransportControlsSession;
using Status = GlobalSystemMediaTransportControlsSessionPlaybackStatus;
using Value = flutter::EncodableValue;
using Reply = std::unique_ptr<flutter::MethodResult<Value>>;
using Seconds = std::chrono::duration<double>;
using Properties = GlobalSystemMediaTransportControlsSessionMediaProperties;
using Clock = std::chrono::steady_clock;
using namespace winrt::Windows::Storage::Streams;

struct Cover {
  std::mutex mutex;
  std::vector<uint8_t> bytes;
  bool failed = false;
};

// Accessed only by a single background operation at a time.
struct Player {
  Manager manager{nullptr};
  Session displayed{nullptr};
  std::shared_ptr<Cover> cover;
  winrt::hstring title, artist, album;
  int64_t revision = 0;
  int64_t session_id = 0;
  Clock::time_point retry_at{};
};

// A stalled thumbnail provider must not delay playback or the session poll.
template <typename Operation>
winrt::fire_and_forget CancelIfLate(Operation operation) {
  try {
    co_await winrt::resume_after(std::chrono::seconds(2));
    if (operation.Status() == winrt::Windows::Foundation::AsyncStatus::Started) {
      operation.Cancel();
    }
  } catch (...) {
    // The media app may have exited before the timer elapsed.
  }
}

winrt::fire_and_forget ReadCover(std::shared_ptr<Cover> cover,
                                IRandomAccessStreamReference source) {
  try {
    auto opening = source.OpenReadAsync();
    CancelIfLate(opening);
    const auto stream = co_await opening;
    if (!stream) throw winrt::hresult_invalid_argument();
    const auto size = stream.Size();
    if (size > 0 && size <= 2 * 1024 * 1024) {
      const auto count = static_cast<uint32_t>(size);
      const auto input = stream.GetInputStreamAt(0);
      if (!input) throw winrt::hresult_invalid_argument();
      const DataReader reader(input);
      auto reading = reader.LoadAsync(count);
      CancelIfLate(reading);
      const auto loaded = co_await reading;
      if (loaded == count) {
        std::vector<uint8_t> bytes(count);
        reader.ReadBytes(bytes);
        std::lock_guard lock(cover->mutex);
        cover->bytes = std::move(bytes);
        co_return;
      }
    }
  } catch (...) {
    // An optional thumbnail can fail independently of the media session.
  }
  std::lock_guard lock(cover->mutex);
  cover->failed = true;
}

void AddCover(Player& player, const Session& session, const Properties& media,
              int64_t known, Value& snapshot) {
  auto* map = std::get_if<flutter::EncodableMap>(&snapshot);
  if (!map) return;
  if (session != player.displayed) ++player.session_id;
  map->emplace(Value("sessionId"), Value(player.session_id));
  try {
    const auto title = media.Title();
    const auto artist = media.Artist();
    const auto album = media.AlbumTitle();
    if (session != player.displayed || player.title != title ||
        player.artist != artist || player.album != album) {
      player.title = title;
      player.artist = artist;
      player.album = album;
      player.cover.reset();
    }
    if (!player.cover) {
      const auto thumbnail = media.Thumbnail();
      if (!thumbnail) return;
      player.cover = std::make_shared<Cover>();
      ++player.revision;
      player.retry_at = Clock::now() + std::chrono::seconds(30);
      ReadCover(player.cover, thumbnail);
    }
    // An old request finishes into its own detached Cover after a track change.
    const auto cover = player.cover;
    std::lock_guard lock(cover->mutex);
    if (cover->failed && Clock::now() >= player.retry_at) player.cover.reset();
    if (cover->bytes.empty()) return;
    map->emplace(Value("artworkId"), Value(player.revision));
    if (known != player.revision) {
      map->emplace(Value("artwork"), Value(cover->bytes));
    }
  } catch (...) {
    player.cover.reset();
  }
}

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
                                    std::string method, int64_t known) {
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
        AddCover(*player, session, media, known, value);
      }
      if (value.IsNull()) player->cover.reset();
      player->displayed = value.IsNull() ? nullptr : session;
    } catch (...) {
      // Players disappear and Windows may deny media access. Reconnect on poll.
      player->displayed = nullptr;
      player->cover.reset();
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
      const auto* args = call.arguments();
      const int64_t known = args ? args->TryGetLongValue().value_or(0) : 0;
      State::Run(state_, state_->player, method, known);
    }
  });
}

MediaBridge::~MediaBridge() {
  channel_.SetMethodCallHandler(nullptr);
  if (state_->pending) state_->pending->Error("media_closed", "Window closed.");
}
