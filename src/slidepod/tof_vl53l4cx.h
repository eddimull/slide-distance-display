// VL53L4CX backend (build with -D SLIDEPOD_TOF_L4CX, env slidepod-rev2-l4cx).
//
// The VL53L4CX is a histogram ranger. Each reading reports up to 4 targets
// along the beam, each with its own distance, status and signal rate. The
// VL53L1X reports one blended distance, so when the weak crossbar return at
// 6th-7th competes with the room behind it, the L1X either picks the wrong
// one or fails the reading. Here the firmware sees each return and picks one.
//
// Target choice: the nearest target with a valid status. The beam runs down
// the slide away from the player, so the crossbar is the first thing it
// meets; the room, music stand and wall are further out. When more than one
// target is valid, all of them go to serial as
//   # tgt <n> <mm>/<signal Mcps> <mm>/<signal Mcps> ...
// so a capture shows what else the sensor saw.
//
// Limits: two returns only resolve as separate targets when they are far
// enough apart in depth. The player's hand on the handle brace sits right at
// the crossbar, so it merges with it (which is fine: same distance). This
// helps against the room and stand behind the slide, not the hand.
//
// Modes follow the VL53L1X backend: Short near the mouthpiece, Medium past
// 500 mm, back to Short below 450 mm or after 8 misses in a row in Medium.
// ROIs cover the same angles as the L1X's (4x8 near, 6x6 far, of 27
// degrees): this part's full view is 18 degrees, so each SPAD is 1.5x
// narrower and the same angles need 6x12 and 9x9 SPADs. Override with
// -D TOF_L4CX_NEAR_ROI_W=.. _H=.., TOF_L4CX_FAR_ROI_W=.. _H=..
// Budgets: -D TOF_L4CX_NEAR_BUDGET_US=.., TOF_L4CX_FAR_BUDGET_US=..
#pragma once

#include <vl53l4cx_class.h>

#define TOF_NAME "VL53L4CX"

#ifndef TOF_L4CX_NEAR_ROI_W
  #define TOF_L4CX_NEAR_ROI_W 6
#endif
#ifndef TOF_L4CX_NEAR_ROI_H
  #define TOF_L4CX_NEAR_ROI_H 12
#endif
#ifndef TOF_L4CX_FAR_ROI_W
  #define TOF_L4CX_FAR_ROI_W 9
#endif
#ifndef TOF_L4CX_FAR_ROI_H
  #define TOF_L4CX_FAR_ROI_H 9
#endif
#ifndef TOF_L4CX_NEAR_BUDGET_US
  #define TOF_L4CX_NEAR_BUDGET_US 20000
#endif
#ifndef TOF_L4CX_FAR_BUDGET_US
  #define TOF_L4CX_FAR_BUDGET_US 33000
#endif

// XSHUT is driven by setup() in main.cpp, so the driver doesn't own it (-1).
VL53L4CX tof(&Wire, -1);
static constexpr uint16_t TOF_FAR_ABOVE_MM = 500;
static constexpr uint16_t TOF_NEAR_BELOW_MM = 450;
static constexpr uint8_t TOF_MISSES_TO_NEAR = 8;
static constexpr uint32_t TOF_READ_TIMEOUT_MS = 500;
// Status codes for failures that aren't a target's RangeStatus.
static constexpr uint8_t TOF_STATUS_NO_TARGET = 255;
static constexpr uint8_t TOF_STATUS_TIMEOUT = 254;
static constexpr uint8_t TOF_STATUS_I2C = 253;
static bool tof_far = false;
static bool tof_valid = false;
static uint8_t tof_status = 0;
static uint8_t tof_misses = 0;

// Centred ROI of w x h SPADs on the 16x16 array. In the VL53LX API, y counts
// up, so the top-left corner has the larger y.
static VL53L4CX_UserRoi_t tof_roi(uint8_t w, uint8_t h) {
  VL53L4CX_UserRoi_t roi;
  roi.TopLeftX = 8 - w / 2;
  roi.BotRightX = roi.TopLeftX + w - 1;
  roi.TopLeftY = 7 + h / 2;
  roi.BotRightY = roi.TopLeftY - h + 1;
  return roi;
}

static bool tof_init() {
  // Histogram results are a bigger read than the L1X's; use fast mode.
  Wire.setClock(400000);
  // InitSensor keeps the default address (0x52 in 8-bit form = 0x29).
  return tof.InitSensor(VL53L4CX_DEFAULT_DEVICE_ADDRESS) == VL53L4CX_ERROR_NONE;
}

static void tof_set_far(bool far) {
  tof.VL53L4CX_StopMeasurement();
  // Mode first: setting the distance mode resets the timing budget.
  tof.VL53L4CX_SetDistanceMode(far ? VL53L4CX_DISTANCEMODE_MEDIUM
                                   : VL53L4CX_DISTANCEMODE_SHORT);
  tof.VL53L4CX_SetMeasurementTimingBudgetMicroSeconds(
      far ? TOF_L4CX_FAR_BUDGET_US : TOF_L4CX_NEAR_BUDGET_US);
  VL53L4CX_UserRoi_t roi = far ? tof_roi(TOF_L4CX_FAR_ROI_W, TOF_L4CX_FAR_ROI_H)
                               : tof_roi(TOF_L4CX_NEAR_ROI_W, TOF_L4CX_NEAR_ROI_H);
  tof.VL53L4CX_SetUserROI(&roi);
  tof.VL53L4CX_StartMeasurement();
  tof_far = far;
  tof_misses = 0;
  Serial.printf("# tof %s %s: %s %ux%u, %lu us\n", TOF_NAME,
                far ? "far" : "near", far ? "Medium" : "Short",
                far ? TOF_L4CX_FAR_ROI_W : TOF_L4CX_NEAR_ROI_W,
                far ? TOF_L4CX_FAR_ROI_H : TOF_L4CX_NEAR_ROI_H,
                (unsigned long)(far ? TOF_L4CX_FAR_BUDGET_US
                                    : TOF_L4CX_NEAR_BUDGET_US));
}

static void tof_start() {
  tof_set_far(false);
}

// Stop ranging: the sensor drops to software standby. XSHUT is left alone
// (its pull-up keeps it high), as for the VL53L1X.
static void tof_stop() {
  tof.VL53L4CX_StopMeasurement();
}
// When the last reading was taken (millis()).
static uint32_t tof_taken = 0;
static uint32_t tof_taken_ms() { return tof_taken; }

static uint16_t tof_read() {
  tof_valid = false;
  uint8_t ready = 0;
  const uint32_t t0 = millis();
  while (!ready) {
    if (tof.VL53L4CX_GetMeasurementDataReady(&ready) != VL53L4CX_ERROR_NONE) {
      tof_status = TOF_STATUS_I2C;
      tof_taken = millis();   // nothing measured: now, not the last one's
      return 0;
    }
    if (!ready) {
      if (millis() - t0 > TOF_READ_TIMEOUT_MS) {
        tof_status = TOF_STATUS_TIMEOUT;
        tof_taken = millis();
        // Restart ranging in case the sensor stopped.
        tof_set_far(tof_far);
        return 0;
      }
      delay(1);
    }
  }

  VL53L4CX_MultiRangingData_t data;
  const VL53L4CX_Error err = tof.VL53L4CX_GetMultiRangingData(&data);
  // Its moment, the middle of its budget: before a mode switch below.
  tof_taken = millis() -
              (tof_far ? TOF_L4CX_FAR_BUDGET_US : TOF_L4CX_NEAR_BUDGET_US) / 2000;
  tof.VL53L4CX_ClearInterruptAndStartMeasurement();
  if (err != VL53L4CX_ERROR_NONE) {
    tof_status = TOF_STATUS_I2C;
    return 0;
  }

  // Nearest valid target.
  int best = -1;
  int nvalid = 0;
  for (int i = 0; i < data.NumberOfObjectsFound; i++) {
    const VL53L4CX_TargetRangeData_t &t = data.RangeData[i];
    if (t.RangeStatus != VL53L4CX_RANGESTATUS_RANGE_VALID) continue;
    nvalid++;
    if (best < 0 || t.RangeMilliMeter < data.RangeData[best].RangeMilliMeter)
      best = i;
  }
  if (nvalid > 1) {
    Serial.printf("# tgt %d", nvalid);
    for (int i = 0; i < data.NumberOfObjectsFound; i++) {
      const VL53L4CX_TargetRangeData_t &t = data.RangeData[i];
      if (t.RangeStatus != VL53L4CX_RANGESTATUS_RANGE_VALID) continue;
      Serial.printf(" %d/%.2f", t.RangeMilliMeter,
                    t.SignalRateRtnMegaCps / 65536.0f);
    }
    Serial.println();
  }

  uint16_t mm = 0;
  if (best >= 0) {
    const int16_t d = data.RangeData[best].RangeMilliMeter;
    mm = d < 0 ? 0 : (uint16_t)d;
    tof_status = VL53L4CX_RANGESTATUS_RANGE_VALID;
    tof_valid = true;
  } else {
    tof_status = data.NumberOfObjectsFound > 0 ? data.RangeData[0].RangeStatus
                                               : TOF_STATUS_NO_TARGET;
  }

  // Mode switching, as in the VL53L1X backend.
  if (tof_valid) {
    tof_misses = 0;
    if (!tof_far && mm > TOF_FAR_ABOVE_MM) tof_set_far(true);
    else if (tof_far && mm < TOF_NEAR_BELOW_MM) tof_set_far(false);
  } else if (tof_far && ++tof_misses >= TOF_MISSES_TO_NEAR) {
    tof_set_far(false);
  }
  return mm;
}

static bool tof_ok() { return tof_valid; }
static unsigned tof_status_code() { return tof_status; }
static const char *tof_mode_name() { return tof_far ? "far" : "near"; }
