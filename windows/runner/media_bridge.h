#ifndef RUNNER_MEDIA_BRIDGE_H_
#define RUNNER_MEDIA_BRIDGE_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

class MediaBridge {
 public:
  explicit MediaBridge(flutter::BinaryMessenger* messenger);
  ~MediaBridge();

 private:
  struct State;
  std::shared_ptr<State> state_;
  flutter::MethodChannel<> channel_;
};

#endif  // RUNNER_MEDIA_BRIDGE_H_
