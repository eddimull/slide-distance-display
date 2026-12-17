#pragma once
/*
 * YIN pitch detector (de Cheveigné & Kawahara, 2002), sized for a trombone
 * piezo pickup. Plain C++, no Arduino dependencies, so it can be unit-tested
 * on the host (test/pitch_yin/).
 *
 * Feed samples with push(); call detect() once per hop. The caller owns
 * timing: on hardware that's the ADC DMA task, ~every 20 ms.
 */

#include <math.h>
#include <stdint.h>
#include <string.h>

// RateHz: the rate samples are pushed at. Keep it around 13 kHz or more: at
// 8 kHz an F5 period is only ~11 samples, and YIN's integer-lag difference
// function misses it and lands an octave low.
// Window: samples analysed per detect(); 60 ms is ~2 periods of pedal C
// (C1, 33 Hz). At 48 ms it read C1 a minor third up now and then.
// MaxStride: at a lag of tau the difference function sums every
// (tau / 32)-th sample of the window, up to every MaxStride-th (every lag
// is still tried). Input upsampled by interpolation (the accelerometer's,
// 4x) holds no more than every 4th sample says, and the long lags (low
// notes) were most of the time: 9 ms of every 20 ms hop on the pod for the
// 62 ms window. Short lags (high notes) sum every sample: summing every
// 4th there read a B♭5 an octave low.
template <int RateHz, int Window, int MaxStride = 1>
class PitchYinT {
 public:
  static constexpr float kSampleRate = (float)RateHz;
  static constexpr float kMinHz = 30.0f;    // below pedal C (C1, 33 Hz: T6 with F)
  static constexpr float kMaxHz = 1000.0f;  // well above a high Bb5 (932 Hz)
  static constexpr int kWindow = Window;
  static constexpr int kTauMin = (int)(kSampleRate / kMaxHz);
  static constexpr int kTauMax = (int)(kSampleRate / kMinHz);
  static constexpr int kIntegrate = kWindow - kTauMax;

  // Absolute YIN threshold: lower = stricter about periodicity.
  float threshold = 0.15f;
  // Below this RMS (in the input's units, after DC removal) the horn isn't
  // sounding and we report 0. 8 suits the piezo's ADC counts.
  float minRms = 8.0f;

  // Octave-up check (off unless set). YIN takes the first period that fits
  // well enough, and where the 2nd harmonic dominates, half the period fits
  // well enough: the note reads an octave up. Then the full period fits far
  // better. So when the period found fits only moderately (d' above
  // octaveMinD) and twice it fits octaveRatio times better or more, and that
  // is still a playable note (octaveMinHz and up: the pedals, down to C1
  // with the trigger, ring mostly at their harmonics), the longer one is
  // taken.
  // A real octave up fits the short period about as well as the long one.
  bool octaveCheck = false;
  float octaveMinD = 0.02f;
  float octaveRatio = 0.25f;
  float octaveMinHz = 30.0f;

  /// Add one sample (piezo: raw ADC, 0–4095, mid-rail ≈ 2048).
  void push(float raw) {
    // One-pole high-pass (~20 Hz) removes the mid-rail bias and drift,
    // one-pole low-pass (~1.2 kHz) knocks down hiss and upper harmonics
    // that otherwise tempt YIN toward octave-up errors.
    const float hp = kHpA * (hpPrevOut_ + raw - hpPrevIn_);
    hpPrevIn_ = raw;
    hpPrevOut_ = hp;
    lp_ += kLpA * (hp - lp_);
    buf_[head_] = lp_;
    head_ = (head_ + 1) % kWindow;
    if (filled_ < kWindow) filled_++;
  }

  /// Returns the fundamental in Hz, or 0 if there's no clear pitch.
  /// Also sets rms() for the window that was analysed.
  float detect() { return detect(kWindow, kMinHz); }

  /// The same on only the newest [window] samples (up to kWindow), looking
  /// no lower than [minHz] (kMinHz or higher). A shorter window answers
  /// sooner after a change of note, since the old note leaves it sooner,
  /// but needs ~2 periods of the lowest note in it.
  float detect(int window, float minHz) {
    if (window > kWindow) window = kWindow;
    if (minHz < kMinHz) minHz = kMinHz;
    if (filled_ < window) return 0;
    const int tauMax = (int)(kSampleRate / minHz);
    const int integrate = window - tauMax;
    if (integrate <= 0) return 0;

    // Unroll the newest [window] samples of the ring buffer in order.
    const int start = head_ + kWindow - window;
    for (int i = 0; i < window; i++) win_[i] = buf_[(start + i) % kWindow];

    float sumSq = 0;
    for (int i = 0; i < window; i++) sumSq += win_[i] * win_[i];
    rms_ = sqrtf(sumSq / window);
    if (rms_ < minRms) return 0;
    // Only now: d' is about to be filled to this lag. Set before a quiet
    // window returned, fitAt() would read the lags past the last window's
    // from an older hop.
    tauMax_ = tauMax;

    // Step 2–3: difference function, cumulative-mean normalised.
    d_[0] = 1.0f;
    float running = 0;
    for (int tau = 1; tau <= tauMax; tau++) {
      int stride = tau / 32;
      if (stride < 1) stride = 1;
      if (stride > MaxStride) stride = MaxStride;
      float sum = 0;
      for (int i = 0; i < integrate; i += stride) {
        const float delta = win_[i] - win_[i + tau];
        sum += delta * delta;
      }
      sum *= stride;   // as if every sample had been summed
      running += sum;
      cum_[tau] = running;
      d_[tau] = running > 0 ? sum * tau / running : 1.0f;
    }

    // Step 4: first dip under the threshold, then walk to its bottom.
    int tau = -1;
    for (int t = kTauMin; t < tauMax_; t++) {
      if (d_[t] < threshold) {
        while (t + 1 < tauMax_ && d_[t + 1] < d_[t]) t++;
        tau = t;
        break;
      }
    }
    // Still falling at the last lag: the period is longer than this window
    // looks (the 48 ms one under a pedal), not here.
    if (tau < 0 || (tau == tauMax_ - 1 && d_[tauMax_] < d_[tau])) return 0;

    // The dips' bottoms are compared where they really are, between lags:
    // a high note's period is only ~20 lags (683 Hz: 19.5), and its d' at
    // the nearest whole lag reads several times its true depth, against a
    // double period that happens to land on a whole lag (C5, E♭5 halved).
    const float d1 = dipFloor(tau);
    if (octaveCheck && d1 > octaveMinD) {
      const int lo = (int)(tau * 1.9f), hi = (int)(tau * 2.1f) + 1;
      int t2 = -1;
      for (int t = lo; t <= hi && t < tauMax_; t++)
        if (t2 < 0 || d_[t] < d_[t2]) t2 = t;
      // Not where d' is still falling at the last lag: the double period
      // is longer than this window looks (as in step 4).
      if (t2 == tauMax_ - 1 && d_[tauMax_] < d_[t2]) t2 = -1;
      if (t2 > 0 && dipFloor(t2) < octaveRatio * d1 && kSampleRate / t2 >= octaveMinHz) {
        tau = t2;
      } else {
        // The same at 1.5 periods: with the 3rd harmonic far louder than
        // the fundamental, a dip at 2/3 of the period (two of its periods)
        // gets under the threshold first, and the note reads a fifth high.
        // (Looking at 3 periods too, for one of its periods, read notes
        // near 900 Hz and some at 65 Hz wrong.)
        const int lo3 = (int)(tau * 1.45f), hi3 = (int)(tau * 1.55f) + 1;
        int t3 = -1;
        for (int t = lo3; t <= hi3 && t < tauMax_; t++)
          if (t3 < 0 || d_[t] < d_[t3]) t3 = t;
        if (t3 > 0 && dipFloor(t3) < octaveRatio * d1 && kSampleRate / t3 >= octaveMinHz)
          tau = t3;
      }
    }

    // Summed every few samples, d' ripples from lag to lag (on
    // interpolated input, lags in step with the original samples compare
    // originals with originals), which put pedals' readings 3-5 cents out.
    // So around the dip it's summed again in full, and its bottom found
    // there.
    if (MaxStride > 1 && tau / 32 > 1) {
      const int lo = tau - 2 > 1 ? tau - 2 : 1;
      const int hi = tau + 2 < tauMax_ ? tau + 2 : tauMax_;
      for (int t = lo; t <= hi; t++) {
        float sum = 0;
        for (int i = 0; i < integrate; i++) {
          const float delta = win_[i] - win_[i + t];
          sum += delta * delta;
        }
        d_[t] = cum_[t] > 0 ? sum * t / cum_[t] : 1.0f;
      }
      for (int t = lo; t <= hi; t++)
        if (d_[t] < d_[tau]) tau = t;
    }
    // Moved to the window's last lags by the checks above: as in step 4, a
    // dip there can't be told from one past the window.
    if (tau >= tauMax_ - 1) return 0;

    // Step 5: parabolic interpolation for sub-sample period.
    float betterTau = (float)tau;
    if (tau > kTauMin && tau < tauMax_) {
      const float s0 = d_[tau - 1], s1 = d_[tau], s2 = d_[tau + 1];
      const float denom = s0 - 2 * s1 + s2;
      if (fabsf(denom) > 1e-9f) betterTau += 0.5f * (s0 - s2) / denom;
    }
    return kSampleRate / betterTau;
  }

  float rms() const { return rms_; }

  /// The bottom of the dip at lag [t], interpolated between lags (the
  /// parabola through t-1, t, t+1): d' at a whole lag overstates the depth
  /// when the period falls between lags.
  float dipFloor(int t) const {
    if (t <= kTauMin || t >= tauMax_) return d_[t];
    const float s0 = d_[t - 1], s1 = d_[t], s2 = d_[t + 1];
    const float denom = s0 - 2 * s1 + s2;
    if (denom <= 1e-9f) return s1;   // not a dip's bottom
    return fmaxf(0.0f, s1 - (s0 - s2) * (s0 - s2) / (8 * denom));
  }

  /// How well the last window fits a period of [hz] (YIN's d', the best
  /// within ±5% of it; lower is better, under [threshold] counts as a
  /// pitch). 1 when there's no such lag or nothing was analysed.
  float fitAt(float hz) const {
    if (hz <= 0) return 1.0f;
    const float c = kSampleRate / hz;
    int lo = (int)(c * 0.95f), hi = (int)(c * 1.05f) + 1;
    if (lo < kTauMin) lo = kTauMin;
    if (hi > tauMax_) hi = tauMax_;
    float best = 1.0f;
    for (int t = lo; t <= hi; t++) best = fminf(best, d_[t]);
    return best;
  }

 private:
  // RC constants for the one-pole filters at kSampleRate.
  const float kHpA = expf(-2 * (float)M_PI * 20 / kSampleRate);
  const float kLpA = 1 - expf(-2 * (float)M_PI * 1200 / kSampleRate);

  float buf_[kWindow] = {};
  float win_[kWindow] = {};
  float d_[kTauMax + 1] = {};
  float cum_[kTauMax + 1] = {};   // the difference function summed to each lag
  int head_ = 0;
  int filled_ = 0;
  float hpPrevIn_ = 0, hpPrevOut_ = 0, lp_ = 0;
  float rms_ = 0;
  int tauMax_ = kTauMax;   // the longest lag the last detect() looked at
};

// The piezo pickup's detector (rev 0.1): 16 kHz ADC, 48 ms window.
using PitchYin = PitchYinT<16000, 960>;
