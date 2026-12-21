// VL53L1X backend (rev 0.1 boards and some rev 0.2 boards).
// Included by main.cpp; see tof_select.h for the tof_* interface.
#pragma once

#define TOF_NAME "VL53L1X"

  // Real hardware: VL53L1X, switching mode with distance.
  //
  // Near (slide in, < 500 mm): Short mode, 4x8 ROI, 15 ms
  // timing budget, 19 ms inter-measurement period -> a reading every
  // ~17.6 ms (the sensor's clock runs ~7.5% fast). The period needs ~4 ms
  // of headroom over the budget: with both at 20 ms it skipped every other
  // slot (37 ms), and 15/18 did the same at close range. Measured noise
  // with the old 16x16 view: ~2 mm mid-slide, ~11 mm at 1st (4x8: 0-2 mm
  // held in 1st).
  //
  // The ROI is 4 wide x 8 tall (of 16x16 SPADs) so the sensor sees only
  // the narrow slide brace. With the full 16x16 view it saw a second
  // surface too and flipped between the two every other reading (194/232
  // mm held still at 3rd, 0/15 mm in 1st; 2026-11-20). Held still at 3rd:
  // 4x4-4x10 all steady (sd ~1.8 mm); from 4x12 up the second surface
  // creeps back in. 4x8 tracked a full 1st-7th gliss with no flipping.
  //
  // Far (past 500 mm): the slide crossbar is a weak return out there and
  // Short mode often loses it to the player's hand or the room. Medium mode
  // is more sensitive, and a 6x6 ROI (about half the field of view) keeps
  // more of the hand and room out. Medium needs a 33 ms budget; 37 ms
  // period skipped every other slot, 39 ms didn't; 41 ms -> ~26 readings/s.
  //
  // With the old 16x16 near view Medium read ~35 mm further than Short at
  // 5th (likely the second surface, see above). With 4x8 the readings run
  // straight across every switch, out and back, no step beyond the motion
  // (slow passes, 2026-11-20). The switch points stay apart (out at 500,
  // back at 450) so noise at the boundary can't make the modes flap.
  #include <VL53L1X.h>
  VL53L1X tof;
  static constexpr uint16_t TOF_FAR_ABOVE_MM = 500;
  static constexpr uint16_t TOF_NEAR_BELOW_MM = 450;
  static constexpr uint8_t TOF_ROI_CENTRE = 199;  // optical centre (col 8, row 8)
  static bool tof_far = false;
  static bool tof_valid = false;
  static uint8_t tof_status = 0;   // last VL53L1X::RangeStatus
  static uint8_t tof_misses = 0;   // invalid readings in a row

  // The switch back to near used to need a valid reading under 450 mm, but
  // with the slide closed Medium can fail every reading, so the pod stuck in
  // far mode reporting nothing (45 s with the slide in 1st, 2026-11-20).
  // After this many misses in a row in far mode (~330 ms), go back to
  // near. Only that way: near rarely fails, and swapping on its misses too
  // made the modes flap every ~0.5 s around 6th-7th (2026-11-20 capture).
  static constexpr uint8_t TOF_MISSES_TO_NEAR = 8;

  // And the other way: Short with the narrow 4x8 view can't see the slide
  // past ~550 mm, so near mode never got the valid reading over 500 mm it
  // needed to switch to far, and the pod sat in near reporting nothing at
  // 7th (about half the readings, 2026-11-24). Medium 6x6 reads 7th 100%
  // (622 mm, sd 4.6, in a held-still sweep of the far settings). So after
  // this many misses in a row in near mode (~80 ms), try far.
  static constexpr uint8_t TOF_MISSES_TO_FAR = 4;

  // The first readings after a mode change are often invalid while the
  // sensor settles. Counted as misses, they switched straight back, and
  // the pod flapped near/far missing most readings at 6th-7th
  // (2026-11-24). They aren't counted.
  static constexpr uint8_t TOF_SETTLE = 3;
  static uint8_t tof_settling = 0;

  // The library calibrates on the first reading after ranging starts and
  // keeps it. Far mode starts the moment the slide passes 500 mm, often
  // still moving, and then missed ~45% at 6th-7th (WrapTargetFail) where a
  // start with the slide held still read ~100% (2026-11-24). So when far
  // misses with the slide last seen far out, start far again (a fresh
  // calibration) rather than dropping to near, which can't see it there.
  static uint16_t tof_last_mm = 0;

  // Misses interleaved with good readings (about half, at 6th) never made
  // 8 in a row, so the restart waited ~3 s. So far mode also restarts when
  // TOF_FAR_RECAL_MISSES of the last 16 readings missed, and once
  // TOF_FAR_RECAL_MS after it starts, when the slide has mostly stopped.
  static constexpr uint8_t TOF_FAR_RECAL_MISSES = 6;
  static constexpr uint32_t TOF_FAR_RECAL_MS = 250;
  static uint16_t tof_recent = 0;      // last 16 far readings, 1 = miss
  static uint32_t tof_far_since = 0;   // when far mode was started from near
  static bool tof_far_recal_done = false;

  static bool tof_init() {
    tof.setTimeout(500);
    return tof.init();
  }
  static void tof_set_far(bool far) {
    tof.stopContinuous();
    if (far) {
      tof.setDistanceMode(VL53L1X::Medium);
      tof.setMeasurementTimingBudget(33000);
      tof.setROISize(6, 6);
      tof.setROICenter(TOF_ROI_CENTRE);
      tof.startContinuous(41);
    } else {
      tof.setDistanceMode(VL53L1X::Short);
      tof.setMeasurementTimingBudget(15000);
      tof.setROISize(4, 8);
      tof.setROICenter(TOF_ROI_CENTRE);
      tof.startContinuous(19);
    }
    if (far && !tof_far) {
      tof_far_since = millis();
      tof_far_recal_done = false;
    }
    tof_far = far;
    tof_misses = 0;
    tof_settling = TOF_SETTLE;
    tof_recent = 0;
    Serial.printf("# tof %s\n", far ? "far: Medium 6x6" : "near: Short 4x8");
  }
  static void tof_start() {
    tof_set_far(false);
  }
  // Stop ranging: the sensor drops to software standby (a few µA). XSHUT is
  // left alone: its 10k pull-up keeps it high (held low, it would sink
  // ~330 µA through the pull-up).
  static void tof_stop() {
    tof.stopContinuous();
  }
  // When the last reading was taken (millis()): the middle of its budget
  // (Short 15 ms, Medium 33 ms), stamped before a mode switch can change
  // which budget that is.
  static uint32_t tof_taken = 0;
  static uint32_t tof_taken_ms() { return tof_taken; }

  static uint16_t tof_read() {
    const uint16_t mm = tof.read();
    tof_taken = millis() - (tof_far ? 17 : 8);
    tof_status = tof.ranging_data.range_status;
    tof_valid = tof_status == VL53L1X::RangeValid;
    if (tof_settling) {
      tof_settling--;
    } else if (tof_far) {
      tof_recent = (tof_recent << 1) | (tof_valid ? 0 : 1);
    }
    // Switch on valid readings; this one is still reported as is.
    if (tof_valid) {
      tof_misses = 0;
      tof_last_mm = mm;
      if (!tof_far && mm > TOF_FAR_ABOVE_MM) tof_set_far(true);
      else if (tof_far && mm < TOF_NEAR_BELOW_MM) tof_set_far(false);
    }
    // Far: a fresh calibration once the slide has settled, or when it's
    // missing too often while still far out.
    if (tof_far && !tof_settling && tof_last_mm >= TOF_NEAR_BELOW_MM &&
        ((!tof_far_recal_done && millis() - tof_far_since >= TOF_FAR_RECAL_MS) ||
         __builtin_popcount(tof_recent) >= TOF_FAR_RECAL_MISSES)) {
      tof_far_recal_done = true;
      tof_set_far(true);
      return mm;
    }
    if (tof_valid || tof_settling) {
      // a reading, or just switched: not a miss
    } else if (++tof_misses >= (tof_far ? TOF_MISSES_TO_NEAR : TOF_MISSES_TO_FAR)) {
      // Far and still far out: restart far (recalibrates). Otherwise swap.
      tof_set_far(tof_far ? tof_last_mm >= TOF_NEAR_BELOW_MM : true);
    }
    return mm;
  }
  static bool tof_ok() {
    return tof_valid;
  }

#ifdef SLIDEPOD_TOF_SWEEP
  // Test build: hold the slide still and this cycles through far-range
  // settings, ~5 s each, logging how each one reads. Not for release.
  struct TofCfg { const char* name; VL53L1X::DistanceMode mode; uint32_t budgetUs; uint8_t w, h; uint16_t periodMs; };
  static const TofCfg kSweep[] = {
    {"A medium 6x6 33ms",  VL53L1X::Medium, 33000, 6, 6, 41},
    {"B medium 8x8 33ms",  VL53L1X::Medium, 33000, 8, 8, 41},
    {"C medium 16x16 33ms", VL53L1X::Medium, 33000, 16, 16, 41},
    {"D long 6x6 50ms",    VL53L1X::Long, 50000, 6, 6, 58},
    {"E long 8x8 50ms",    VL53L1X::Long, 50000, 8, 8, 58},
    {"F long 16x16 50ms",  VL53L1X::Long, 50000, 16, 16, 58},
    {"G medium 6x6 50ms",  VL53L1X::Medium, 50000, 6, 6, 58},
    {"H long 16x16 100ms", VL53L1X::Long, 100000, 16, 16, 108},
  };
  static void tof_sweep() {
    static int cfg = -1;
    static uint32_t since = 0;
    static uint16_t vals[200];
    static int n = 0, total = 0;
    static uint16_t codes[16];
    auto report = [&]() {
      if (cfg < 0 || !total) return;
      // median and spread of the valid readings
      for (int i = 1; i < n; i++) for (int j = i; j > 0 && vals[j-1] > vals[j]; j--) { uint16_t t = vals[j]; vals[j] = vals[j-1]; vals[j-1] = t; }
      double mean = 0, var = 0;
      for (int i = 0; i < n; i++) mean += vals[i];
      if (n) mean /= n;
      for (int i = 0; i < n; i++) var += (vals[i] - mean) * (vals[i] - mean);
      Serial.printf("SWEEP %s | readings %d valid %d (%d%%) | median %u mm sd %.1f | p10 %u p90 %u | fails:",
          kSweep[cfg].name, total, n, total ? 100 * n / total : 0,
          n ? vals[n / 2] : 0, n ? sqrt(var / n) : 0.0, n ? vals[n / 10] : 0, n ? vals[n * 9 / 10] : 0);
      for (int c = 0; c < 16; c++) if (codes[c] && c != VL53L1X::RangeValid) Serial.printf(" s%d×%u", c, codes[c]);
      Serial.println();
    };
    if (cfg < 0 || millis() - since > 5000) {
      report();
      cfg = (cfg + 1) % (int)(sizeof kSweep / sizeof kSweep[0]);
      if (cfg == 0) Serial.println("SWEEP ---- round ----");
      const TofCfg& c = kSweep[cfg];
      tof.stopContinuous();
      tof.setDistanceMode(c.mode);
      tof.setMeasurementTimingBudget(c.budgetUs);
      tof.setROISize(c.w, c.h);
      tof.setROICenter(TOF_ROI_CENTRE);
      tof.startContinuous(c.periodMs);
      since = millis(); n = 0; total = 0;
      memset(codes, 0, sizeof codes);
      // let the first readings settle
      tof.read(); tof.read();
    }
    const uint16_t mm = tof.read();
    const uint8_t st = tof.ranging_data.range_status;
    total++;
    if (st < 16) codes[st]++;
    if (st == VL53L1X::RangeValid && n < 200) vals[n++] = mm;
  }
#endif
  static unsigned tof_status_code() { return tof_status; }
  static const char *tof_mode_name() { return tof_far ? "far" : "near"; }
