#include "media_bridge.h"

#include <flutter/standard_method_codec.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.Control.h>
#include <winrt/Windows.Media.h>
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

// Owned exclusively by the metadata reader. Transport only receives a
// snapshot of the last published session and never touches the cover cache.
struct Player {
  Manager manager{nullptr};
  Session displayed{nullptr};
  std::shared_ptr<Cover> cover;
  winrt::hstring title, artist, album;
  int64_t revision = 0;
  int64_t session_id = 0;
  Clock::time_point retry_at{};
};

// Bound slow media providers without waiting on the platform thread.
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
    const auto kind = media.PlaybackType();
    const auto source = winrt::to_string(session.SourceAppUserModelId());
    const bool video = (kind && kind.Value() == winrt::Windows::Media::MediaPlaybackType::Video) ||
                       source.find("YouTube") != std::string::npos ||
                       source.find("youtube") != std::string::npos;
    map->emplace(Value("video"), Value(video));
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
    Session session, std::string method, bool was_playing) {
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
    if (IsPlaying(info) != was_playing) co_return false;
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
      {Value("subtitle"), Value(winrt::to_string(media.Subtitle()))},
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
  // Keep replies on the platform thread. A command can run during a read,
  // but two reads (or two commands) never run concurrently.
  Reply pending, transport;
  std::shared_ptr<Player> player = std::make_shared<Player>();
  struct Target {
    Manager manager;
    Session session;
    int64_t id;
  };
  std::shared_ptr<const Target> displayed;

  static winrt::fire_and_forget Send(std::weak_ptr<State> owner,
                                      std::shared_ptr<const Target> target,
                                      std::string method, bool was_playing) {
    winrt::apartment_context platform;
    bool accepted = false;
    try {
      co_await winrt::resume_background();
      if (!owner.expired() &&
          target->manager.GetCurrentSession() == target->session) {
        accepted = co_await Control(target->session, method, was_playing);
      }
    } catch (...) {
      // The provider can disappear between the session check and the command.
    }
    try {
      co_await platform;
    } catch (...) {
      co_return;
    }
    if (auto state = owner.lock()) {
      auto reply = std::move(state->transport);
      if (accepted) {
        reply->Success(Value(flutter::EncodableMap{{Value("accepted"), Value(true)}}));
      } else {
        reply->Error("media_command_failed", "Player changed or rejected the command.");
      }
    }
  }

  static winrt::fire_and_forget Read(std::weak_ptr<State> owner,
                                      std::shared_ptr<Player> player,
                                      int64_t known) {
    winrt::apartment_context platform;
    Value value;
    std::shared_ptr<const Target> target;
    try {
      co_await winrt::resume_background();
      if (!player->manager) player->manager = co_await Manager::RequestAsync();
      auto session = player->manager ? player->manager.GetCurrentSession() : nullptr;
      if (session) {
        auto reading = session.TryGetMediaPropertiesAsync();
        CancelIfLate(reading);
        const auto media = co_await reading;
        if (session == player->manager.GetCurrentSession()) {
          value = Snapshot(session, media);
          AddCover(*player, session, media, known, value);
          if (!value.IsNull()) {
            target = std::make_shared<Target>(
                Target{player->manager, session, player->session_id});
          }
        }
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
      state->displayed = std::move(target);
      reply->Success(value);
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
    } else if (method == "current") {
      if (state_->pending) {
        reply->Error("media_busy", "A media read is already in progress.");
        return;
      }
      state_->pending = std::move(reply);
      const auto* args = call.arguments();
      const int64_t known = args ? args->TryGetLongValue().value_or(0) : 0;
      State::Read(state_, state_->player, known);
    } else {
      const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
      const auto target = state_->displayed;
      if (state_->transport || !target || !args ||
          !args->count(Value("sessionId")) ||
          args->at(Value("sessionId")).TryGetLongValue() != target->id ||
          !args->count(Value("playing")) ||
          !std::holds_alternative<bool>(args->at(Value("playing")))) {
        reply->Error("media_command_failed", "Player changed or command pending.");
        return;
      }
      state_->transport = std::move(reply);
      State::Send(state_, target, method, std::get<bool>(args->at(Value("playing"))));
    }
  });
}

MediaBridge::~MediaBridge() {
  channel_.SetMethodCallHandler(nullptr);
  if (state_->transport) state_->transport->Error("media_closed", "Window closed.");
  if (state_->pending) state_->pending->Error("media_closed", "Window closed.");
}
