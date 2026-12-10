// Host-side test for src/slidepod/pitch_yin.h.
//   g++ -O2 -std=c++17 -I src/slidepod test/pitch_yin/test_pitch_yin.cpp -o /tmp/t && /tmp/t
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#include "pitch_yin.h"

static int failures = 0;
static const int kHop = PitchYin::kSampleRate / 50;  // 20 ms, matches firmware

// Brass-ish tone as a piezo on the slide might see it: weak fundamental,
// strongest energy in harmonics 2–4, rolling off above. Mid-rail bias,
// white noise, and slight vibrato.
static float brassSample(float f, int n, float amp, float noise) {
  static const float h[] = {0.35f, 1.0f, 0.9f, 0.7f, 0.45f, 0.3f, 0.2f, 0.1f};
  const float t = n / PitchYin::kSampleRate;
  // ±5¢ vibrato at 5.5 Hz, phase-integrated so the mean pitch stays f.
  const float vr = 5.5f, depth = 0.003f;
  const float phase =
      2 * M_PI * f * (t - depth / (2 * M_PI * vr) * cosf(2 * M_PI * vr * t));
  float s = 0;
  for (int k = 0; k < 8; k++) {
    if (f * (k + 1) > 0.45f * PitchYin::kSampleRate) break;  // RC kills it
    s += h[k] * sinf((k + 1) * phase + k);
  }
  const float r = ((float)rand() / RAND_MAX - 0.5f) * 2 * noise;
  return 2048 + amp * s + r;
}

static float centsOff(float got, float want) {
  return 1200 * log2f(got / want);
}

// Runs ~0.5 s of tone; checks every detection after the window has filled.
static void checkNote(const char* name, float f, float amp, float noise) {
  PitchYin yin;
  int n = 0, frames = 0, bad = 0, silent = 0;
  float worst = 0;
  for (int frame = 0; frame < 25; frame++) {
    for (int i = 0; i < kHop; i++) yin.push(brassSample(f, n++, amp, noise));
    const float got = yin.detect();
    if (frame < 4) continue;  // window + filter settling
    frames++;
    if (got == 0) { silent++; continue; }
    const float c = centsOff(got, f);
    if (fabsf(c) > fabsf(worst)) worst = c;
    if (fabsf(c) > 15) bad++;
  }
  const bool ok = bad == 0 && silent <= frames / 10;
  printf("%-5s %7.2f Hz  worst %+6.1f¢  misses %d/%d  wrong %d  %s\n", name, f,
         worst, silent, frames, bad, ok ? "ok" : "FAIL");
  if (!ok) failures++;
}

int main() {
  srand(1);
  // Range of a tenor trombone's normal playing: E2 (2nd partial, 7th pos)
  // up to F5; plus the pedals, B♭1 in 1st to E1 in 7th, and with the
  // trigger down to C1.
  checkNote("C1", 32.70f, 400, 20);
  checkNote("Db1", 34.65f, 400, 20);
  checkNote("D1", 36.71f, 400, 20);
  checkNote("Eb1", 38.89f, 400, 20);
  checkNote("E1", 41.20f, 400, 20);
  checkNote("F1", 43.65f, 400, 20);
  checkNote("G1", 49.00f, 400, 20);
  checkNote("Ab1", 51.91f, 400, 20);
  checkNote("Bb1", 58.27f, 400, 20);
  checkNote("E2", 82.41f, 400, 20);
  checkNote("Bb2", 116.54f, 400, 20);
  checkNote("F3", 174.61f, 400, 20);
  checkNote("Bb3", 233.08f, 400, 20);
  checkNote("D4", 293.66f, 400, 20);
  checkNote("F4", 349.23f, 400, 20);
  checkNote("Bb4", 466.16f, 400, 20);
  checkNote("F5", 698.46f, 400, 20);
  // Quiet and noisy: SNR ~ 6 dB on the strongest harmonic.
  checkNote("F3 lo", 174.61f, 60, 30);

  // Silence (bias + a little noise) must report 0.
  PitchYin yin;
  int n = 0, falsePitch = 0;
  for (int frame = 0; frame < 25; frame++) {
    for (int i = 0; i < kHop; i++)
      yin.push(2048 + ((float)rand() / RAND_MAX - 0.5f) * 6);
    (void)n;
    if (frame >= 4 && yin.detect() != 0) falsePitch++;
  }
  printf("silence: %d false detections  %s\n", falsePitch,
         falsePitch ? "FAIL" : "ok");
  if (falsePitch) failures++;

  // Octave check: the slide tube's vibration on some notes is mostly the 2nd
  // harmonic (B♭3 gliss around 175 Hz, 2026-12-09), and plain YIN takes half
  // the period. With octaveCheck it must read the note; a real octave up
  // (most energy at the fundamental) must stay up.
  {
    struct Case { const char* name; float f, h1, h3, want; bool check; };
    const Case cases[] = {
        {"F3, 2nd harmonic dominant, plain YIN", 174.61f, 0.12f, 0.03f, 349.23f, false},
        {"F3, 2nd harmonic dominant, octave check", 174.61f, 0.12f, 0.03f, 174.61f, true},
        {"F4 (a real octave), octave check", 349.23f, 1.0f, 0.3f, 349.23f, true},
        {"Bb2, octave check", 116.54f, 1.0f, 0.3f, 116.54f, true},
        // A pedal ringing at its harmonics reads an octave up without it.
        {"Bb1 pedal, 2nd harmonic dominant, octave check", 58.27f, 0.12f, 0.03f, 58.27f, true},
        {"E1 pedal, 2nd harmonic dominant, octave check", 41.20f, 0.12f, 0.03f, 41.20f, true},
        {"C1 pedal, 2nd harmonic dominant, octave check", 32.70f, 0.12f, 0.03f, 32.70f, true},
    };
    for (const Case& c : cases) {
      PitchYin y;
      y.octaveCheck = c.check;
      int m = 0, frames = 0, right = 0;
      for (int frame = 0; frame < 25; frame++) {
        for (int i = 0; i < kHop; i++, m++) {
          const float t = m / PitchYin::kSampleRate;
          const float w = 2 * (float)M_PI * c.f * t;
          const float r = ((float)rand() / RAND_MAX - 0.5f) * 2 * 10;
          y.push(2048 + 400 * (c.h1 * sinf(w) + sinf(2 * w + 1) + c.h3 * sinf(3 * w + 2)) + r);
        }
        const float got = y.detect();
        if (frame < 4) continue;
        frames++;
        if (got > 0 && fabsf(centsOff(got, c.want)) < 15) right++;
      }
      const bool ok = right >= frames - 1;
      printf("%-42s %d/%d at %.0f Hz  %s\n", c.name, right, frames, c.want, ok ? "ok" : "FAIL");
      if (!ok) failures++;
    }
  }

  // At the accelerometer's rate (13.32 kHz after 4x upsampling) a high
  // note's period is ~20 lags and falls between them; the octave check
  // must not take that for a poor fit and halve it (C5, E♭5 and 683 Hz did
  // before it compared the dips' interpolated bottoms). Every pitch from
  // C1 (pedal C) to B♭5 in ~9¢ steps, with the check on.
  {
    using ImuYin = PitchYinT<13320, 832>;  // ImuPitch::Yin
    int wrongPitches = 0, pitches = 0;
    for (float f = 32.70f; f <= 932.33f; f *= 1.005f) {
      pitches++;
      ImuYin y;
      y.minRms = 15;
      y.octaveCheck = true;
      y.octaveMinD = 0.01f;
      int wrong = 0;
      for (int m = 0, frame = 0; frame < 15; frame++) {
        for (int i = 0; i < 13320 / 50; i++, m++) {
          const float w = 2 * (float)M_PI * f * m / 13320.0f;
          y.push(300 * (sinf(w) + 0.5f * sinf(2 * w + 1) + 0.3f * sinf(3 * w + 2)));
        }
        const float got = y.detect();
        if (frame < 4) continue;
        if (!(got > 0 && fabsf(centsOff(got, f)) < 20)) wrong++;
      }
      if (wrong) {
        wrongPitches++;
        printf("  imu rate, octave check: %.1f Hz wrong in %d frames\n", f, wrong);
      }
    }
    printf("imu rate, octave check, C1-Bb5: %d of %d pitches wrong  %s\n", wrongPitches,
           pitches, wrongPitches ? "FAIL" : "ok");
    if (wrongPitches) failures++;
  }

  printf(failures ? "\n%d FAILED\n" : "\nall passed\n", failures);
  return failures ? 1 : 0;
}
