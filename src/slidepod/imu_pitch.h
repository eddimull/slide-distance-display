#pragma once
/*
 * Pitch from the accelerometer on the slide (rev 0.2+). Plain C++, no
 * Arduino dependencies, so it runs on the host against recorded captures
 * (test/imu_pitch/).
 *
 * What a capture on the horn showed (tools/imu_capture.py, 2026-12-08):
 * playing gives 100-450 mg of vibration against ~3 mg at rest, on all three
 * axes, and YIN on any axis found every note (Bb2, F3, Bb3, a slur from 1st
 * to 6th). The tube vibrates mostly at the harmonics: on Bb2 the strongest
 * component was the 2nd or 3rd harmonic, never the fundamental, so the
 * period has to be found (YIN); picking the strongest frequency won't do.
 *
 * Per sample: each axis is high-passed (gravity and slide motion out), the
 * axis carrying the most vibration lately is picked, and that is upsampled
 * 4x (linear) into YIN. At 3.33 kHz an F5 period is under 5 samples and
 * YIN's integer lags would miss it; at 13.3 kHz it's ~19.
 *
 * The LSM6's clock is off by up to a few % (one pod: ~1.4% fast, ~24 cents),
 * so the caller measures the real sample rate against the ESP32's crystal
 * and sets rateHz; detect() scales the result by it.
 */

#include <math.h>

#include "pitch_yin.h"

class ImuPitch {
 public:
  static constexpr float kNominalRate = 3330.0f;   // LSM6 ODR setting
  static constexpr int kUp = 4;
  // 13.3 kHz after upsampling, 62 ms window (~2 periods of pedal C, C1).
  using Yin = PitchYinT<(int)kNominalRate * kUp, 832>;

  // The real sample rate, measured by the caller.
  float rateHz = kNominalRate;

  ImuPitch() {
    // mg after the filters. At rest ~3 mg; held notes measured 100-450 mg;
    // knocks and handling 7-30 mg (and not periodic, so YIN rejects most).
    yin_.minRms = 15.0f;
    // The tube rings mostly at the harmonics (see above), and on some notes
    // the 2nd harmonic is enough for YIN to take half the period: a B♭3
    // gliss on 2026-12-09 read 345-361 Hz for ~0.9 s around 172-182 Hz,
    // and the game lost holds on E♭3 and G♭3 to it.
    yin_.octaveCheck = true;
    // On the 2026-12-09 captures the errors had d' 0.012-0.15
    // at the short period; at 0.005 correct B♭3 and G4 started to halve.
    yin_.octaveMinD = 0.01f;
  }

  // One accelerometer sample, in mg.
  void push(float x, float y, float z) {
    const float in[3] = {x, y, z};
    if (!primed_) {   // start the high-pass at rest, not with a 1 g step
      for (int a = 0; a < 3; a++) prevIn_[a] = in[a];
      primed_ = true;
    }
    for (int a = 0; a < 3; a++) {
      // one-pole high-pass, ~20 Hz
      hp_[a] = kHpA * (hp_[a] + in[a] - prevIn_[a]);
      prevIn_[a] = in[a];
      energy_[a] += kEnergyA * (hp_[a] * hp_[a] - energy_[a]);
    }
    // Switch axis only when another carries clearly more (2x the energy), so
    // it doesn't flip back and forth between two near-equal axes.
    for (int a = 0; a < 3; a++)
      if (energy_[a] > 2 * energy_[axis_]) axis_ = a;
    const float cur = hp_[axis_];
    // On a switch, interpolate from this axis's last value, not the old axis's.
    const float prev = prevHp_[axis_];
    for (int k = 1; k <= kUp; k++) yin_.push(prev + (cur - prev) * k / kUp);
    for (int a = 0; a < 3; a++) prevHp_[a] = hp_[a];
  }

  // A played note holds its level, or grows; something knocked rings down.
  // A tap on the pod with the horn on a stand rang at ~156 Hz (and YIN
  // sometimes took half of it, ~78 Hz), halving every ~50 ms: 372, 131, 69,
  // 34 mg in 50 ms steps. Notes held flat (242, 237, 234, 246) until let go.
  // So no pitch while the level is under sustainRatio of the loudest window
  // in the last kPeakHops hops. On the 2026-12-08 captures (test/imu_pitch/)
  // 0.5 cut pitched tap/handling hops from 12 to 2, never delayed a note's
  // start, and ended short notes 20-100 ms early (the tube ringing after the
  // note stops). Stricter values cost note hops and blocked no more taps.
  float sustainRatio = 0.5f;
  static constexpr int kPeakHops = 6;   // 120 ms at a 20 ms hop

  // Fundamental in Hz, or 0 when nothing clear is sounding. Call every hop.
  float detect() {
    const float f = yin_.detect();
    const float r = yin_.rms();
    float peak = r;
    for (float h : recent_) peak = fmaxf(peak, h);
    recent_[recentAt_] = r;
    recentAt_ = (recentAt_ + 1) % kPeakHops;
    if (f <= 0 || r < sustainRatio * peak) {
      last_ = 0;
      return 0;
    }
    float out = f;
    // An octave up straight from the hop before, with the old period still
    // fitting: the 2nd harmonic took over for a moment, not a new note. On
    // the 2026-12-09 captures every real change of partial (slurs, octave
    // slurs) passed through 2-6 hops with no pitch, and every false octave
    // came straight from a pitched hop. Held for at most kOctaveHoldHops, so
    // a slur up an octave with no break still gets through.
    if (last_ > 0 && fabsf(1200 * log2f(f / (2 * last_))) < 60 &&
        yin_.fitAt(f / 2) < yin_.threshold && octaveHeld_ < kOctaveHoldHops) {
      out = f / 2;
      octaveHeld_++;
    } else {
      octaveHeld_ = 0;
    }
    last_ = out;
    return out * rateHz / kNominalRate;
  }
  static constexpr int kOctaveHoldHops = 15;   // 300 ms

  float rms() const { return yin_.rms(); }   // mg, the window just analysed
  int axis() const { return axis_; }         // 0 = X, 1 = Y, 2 = Z

 private:
  const float kHpA = expf(-2 * (float)M_PI * 20 / kNominalRate);
  // ~0.25 s averaging for the axis choice
  const float kEnergyA = 1 - expf(-1 / (0.25f * kNominalRate));

  Yin yin_;
  float hp_[3] = {}, prevIn_[3] = {}, prevHp_[3] = {}, energy_[3] = {};
  float recent_[kPeakHops] = {};   // window levels of the last hops, mg
  int recentAt_ = 0;
  int axis_ = 1;
  float last_ = 0;        // the last hop's pitch, nominal-rate Hz (0 = none)
  int octaveHeld_ = 0;    // hops in a row held down an octave
  bool primed_ = false;
};
