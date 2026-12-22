#include "audio_rhythm.h"

#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <audioclient.h>
#include <audioclientactivationparams.h>
#include <mmdeviceapi.h>
#include <wrl/client.h>
#include <wrl/ftm.h>
#include <wrl/implements.h>

#include <algorithm>
#include <cstdint>

#include "rhythm_analyzer.h"

namespace {

using flutter::EncodableList;
using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

constexpr int kSampleRate = 44100;
constexpr int kChannels = 2;
constexpr auto kLiveWindow = std::chrono::milliseconds(400);

// Receives the result of ActivateAudioInterfaceAsync. FtmBase makes it agile,
// which the API requires.
class ActivationHandler
    : public Microsoft::WRL::RuntimeClass<
          Microsoft::WRL::RuntimeClassFlags<Microsoft::WRL::ClassicCom>,
          Microsoft::WRL::FtmBase, IActivateAudioInterfaceCompletionHandler> {
 public:
  ActivationHandler() { done_ = CreateEventW(nullptr, TRUE, FALSE, nullptr); }
  ~ActivationHandler() {
    if (done_) CloseHandle(done_);
  }

  STDMETHOD(ActivateCompleted)
  (IActivateAudioInterfaceAsyncOperation* operation) override {
    HRESULT activate_result = E_FAIL;
    ComPtr<IUnknown> unknown;
    if (SUCCEEDED(operation->GetActivateResult(&activate_result, &unknown)) &&
        SUCCEEDED(activate_result) && unknown) {
      unknown.As(&client_);
    }
    SetEvent(done_);
    return S_OK;
  }

  // Waits for activation; null on failure or timeout.
  ComPtr<IAudioClient> Wait(DWORD timeout_ms) {
    if (!done_ || WaitForSingleObject(done_, timeout_ms) != WAIT_OBJECT_0) {
      return nullptr;
    }
    return client_;
  }

 private:
  HANDLE done_ = nullptr;
  ComPtr<IAudioClient> client_;
};

// Activates a capture client for this process tree (Flutify + WebView2).
ComPtr<IAudioClient> ActivateProcessLoopback() {
  AUDIOCLIENT_ACTIVATION_PARAMS params = {};
  params.ActivationType = AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK;
  params.ProcessLoopbackParams.TargetProcessId = GetCurrentProcessId();
  params.ProcessLoopbackParams.ProcessLoopbackMode =
      PROCESS_LOOPBACK_MODE_INCLUDE_TARGET_PROCESS_TREE;
  PROPVARIANT variant = {};
  variant.vt = VT_BLOB;
  variant.blob.cbSize = sizeof(params);
  variant.blob.pBlobData = reinterpret_cast<BYTE*>(&params);

  auto handler = Microsoft::WRL::Make<ActivationHandler>();
  if (!handler) return nullptr;
  ComPtr<IActivateAudioInterfaceAsyncOperation> operation;
  if (FAILED(ActivateAudioInterfaceAsync(
          VIRTUAL_AUDIO_DEVICE_PROCESS_LOOPBACK, __uuidof(IAudioClient),
          &variant, handler.Get(), &operation))) {
    return nullptr;
  }
  return handler->Wait(2000);
}

}  // namespace

AudioRhythm::AudioRhythm(flutter::BinaryMessenger* messenger) {
  ready_event_ = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  wake_event_ = CreateEventW(nullptr, FALSE, FALSE, nullptr);
  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "com.flutify/audio_rhythm",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    OnMethodCall(call, std::move(result));
  });
}

AudioRhythm::~AudioRhythm() {
  channel_->SetMethodCallHandler(nullptr);
  Stop();
  if (ready_event_) CloseHandle(ready_event_);
  if (wake_event_) CloseHandle(wake_event_);
}

void AudioRhythm::OnMethodCall(
    const flutter::MethodCall<EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  const auto& method = call.method_name();
  if (method == "start") {
    result->Success(EncodableValue(Start()));
  } else if (method == "stop") {
    Stop();
    result->Success();
  } else if (method == "sample") {
    std::lock_guard<std::mutex> lock(mutex_);
    const bool live = thread_.joinable() &&
                      std::chrono::steady_clock::now() - last_audible_ <
                          kLiveWindow;
    EncodableList values{EncodableValue(static_cast<double>(pending_beat_)),
                         EncodableValue(static_cast<double>(energy_)),
                         EncodableValue(live ? 1.0 : 0.0)};
    pending_beat_ = 0;
    result->Success(EncodableValue(std::move(values)));
  } else {
    result->NotImplemented();
  }
}

bool AudioRhythm::Start() {
  if (thread_.joinable()) {
    if (ok_.load()) return true;
    // The capture thread gave up (device lost): start over.
    Stop();
  }
  if (!ready_event_ || !wake_event_) return false;
  stopping_ = false;
  ok_ = false;
  ResetEvent(ready_event_);
  thread_ = std::thread([this] { CaptureLoop(); });
  // Activation is quick (a few ms); waiting keeps start() honest about
  // whether the API exists, so Dart can fall back right away.
  WaitForSingleObject(ready_event_, 2500);
  if (!ok_.load()) {
    Stop();
    return false;
  }
  return true;
}

void AudioRhythm::Stop() {
  if (!thread_.joinable()) return;
  stopping_ = true;
  SetEvent(wake_event_);
  thread_.join();
  std::lock_guard<std::mutex> lock(mutex_);
  pending_beat_ = 0;
  energy_ = 0;
  last_audible_ = {};
}

void AudioRhythm::CaptureLoop() {
  const HRESULT co = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  HANDLE wake = wake_event_;
  ComPtr<IAudioClient> client = ActivateProcessLoopback();
  ComPtr<IAudioCaptureClient> capture;
  bool started = false;
  if (client && wake) {
    WAVEFORMATEX format = {};
    format.wFormatTag = WAVE_FORMAT_PCM;
    format.nChannels = static_cast<WORD>(kChannels);
    format.nSamplesPerSec = kSampleRate;
    format.wBitsPerSample = 16;
    format.nBlockAlign =
        static_cast<WORD>(format.nChannels * format.wBitsPerSample / 8);
    format.nAvgBytesPerSec = format.nSamplesPerSec * format.nBlockAlign;
    // 20 ms buffer; process loopback needs the event-driven mode.
    started =
        SUCCEEDED(client->Initialize(
            AUDCLNT_SHAREMODE_SHARED,
            AUDCLNT_STREAMFLAGS_LOOPBACK | AUDCLNT_STREAMFLAGS_EVENTCALLBACK |
                AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM,
            200000, 0, &format, nullptr)) &&
        SUCCEEDED(client->SetEventHandle(wake)) &&
        SUCCEEDED(client->GetService(IID_PPV_ARGS(&capture))) &&
        SUCCEEDED(client->Start());
  }
  ok_ = started;
  SetEvent(ready_event_);

  rhythm::Analyzer analyzer;
  // Predicted beats 100 ms early: a beat takes ~120 ms to reach full
  // brightness (RhythmFollower) and a frame or two to reach the screen.
  analyzer.Reset(kSampleRate, 10);
  rhythm::Hop hop;
  bool failed = false;
  while (started && !failed && !stopping_.load()) {
    // Woken by new audio or by Stop(); the timeout covers stretches where
    // nothing plays.
    WaitForSingleObject(wake, 200);
    UINT32 packet = 0;
    while (!stopping_.load()) {
      if (FAILED(capture->GetNextPacketSize(&packet))) {
        failed = true;
        break;
      }
      if (packet == 0) break;
      BYTE* data = nullptr;
      UINT32 frames = 0;
      DWORD flags = 0;
      if (FAILED(capture->GetBuffer(&data, &frames, &flags, nullptr, nullptr))) {
        // The audio device went away: stop instead of spinning; Dart sees
        // no live readings and falls back to the beat analysis.
        failed = true;
        break;
      }
      const bool silent = (flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0 || !data;
      const auto* samples = reinterpret_cast<const int16_t*>(data);
      float beat = 0;
      bool audible = false;
      bool any_hop = false;
      for (UINT32 i = 0; i < frames; ++i) {
        const float mono =
            silent ? 0.0f
                   : (samples[i * kChannels] + samples[i * kChannels + 1]) /
                         65536.0f;
        if (analyzer.Push(mono, &hop)) {
          any_hop = true;
          beat = std::max(beat, hop.beat);
          audible = audible || hop.audible;
        }
      }
      capture->ReleaseBuffer(frames);
      if (any_hop) {
        std::lock_guard<std::mutex> lock(mutex_);
        pending_beat_ = std::max(pending_beat_, beat);
        energy_ = hop.energy;
        if (audible) last_audible_ = std::chrono::steady_clock::now();
      }
    }
  }

  if (failed) ok_ = false;
  if (started) client->Stop();
  capture.Reset();
  client.Reset();
  if (SUCCEEDED(co)) CoUninitialize();
}
