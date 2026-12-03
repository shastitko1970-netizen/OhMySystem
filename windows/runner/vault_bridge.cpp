#include "vault_bridge.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <wincrypt.h>
#include <winrt/base.h>

#include <map>
#include <mutex>
#include <vector>

namespace {
using Bytes = std::vector<uint8_t>;
using Value = flutter::EncodableValue;
using Reply = std::unique_ptr<flutter::MethodResult<Value>>;
constexpr UINT kVaultReady = WM_APP + 70;
constexpr size_t kPlainLimit = 64 * 1024 * 1024;
constexpr size_t kProtectedLimit = kPlainLimit + 1024 * 1024;

void Wipe(Bytes& data) {
  if (!data.empty()) SecureZeroMemory(data.data(), data.size());
}

struct Job {
  bool protect;
  Bytes data;
  bool ok = false;

  ~Job() { Wipe(data); }
};

struct Output {
  DATA_BLOB blob{};
  ~Output() {
    if (blob.pbData) {
      SecureZeroMemory(blob.pbData, blob.cbData);
      LocalFree(blob.pbData);
    }
  }
};

void Transform(Job& job) {
  DATA_BLOB input{static_cast<DWORD>(job.data.size()), job.data.data()};
  // Fixed application context separates IslandBot records from unrelated
  // DPAPI blobs. Windows supplies the current user's actual protection key.
  BYTE context[] = "IslandBot/vault/v1";
  DATA_BLOB entropy{sizeof(context) - 1, context};
  Output out;
  const BOOL success = job.protect
      ? CryptProtectData(&input, L"IslandBot", &entropy, nullptr, nullptr,
                         CRYPTPROTECT_UI_FORBIDDEN, &out.blob)
      : CryptUnprotectData(&input, nullptr, &entropy, nullptr, nullptr,
                           CRYPTPROTECT_UI_FORBIDDEN, &out.blob);
  Wipe(job.data);
  job.data.clear();
  if (!success || !out.blob.cbData ||
      out.blob.cbData > (job.protect ? kProtectedLimit : kPlainLimit)) return;
  job.data.assign(out.blob.pbData, out.blob.pbData + out.blob.cbData);
  job.ok = true;
}

struct Mailbox {
  std::mutex mutex;
  HWND owner = nullptr;
  std::vector<std::shared_ptr<Job>> ready;
};

// The worker never owns a Flutter messenger or method reply. Closing the
// window detaches the mailbox, even if DPAPI is still finishing a large item.
winrt::fire_and_forget Run(std::shared_ptr<Mailbox> box, std::shared_ptr<Job> job) {
  try {
    co_await winrt::resume_background();
    Transform(*job);
  } catch (...) {
    job->ok = false;
  }
  std::lock_guard lock(box->mutex);
  if (!box->owner) co_return;
  box->ready.push_back(std::move(job));
  PostMessageW(box->owner, kVaultReady, 0, 0);
}
}  // namespace

struct VaultBridge::State {
  flutter::MethodChannel<Value> channel;
  std::shared_ptr<Mailbox> box = std::make_shared<Mailbox>();
  std::map<Job*, Reply> replies;

  State(flutter::BinaryMessenger* messenger, HWND owner)
      : channel(messenger, "island/vault", &flutter::StandardMethodCodec::GetInstance()) {
    box->owner = owner;
    channel.SetMethodCallHandler([this](const auto& call, Reply result) {
      const bool protect = call.method_name() == "protect";
      if (!protect && call.method_name() != "unprotect") {
        result->NotImplemented();
        return;
      }
      const auto* bytes = std::get_if<Bytes>(call.arguments());
      if (!bytes || bytes->empty() ||
          bytes->size() > (protect ? kPlainLimit : kProtectedLimit)) {
        result->Error("invalid_data", "Invalid vault payload.");
        return;
      }
      if (replies.size() >= 3) {
        result->Error("busy", "A vault operation is already in progress.");
        return;
      }
      auto job = std::make_shared<Job>();
      job->protect = protect;
      job->data = *bytes;
      replies.emplace(job.get(), std::move(result));
      Run(box, std::move(job));
    });
  }

  ~State() {
    channel.SetMethodCallHandler(nullptr);
    std::lock_guard lock(box->mutex);
    box->owner = nullptr;
    box->ready.clear();
  }
};

VaultBridge::VaultBridge(flutter::BinaryMessenger* messenger, HWND owner)
    : state_(std::make_unique<State>(messenger, owner)) {}

VaultBridge::~VaultBridge() = default;

bool VaultBridge::HandleMessage(UINT message) {
  if (message != kVaultReady) return false;
  std::vector<std::shared_ptr<Job>> ready;
  {
    std::lock_guard lock(state_->box->mutex);
    ready.swap(state_->box->ready);
  }
  for (auto& job : ready) {
    auto reply = state_->replies.extract(job.get());
    if (reply.empty()) continue;
    if (!job->ok) {
      reply.mapped()->Error("vault_failure", "Windows could not process the vault record.");
      continue;
    }
    Value value(std::move(job->data));
    reply.mapped()->Success(value);
    Wipe(std::get<Bytes>(value));
  }
  return true;
}
