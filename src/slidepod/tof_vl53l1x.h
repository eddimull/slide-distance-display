// VL53L1X backend (the part fitted on rev 0.1 and rev 0.2 boards).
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
    tof_far = far;
    tof_misses = 0;
    Serial.printf("# tof %s\n", far ? "far: Medium 6x6" : "near: Short 4x8");
  }
  static void tof_start() {
    tof_set_far(false);
  }
  static uint16_t tof_read() {
    const uint16_t mm = tof.read();
    tof_status = tof.ranging_data.range_status;
    tof_valid = tof_status == VL53L1X::RangeValid;
    // Switch on valid readings; this one is still reported as is.
    if (tof_valid) {
      tof_misses = 0;
      if (!tof_far && mm > TOF_FAR_ABOVE_MM) tof_set_far(true);
      else if (tof_far && mm < TOF_NEAR_BELOW_MM) tof_set_far(false);
    } else if (tof_far && ++tof_misses >= TOF_MISSES_TO_NEAR) {
      tof_misses = 0;
      tof_set_far(false);
    }
    return mm;
  }
  static bool tof_ok() {
    return tof_valid;
  }
  static unsigned tof_status_code() { return tof_status; }
  static const char *tof_mode_name() { return tof_far ? "far" : "near"; }
