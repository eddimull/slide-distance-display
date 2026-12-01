// Picks the ToF backend at build time. All three sensors share the VL53L1X's
// 12-pad LGA land pattern and pinout (ST lists the VL53L4CD and VL53L4CX as
// pin-compatible with the VL53L1X), so a rev 0.1 / 0.2 board takes any of
// them in U2 and only the firmware changes.
//
//   (default)               VL53L1X   pololu/VL53L1X
//   -D SLIDEPOD_TOF_L4CD    VL53L4CD  pololu/VL53L4CD
//   -D SLIDEPOD_TOF_L4CX    VL53L4CX  stm32duino/STM32duino VL53L4CX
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
  #include "tof_vl53l1x.h"
#endif
