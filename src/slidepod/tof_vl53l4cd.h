// VL53L4CD backend (found at boot by the default build, or forced with -D SLIDEPOD_TOF_L4CD).
//
// The VL53L4CD is ST's short-range part (up to ~1.3 m), tuned for accuracy
// under 1 m. 18 degree field of view, fixed: the ULD driver has no ROI and
// no distance modes, so there is one configuration for the whole slide.
//
// For comparison, the VL53L1X's full view is 27 degrees, and its far-mode
// 6x6 ROI is narrower than this part's whole view. So at 6th-7th the L4CD
// sees more of the hand and room than the L1X does now. Whether it still
// does better comes down to its signal and ambient handling on the weak
// crossbar return, which is what this build is for measuring.
//
// Timing: continuous back-to-back ranging (inter-measurement 0) with the
// budget below. Override with -D TOF_L4CD_BUDGET_MS=<10..200>. A longer
// budget gathers more signal at 6th-7th at the cost of fewer readings/s.
#pragma once

#include <VL53L4CD.h>

#define TOF_NAME "VL53L4CD"

#ifndef TOF_L4CD_BUDGET_MS
  #define TOF_L4CD_BUDGET_MS 20
#endif

VL53L4CD tof;
static bool tof_valid = false;
static uint8_t tof_status = 0;   // last VL53L4CD range status (0 = valid)

static bool tof_init() {
  tof.setTimeout(500);
  if (!tof.init()) return false;
  return tof.setRangeTiming(TOF_L4CD_BUDGET_MS, 0);
}
static void tof_start() {
  tof.startContinuous();
  Serial.printf("# tof %s: %u ms budget, continuous\n", TOF_NAME,
                (unsigned)TOF_L4CD_BUDGET_MS);
}
// Stop ranging: the sensor drops to software standby. XSHUT is left alone
// (its pull-up keeps it high), as for the VL53L1X.
static void tof_stop() {
  tof.stopContinuous();
}
static uint16_t tof_read() {
  const uint16_t mm = tof.read();
  tof_status = tof.timeoutOccurred() ? 255 : tof.ranging_data.range_status;
  tof_valid = tof_status == 0;
  return mm;
}
static bool tof_ok() { return tof_valid; }
static unsigned tof_status_code() { return tof_status; }
static const char *tof_mode_name() { return "l4cd"; }
