#ifndef RUNNER_RHYTHM_ANALYZER_H_
#define RUNNER_RHYTHM_ANALYZER_H_

#include <algorithm>
#include <cmath>

// Lyrics background rhythm: turns a mono PCM stream into one (beat, energy)
// pair every ~20 ms. Kept free of Windows headers so it can be unit-tested on
// any host; the Android side (RhythmAnalyzer in RhythmTap.kt) is a
// line-by-line port, so both platforms pulse on the same beats.
//
// - energy: loudness of the hop relative to the recent peak (an automatic
//   gain control with a ~6 s release), smoothed with a fast attack and a slow
//   release, 0..1.
// - beat: 0 for most hops; 0.45..1 on a hop where the bass envelope (one-pole
//   low-pass at ~150 Hz, mixed with a quarter of the full band) rises clearly
//   above its running mean (spectral-flux style onset with an adaptive
//   threshold), at most one beat every 300 ms.
namespace rhythm {

struct Hop {
  float beat = 0;
  float energy = 0;
  // True when the hop held real sound (not digital silence).
  bool audible = false;
};

class Analyzer {
 public:
  void Reset(int sample_rate) {
    sample_rate_ = std::max(8000, sample_rate);
    hop_length_ = sample_rate_ / 50;
    hop_seconds_ = static_cast<float>(hop_length_) / sample_rate_;
    lowpass_coefficient_ = static_cast<float>(
        1.0 - std::exp(-2.0 * 3.14159265358979 * 150.0 / sample_rate_));
    peak_decay_ = std::exp(-hop_seconds_ / 6.0f);
    mean_alpha_ = 1.0f - std::exp(-hop_seconds_ / 0.8f);
    count_ = 0;
    lowpass_ = 0;
    sum_bass_ = 0;
    sum_full_ = 0;
    bass_peak_ = 0;
    full_peak_ = 0;
    previous_bass_ = 0;
    previous_full_ = 0;
    flux_mean_ = 0;
    flux_variance_ = 0;
    since_beat_ = 0;
    // The peaks start at zero, so the first audible hops always look like a
    // huge onset: learn the level for half a second before reporting beats.
    warmup_hops_ = 25;
    energy_ = 0;
  }

  // Feeds one mono sample in [-1, 1]; returns true and fills |out| when a hop
  // completes.
  bool Push(float sample, Hop* out) {
    lowpass_ += lowpass_coefficient_ * (sample - lowpass_);
    sum_bass_ += lowpass_ * lowpass_;
    sum_full_ += sample * sample;
    if (++count_ < hop_length_) return false;
    const float bass = std::sqrt(sum_bass_ / count_);
    const float full = std::sqrt(sum_full_ / count_);
    count_ = 0;
    sum_bass_ = 0;
    sum_full_ = 0;

    bass_peak_ = std::max(bass, bass_peak_ * peak_decay_);
    full_peak_ = std::max(full, full_peak_ * peak_decay_);
    const float b = bass / std::max(bass_peak_, 1e-3f);
    const float f = full / std::max(full_peak_, 1e-3f);
    const float flux = 0.75f * std::max(0.0f, b - previous_bass_) +
                       0.25f * std::max(0.0f, f - previous_full_);
    previous_bass_ = b;
    previous_full_ = f;

    const bool audible = full > 0.003f;
    const float deviation = std::sqrt(std::max(flux_variance_, 0.0f));
    const float threshold = flux_mean_ + 1.6f * deviation + 0.07f;
    since_beat_ += hop_seconds_;
    float beat = 0;
    if (warmup_hops_ > 0) {
      --warmup_hops_;
    } else if (audible && flux > threshold && since_beat_ >= 0.3f) {
      beat = std::clamp(0.45f + (flux - threshold) / (3 * deviation + 0.08f),
                        0.45f, 1.0f);
      since_beat_ = 0;
    }
    const float delta = flux - flux_mean_;
    flux_mean_ += mean_alpha_ * delta;
    flux_variance_ += mean_alpha_ * (delta * delta - flux_variance_);

    const float target = audible ? f : 0.0f;
    energy_ += (target - energy_) * (target > energy_ ? 0.5f : 0.08f);

    out->beat = beat;
    out->energy = std::clamp(energy_, 0.0f, 1.0f);
    out->audible = audible;
    return true;
  }

 private:
  int sample_rate_ = 44100;
  int hop_length_ = 882;
  float hop_seconds_ = 0.02f;
  float lowpass_coefficient_ = 0;
  float peak_decay_ = 0;
  float mean_alpha_ = 0;
  int count_ = 0;
  float lowpass_ = 0;
  float sum_bass_ = 0;
  float sum_full_ = 0;
  float bass_peak_ = 0;
  float full_peak_ = 0;
  float previous_bass_ = 0;
  float previous_full_ = 0;
  float flux_mean_ = 0;
  float flux_variance_ = 0;
  float since_beat_ = 0;
  int warmup_hops_ = 25;
  float energy_ = 0;
};

}  // namespace rhythm

#endif  // RUNNER_RHYTHM_ANALYZER_H_
