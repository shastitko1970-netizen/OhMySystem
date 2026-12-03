#ifndef RUNNER_SPOTIFY_STORAGE_H_
#define RUNNER_SPOTIFY_STORAGE_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

void HandleSpotifyStorage(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

#endif  // RUNNER_SPOTIFY_STORAGE_H_
