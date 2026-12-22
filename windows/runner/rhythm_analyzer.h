#ifndef RUNNER_RHYTHM_ANALYZER_H_
#define RUNNER_RHYTHM_ANALYZER_H_

#include <algorithm>
#include <cmath>

// Lyrics background rhythm: turns a mono PCM stream into one (beat, energy)
// pair every 10 ms. Kept free of Windows headers so it can be unit-tested on
// any host; the Android side (RhythmAnalyzer in RhythmTap.kt) is a
// line-by-line port, so both platforms pulse on the same beats.
//
// - energy: loudness of the hop relative to the recent peak (an automatic
//   gain control with a ~6 s release), smoothed with a fast attack and a slow
//   release, 0..1.
// - beat: 0 for most hops, 0.45..1 on a beat. Two stages:
//   1. Onset strength: how much the log level of three bands (bass, middle,
//      treble) rises over 20 ms. The log and the separate bands keep a snare
//      or a kick visible in loudly mastered music, where the overall level
//      hardly moves.
//   2. Beat tracking: every half second the autocorrelation of the last ~10 s
//      of onsets gives the tempo, and a running score (each hop's onset plus
//      the best score about one beat earlier) gives the phase; the next beat
//      is predicted half a beat ahead (after Stark, Davies & Plumbley, "Real-
//      time beat-synchronous analysis of musical audio", 2009). So the pulse
//      keeps going through beats the drums skip and lands on time.
//   While no steady tempo stands out (free time, the first seconds), single
//   clear onsets count as beats instead.
//   Never more than about three beats a second: faster than that, lights
//   going on and off count as flashing.
namespace rhythm {

struct Hop {
  float beat = 0;
  float energy = 0;
  // True when the hop held real sound (not digital silence).
  bool audible = false;
};

class Analyzer {
 public:
  // With |lead_hops| predicted beats come that many hops early, to make up
  // for the way from here to the screen.
  void Reset(int sample_rate, int lead_hops = 0) {
    lead_hops_ = std::max(0, lead_hops);
    sample_rate_ = std::max(8000, sample_rate);
    hop_length_ = sample_rate_ / 100;
    hop_seconds_ = static_cast<float>(hop_length_) / sample_rate_;
    low_coefficient_ = Coefficient(150);
    high_coefficient_ = Coefficient(3000);
    peak_decay_ = std::exp(-hop_seconds_ / 6.0f);
    mean_alpha_ = 1.0f - std::exp(-hop_seconds_ / 1.5f);
    count_ = 0;
    low_a_ = low_b_ = middle_ = 0;
    sum_full_ = 0;
    full_peak_ = 0;
    for (int b = 0; b < kBands; b++) {
      sum_[b] = 0;
      band_peak_[b] = 0;
      level_1_[b] = level_2_[b] = 0;
    }
    onset_mean_ = 0;
    onset_variance_ = 0;
    since_beat_ = 0;
    last_strength_ = 0;
    Forget();
    // The peaks start at zero, so the first audible hops always look like a
    // huge onset: learn the level for half a second before reporting beats.
    warmup_hops_ = 50;
    quiet_hops_ = 0;
    energy_ = 0;
  }

  // Feeds one mono sample in [-1, 1]; returns true and fills |out| when a hop
  // completes.
  bool Push(float sample, Hop* out) {
    low_a_ += low_coefficient_ * (sample - low_a_);
    low_b_ += low_coefficient_ * (low_a_ - low_b_);
    middle_ += high_coefficient_ * (sample - middle_);
    const float mid = middle_ - low_a_;
    const float high = sample - middle_;
    sum_[0] += low_b_ * low_b_;
    sum_[1] += mid * mid;
    sum_[2] += high * high;
    sum_full_ += sample * sample;
    if (++count_ < hop_length_) return false;

    const float full = std::sqrt(sum_full_ / count_);
    const bool audible = full > 0.003f;
    full_peak_ = std::max(full, full_peak_ * peak_decay_);
    float onset = 0;
    for (int b = 0; b < kBands; b++) {
      const float rms = std::sqrt(sum_[b] / count_);
      sum_[b] = 0;
      band_peak_[b] = std::max(rms, band_peak_[b] * peak_decay_);
      const float level =
          std::log(1.0f + 2.0f * rms / std::max(band_peak_[b], 1e-3f));
      onset += kWeights[b] * std::max(0.0f, level - level_2_[b]);
      level_2_[b] = level_1_[b];
      level_1_[b] = level;
    }
    count_ = 0;
    sum_full_ = 0;
    // The ripple of a held chord isn't a hit.
    onset = audible && warmup_hops_ == 0 ? std::max(0.0f, onset - 0.03f) : 0;

    const float deviation = std::sqrt(std::max(onset_variance_, 0.0f));
    // How far the hop stands out of the last seconds: 1 is a clear hit, a
    // strong accent goes beyond.
    const float accent = std::clamp(
        (onset - onset_mean_) / (4 * deviation + 0.06f), 0.0f, 3.0f);
    const float salience = std::min(accent, 1.0f);
    const float delta = onset - onset_mean_;
    onset_mean_ += mean_alpha_ * delta;
    onset_variance_ += mean_alpha_ * (delta * delta - onset_variance_);

    now_++;
    onsets_[now_ & kMask] = accent;
    Track(accent);

    // Gaps between hits don't stop the beat, half a second of silence
    // does: what follows is a new song (or a seek), so find its tempo afresh.
    quiet_hops_ = audible ? 0 : quiet_hops_ + 1;
    const bool sounding = quiet_hops_ < 50;
    if (quiet_hops_ == 50) Forget();
    since_beat_ += hop_seconds_;
    float beat = 0;
    if (warmup_hops_ > 0) {
      warmup_hops_--;
    } else if (sounding) {
      const bool steady = period_ > 0 && clarity_ > kSteady;
      if (steady) {
        if (due_ && since_beat_ >= kShortestGap) {
          // The hit itself may still be to come: assume the usual strength.
          float expected = std::max(salience, usual_accent_);
          if (lead_hops_ == 0) {
            for (int i = 1; i <= 4; i++) {
              expected = std::max(expected, onsets_[(now_ - i) & kMask]);
            }
          }
          beat = 0.5f + 0.5f * std::min(expected, 1.0f);
          loudest_since_beat_ = 0;
          beat_ahead_ = true;
        }
      } else if (salience > 0.65f && since_beat_ >= kShortestGap) {
        beat = salience;
        beat_ahead_ = false;
      }
      if (beat_ahead_) {
        loudest_since_beat_ = std::max(loudest_since_beat_, salience);
        if (since_beat_ >= lead_hops_ * hop_seconds_ + 0.05f && beat == 0) {
          usual_accent_ += 0.25f * (loudest_since_beat_ - usual_accent_);
          beat_ahead_ = false;
        }
        // A harder hit than expected: top the beat up.
        const float strength = 0.5f + 0.5f * salience;
        if (beat == 0 && strength > last_strength_ + 0.05f) beat = strength;
      }
      if (beat > 0) {
        if (since_beat_ >= kShortestGap) since_beat_ = 0;
        last_strength_ = beat;
      }
    }

    const float f = full / std::max(full_peak_, 1e-3f);
    const float target = audible ? f : 0.0f;
    energy_ += (target - energy_) * (target > energy_ ? 0.3f : 0.04f);

    out->beat = beat;
    out->energy = std::clamp(energy_, 0.0f, 1.0f);
    out->audible = audible;
    return true;
  }

  // For tests: the beat period in hops (0 = none yet) and how clearly it
  // stands out, 0..1.
  float period() const { return period_; }
  float clarity() const { return clarity_; }

 private:
  static constexpr int kBands = 3;
  static constexpr float kWeights[kBands] = {0.5f, 0.35f, 0.15f};
  static constexpr int kHistory = 1024;
  static constexpr int kMask = kHistory - 1;
  // Beat periods considered, in hops of 10 ms: 176 to 60 BPM.
  static constexpr int kShortest = 34;
  static constexpr int kLongest = 100;
  static constexpr float kSteady = 0.2f;
  static constexpr float kShortestGap = 0.325f;

  // Drops the tempo and the onsets it came from.
  void Forget() {
    for (int i = 0; i < kHistory; i++) onsets_[i] = scores_[i] = 0;
    now_ = 0;
    period_ = 0;
    clarity_ = 0;
    until_beat_ = -1;
    until_prediction_ = -1;
    due_ = announced_ = false;
    usual_accent_ = 0.7f;
    beat_ahead_ = false;
  }

  float Coefficient(double hertz) const {
    return static_cast<float>(
        1.0 - std::exp(-2.0 * 3.14159265358979 * hertz / sample_rate_));
  }

  // The best score about one beat before hop |at|, weighted by how close to
  // exactly one beat it is. |scores| is indexed by hop.
  float BestBefore(int at) const {
    float best = 0;
    const int from = static_cast<int>(period_ * 0.5f);
    const int to = static_cast<int>(period_ * 2.0f);
    for (int lag = std::max(1, from); lag <= to; lag++) {
      best = std::max(best, closeness_[lag] * scores_[(at - lag) & kMask]);
    }
    return best;
  }

  void Track(float accent) {
    due_ = false;
    if (now_ % 50 == 0) UpdateTempo();
    if (period_ <= 0) {
      scores_[now_ & kMask] = accent;
      return;
    }
    scores_[now_ & kMask] = 0.1f * accent + 0.9f * BestBefore(now_);
    if (until_beat_ > 0) {
      until_beat_--;
      if (!announced_ && until_beat_ <= lead_hops_) due_ = announced_ = true;
      if (until_beat_ == 0) {
        until_prediction_ = static_cast<int>(period_ / 2 + 0.5f);
      }
    }
    if (until_beat_ <= 0 && --until_prediction_ <= 0) Predict();
  }

  // Runs the score one beat ahead without new onsets and picks its peak. Half
  // a beat from now, where the present beat goes on, wins unless another
  // place is clearly better: no hopping between beat and off-beat, and no
  // staying on the off-beat after a wrong start either.
  void Predict() {
    const int span = static_cast<int>(period_ + 0.5f);
    float best = -1;
    int best_at = span / 2;
    for (int i = 1; i <= span; i++) {
      const float score = 0.9f * BestBefore(now_ + i);
      scores_[(now_ + i) & kMask] = score;
      const float off = (i - period_ / 2) / (period_ / 8);
      const float weighted =
          score * (1.0f + kStay * std::exp(-0.5f * off * off));
      if (weighted > best) {
        best = weighted;
        best_at = i;
      }
    }
    until_beat_ = std::max(1, best_at);
    announced_ = false;
  }

  float Correlation(int lag) const {
    float sum = 0;
    const int terms = kHistory - lag;
    for (int i = 0; i < terms; i++) {
      sum += smooth_[i] * smooth_[i + lag];
    }
    return sum / terms;
  }

  // The highest correlation within |reach| hops of |lag|.
  float Near(int lag, int reach) const {
    float best = correlation_[lag];
    for (int i = 1; i <= reach; i++) {
      best = std::max(best, correlation_[lag - i]);
      best = std::max(best, correlation_[lag + i]);
    }
    return best;
  }

  void UpdateTempo() {
    if (now_ < 200) return;
    // Oldest first, lightly smoothed (hits rarely fall on exact hops) and
    // without the mean, so that only repetition counts.
    float mean = 0;
    for (int i = 0; i < kHistory; i++) {
      const int at = now_ + 1 + i;
      const float next = i + 1 < kHistory ? onsets_[(at + 1) & kMask] : 0.0f;
      smooth_[i] = 0.25f * onsets_[(at - 1) & kMask] +
                   0.5f * onsets_[at & kMask] + 0.25f * next;
      mean += smooth_[i] / kHistory;
    }
    for (int i = 0; i < kHistory; i++) smooth_[i] -= mean;
    const float power = Correlation(0);
    if (power < 1e-5f) {
      clarity_ *= 0.7f;
      return;
    }
    for (int lag = kShortest - 1; lag <= 4 * kLongest + 2; lag++) {
      correlation_[lag] = Correlation(lag) / power;
    }
    float best = 0;
    int best_lag = 0;
    float best_repeats = 0;
    for (int lag = kShortest; lag <= kLongest; lag++) {
      // A real beat also repeats after two and four beats; a syncopated
      // figure (three eighths, say) doesn't.
      const float twice = Near(2 * lag, 1);
      const float bar = Near(4 * lag, 2);
      // Tempos near 120 BPM are the likely ones; the present tempo keeps a
      // head start so it doesn't flip between half and double.
      const float octaves = std::log2(lag / 50.0f);
      const float repeats = (correlation_[lag] + twice + bar) / 3;
      float score =
          repeats * std::exp(-0.5f * octaves * octaves / (0.7f * 0.7f));
      if (period_ > 0 && std::fabs(lag - period_) < 0.06f * period_) {
        score *= 1.4f;
      }
      if (score > best) {
        best = score;
        best_lag = lag;
        best_repeats = repeats;
      }
    }
    if (best_lag == 0) {
      clarity_ *= 0.7f;
      return;
    }
    const float before = correlation_[best_lag - 1];
    const float at = correlation_[best_lag];
    const float after = correlation_[best_lag + 1];
    const float bend = before - 2 * at + after;
    const float shift =
        bend < -1e-6f ? std::clamp(0.5f * (before - after) / bend, -0.5f, 0.5f)
                      : 0.0f;
    period_ = best_lag + shift;
    clarity_ += 0.5f * (best_repeats - clarity_);
    for (int lag = 1; lag <= 2 * kLongest + 1; lag++) {
      const float off = kTightness * std::log(lag / period_);
      closeness_[lag] = std::exp(-0.5f * off * off);
    }
    // Follow the last 5 s again at this tempo: after a new song (or a wrong
    // first guess) the phase then doesn't stay stuck on the old one.
    for (int back = 499; back >= 0; back--) {
      const int hop = now_ - back;
      const float accent = onsets_[hop & kMask];
      scores_[hop & kMask] = back > 499 - kLongest
                                 ? accent
                                 : 0.1f * accent + 0.9f * BestBefore(hop);
    }
  }

  static constexpr float kStay = 0.3f;
  static constexpr float kTightness = 8.0f;

  int sample_rate_ = 44100;
  int hop_length_ = 441;
  float hop_seconds_ = 0.01f;
  float low_coefficient_ = 0;
  float high_coefficient_ = 0;
  float peak_decay_ = 0;
  float mean_alpha_ = 0;
  int count_ = 0;
  float low_a_ = 0;
  float low_b_ = 0;
  float middle_ = 0;
  float sum_[kBands] = {};
  float sum_full_ = 0;
  float full_peak_ = 0;
  float band_peak_[kBands] = {};
  float level_1_[kBands] = {};
  float level_2_[kBands] = {};
  float onset_mean_ = 0;
  float onset_variance_ = 0;
  float onsets_[kHistory] = {};
  float scores_[kHistory] = {};
  float smooth_[kHistory] = {};
  float correlation_[4 * kLongest + 3] = {};
  float closeness_[2 * kLongest + 2] = {};
  int now_ = 0;
  float period_ = 0;
  float clarity_ = 0;
  int until_beat_ = -1;
  int until_prediction_ = -1;
  bool due_ = false;
  bool announced_ = false;
  bool beat_ahead_ = false;
  float loudest_since_beat_ = 0;
  float usual_accent_ = 0.7f;
  int lead_hops_ = 0;
  float since_beat_ = 0;
  float last_strength_ = 0;
  int warmup_hops_ = 50;
  int quiet_hops_ = 0;
  float energy_ = 0;
};

}  // namespace rhythm

#endif  // RUNNER_RHYTHM_ANALYZER_H_
