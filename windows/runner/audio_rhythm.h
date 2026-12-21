#ifndef RUNNER_AUDIO_RHYTHM_H_
#define RUNNER_AUDIO_RHYTHM_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <atomic>
#include <chrono>
#include <memory>
#include <mutex>
#include <thread>

// Lyrics background rhythm on Windows.
//
// DRM tracks play inside WebView2, and protected media routed through WebAudio
// comes out silent, so the page itself cannot measure the music. Instead this
// captures what Flutify itself renders, after decryption and mixing, with
// process loopback (WASAPI, the "application audio capture" API, Windows 10
// 2004 or later): only this process and its children (the WebView2 audio
// service, just_audio) are recorded, never other apps or the microphone.
//
// MethodChannel `com.flutify/audio_rhythm` (Dart side:
// lib/services/audio/audio_rhythm.dart):
//   start() -> bool   starts the capture thread; false when the API is
//                     missing (older Windows), so Dart keeps the random flow
//   stop()            stops it; nothing runs while stopped
//   sample() -> [beat, energy, live]   strongest beat since the last call,
//                     current energy, and 1 when sound was heard in the last
//                     400 ms (0 otherwise)
class AudioRhythm {
 public:
  explicit AudioRhythm(flutter::BinaryMessenger* messenger);
  ~AudioRhythm();

  AudioRhythm(const AudioRhythm&) = delete;
  AudioRhythm& operator=(const AudioRhythm&) = delete;

 private:
  void OnMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  bool Start();
  void Stop();
  void CaptureLoop();

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::thread thread_;
  std::atomic<bool> stopping_{false};
  // Set by the capture thread once activation finished (ok_ says how).
  std::atomic<bool> ok_{false};
  // Signalled by the capture thread when activation finished.
  HANDLE ready_event_ = nullptr;
  // Wakes the capture thread: audio arrived, or Stop() wants it to exit.
  HANDLE wake_event_ = nullptr;

  std::mutex mutex_;
  float pending_beat_ = 0;
  float energy_ = 0;
  std::chrono::steady_clock::time_point last_audible_{};
};

#endif  // RUNNER_AUDIO_RHYTHM_H_
