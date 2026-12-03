#include "spotify_storage.h"

#include <windows.h>
#include <wincred.h>

#include <string_view>

namespace {
using Value = flutter::EncodableValue;

bool IsSpotifyKey(std::string_view key) {
  constexpr std::string_view prefix = "islandbot.spotify.refresh.";
  if (key.size() != prefix.size() + 32 || !key.starts_with(prefix)) return false;
  for (char c : key.substr(prefix.size())) {
    if (!(('a' <= c && c <= 'z') || ('A' <= c && c <= 'Z') ||
          ('0' <= c && c <= '9'))) {
      return false;
    }
  }
  return true;
}
}  // namespace

void HandleSpotifyStorage(const flutter::MethodCall<Value>& call,
                          std::unique_ptr<flutter::MethodResult<Value>> result) {
  const auto& method = call.method_name();
  if (method != "read" && method != "write" && method != "delete") {
    result->NotImplemented();
    return;
  }
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  const auto field = [args](const char* name) -> const std::string* {
    if (!args) return nullptr;
    const auto it = args->find(Value(name));
    return it == args->end() ? nullptr : std::get_if<std::string>(&it->second);
  };
  const auto* key = field("key");
  if (!key || !IsSpotifyKey(*key)) {
    result->Error("invalid_key", "Invalid Spotify storage key.");
    return;
  }
  std::wstring target(key->begin(), key->end());
  if (method == "read") {
    PCREDENTIALW record = nullptr;
    if (CredReadW(target.c_str(), CRED_TYPE_GENERIC, 0, &record)) {
      if (record->CredentialBlobSize && record->CredentialBlob) {
        Value token(std::string(reinterpret_cast<const char*>(record->CredentialBlob),
                                record->CredentialBlobSize));
        SecureZeroMemory(record->CredentialBlob, record->CredentialBlobSize);
        CredFree(record);
        result->Success(token);
        auto& text = std::get<std::string>(token);
        SecureZeroMemory(text.data(), text.size());
      } else {
        CredFree(record);
        result->Success();
      }
      return;
    }
    if (GetLastError() == ERROR_NOT_FOUND) {
      result->Success();
      return;
    }
  } else if (method == "delete") {
    if (CredDeleteW(target.c_str(), CRED_TYPE_GENERIC, 0) ||
        GetLastError() == ERROR_NOT_FOUND) {
      result->Success();
      return;
    }
  } else {
    const auto* value = field("value");
    if (!value || value->empty() || value->size() > CRED_MAX_CREDENTIAL_BLOB_SIZE) {
      result->Error("invalid_value", "Invalid Spotify refresh token size.");
      return;
    }
    std::string bytes = *value;
    CREDENTIALW credential{};
    credential.Type = CRED_TYPE_GENERIC;
    credential.TargetName = target.data();
    credential.Persist = CRED_PERSIST_LOCAL_MACHINE;
    credential.CredentialBlob = reinterpret_cast<BYTE*>(bytes.data());
    credential.CredentialBlobSize = static_cast<DWORD>(bytes.size());
    const BOOL saved = CredWriteW(&credential, 0);
    SecureZeroMemory(bytes.data(), bytes.size());
    if (saved) {
      result->Success();
      return;
    }
  }
  result->Error("storage_error", "Windows Credential Manager is unavailable.");
}
