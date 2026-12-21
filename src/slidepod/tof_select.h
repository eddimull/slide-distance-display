// Picks the ToF backend. All three sensors share the VL53L1X's 12-pad LGA
// land pattern and pinout (ST lists the VL53L4CD and VL53L4CX as
// pin-compatible with the VL53L1X), so a rev 0.1 / 0.2 board takes any of
// them in U2.
//
//   (default)               VL53L1X or VL53L4CD, found at boot
//   -D SLIDEPOD_TOF_L4CD    VL53L4CD only   pololu/VL53L4CD
//   -D SLIDEPOD_TOF_L4CX    VL53L4CX only   stm32duino/STM32duino VL53L4CX
//
// The default build carries both Pololu drivers (pololu/VL53L1X and
// pololu/VL53L4CD) and uses whichever chip answers, because rev 0.2 boards
// came back from assembly with both parts. One binary per board revision is
// what OTA updates rely on: a build for the wrong chip leaves the pod blinking
// red ("sensor not found") until it is reflashed over USB. Each driver's init()
// checks the chip's model ID (0xEACC / 0xEBAA) before writing anything, so
// trying the L1X first and then the L4CD is harmless.
//
// Each backend provides:
//   TOF_NAME                         sensor name for the boot log
//   bool tof_init()                  probe and configure; false if not found
//   void tof_start()                 start continuous ranging
//   void tof_stop()                  stop ranging (standby, for auto-off)
//   uint16_t tof_read()              block until the next reading, return mm
//   bool tof_ok()                    was the last reading valid?
//   unsigned tof_status_code()       last range status (driver-specific)
//   const char *tof_mode_name()      current mode, for the serial log
#pragma once

#if defined(SLIDEPOD_TOF_L4CD) && defined(SLIDEPOD_TOF_L4CX)
  #error "Pick one ToF backend: SLIDEPOD_TOF_L4CD or SLIDEPOD_TOF_L4CX"
#endif

#if defined(SLIDEPOD_TOF_L4CD)
  #include "tof_vl53l4cd.h"
#elif defined(SLIDEPOD_TOF_L4CX)
  #include "tof_vl53l4cx.h"
#else
  // Both backends, each in its own namespace. The library headers go in at
  // file scope first, so the backends' own #includes of them are no-ops.
  #include <VL53L1X.h>
  #include <VL53L4CD.h>
  namespace tof_l1x {
    #include "tof_vl53l1x.h"
  }
  #undef TOF_NAME
  namespace tof_l4cd {
    #include "tof_vl53l4cd.h"
  }
  #undef TOF_NAME

  static bool tof_is_l4cd = false;
  static const char *tof_name = "VL53L1X/VL53L4CD";
  #define TOF_NAME tof_name

  static bool tof_init() {
    if (tof_l1x::tof_init()) {
      tof_name = "VL53L1X";
      return true;
    }
    if (tof_l4cd::tof_init()) {
      tof_name = "VL53L4CD";
      tof_is_l4cd = true;
      return true;
    }
    return false;
  }
  static void tof_start() {
    if (tof_is_l4cd) tof_l4cd::tof_start(); else tof_l1x::tof_start();
  }
  static void tof_stop() {
    if (tof_is_l4cd) tof_l4cd::tof_stop(); else tof_l1x::tof_stop();
  }
  static uint16_t tof_read() {
    return tof_is_l4cd ? tof_l4cd::tof_read() : tof_l1x::tof_read();
  }
  static uint32_t tof_taken_ms() {
    return tof_is_l4cd ? tof_l4cd::tof_taken_ms() : tof_l1x::tof_taken_ms();
  }
  static bool tof_ok() {
    return tof_is_l4cd ? tof_l4cd::tof_ok() : tof_l1x::tof_ok();
  }
  static unsigned tof_status_code() {
    return tof_is_l4cd ? tof_l4cd::tof_status_code() : tof_l1x::tof_status_code();
  }
  static const char *tof_mode_name() {
    return tof_is_l4cd ? tof_l4cd::tof_mode_name() : tof_l1x::tof_mode_name();
  }
  #ifdef SLIDEPOD_TOF_SWEEP
  // Test builds: each chip's settings sweep (far-range settings on the L1X,
  // timing budgets on the L4CD).
  static void tof_sweep() {
    if (tof_is_l4cd) tof_l4cd::tof_sweep(); else tof_l1x::tof_sweep();
  }
  #endif
#endif
