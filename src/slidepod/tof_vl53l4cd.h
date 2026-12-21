// VL53L4CD backend (found at boot by the default build, or forced with -D SLIDEPOD_TOF_L4CD).
//
// The VL53L4CD is ST's short-range part (up to ~1.3 m), tuned for accuracy
// under 1 m. 18 degree field of view, fixed: the ULD driver has no ROI and
// no distance modes, so only the timing budget changes along the slide.
// (The VL53L1X's full view is 27 degrees; its far-mode 6x6 ROI is narrower
// than this part's whole view.)
//
// Timing: continuous back-to-back ranging (inter-measurement 0), with the
// budget switched by distance, as the VL53L1X backend switches modes. A
// held-still sweep on a rev 0.2 pod (slidepod-rev2-tofsweep, 2026-12-08):
//
//              signal    10 ms (~103/s)   20 ms (~52/s)   33 ms (~31/s)
//   1st  52 mm  7500 kcps   sd 3 mm          2 mm            2 mm
//   4th 343 mm  3000        12               7               6
//   6th 570 mm   950        50-60            35              25
//   7th 660 mm  600-1700    40-115           25-65           25
//
// Near, the return is strong and 10 ms gives ~100 readings/s at a few mm.
// Far, the crossbar is a weak return, each reading's noise grows as the
// budget shrinks, and 33 ms gives ~31/s at ~25 mm. The switch points stay
// apart (out past 500, back under 450) so the budget can't flap. Override
// with -D TOF_L4CD_NEAR_MS / TOF_L4CD_FAR_MS (10..200).
//
// Range status: ST's ULD (and the Pololu driver, which maps to it) reports
// 1 (sigma above threshold) and 2 (signal below threshold) as warnings, not
// failures. At 6th-7th most readings come back as 1 or 2 (status 0 was
// 4-14% at 20 ms), and they land on the same distance as the status 0 ones
// (medians within ~10 mm). Taking only 0 left the pod reporting "no
// reading" ~90% of the time out there, so 0, 1 and 2 count as readings.
// The rest (wrap-around, phase out of range, hardware) don't.
#pragma once

#include <VL53L4CD.h>

#define TOF_NAME "VL53L4CD"

#ifndef TOF_L4CD_NEAR_MS
  #define TOF_L4CD_NEAR_MS 10
#endif
#ifndef TOF_L4CD_FAR_MS
  #define TOF_L4CD_FAR_MS 33
#endif

VL53L4CD tof;
static bool tof_valid = false;
static uint8_t tof_status = 0;   // last VL53L4CD range status (0 = valid)
static bool tof_far = false;
static constexpr uint16_t TOF_FAR_ABOVE_MM = 500;
static constexpr uint16_t TOF_NEAR_BELOW_MM = 450;

// Readings alternate. Held still between 4th and 5th (~415 mm) on a rev 0.2
// pod, they went 440, 385, 440, 385, ... every other reading, at both a 10
// and a 20 ms budget (2026-12-08): ~55 mm apart, sd 29 mm. The sensor sees
// two surfaces there (its 18 degree view can't be narrowed) and its
// alternating ranging phases weigh them differently. At 1st and 4th it
// didn't (sd 2-6 mm). Each reading reported is the mean of it and the one
// before, which cancels the alternation (sd 29 -> 8 mm on that hold) for
// ~half a reading of lag (5 ms near).
static uint16_t tof_prev_mm = 0;
static bool tof_prev_ok = false;

// A reading takes one budget (10 or 33 ms). Waiting longer than this means
// the sensor has stopped: until 0.6.12 the wait was 500 ms and nothing
// restarted it, so the pod sent one packet every half second, the pitch
// with it, for as long as it stayed stopped (2 s at 3rd, 2026-12-20).
// Now a timeout restarts ranging, and the pitch keeps coming meanwhile.
// At least 100 ms, and a longer budget built in (up to 200) with room.
static constexpr uint16_t TOF_L4CD_MAX_BUDGET_MS =
    TOF_L4CD_FAR_MS > TOF_L4CD_NEAR_MS ? TOF_L4CD_FAR_MS : TOF_L4CD_NEAR_MS;
static constexpr uint16_t TOF_L4CD_TIMEOUT_MS =
    TOF_L4CD_MAX_BUDGET_MS + 50 > 100 ? TOF_L4CD_MAX_BUDGET_MS + 50 : 100;
static uint32_t tof_timeouts = 0;

// When the last reading was taken (millis()): the middle of its budget,
// and with the mean of two (below) the middle of both. Stamped as it's
// read, before a budget change.
static uint32_t tof_taken = 0;
static uint32_t tof_taken_ms() { return tof_taken; }

static bool tof_init() {
  tof.setTimeout(TOF_L4CD_TIMEOUT_MS);
  return tof.init();
}
static void tof_set_far(bool far) {
  tof.stopContinuous();
  tof.setRangeTiming(far ? TOF_L4CD_FAR_MS : TOF_L4CD_NEAR_MS, 0);
  tof.startContinuous();
  tof_far = far;
  tof_prev_ok = false;   // don't average across the budget change
  Serial.printf("# tof %s: %u ms budget\n", far ? "far" : "near",
                (unsigned)(far ? TOF_L4CD_FAR_MS : TOF_L4CD_NEAR_MS));
}
static void tof_start() {
  tof_set_far(false);
}
// Stop ranging: the sensor drops to software standby. XSHUT is left alone
// (its pull-up keeps it high), as for the VL53L1X.
static void tof_stop() {
  tof.stopContinuous();
}
static uint16_t tof_read() {
  const uint16_t raw = tof.read();
  const uint32_t readAt = millis();
  const bool timedOut = tof.timeoutOccurred();
  tof_status = timedOut ? 255 : tof.ranging_data.range_status;
  tof_valid = tof_status <= 2;
  if (timedOut) {
    // Stopped: start it again (a few readings to log, then every 50th).
    if (++tof_timeouts <= 5 || tof_timeouts % 50 == 0)
      Serial.printf("# tof timeout (%lu): restarting ranging\n",
                    (unsigned long)tof_timeouts);
    tof_taken = readAt;
    tof_set_far(tof_far);
    return raw;
  }
  const uint16_t budget = tof_far ? TOF_L4CD_FAR_MS : TOF_L4CD_NEAR_MS;
  const bool averaged = tof_valid && tof_prev_ok;
  tof_taken = readAt - (averaged ? budget : budget / 2);
  const uint16_t mm = averaged ? (raw + tof_prev_mm + 1) / 2 : raw;
  tof_prev_mm = raw;
  tof_prev_ok = tof_valid;
  // Switch on readings; this one is still reported as is.
  if (tof_valid) {
    if (!tof_far && mm > TOF_FAR_ABOVE_MM) tof_set_far(true);
    else if (tof_far && mm < TOF_NEAR_BELOW_MM) tof_set_far(false);
  }
  return mm;
}
static bool tof_ok() { return tof_valid; }
static unsigned tof_status_code() { return tof_status; }
static const char *tof_mode_name() { return tof_far ? "far" : "near"; }

#ifdef SLIDEPOD_TOF_SWEEP
// Test build: hold the slide still and this cycles through timing budgets,
// ~6 s each, logging the reading rate and how each budget reads. Status 2
// ("signal below threshold") is a warning in ST's ULD, not a failed range,
// so its readings are reported separately to see whether they're usable.
// Not for release.
static const uint8_t kSweepBudgets[] = {10, 15, 20, 33, 50};
static void tof_sweep() {
  static int cfg = -1;
  static uint32_t since = 0;
  static uint16_t ok[400], warn[400], sig[400];
  static int nOk = 0, nWarn = 0, nSig = 0, total = 0, cOk = 0, cWarn = 0;   // n* stored (max 400), c* counted
  static uint16_t codes[16], timeouts, unknown;
  auto sort = [](uint16_t *v, int n) {
    for (int i = 1; i < n; i++)
      for (int j = i; j > 0 && v[j - 1] > v[j]; j--) { uint16_t t = v[j]; v[j] = v[j - 1]; v[j - 1] = t; }
  };
  auto sd = [](const uint16_t *v, int n) {
    double m = 0, s = 0;
    for (int i = 0; i < n; i++) m += v[i];
    if (!n) return 0.0;
    m /= n;
    for (int i = 0; i < n; i++) s += (v[i] - m) * (v[i] - m);
    return sqrt(s / n);
  };
  auto report = [&]() {
    if (cfg < 0 || !total) return;
    const float secs = (millis() - since) / 1000.0f;
    sort(ok, nOk); sort(warn, nWarn); sort(sig, nSig);
    Serial.printf("SWEEP %2u ms | %5.1f/s | valid %3d%% median %4u sd %5.1f | s2 %3d%% median %4u sd %5.1f | signal kcps %u | other:",
        kSweepBudgets[cfg], total / secs,
        100 * cOk / total, nOk ? ok[nOk / 2] : 0, sd(ok, nOk),
        100 * cWarn / total, nWarn ? warn[nWarn / 2] : 0, sd(warn, nWarn),
        nSig ? sig[nSig / 2] : 0);
    for (int c = 0; c < 16; c++) if (codes[c] && c != 0 && c != 2) Serial.printf(" s%d x%u", c, codes[c]);
    if (timeouts) Serial.printf(" timeout x%u", timeouts);
    if (unknown) Serial.printf(" unmapped x%u", unknown);
    Serial.println();
  };
  if (cfg < 0 || millis() - since > 6000) {
    report();
    cfg = (cfg + 1) % (int)sizeof kSweepBudgets;
    if (cfg == 0) Serial.println("SWEEP ---- round ----");
    tof.stopContinuous();
    tof.setRangeTiming(kSweepBudgets[cfg], 0);
    tof.startContinuous();
    tof.read(); tof.read();   // let it settle
    since = millis();
    nOk = nWarn = nSig = total = cOk = cWarn = 0;
    memset(codes, 0, sizeof codes);
    timeouts = unknown = 0;
  }
  const uint16_t mm = tof.read();
  const bool to = tof.timeoutOccurred();
  const uint8_t st = to ? 254 : tof.ranging_data.range_status;
  total++;
  if (to) timeouts++;
  else if (st < 16) codes[st]++;
  else unknown++;   // a raw status the driver doesn't map (255)
  if (st == 0) cOk++;
  if (st == 2) cWarn++;
  if (st == 0 && nOk < 400) ok[nOk++] = mm;
  if (st == 2 && nWarn < 400) warn[nWarn++] = mm;
  if (nSig < 400) sig[nSig++] = tof.ranging_data.signal_rate_kcps;
}
#endif
