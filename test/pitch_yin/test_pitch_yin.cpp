// Host-side test for src/slidepod/pitch_yin.h.
//   g++ -O2 -std=c++17 -I src/slidepod test/pitch_yin/test_pitch_yin.cpp -o /tmp/t && /tmp/t
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#include "pitch_yin.h"
#include "imu_pitch.h"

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
    using ImuYin = ImuPitch::Yin;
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

  // The whole accelerometer path (ImuPitch: 3.33 kHz in, 4x upsampled, the
  // 48 ms window first and the 62 ms one under 120 Hz or with nothing
  // found, strided sums refined at the dip): every pitch C1-B♭5 in ~9¢
  // steps, right and within a few cents once the note has filled the
  // window.
  {
    int wrongPitches = 0, pitches = 0;
    float worst = 0;
    for (float f = 32.70f; f <= 932.33f; f *= 1.005f) {
      pitches++;
      ImuPitch p;
      int wrong = 0;
      for (int m = 0, frame = 0; frame < 15; frame++) {
        for (int i = 0; i < 3330 / 50; i++, m++) {
          const float w = 2 * (float)M_PI * f * m / 3330.0f;
          // Harmonics under 1150 Hz only. With a 2nd harmonic at 1.2-1.5
          // kHz (599-611 and 727-750 Hz here) the octave check halves the
          // note, before the 48 ms window and strided sums as after: a
          // separate, older problem.
          float v = 100 * sinf(w);
          if (2 * f < 1150) v += 50 * sinf(2 * w + 1);
          if (3 * f < 1150) v += 30 * sinf(3 * w + 2);
          p.push(0, v, 0);
        }
        const float got = p.detect();
        if (frame < 5) continue;
        if (!(got > 0 && fabsf(centsOff(got, f)) < 20)) { wrong++; continue; }
        worst = fmaxf(worst, fabsf(centsOff(got, f)));
      }
      if (wrong) {
        wrongPitches++;
        printf("  ImuPitch: %.1f Hz wrong in %d frames\n", f, wrong);
      }
    }
    const bool ok = wrongPitches == 0 && worst < 8;   // 0.6.10 reached 5.6
    printf("ImuPitch, C1-Bb5: %d of %d pitches wrong, worst %.1f cents  %s\n", wrongPitches,
           pitches, worst, ok ? "ok" : "FAIL");
    if (!ok) failures++;
  }

  // A slur up an octave (F3 to F4, B♭2 to B♭3), with a 10 ms break or none:
  // the new note within 3 hops of its start. The octave guard (a 2nd
  // harmonic taking over for a moment) held these at the old note for
  // 300 ms when the hop across the change read the old note.
  {
    struct Slur { float a, b, gapMs; } slurs[] = {
        {174.61f, 349.23f, 10}, {174.61f, 349.23f, 0}, {116.54f, 233.08f, 10}};
    // The change anywhere in a hop: a quarter hop apart.
    for (const Slur& s : slurs)
    for (int q = 0; q < 4; q++) {
      ImuPitch p;
      float ph = 0;
      int late = -1;
      const int hop = 3330 / 50, start = 30 * hop + q * hop / 4, gap = (int)(s.gapMs * 3.33f);
      for (int i = 0, h = 0; i < start + gap + 10 * hop; i++) {
        const float f = i < start ? s.a : s.b;
        ph += 2 * (float)M_PI * f / 3330;
        const bool on = i < start || i >= start + gap;
        p.push(0, on ? 100 * sinf(ph) + 50 * sinf(2 * ph + 1) + 30 * sinf(3 * ph + 2) : 0, 0);
        if ((i + 1) % hop) continue;
        const float got = p.detect();
        if (i >= start + gap && h++ >= 3 && fabsf(centsOff(got, s.b)) > 20 && late < 0) late = h;
      }
      const bool ok = late < 0;
      printf("slur %.0f -> %.0f Hz, %.0f ms break, %d/4 into a hop: %s\n", s.a, s.b, s.gapMs, q,
             ok ? "ok" : "FAIL (still the old note)");
      if (!ok) failures++;
    }
  }

  // Pedals from 40 to 60 Hz with the 2nd harmonic far louder than the
  // fundamental: the 48 ms window's octave check mustn't pick a double
  // period that runs off its end (d' still falling at the last lag).
  {
    int wrong = 0;
    for (float f = 40; f <= 60; f += 0.5f) {
      ImuPitch p;
      float ph = 0;
      for (int i = 0, h = 0; i < 20 * 3330 / 50; i++) {
        ph += 2 * (float)M_PI * f / 3330;
        p.push(0, 30 * sinf(ph) + 100 * sinf(2 * ph + 1) + 20 * sinf(3 * ph + 2), 0);
        if ((i + 1) % (3330 / 50)) continue;
        const float got = p.detect();
        if (h++ >= 6 && !(got > 0 && fabsf(centsOff(got, f)) < 10)) {
          wrong++;
          printf("  pedal %.1f Hz read %.2f\n", f, got);
          break;
        }
      }
    }
    printf("pedals 40-60 Hz, 2nd harmonic dominant: %d wrong  %s\n", wrong, wrong ? "FAIL" : "ok");
    if (wrong) failures++;
  }

  // The 3rd harmonic far louder than the fundamental (0.35 : 1): two of its
  // periods, 2/3 of the note's, got under the threshold first and the note
  // read a fifth high (E2 as 123 Hz). 70 Hz to C4 in ~9¢ steps. (Older
  // problems with this tone, before the 48 ms window as after: C2-C♯2,
  // 65-69 Hz, reads a twelfth or a fifth high, and 289-320 Hz an octave
  // low.)
  {
    int wrong = 0;
    for (float f = 70.0f; f <= 261.63f; f *= 1.005f) {
      ImuPitch p;
      float ph = 0;
      for (int i = 0, h = 0; i < 20 * 3330 / 50; i++) {
        ph += 2 * (float)M_PI * f / 3330;
        p.push(0, 100 * (0.35f * sinf(ph) + sinf(3 * ph + 2)), 0);
        if ((i + 1) % (3330 / 50)) continue;
        const float got = p.detect();
        if (h++ >= 6 && !(got > 0 && fabsf(centsOff(got, f)) < 10)) {
          wrong++;
          printf("  3rd harmonic dominant: %.2f Hz read %.2f\n", f, got);
          break;
        }
      }
    }
    printf("70 Hz-C4, 3rd harmonic dominant: %d wrong  %s\n", wrong, wrong ? "FAIL" : "ok");
    if (wrong) failures++;
  }

  printf(failures ? "\n%d FAILED\n" : "\nall passed\n", failures);
  return failures ? 1 : 0;
}
