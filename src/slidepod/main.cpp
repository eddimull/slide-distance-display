/*
 * SlidePod rev 0.1 — trombone slide position sensor
 *
 * Reads VL53L1X distance, maps it to a rough slide position (0.0–1.0) for
 * the LED, and broadcasts the raw reading via BLE GATT notify. Smoothing
 * (One-Euro filter) and calibrated position are done in the phone app.
 * A piezo contact pickup on the slide is sampled at 16 kHz (ADC DMA) and
 * run through YIN pitch detection every 20 ms.
 * Serial CSV output mirrors the BLE payload for debugging.
 *
 * Auto-off: after SLIDEPOD_AUTO_OFF_MIN minutes (default 10) on battery with
 * the slide still, no app connected and no update coming in, the pod blinks
 * blue three times and goes into deep sleep with no wake source. Switching
 * it off and on starts it again (the switch cuts power after the battery
 * and USB are combined, so it always resets the chip). Rev 0.3 has no power
 * switch: its side button (SW1, IO14) wakes it. See auto_off_tick().
 *
 * BLE service: GATT notify, 20-byte payload (raw_mm + filt_mm + pos + pitch
 * + level + gravity + when the reading and the pitch were taken).
 * Each pod has a serial (its chip's factory MAC, 12 hex digits) and a name,
 * "SlidePod" plus the serial's last 4 digits until the app renames it. It
 * advertises the name, the service and the serial (manufacturer data), so
 * the app can tell pods apart before connecting. See ble_init().
 *
 * Build targets:
 *   pio run -e slidepod-sim   Wokwi simulation (mock ToF, no BLE)
 *   pio run -e slidepod-wokwi Wokwi rev 0.2 board sim: real ToF driver against an
 *                             emulated VL53L1X (sim/wokwi-rev2), no BLE
 *   pio run -e slidepod       Real hardware (VL53L1X + NimBLE)
 */

#include <Arduino.h>
#include <Wire.h>
#include <esp_sleep.h>
#include "pitch_yin.h"

// ── Sensor library — switched at compile time ────────────────────────────
#ifdef WOKWI_SIM
  // Wokwi ESP32 I2C is non-functional — mock the ToF with a triangle wave.
  static uint16_t mock_dist = 50;
  static int16_t  mock_step = 2;
  static bool     mock_sweep = true;
  static bool tof_init()  { return true; }
  static void tof_start() {}
  static void tof_stop()  {}
  static uint16_t tof_read() {
    if (mock_sweep) {
      mock_dist += mock_step;
      if (mock_dist >= 550) { mock_dist = 550; mock_step = -2; }
      if (mock_dist <= 50)  { mock_dist = 50;  mock_step =  2; }
    }
    return mock_dist;
  }
  static bool tof_ok() { return true; }
  static uint32_t tof_taken_ms() { return millis(); }
  static unsigned tof_status_code() { return 0; }
  static const char *tof_mode_name() { return "sim"; }
  #define TOF_NAME "sim"
#else
  // Real hardware: the ToF backend is chosen at build time (tof_select.h).
  #include "tof_select.h"
#endif

// raw_mm sent when the ToF had no valid reading.
static constexpr uint16_t TOF_NO_READING = 0xFFFF;

// ── Pin assignments ──────────────────────────────────────────────────────
#ifdef WOKWI_SIM
  static constexpr int PIN_LED_R     = 25;
  static constexpr int PIN_LED_G     = 26;
  static constexpr int PIN_LED_B     = 27;
  static constexpr int PIN_BOOT      = 0;
#else
  // Real SlidePod hardware (ESP32-S3-MINI-1). Build with -DSLIDEPOD_REV=2 for rev 0.2 boards,
  // -DSLIDEPOD_REV=3 for rev 0.3.
  #ifndef SLIDEPOD_REV
    #define SLIDEPOD_REV 1
  #endif
  #if SLIDEPOD_REV >= 3
  // rev 0.3 (long L-shape, 36 x 20 mm main board + flex ToF fin): each group on the module
  // pins nearest its parts, so the board could be routed. Source of truth: the `esp` map in
  // hardware/rev03/main/circuit.py; `python hardware/tools/check_pins.py 3` checks this block.
  // ToF (VL53L4CD on the fin, via J3) on Wire, IMU on Wire1, each with its own pull-ups.
  // IMU_INT is on IO8, an RTC GPIO, so it can wake the chip from deep sleep.
  static constexpr int PIN_LED_R     = 21;
  static constexpr int PIN_LED_G     = 18;
  static constexpr int PIN_LED_B     = 17;
  static constexpr int PIN_SCL       = 1;    // ToF bus
  static constexpr int PIN_SDA       = 3;
  static constexpr int PIN_TOF_INT   = 4;
  static constexpr int PIN_TOF_XSHUT = 5;
  static constexpr int PIN_IMU_SCL   = 6;    // IMU (LSM6DS3TR-C, 0x6A) bus -> Wire1
  static constexpr int PIN_IMU_SDA   = 7;
  static constexpr int PIN_IMU_INT   = 8;    // LSM6DS3TR-C INT1
  static constexpr int PIN_BUTTON    = 14;   // SW1 to GND, 100k pull-up; RTC GPIO (deep-sleep wake)
  #if defined(SLIDEPOD_PIEZO)
    #error "rev 0.3 has no piezo: GPIO1 (the piezo ADC input) is the ToF's SCL"
  #endif
  #elif SLIDEPOD_REV >= 2
  // rev 0.2 (32 x 26 mm): everything on the module's right edge; LSM6DS3TR-C IMU added.
  // NOTE: these pins were reassigned during PCB layout so the traces could be routed (the
  // order along the module edge follows the parts on the board). They are NOT the earlier
  // rev 0.2 draft map (SDA 37 / SCL 36 / XSHUT 42 / INT 41 / LEDs 40-38 / IMU_INT 35).
  // The source of truth is the `esp` pin map in hardware/tools/circuit.py; keep them in sync.
  // The ToF and the IMU are on separate I2C buses: ToF on Wire (PIN_SDA/PIN_SCL),
  // IMU on Wire1 (PIN_IMU_SDA/PIN_IMU_SCL), each with its own 4.7k pull-ups on the board.
  static constexpr int PIN_LED_R     = 42;
  static constexpr int PIN_LED_G     = 41;
  static constexpr int PIN_LED_B     = 40;
  static constexpr int PIN_SCL       = 39;   // ToF (VL53L1X, 0x29) bus
  static constexpr int PIN_SDA       = 38;
  static constexpr int PIN_TOF_INT   = 37;
  static constexpr int PIN_TOF_XSHUT = 36;
  static constexpr int PIN_IMU_SCL   = 35;   // IMU (LSM6DS3TR-C, 0x6A) bus -> Wire1
  static constexpr int PIN_IMU_SDA   = 48;
  static constexpr int PIN_IMU_INT   = 34;   // LSM6DS3TR-C INT1
  #else
  // rev 0.1
  static constexpr int PIN_SDA       = 8;
  static constexpr int PIN_SCL       = 9;
  static constexpr int PIN_TOF_XSHUT = 5;
  static constexpr int PIN_TOF_INT   = 4;
  static constexpr int PIN_LED_R     = 11;
  static constexpr int PIN_LED_G     = 12;
  static constexpr int PIN_LED_B     = 13;
  #endif
  static constexpr int PIN_BOOT      = 0;
  // The button the app can give actions to (see button_tick): rev 0.3's side
  // button; on rev 0.1 the BOOT button, free once the chip has booted. Rev
  // 0.2 has none.
  #if SLIDEPOD_REV >= 3
    #define SLIDEPOD_BUTTONS 1
    static constexpr int PIN_USER_BUTTON = PIN_BUTTON;
  #elif SLIDEPOD_REV == 1
    #define SLIDEPOD_BUTTONS 1
    static constexpr int PIN_USER_BUTTON = PIN_BOOT;
  #endif
  // PIEZO_ADC is GPIO1 = ADC1_CH0 (hard-wired in the DMA config below).
  // Same on rev 0.1, 0.2 and 0.3 (module pins 6 and 14; hardware/tools/circuit.py,
  // hardware/rev03/main/circuit.py).
  static constexpr int PIN_VBAT_SENSE = 2;   // ADC1_CH1, VBAT through 1M/1M
  static constexpr int PIN_VBUS_SENSE = 10;  // VBUS through 100k/100k: USB present
#endif

#ifndef SLIDEPOD_BUTTONS
  #define SLIDEPOD_BUTTONS 0
#endif

// ── Piezo pitch detection ────────────────────────────────────────────────
// Written by the piezo task, read by loop(). 32-bit aligned floats are
// atomic on Xtensa, so no lock needed for a single latest value.
static volatile float g_pitchHz  = 0;   // 0 = no clear pitch
static volatile float g_piezoRms = 0;   // ADC counts, for tuning amp gain
                                        // (the accelerometer: mg)
// When the sound [g_pitchHz] was found in was played (millis()): the middle
// of the window it was found in. With the ToF reading's own moment it goes
// in each packet, so the app knows how old each one is, whatever the radio
// took to bring it (0.6.12+).
static volatile uint32_t g_pitchMs = 0;
// Half the window the pitch is found in (the accelerometer's 48 ms short
// window; the piezo's about the same).
static constexpr uint32_t kPitchHalfWindowMs = 24;

// Which way is down, in the accelerometer's axes (mg): its readings
// low-passed (~0.25 s), so the slide's own motion and the tube's ringing
// average out and gravity is left. The app learns which way the slide
// points while a note's played and calls the horn lowered when this turns
// well away from it (Target Practice's reset between shots). All 0: no
// accelerometer.
static volatile float g_grav[3] = {0, 0, 0};

// The pickup's level for the BLE payload, 0.1 units, held to the field.
static uint16_t level10(float rms) {
  const float v = rms * 10.0f + 0.5f;
  return v <= 0 ? 0 : v >= 65535.0f ? 65535 : (uint16_t)v;
}

// The pitch, its level and its moment are set together by the pitch task
// and read together by loop(): one hop's pitch must not go out with the
// next hop's moment (each alone is atomic, the three aren't).
static portMUX_TYPE g_pitchMux = portMUX_INITIALIZER_UNLOCKED;
static void pitch_set(float hz, float rms, uint32_t ms) {
  portENTER_CRITICAL(&g_pitchMux);
  g_pitchHz = hz;
  g_piezoRms = rms;
  g_pitchMs = ms;
  portEXIT_CRITICAL(&g_pitchMux);
}
// No pitch from [ms] (the level stands). A new moment: the app takes a
// pitch with the moment it had already as the same pitch again, and would
// keep the last one up.
static void pitch_clear(uint32_t ms) {
  portENTER_CRITICAL(&g_pitchMux);
  g_pitchHz = 0;
  if ((int32_t)(ms - g_pitchMs) > 0) g_pitchMs = ms;
  portEXIT_CRITICAL(&g_pitchMux);
}
struct PitchNow { float hz, rms; uint32_t ms; };
static PitchNow pitch_now() {
  portENTER_CRITICAL(&g_pitchMux);
  const PitchNow p = {g_pitchHz, g_piezoRms, g_pitchMs};
  portEXIT_CRITICAL(&g_pitchMux);
  return p;
}

// Off by default: rev 0.1 boards have no piezo fitted. Build with
// -D SLIDEPOD_PIEZO to turn it back on. The 57 Hz loop / 7.5 ms BLE
// timing was verified with it off; re-check that if you enable it.
#if !defined(WOKWI_SIM) && defined(SLIDEPOD_PIEZO)
#include <driver/adc.h>

static PitchYin yin;  // ~7 KB of buffers; global, not on the task stack

static void piezo_task(void*) {
  adc_digi_init_config_t init = {};
  init.max_store_buf_size = 4096;   // ~64 ms of slack at 16 kHz
  init.conv_num_each_intr = 256;    // bytes per DMA interrupt (64 samples)
  init.adc1_chan_mask     = BIT(0); // ADC1_CH0 = GPIO1
  init.adc2_chan_mask     = 0;

  adc_digi_pattern_config_t pat = {};
  pat.atten     = ADC_ATTEN_DB_11;  // ~0–3.1 V, amp output is mid-rail biased
  pat.channel   = ADC1_CHANNEL_0;
  pat.unit      = 0;                // ADC1
  pat.bit_width = SOC_ADC_DIGI_MAX_BITWIDTH;

  adc_digi_configuration_t cfg = {};
  cfg.conv_limit_en  = false;
  cfg.conv_limit_num = 250;
  cfg.pattern_num    = 1;
  cfg.adc_pattern    = &pat;
  cfg.sample_freq_hz = (uint32_t)PitchYin::kSampleRate;
  cfg.conv_mode      = ADC_CONV_SINGLE_UNIT_1;
  cfg.format         = ADC_DIGI_OUTPUT_FORMAT_TYPE2;

  esp_err_t err = adc_digi_initialize(&init);
  if (err == ESP_OK) err = adc_digi_controller_configure(&cfg);
  if (err == ESP_OK) err = adc_digi_start();
  if (err != ESP_OK) {
    Serial.printf("# ERROR: piezo ADC DMA init failed (%d)\n", err);
    vTaskDelete(nullptr);
    return;
  }

  static constexpr int kHop = (int)(PitchYin::kSampleRate / 50);  // 20 ms
  uint8_t buf[256];
  int sinceHop = 0;
  for (;;) {
    uint32_t n = 0;
    err = adc_digi_read_bytes(buf, sizeof(buf), &n, 100);
    // INVALID_STATE = driver buffer overflowed (we fell behind); the bytes
    // returned are still good, so keep going.
    if (err != ESP_OK && err != ESP_ERR_INVALID_STATE) continue;
    for (uint32_t i = 0; i + sizeof(adc_digi_output_data_t) <= n;
         i += sizeof(adc_digi_output_data_t)) {
      const auto* d = reinterpret_cast<const adc_digi_output_data_t*>(&buf[i]);
      if (d->type2.unit != 0 || d->type2.channel != 0) continue;
      yin.push((float)d->type2.data);
      if (++sinceHop >= kHop) {
        sinceHop = 0;
        const float hz = yin.detect();
        pitch_set(hz, yin.rms(), millis() - kPitchHalfWindowMs);
      }
    }
  }
}

static void piezo_init() {
  // Core 1 alongside loop(), higher priority so sampling never starves;
  // a detect() pass is ~2 ms per 20 ms hop. NimBLE's host runs on core 0.
  xTaskCreatePinnedToCore(piezo_task, "piezo", 4096, nullptr, 2, nullptr, 1);
}
#else
static void piezo_init() {}  // disabled or Wokwi: pitch stays 0
#endif

// ── Accelerometer (rev 0.2+: LSM6DS3TR-C on Wire1) ──────────────────────
// The pitch pickup: the slide tube vibrates at the note being played (see
// imu_pitch.h). A task on core 1 drains the FIFO every 5 ms, feeds
// ImuPitch, and runs a detection every 20 ms into g_pitchHz, which goes out
// in every BLE packet (the field rev 0.1's piezo used). g_piezoRms gets the
// vibration level in mg, for the serial log.
//
// The capture build (-D SLIDEPOD_IMU_CAPTURE, env slidepod-rev2-imucap)
// streams raw X/Y/Z over USB serial instead, for tools/imu_capture.py.
#if !defined(WOKWI_SIM) && SLIDEPOD_REV >= 2
#include "imu_lsm6.h"
#include "imu_pitch.h"
#include <esp_timer.h>
static bool g_imuOk = false;
static TaskHandle_t g_imuTask = nullptr;
// The accelerometer's temperature (0.01 °C), read by the task that owns the
// bus every few seconds; INT16_MIN until then. See imu::temp_centi().
static volatile int16_t g_imuTempCenti = INT16_MIN;

// Stopping the IMU task (before deep sleep). It's asked, not deleted from
// outside: deleted in the middle of a Wire1 transfer, it would die holding
// the bus mutex (FreeRTOS doesn't release it), and imu::power_down() would
// then wait for it forever and the pod never sleep. So the task checks
// between transfers, powers the accelerometer down itself, tells the one
// waiting, and deletes itself.
static volatile bool g_imuStop = false;
static TaskHandle_t g_imuStopWaiter = nullptr;

static void imu_task_stop_if_asked() {
  if (!g_imuStop) return;
  imu::power_down();
  if (g_imuStopWaiter) xTaskNotifyGive(g_imuStopWaiter);
  vTaskDelete(nullptr);
}

#ifndef SLIDEPOD_IMU_CAPTURE
static ImuPitch g_imuPitch;   // ~6 KB of buffers: global, not on the task stack

static void imu_pitch_task(void*) {
  static int16_t xyz[3 * 64];
  // The LSM6's clock is off by up to a few %: count its samples against the
  // ESP32's crystal and give ImuPitch the real rate. The clock starts once
  // the FIFO has been emptied (a read that came back short of a full batch):
  // what was waiting in it was sampled before then, and counting it would
  // read the rate high. After 2 s the estimate is within ~0.5% (5 ms of FIFO
  // backlog / 2 s), and it keeps tightening.
  int64_t t0 = 0;
  uint32_t counted = 0;
  bool rateLogged = false;
  float sinceHop = 0;
  uint32_t busErrors = 0;
  int64_t lastSample = 0;
  uint32_t overrunsSeen = imu::overruns;
#ifdef SLIDEPOD_IMU_TAP
  // Debug (env slidepod-rev2-imutap): the raw samples as the capture build
  // streams them, and after each block the pitch the firmware found at each
  // hop in it ("#p <sample index> <Hz>"), so a capture can be replayed
  // against what the pod really reported.
  static char tap[16 + 64 * 13 + 4 * 24];
  uint32_t tapIndex = 0;
#endif
  int64_t lastTemp = 0;
  for (;;) {
    vTaskDelay(pdMS_TO_TICKS(5));
    imu_task_stop_if_asked();
    if (esp_timer_get_time() - lastTemp > 2000000) {
      lastTemp = esp_timer_get_time();
      g_imuTempCenti = imu::temp_centi();
    }
    int n, left = 0;
    while ((n = imu::read_samples(xyz, 64, &left)) > 0) {
#ifdef SLIDEPOD_IMU_TAP
      int tapLen = snprintf(tap, sizeof tap, "b%lu,%d,%lu\n", (unsigned long)tapIndex, n,
                            (unsigned long)imu::overruns);
      for (int i = 0; i < n; i++)
        tapLen += snprintf(tap + tapLen, sizeof tap - tapLen, "%04x%04x%04x\n",
                           (uint16_t)xyz[3 * i], (uint16_t)xyz[3 * i + 1],
                           (uint16_t)xyz[3 * i + 2]);
#endif
      const int64_t now = esp_timer_get_time();
      // Samples lost (the FIFO overran, or a gap: a bus fault or a stall)
      // aren't counted but their time is, and the rate would come out low
      // (a 500 ms outage after 10 s: 3235 Hz, ~-50 cents, within the 5%
      // guard). So the measurement starts again, and the rate in use stays
      // the last one measured clean.
      if (imu::overruns != overrunsSeen || (lastSample && now - lastSample > 50000)) {
        overrunsSeen = imu::overruns;
        t0 = 0;
        counted = 0;
      }
      lastSample = now;
      if (t0 != 0) counted += n;
      else if (n < 64) t0 = now;   // FIFO empty: start the clock
      for (int i = 0; i < n; i++) {
        const float gx = xyz[3 * i] * imu::kMgPerLsb, gy = xyz[3 * i + 1] * imu::kMgPerLsb,
                    gz = xyz[3 * i + 2] * imu::kMgPerLsb;
        g_imuPitch.push(gx, gy, gz);
        // ~0.25 s at the nominal rate; primed with the first sample.
        static const float kGravA = 1 - expf(-1 / (0.25f * ImuPitch::kNominalRate));
        if (g_grav[0] == 0 && g_grav[1] == 0 && g_grav[2] == 0) {
          g_grav[0] = gx; g_grav[1] = gy; g_grav[2] = gz;
        } else {
          g_grav[0] += kGravA * (gx - g_grav[0]);
          g_grav[1] += kGravA * (gy - g_grav[1]);
          g_grav[2] += kGravA * (gz - g_grav[2]);
        }
        if (++sinceHop >= g_imuPitch.rateHz / 50) {   // every 20 ms
          sinceHop -= g_imuPitch.rateHz / 50;
          const float hz = g_imuPitch.detect();
          // This sample's time: the block was read at [now], the newest
          // sample then the last of those still queued after it ([left]:
          // 192 behind at 3330 Hz is 58 ms); the pitch belongs to the
          // middle of the window.
          pitch_set(hz, g_imuPitch.rms(),
                    (uint32_t)((now - (int64_t)((n - 1 - i + left) * 1e6f /
                                                g_imuPitch.rateHz)) / 1000) -
                        kPitchHalfWindowMs);
#ifdef SLIDEPOD_IMU_TAP
          tapLen += snprintf(tap + tapLen, sizeof tap - tapLen, "#p %lu %.1f\n",
                             (unsigned long)(tapIndex + i + 1), g_pitchHz);
#endif
        }
      }
#ifdef SLIDEPOD_IMU_TAP
      Serial.write((const uint8_t*)tap, tapLen);
      tapIndex += n;
#endif
      if (n < 64) break;
    }
    // No samples (a bus error, or none for 100 ms): no pitch. The last one
    // must not stay up: the app would hear a note held, and a game hold
    // could finish on it. Only the log is throttled.
    if (n < 0) {
      pitch_clear(millis());
      g_grav[0] = g_grav[1] = g_grav[2] = 0;   // no reading: none, not stale
      t0 = 0;   // the measurement starts again (see above)
      counted = 0;
      if ((busErrors++ % 1000) == 0)
        Serial.printf("# imu: I2C read failed (%lu)\n", (unsigned long)busErrors);
    } else if (esp_timer_get_time() - lastSample > 100000) {
      pitch_clear(millis());
      g_grav[0] = g_grav[1] = g_grav[2] = 0;
    }
    // Measured up to the last block that came, not to now: during an outage
    // (polls that find the FIFO empty) the count stands still while now
    // moves on, and the rate would sag (500 ms after 10 s: 3171 Hz, ~-84
    // cents) until samples came back and the gap reset it.
    const int64_t us = lastSample - t0;
    if (t0 && us > 2000000) {
      const float rate = counted * 1e6f / us;
      // Ignore a figure that can't be right (a stall, a bus fault).
      if (fabsf(rate / ImuPitch::kNominalRate - 1) < 0.05f) g_imuPitch.rateHz = rate;
      if (!rateLogged && us > 10000000) {
        rateLogged = true;
        Serial.printf("# imu rate %.1f Hz (nominal %.0f), %lu overruns\n", rate,
                      ImuPitch::kNominalRate, (unsigned long)imu::overruns);
      }
    }
  }
}
#endif

#ifdef SLIDEPOD_IMU_CAPTURE
// One block per poll: "b<first sample index>,<count>,<overruns>" then one
// line per sample, X/Y/Z as 4 hex digits each (raw int16, imu::kMgPerLsb).
// ~43 KB/s at 3.33 kHz, well within USB-Serial/JTAG. The sample index
// lets the recorder spot gaps.
static void imu_capture_task(void*) {
  static int16_t xyz[3 * 64];
  static char out[16 + 64 * 13];
  uint32_t index = 0;
  for (;;) {
    vTaskDelay(pdMS_TO_TICKS(10));
    imu_task_stop_if_asked();
    int n;
    while ((n = imu::read_samples(xyz, 64)) > 0) {
      int len = snprintf(out, sizeof out, "b%lu,%d,%lu\n", (unsigned long)index, n,
                         (unsigned long)imu::overruns);
      for (int i = 0; i < n; i++)
        len += snprintf(out + len, sizeof out - len, "%04x%04x%04x\n",
                        (uint16_t)xyz[3 * i], (uint16_t)xyz[3 * i + 1],
                        (uint16_t)xyz[3 * i + 2]);
      Serial.write((const uint8_t*)out, len);
      index += n;
      if (n < 64) break;
    }
  }
}
#endif

static void imu_init() {
  g_imuOk = imu::init(PIN_IMU_SDA, PIN_IMU_SCL);
  if (!g_imuOk) {
    Serial.println("# ERROR: LSM6DS3TR-C accelerometer not found");
    return;
  }
  Serial.printf("# imu LSM6DS3TR-C: %.0f Hz, +-4 g\n", imu::kSampleRate);
#ifdef SLIDEPOD_IMU_CAPTURE
  Serial.println("# imu capture: b<index>,<count>,<overruns> then xxxxyyyyzzzz per sample");
  xTaskCreatePinnedToCore(imu_capture_task, "imucap", 4096, nullptr, 2, &g_imuTask, 1);
#else
  // Core 1 alongside loop(), as the piezo task was; a detect() is ~2 ms per
  // 20 ms hop. NimBLE's host runs on core 0.
  xTaskCreatePinnedToCore(imu_pitch_task, "imupitch", 4096, nullptr, 2, &g_imuTask, 1);
#endif
}

// Before deep sleep: stop the task and power the accelerometer down
// (running, it draws ~0.5 mA from the battery while the pod is "off"). The
// task does both (imu_task_stop_if_asked); it checks every 5-10 ms. If it
// doesn't answer in 500 ms (stuck in a transfer), sleep anyway rather than
// touch the bus: the pod still sleeps, only the accelerometer stays on.
static void imu_off() {
  if (!g_imuTask) {
    if (g_imuOk) imu::power_down();
    return;
  }
  g_imuStopWaiter = xTaskGetCurrentTaskHandle();
  g_imuStop = true;
  if (!ulTaskNotifyTake(pdTRUE, pdMS_TO_TICKS(500)))
    Serial.println("# imu: task didn't stop; sleeping with the accelerometer on");
  g_imuTask = nullptr;
}
#else
static void imu_init() {}
static void imu_off() {}
#endif

// The board's temperature (0.01 °C) from the accelerometer, or INT16_MIN
// (no accelerometer, or not read yet).
static int16_t pod_temp_centi() {
#if !defined(WOKWI_SIM) && SLIDEPOD_REV >= 2 && !defined(SLIDEPOD_IMU_CAPTURE)
  return g_imuOk ? g_imuTempCenti : INT16_MIN;
#else
  return INT16_MIN;
#endif
}

// Does this pod hear the notes (and fill the BLE pitch field)?
static bool pitch_pickup() {
#if !defined(WOKWI_SIM) && SLIDEPOD_REV >= 2 && !defined(SLIDEPOD_IMU_CAPTURE)
  return g_imuOk;
#elif !defined(WOKWI_SIM) && defined(SLIDEPOD_PIEZO)
  return true;
#else
  return false;
#endif
}

// ── BLE (real hardware only — Wokwi has no BLE stack) ───────────────────
// LED colour from the app (see LedWrite). Written from the BLE task.
static volatile bool g_ledFromApp = false;
static volatile uint8_t g_ledR = 0, g_ledG = 0, g_ledB = 0;
// Until when the LED flashes: white, a button press registered; red, it was
// a page-turn key with no keyboard host to send it to.
static volatile uint32_t g_ledFlashUntil = 0;
static volatile bool g_ledFlashRed = false;
// When the button went down, while it's down (0 when up): held long, the
// LED counts down to the pod turning off (see the LED in loop()).
static volatile uint32_t g_btnDownAt = 0;
// LED brightness, 1–100 %, set by the app (see LedLevelWrite) and saved in
// flash. Scales every colour, the pod's own and the app's.
static constexpr uint8_t LED_LEVEL_MIN = 1, LED_LEVEL_MAX = 100;
static volatile uint8_t g_ledLevel = LED_LEVEL_MAX;

// SLIDEPOD_NO_BLE: real-hardware build without BLE, for the Wokwi rev 0.2 sim
// (env slidepod-wokwi). Wokwi doesn't simulate the ESP32-S3's Bluetooth.
#if !defined(WOKWI_SIM) && !defined(SLIDEPOD_NO_BLE)
#include <NimBLEDevice.h>

#define SLIDEPOD_SVC_UUID  "d5e40001-7537-4463-a441-27f2d3140fab"
#define SLIDEPOD_POS_UUID  "d5e40002-7537-4463-a441-27f2d3140fab"
#define SLIDEPOD_LED_UUID  "d5e40003-7537-4463-a441-27f2d3140fab"
#define SLIDEPOD_NAME_UUID "d5e40004-7537-4463-a441-27f2d3140fab"
#define SLIDEPOD_INFO_UUID "d5e40005-7537-4463-a441-27f2d3140fab"
#define SLIDEPOD_POWER_UUID "d5e40006-7537-4463-a441-27f2d3140fab"
#define SLIDEPOD_OTA_CTRL_UUID "d5e40007-7537-4463-a441-27f2d3140fab"
#define SLIDEPOD_OTA_DATA_UUID "d5e40008-7537-4463-a441-27f2d3140fab"
#define SLIDEPOD_LED_LEVEL_UUID "d5e40009-7537-4463-a441-27f2d3140fab"
#define SLIDEPOD_BUTTON_UUID "d5e4000a-7537-4463-a441-27f2d3140fab"
#define SLIDEPOD_KEYS_UUID "d5e4000b-7537-4463-a441-27f2d3140fab"

// Firmware version, reported in the info characteristic.
#define SLIDEPOD_FW "0.6.14"

// Longest name, in UTF-8 bytes: fits the scan response (31 bytes) with room
// to spare, and the app's lists.
static constexpr size_t POD_NAME_MAX = 20;

#include <NimBLEHIDDevice.h>
#include "nimble/nimble/host/services/gatt/include/services/gatt/ble_svc_gatt.h"
#include <Preferences.h>
#include <Update.h>
#include <mbedtls/pk.h>
#include <mbedtls/sha256.h>
#include <freertos/stream_buffer.h>
#include <esp_ota_ops.h>
#include "ota_key.h"

static char g_serial[13];          // e.g. "7CDFA1E23F2A"
static std::string g_name;          // what the pod advertises

// The chip's factory (base) MAC, as 12 hex digits. The BLE address is
// derived from it, but the base MAC is what's printed for the chip and
// doesn't change if the BLE address type does.
static void load_serial() {
  const uint64_t mac = ESP.getEfuseMac();  // byte 0 of the MAC is the low byte
  snprintf(g_serial, sizeof g_serial, "%02X%02X%02X%02X%02X%02X",
           (unsigned)(mac & 0xFF), (unsigned)((mac >> 8) & 0xFF),
           (unsigned)((mac >> 16) & 0xFF), (unsigned)((mac >> 24) & 0xFF),
           (unsigned)((mac >> 32) & 0xFF), (unsigned)((mac >> 40) & 0xFF));
}

static std::string default_name() {
  return std::string("SlidePod ") + (g_serial + 8);
}

// A name is 1–POD_NAME_MAX bytes of valid UTF-8 with no control characters,
// and not just spaces.
static bool valid_name(const std::string& n) {
  if (n.empty() || n.size() > POD_NAME_MAX) return false;
  bool visible = false;
  for (size_t i = 0; i < n.size();) {
    const uint8_t c = n[i];
    size_t len = c < 0x80 ? 1 : (c >> 5) == 0x6 ? 2 : (c >> 4) == 0xE ? 3
               : (c >> 3) == 0x1E ? 4 : 0;
    if (!len || i + len > n.size()) return false;
    for (size_t k = 1; k < len; k++)
      if ((uint8_t(n[i + k]) >> 6) != 0x2) return false;
    if (len == 1 && (c < 0x20 || c == 0x7F)) return false;
    if (c != ' ') visible = true;
    i += len;
  }
  return visible;
}

static void load_name() {
  Preferences prefs;
  prefs.begin("slidepod", true);
  const String saved = prefs.getString("name", "");
  prefs.end();
  g_name = saved.length() ? std::string(saved.c_str()) : default_name();
  if (!valid_name(g_name)) g_name = default_name();
}

static NimBLECharacteristic* posChr = nullptr;
static NimBLECharacteristic* buttonChr = nullptr;
static NimBLECharacteristic* powerChr = nullptr;

// LED colour set by the app (Easy mode colour-codes positions; only the app
// knows the calibrated position). Write [1, r, g, b] to hold a colour,
// [0] to hand the LED back to the pod.
class LedWrite : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c) override {
    const std::string v = c->getValue();
    if (v.size() >= 4 && v[0] == 1) {
      g_ledR = v[1]; g_ledG = v[2]; g_ledB = v[3];
      g_ledFromApp = true;
    } else {
      g_ledFromApp = false;
    }
  }
};
static LedWrite ledWriteCb;

// LED brightness: read or write one byte, 1–100 (%). The app writes as a
// slider moves, so it takes effect at once and is saved to flash only once
// it has stopped changing (see led_level_save).
static volatile uint32_t g_ledLevelChangedMs = 0;  // 0: saved
class LedLevelWrite : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c) override {
    const std::string v = c->getValue();
    if (v.size() == 1) {
      g_ledLevel = constrain((uint8_t)v[0], LED_LEVEL_MIN, LED_LEVEL_MAX);
      g_ledLevelChangedMs = millis() | 1;
    }
    const uint8_t now = g_ledLevel;
    c->setValue(&now, 1);  // reads back what the pod took
  }
};
static LedLevelWrite ledLevelWriteCb;

static void load_led_level() {
  Preferences prefs;
  prefs.begin("slidepod", true);
  g_ledLevel = constrain(prefs.getUChar("led", LED_LEVEL_MAX), LED_LEVEL_MIN,
                         LED_LEVEL_MAX);
  prefs.end();
}

// Saves the brightness 2 s after the last change (not on every slider step:
// flash wears).
static void led_level_save() {
  const uint32_t changed = g_ledLevelChangedMs;
  if (!changed || millis() - changed < 2000) return;
  g_ledLevelChangedMs = 0;
  Preferences prefs;
  prefs.begin("slidepod", false);
  if (g_ledLevel == LED_LEVEL_MAX) prefs.remove("led");
  else prefs.putUChar("led", g_ledLevel);
  prefs.end();
  Serial.printf("# led brightness %u%%\n", g_ledLevel);
}

// The app's connection: the one subscribed to the position. A paired tablet
// (page-turn keys) can be connected too, so "anyone connected" isn't it.
//
// Only an app that subscribes itself counts. A bonded device's
// subscriptions are restored when it reconnects (NimBLE keeps them with the
// bond): an iPhone or tablet that ever ran Seventh comes back as a keyboard
// "subscribed" to the readings with the app closed (2026-12-20). It isn't
// the app, and it gets no readings (see ble_notify).
static uint16_t g_appConn = 0xFFFF;
static bool g_appRefused = false;  // its phone turned 7.5 ms down (iOS)
// When the app's link was last asked to retime (millis()): an accepted
// request takes ~360 ms to apply, and asking again meanwhile is refused
// (0x23B) as if the phone had turned the interval down.
static uint32_t g_appAskedMs = 0;
static constexpr int kMaxSubs = 2;          // as many as can connect
static uint16_t g_subs[kMaxSubs] = {0xFFFF, 0xFFFF};  // apps, by handle
static portMUX_TYPE g_subsMux = portMUX_INITIALIZER_UNLOCKED;
static bool app_connected() { return g_appConn != 0xFFFF; }

// Whether [h] is an app's link (subscribed to readings), not only the
// newest one's.
static bool is_app(uint16_t h) {
  bool app = false;
  portENTER_CRITICAL(&g_subsMux);
  for (int i = 0; i < kMaxSubs; i++)
    if (g_subs[i] == h) app = true;
  portEXIT_CRITICAL(&g_subsMux);
  return app;
}

// ── Page-turn keys: the pod as a Bluetooth keyboard ─────────────────────
// Sheet-music apps (forScore, MobileSheets, Newzik...) turn pages with
// arrow or page keys from a foot pedal. The pod can be that pedal: pair it
// in the tablet's Bluetooth settings, and the gestures the app gives a key
// send it to the tablet (the app does nothing with those). It works with no
// app running.
// Keys characteristic (d5e4000b), saved in flash:
//   write [press, double, hold, style]: each gesture's key, 0 none (the
//     app's action), 1 next page, 2 previous page; style 0 right /
//     left arrows, 1 down / up arrows, 2 Page Down / Page Up.
//   write [0xFF]: forget every paired tablet.
//   read / notify: [press, double, hold, style, host], host: 0 no keyboard
//     host connected; 1 one is, another device (a tablet); 2 one is, and
//     it's the device the app is on (the same connection).
// While any gesture has a key, the pod advertises as a keyboard too, and
// keeps advertising while one of the two (app, tablet) is connected so the
// other can join.
// The keyboard (the HID service, and pairing) is only there while a gesture
// has a key: an iPhone that finds a keyboard pairs with it and hides its
// on-screen keyboard while it's connected, and each pairing takes one of the
// pod's few bond slots (an iPhone whose slot went to another device can't
// connect until it forgets the pod). Keys turned on or all off, the pod
// restarts to add or drop it (the app reconnects by itself).
enum : uint8_t { KEY_NONE = 0, KEY_NEXT = 1, KEY_PREV = 2 };
static uint8_t g_keys[3] = {KEY_NONE, KEY_NONE, KEY_NONE};
static uint8_t g_keyStyle = 0;
static uint8_t g_keyHost = 0;              // as read: 0 none, 1 other, 2 the app's
static uint16_t g_hidConn = 0xFFFF;        // the keyboard host's connection
static NimBLEHIDDevice* g_hid = nullptr;
static NimBLECharacteristic* g_hidInput = nullptr;
static NimBLECharacteristic* keysChr = nullptr;
static bool g_hidUp = false;          // the keyboard is there (see hid_init)
static uint32_t g_keysRebootAt = 0;   // restart to add or drop it (millis())

static bool keys_on() { return g_keys[0] || g_keys[1] || g_keys[2]; }

// A keyboard: report 1 is modifiers, a reserved byte and six keys; the
// output report is the host's LEDs (unused, but hosts expect it).
static const uint8_t HID_KEYBOARD_MAP[] = {
  0x05, 0x01, 0x09, 0x06, 0xA1, 0x01, 0x85, 0x01,
  0x05, 0x07, 0x19, 0xE0, 0x29, 0xE7, 0x15, 0x00, 0x25, 0x01,
  0x75, 0x01, 0x95, 0x08, 0x81, 0x02,
  0x95, 0x01, 0x75, 0x08, 0x81, 0x01,
  0x95, 0x05, 0x75, 0x01, 0x05, 0x08, 0x19, 0x01, 0x29, 0x05, 0x91, 0x02,
  0x95, 0x01, 0x75, 0x03, 0x91, 0x01,
  0x95, 0x06, 0x75, 0x08, 0x15, 0x00, 0x25, 0x65,
  0x05, 0x07, 0x19, 0x00, 0x29, 0x65, 0x81, 0x00,
  0xC0,
};

// HID usages: [style][next, previous].
static const uint8_t KEY_USAGE[3][2] = {
  {0x4F, 0x50},   // right, left arrow
  {0x51, 0x52},   // down, up arrow
  {0x4E, 0x4B},   // Page Down, Page Up
};

static void keys_publish(bool notify) {
  if (!keysChr) return;
  const uint8_t v[5] = {g_keys[0], g_keys[1], g_keys[2], g_keyStyle,
                        g_keyHost};
  keysChr->setValue(v, sizeof v);
  if (notify && keysChr->getSubscribedCount()) keysChr->notify();
}

// Advertisement (31 bytes): flags (3) + the service UUID (18) + the serial
// as manufacturer data (10: company 0xFFFF, the "no company" test ID, then
// the 6 MAC bytes). Scan response: the name, and while page-turn keys are
// on, the keyboard appearance and the HID service, so tablets list it.
static void ble_adv_update() {
  uint8_t mfg[8] = {0xFF, 0xFF};
  const uint64_t mac = ESP.getEfuseMac();
  for (int i = 0; i < 6; i++) mfg[2 + i] = (mac >> (8 * i)) & 0xFF;
  NimBLEAdvertisementData adv, rsp;
  adv.setFlags(BLE_HS_ADV_F_DISC_GEN | BLE_HS_ADV_F_BREDR_UNSUP);
  adv.setCompleteServices(NimBLEUUID(SLIDEPOD_SVC_UUID));
  adv.setManufacturerData(std::string((const char*)mfg, sizeof mfg));
  if (keys_on()) {
    rsp.setAppearance(0x03C1);  // keyboard
    rsp.setCompleteServices16({NimBLEUUID((uint16_t)0x1812)});
  }
  rsp.setName(g_name);
  auto* a = NimBLEDevice::getAdvertising();
  a->setAdvertisementData(adv);
  a->setScanResponseData(rsp);
}

// Advertise while someone else could still join (up to two connections).
// Not only with keys on: a phone the pod's paired with as a keyboard (iOS
// does that whenever it's been opened in the app) reconnects at the system
// level as soon as the pod starts, and with advertising stopped the app's
// scan never found it.
static constexpr int BLE_MAX_CONNS = 2;
// While the app's link is being made fast, nobody else may join (see
// ble_keep_fast): until this time, 0 when not.
static uint32_t g_advHoldUntil = 0;
static bool adv_held() {
  if (g_advHoldUntil && (int32_t)(millis() - g_advHoldUntil) >= 0) g_advHoldUntil = 0;
  return g_advHoldUntil != 0;
}
static void ble_adv_refresh() {
  auto* a = NimBLEDevice::getAdvertising();
  auto* srv = NimBLEDevice::getServer();
  const int n = srv ? srv->getConnectedCount() : 0;
  const bool want = n < BLE_MAX_CONNS && !adv_held();
  if (a->isAdvertising()) a->stop();
  ble_adv_update();
  if (want) a->start();
}

class ServerCb : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer* srv) override {
    // Advertising stops on a connection: carry on if another can join.
    if (srv->getConnectedCount() < BLE_MAX_CONNS && !adv_held())
      NimBLEDevice::getAdvertising()->start();
  }
  // Advertise again when someone leaves (done here rather than by NimBLE's
  // advertiseOnDisconnect, so it can wait out a hold).
  void onDisconnect(NimBLEServer*) override {
    if (!adv_held()) NimBLEDevice::getAdvertising()->start();
  }
};
static ServerCb serverCb;

class KeysWrite : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c) override {
    const std::string v = c->getValue();
    if (v.size() == 1 && (uint8_t)v[0] == 0xFF) {
      NimBLEDevice::deleteAllBonds();
      Serial.println("# keys: forgot paired tablets");
    } else if (v.size() >= 4) {
      for (int i = 0; i < 3; i++) g_keys[i] = (uint8_t)v[i] <= KEY_PREV ? v[i] : KEY_NONE;
      g_keyStyle = (uint8_t)v[3] < 3 ? v[3] : 0;
      Preferences prefs;
      prefs.begin("slidepod", false);
      if (keys_on()) {
        const uint8_t b[4] = {g_keys[0], g_keys[1], g_keys[2], g_keyStyle};
        prefs.putBytes("keys", b, sizeof b);
      } else {
        prefs.remove("keys");
      }
      prefs.end();
      Serial.printf("# keys: press %u double %u hold %u style %u\n", g_keys[0],
                    g_keys[1], g_keys[2], g_keyStyle);
      ble_adv_refresh();
      if (keys_on() != g_hidUp) {
        // Let the write's reply (and the keys' notify) go out first.
        g_keysRebootAt = millis() + 500;
        Serial.printf("# keys: restarting to %s the keyboard\n",
                      keys_on() ? "add" : "drop");
      }
    }
    keys_publish(false);
  }
};
static KeysWrite keysWriteCb;

static void load_keys() {
  Preferences prefs;
  prefs.begin("slidepod", true);
  uint8_t b[4] = {0};
  if (prefs.getBytes("keys", b, sizeof b) == sizeof b) {
    for (int i = 0; i < 3; i++) g_keys[i] = b[i] <= KEY_PREV ? b[i] : KEY_NONE;
    g_keyStyle = b[3] < 3 ? b[3] : 0;
  }
  prefs.end();
}

// Which connection the keyboard host is on: a host subscribes to the input
// report once it has paired.
class HidInputCb : public NimBLECharacteristicCallbacks {
  void onSubscribe(NimBLECharacteristic*, ble_gap_conn_desc* desc,
                   uint16_t subValue) override {
    if (subValue) g_hidConn = desc->conn_handle;
    else if (g_hidConn == desc->conn_handle) g_hidConn = 0xFFFF;
  }
};
static HidInputCb hidInputCb;

static void hid_init(NimBLEServer* srv) {
  g_hidUp = true;
  g_hid = new NimBLEHIDDevice(srv);
  g_hidInput = g_hid->inputReport(1);
  g_hidInput->setCallbacks(&hidInputCb);
  g_hid->outputReport(1);
  g_hid->manufacturer()->setValue("Seventh");
  g_hid->pnp(0x02, 0xE502, 0xA111, 0x0210);  // USB IDs, as ESP32 BLE keyboards use
  g_hid->hidInfo(0x00, 0x01);
  g_hid->reportMap((uint8_t*)HID_KEYBOARD_MAP, sizeof HID_KEYBOARD_MAP);
  g_hid->startServices();
  // Pairing is "just works" and bonded, so the tablet reconnects by itself.
  NimBLEDevice::setSecurityAuth(true, false, true);
  NimBLEDevice::setSecurityIOCap(BLE_HS_IO_NO_INPUT_OUTPUT);
}

// Sends the gesture's key to the keyboard host if it has one. Returns
// KEY_SENT, KEY_NO_HOST (a key, but nobody to send it to), or NOT_A_KEY.
enum KeyResult : uint8_t { NOT_A_KEY, KEY_SENT, KEY_NO_HOST };
static KeyResult ble_key_gesture(uint8_t gesture) {
  const uint8_t k = g_keys[gesture - 1];
  if (k == KEY_NONE) return NOT_A_KEY;
  if (g_hidInput && g_hidInput->getSubscribedCount()) {
    uint8_t r[8] = {0, 0, KEY_USAGE[g_keyStyle][k - 1], 0, 0, 0, 0, 0};
    g_hidInput->setValue(r, sizeof r);
    g_hidInput->notify();
    r[2] = 0;  // and let go
    g_hidInput->setValue(r, sizeof r);
    g_hidInput->notify();
    return KEY_SENT;
  }
  Serial.println("# keys: no keyboard host connected");
  return KEY_NO_HOST;
}

// Once a loop: tell the app when a tablet comes or goes.
static void keys_tick() {
  uint8_t host = 0;
  if (g_hidInput && g_hidInput->getSubscribedCount() > 0)
    host = app_connected() && g_hidConn == g_appConn ? 2 : 1;
  if (host == g_keyHost) return;
  g_keyHost = host;
  static const char* const names[] = {"none", "another device", "the app's device"};
  Serial.printf("# keys: keyboard host %s\n", names[host]);
  keys_publish(true);
}
// The pod's name. Write 1–20 bytes of UTF-8 to rename it, or nothing (an
// empty write) to go back to the default. Saved in flash; advertised from
// the next disconnect (the pod doesn't advertise while connected).
class NameWrite : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c) override {
    std::string v = c->getValue();
    if (v.empty()) {
      v = default_name();
    } else if (!valid_name(v)) {
      c->setValue(g_name);  // refuse: keep reading back the current name
      return;
    }
    Preferences prefs;
    prefs.begin("slidepod", false);
    if (v == default_name()) prefs.remove("name");
    else prefs.putString("name", v.c_str());
    prefs.end();
    g_name = v;
    c->setValue(g_name);
    NimBLEDevice::setDeviceName(g_name);  // the GAP name, read after connecting
    ble_adv_update();  // advertised from the next time it advertises
    Serial.printf("# renamed: %s\n", g_name.c_str());
  }
};
static NameWrite nameWriteCb;

// ── Firmware updates over BLE ───────────────────────────────────────────
// Control (d5e40007, write + notify):
//   app → pod  [1 BEGIN][size u32][hw u8][sha256 ×32]
//              [3 END][sig len u8][ECDSA P-256 signature, DER]
//              [2 ABORT]
//   pod → app  [1 BEGIN][err]          ready (err 0) or refused
//              [4 PROGRESS][bytes u32] written to flash, every 4 KB
//              [5 RESEND][offset u32]  a chunk was missing or didn't fit:
//                                      send again from offset
//              [3 END][err]            installed (0): rebooting into it
//              [6 ERROR][err]          gave up; the old firmware stays
// Data (d5e40008, write without response): [offset u32][bytes].
// Chunks queue in a buffer that a task writes to flash, hashing as it
// goes; at END the hash must match and be signed by our key, or nothing is
// installed. All little-endian.
enum : uint8_t { OTA_BEGIN = 1, OTA_ABORT = 2, OTA_END = 3,
                 OTA_PROGRESS = 4, OTA_RESEND = 5, OTA_ERROR = 6 };
enum : uint8_t { OTA_OK = 0, OTA_E_SIZE = 1, OTA_E_HW = 2, OTA_E_FLASH = 4,
                 OTA_E_HASH = 5, OTA_E_SIG = 6, OTA_E_STATE = 7,
                 OTA_E_SHORT = 8, OTA_E_MSG = 9 };

static NimBLECharacteristic* otaCtrlChr = nullptr;
static volatile bool g_otaActive = false;
static volatile uint8_t g_otaFailed = OTA_OK;   // set by the writer task
static volatile uint32_t g_otaWritten = 0;      // bytes in flash
static uint32_t g_otaSize = 0;
static uint32_t g_otaQueued = 0;                // bytes accepted so far
static bool g_otaResendSent = false;            // one RESEND per gap
static uint8_t g_otaSha[32];
static mbedtls_sha256_context g_otaShaCtx;
static StreamBufferHandle_t g_otaBuf = nullptr;
static uint32_t g_otaRebootAt = 0;
// END, handed to the writer task: checking the signature needs more stack
// than the BLE host task has (it overflowed and rebooted the pod).
static volatile bool g_otaEndRequested = false;
static uint8_t g_otaSig[80];
static size_t g_otaSigLen = 0;
static uint32_t g_otaEndAt = 0;

static void ota_event(uint8_t kind, uint32_t value, bool u32) {
  if (!otaCtrlChr) return;
  uint8_t b[5] = {kind, (uint8_t)value, (uint8_t)(value >> 8),
                  (uint8_t)(value >> 16), (uint8_t)(value >> 24)};
  otaCtrlChr->setValue(b, u32 ? 5 : 2);
  otaCtrlChr->notify();
}

static void ota_fail(uint8_t err) {
  if (g_otaActive) Update.abort();
  g_otaActive = false;
  Serial.printf("# ota: failed, error %u\n", err);
  ota_event(OTA_ERROR, err, false);
}

static uint8_t ota_verify(const uint8_t* sig, size_t sigLen) {
  if (g_otaFailed) return g_otaFailed;
  if (g_otaWritten != g_otaSize) return OTA_E_SHORT;
  uint8_t hash[32];
  mbedtls_sha256_finish(&g_otaShaCtx, hash);
  if (memcmp(hash, g_otaSha, 32) != 0) return OTA_E_HASH;
  mbedtls_pk_context pk;
  mbedtls_pk_init(&pk);
  int rc = mbedtls_pk_parse_public_key(
      &pk, (const unsigned char*)SLIDEPOD_OTA_PUBLIC_KEY,
      sizeof SLIDEPOD_OTA_PUBLIC_KEY);
  if (rc == 0)
    rc = mbedtls_pk_verify(&pk, MBEDTLS_MD_SHA256, hash, sizeof hash, sig, sigLen);
  mbedtls_pk_free(&pk);
  return rc == 0 ? OTA_OK : OTA_E_SIG;
}

// Checks the image and installs it (on the writer task: see g_otaSig).
static void ota_finish() {
  g_otaEndRequested = false;
  const uint8_t err = ota_verify(g_otaSig, g_otaSigLen);
  if (err) { ota_fail(err); return; }
  if (!Update.end(true)) { ota_fail(OTA_E_FLASH); return; }
  g_otaActive = false;
  Serial.println("# ota: installed, rebooting");
  ota_event(OTA_END, OTA_OK, false);
  g_otaRebootAt = millis() + 1000;  // let the notify go out first
}

// Drains the buffer into flash (a flash erase takes tens of ms: not in the
// BLE callback), and finishes the update once END has come and everything
// queued is written.
static void ota_task(void*) {
  static uint8_t chunk[4096];
  for (;;) {
    const size_t n = xStreamBufferReceive(g_otaBuf, chunk, sizeof chunk, pdMS_TO_TICKS(50));
    if (n && g_otaActive && !g_otaFailed) {
      if (Update.write(chunk, n) != n) {
        g_otaFailed = OTA_E_FLASH;
      } else {
        mbedtls_sha256_update(&g_otaShaCtx, chunk, n);
        const uint32_t before = g_otaWritten;
        g_otaWritten = before + n;
        if (g_otaWritten / 4096 != before / 4096 || g_otaWritten == g_otaSize)
          ota_event(OTA_PROGRESS, g_otaWritten, true);
      }
    }
    if (g_otaEndRequested && g_otaActive) {
      if (g_otaWritten >= g_otaQueued || g_otaFailed) ota_finish();
      else if (millis() - g_otaEndAt > 3000) { g_otaEndRequested = false; ota_fail(OTA_E_SHORT); }
    }
  }
}

class OtaCtrlWrite : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c) override {
    const std::string v = c->getValue();
    if (v.empty()) return;
    const uint8_t* b = (const uint8_t*)v.data();
    switch (b[0]) {
      case OTA_BEGIN: {
        if (v.size() != 38) { ota_event(OTA_BEGIN, OTA_E_MSG, false); return; }
        if (g_otaActive) Update.abort();
        g_otaActive = false;
        const uint32_t size = b[1] | (b[2] << 8) | (b[3] << 16) | ((uint32_t)b[4] << 24);
        if (b[5] != SLIDEPOD_REV) { ota_event(OTA_BEGIN, OTA_E_HW, false); return; }
        if (!size || !Update.begin(size)) { ota_event(OTA_BEGIN, OTA_E_SIZE, false); return; }
        memcpy(g_otaSha, b + 6, 32);
        mbedtls_sha256_init(&g_otaShaCtx);
        mbedtls_sha256_starts(&g_otaShaCtx, 0);
        if (!g_otaBuf) {
          g_otaBuf = xStreamBufferCreate(16 * 1024, 1);
          xTaskCreatePinnedToCore(ota_task, "ota", 12288, nullptr, 1, nullptr, 0);
        }
        xStreamBufferReset(g_otaBuf);
        g_otaSize = size;
        g_otaQueued = 0;
        g_otaWritten = 0;
        g_otaFailed = OTA_OK;
        g_otaResendSent = false;
        g_otaEndRequested = false;
        g_otaActive = true;
        Serial.printf("# ota: receiving %u bytes\n", size);
        ota_event(OTA_BEGIN, OTA_OK, false);
        return;
      }
      case OTA_END: {
        if (!g_otaActive) { ota_event(OTA_ERROR, OTA_E_STATE, false); return; }
        if (v.size() < 3 || v.size() != 2u + b[1] || b[1] > sizeof g_otaSig) {
          ota_fail(OTA_E_MSG);
          return;
        }
        memcpy(g_otaSig, b + 2, b[1]);
        g_otaSigLen = b[1];
        g_otaEndAt = millis();
        g_otaEndRequested = true;  // the writer task checks and installs
        return;
      }
      case OTA_ABORT:
        if (g_otaActive) ota_fail(OTA_E_STATE);
        return;
    }
  }
};
static OtaCtrlWrite otaCtrlCb;

class OtaDataWrite : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c) override {
    if (!g_otaActive || g_otaFailed) return;
    const std::string v = c->getValue();
    if (v.size() < 5) return;
    const uint8_t* b = (const uint8_t*)v.data();
    const uint32_t off = b[0] | (b[1] << 8) | (b[2] << 16) | ((uint32_t)b[3] << 24);
    const size_t len = v.size() - 4;
    if (off < g_otaQueued) return;  // a repeat of what we have
    if (off > g_otaQueued || off + len > g_otaSize ||
        xStreamBufferSpacesAvailable(g_otaBuf) < len) {
      // A gap, or no room: ask for it again (once until it comes).
      if (!g_otaResendSent) ota_event(OTA_RESEND, g_otaQueued, true);
      g_otaResendSent = true;
      return;
    }
    xStreamBufferSend(g_otaBuf, b + 4, len, 0);
    g_otaQueued += len;
    g_otaResendSent = false;
  }
};
static OtaDataWrite otaDataCb;

static bool ota_busy() { return g_otaActive; }

static bool ble_connected() {
  NimBLEServer* srv = NimBLEDevice::getServer();
  return srv && srv->getConnectedCount() > 0;
}

// ── Rollback ────────────────────────────────────────────────────────────
// After an update the bootloader starts the new firmware on probation: if
// it resets before saying it works, the bootloader goes back to the
// previous one. The Arduino core says so at once unless this returns true;
// we say so once BLE is up and it has run CONFIRM_MS (see ota_confirm).
// extern "C": the core's weak default is C; a C++ definition wouldn't
// replace it (the first test image marked itself good straight away).
extern "C" bool verifyRollbackLater() { return true; }

static constexpr uint32_t CONFIRM_MS = 15000;

static void ota_confirm() {
  static bool done = false;
  if (done || millis() < CONFIRM_MS) return;
  done = true;
  esp_ota_img_states_t state;
  const esp_partition_t* running = esp_ota_get_running_partition();
  if (esp_ota_get_state_partition(running, &state) == ESP_OK &&
      state == ESP_OTA_IMG_PENDING_VERIFY) {
    esp_ota_mark_app_valid_cancel_rollback();
    Serial.println("# firmware confirmed after an update");
  }
}

// The pod's loop: a failure the writer task flagged, and the reboot.
static void ota_poll() {
  if (g_otaActive && g_otaFailed) ota_fail(g_otaFailed);
  if (g_otaRebootAt && (int32_t)(millis() - g_otaRebootAt) >= 0) ESP.restart();
  if (g_keysRebootAt && (int32_t)(millis() - g_keysRebootAt) >= 0) ESP.restart();
}

// An app subscribed to the readings ([on]) or left. The latest is the
// app whose link is kept fast.
static void app_sub(uint16_t h, bool on) {
  portENTER_CRITICAL(&g_subsMux);
  for (int i = 0; i < kMaxSubs; i++)
    if (g_subs[i] == h) g_subs[i] = 0xFFFF;
  if (on) {
    for (int i = 0; i < kMaxSubs; i++)
      if (g_subs[i] == 0xFFFF) { g_subs[i] = h; break; }
    if (g_appConn != h) g_appRefused = false;
    g_appConn = h;
  } else if (g_appConn == h) {
    g_appConn = 0xFFFF;
    for (int i = 0; i < kMaxSubs; i++)
      if (g_subs[i] != 0xFFFF) g_appConn = g_subs[i];
    g_appRefused = false;
  }
  portEXIT_CRITICAL(&g_subsMux);
}

// Debug: log raw GAP connect/disconnect events (status / reason codes).
static int gap_log(struct ble_gap_event* ev, void*) {
  switch (ev->type) {
    case BLE_GAP_EVENT_CONNECT:
      Serial.printf("# BLE connect status=%d handle=%d\n",
                    ev->connect.status, ev->connect.conn_handle);
      break;
    case BLE_GAP_EVENT_DISCONNECT:
      Serial.printf("# BLE disconnect reason=0x%03x\n", ev->disconnect.reason);
      app_sub(ev->disconnect.conn.conn_handle, false);
      break;
    case BLE_GAP_EVENT_CONN_UPDATE:
      Serial.printf("# BLE conn update status=%d handle=%d\n",
                    ev->conn_update.status, ev->conn_update.conn_handle);
      // 0x23B, unacceptable parameters: the app's phone won't take 7.5 ms
      // (iOS). A collision (0x223) is worth asking again.
      if (ev->conn_update.status == BLE_HS_ERR_HCI_BASE + 0x3B &&
          ev->conn_update.conn_handle == g_appConn)
        g_appRefused = true;
      break;
    case BLE_GAP_EVENT_SUBSCRIBE:
      Serial.printf("# BLE subscribe notify=%d reason=%d\n", ev->subscribe.cur_notify,
                    ev->subscribe.reason);
      if (posChr && ev->subscribe.attr_handle == posChr->getHandle() &&
          ev->subscribe.reason != BLE_GAP_SUBSCRIBE_REASON_RESTORE)
        app_sub(ev->subscribe.conn_handle, ev->subscribe.cur_notify);
      break;
  }
  return 0;
}

// Ask for the fastest BLE connection interval (7.5 ms) once the phone
// subscribes. Android otherwise settles on 45 ms ("balanced") right after
// service discovery, which adds up to 45 ms (avg ~22 ms) before each
// notify goes out. Requesting at subscribe time lands after Android's own
// update, so it isn't overridden. (iOS rejects < 15 ms and keeps its own.)
class FastConnOnSubscribe : public NimBLECharacteristicCallbacks {
  void onSubscribe(NimBLECharacteristic*, ble_gap_conn_desc* desc,
                   uint16_t subValue) override {
    // Which app it is: app_sub(), from gap_log, which sees a restored
    // subscription for what it is.
    if (!subValue || desc->conn_handle != g_appConn) return;
    // Units: interval 1.25 ms (6 = 7.5 ms), timeout 10 ms (200 = 2 s).
    g_appAskedMs = millis();
    NimBLEDevice::getServer()->updateConnParams(desc->conn_handle, 6, 6, 0, 200);
  }
};
static FastConnOnSubscribe fastConnCb;

// Keeps the app's link fast: 7.5 ms, or 15-30 ms for a phone that turns
// 7.5 ms down as unacceptable (iOS takes 15 ms and up, max at least 15 ms
// over min). Re-checked every 1.5 s: a request can collide with the
// phone's own update (0x223) and NimBLE won't retry; an accepted one takes
// ~360 ms to apply, and asking again sooner cancels it (0x23B).
//
// A tablet paired for page turns reconnects as a keyboard by itself,
// whenever the pod's in range: closed, in a backpack across the room
// (2026-12-20). With its link up the app's link can't be retimed: the pod's
// controller refuses its own request (0x212) and the phone's collide
// (0x23), so a phone that connected second stayed on Android's 50 ms. A
// link made fast before the tablet joins stays fast. So when the app's link
// isn't where it should be and the keyboard host is connected, the pod
// drops the keyboard host and doesn't advertise (it can't come back) until
// the app's link is fast or 8 s have gone. Then the tablet reconnects by
// itself.
static void ble_keep_fast() {
  static uint32_t lastCheck = 0;
  static uint8_t tries = 0;
  static uint16_t triesFor = 0xFFFF;
  static bool dropped = false;  // the keyboard host, for this app link
  if (millis() - lastCheck < 1500) return;
  lastCheck = millis();
  auto* srv = NimBLEDevice::getServer();
  // Handles get reused across connections, so reset whenever the app's off.
  if (!srv || !app_connected()) {
    tries = 0;
    triesFor = 0xFFFF;
    g_ledFromApp = false;  // app gone: the pod owns the LED again
    if (g_otaActive) {     // the app left mid-update: keep the old firmware
      Update.abort();
      g_otaActive = false;
      Serial.println("# ota: app disconnected, abandoned");
    }
    if (g_advHoldUntil) {
      g_advHoldUntil = 0;
      ble_adv_refresh();
    }
    return;
  }
  if (triesFor != g_appConn) {
    triesFor = g_appConn;
    tries = 0;
    dropped = false;
  }
  // The keyboard host's 8 s are up, retimed or not: it may come back.
  if (g_advHoldUntil && (int32_t)(millis() - g_advHoldUntil) >= 0) {
    Serial.println("# link: keyboard host's hold is over");
    g_advHoldUntil = 0;
    ble_adv_refresh();
  }
  NimBLEConnInfo info = srv->getPeerIDInfo(g_appConn);
  const uint16_t now = info.getConnInterval();
  const uint16_t want = g_appRefused ? 24 : 6;
  if (now <= want || tries >= 8) {
    if (g_advHoldUntil) {  // done: the tablet may come back
      Serial.printf("# link: app at %u, keyboard host may reconnect\n", now);
      g_advHoldUntil = 0;
      ble_adv_refresh();
    }
    return;
  }
  // The keyboard host connected (another app's link is left alone): drop
  // it, and hold it off while this one's retimed. Once a connection.
  if (!dropped && g_hidConn != 0xFFFF && !is_app(g_hidConn)) {
    dropped = true;
    Serial.printf("# link: app at %u with keyboard host %d connected: "
                  "dropping it for a moment\n", now, g_hidConn);
    g_advHoldUntil = millis() + 8000;
    if (NimBLEDevice::getAdvertising()->isAdvertising())
      NimBLEDevice::getAdvertising()->stop();
    srv->disconnect(g_hidConn);
    return;  // ask once it's gone
  }
  // The last request's still applying (the subscribe's, moments ago).
  if (millis() - g_appAskedMs < 1500) return;
  tries++;
  g_appAskedMs = millis();
  ble_gap_upd_params prm = {};
  prm.itvl_min = g_appRefused ? 12 : 6;
  prm.itvl_max = want;
  prm.latency = 0;
  prm.supervision_timeout = 200;  // 2 s
  prm.min_ce_len = BLE_GAP_INITIAL_CONN_MIN_CE_LEN;
  prm.max_ce_len = BLE_GAP_INITIAL_CONN_MAX_CE_LEN;
  const int rc = ble_gap_update_params(g_appConn, &prm);
  Serial.printf("# link: app at %u, asked %u-%u, rc %d\n", now, prm.itvl_min,
                prm.itvl_max, rc);
}

static void ble_init() {
  load_serial();
  load_name();
  NimBLEDevice::init(g_name);
  NimBLEDevice::setPower(ESP_PWR_LVL_P9);
  NimBLEDevice::setCustomGapHandler(gap_log);

  auto* srv = NimBLEDevice::createServer();
  srv->advertiseOnDisconnect(false);  // ServerCb::onDisconnect does
  srv->setCallbacks(&serverCb);
  load_keys();

  auto* svc = srv->createService(SLIDEPOD_SVC_UUID);
  posChr = svc->createCharacteristic(
    SLIDEPOD_POS_UUID,
    NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::NOTIFY
  );
  posChr->setCallbacks(&fastConnCb);
  svc->createCharacteristic(
    SLIDEPOD_LED_UUID,
    NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR
  )->setCallbacks(&ledWriteCb);
  auto* levelChr = svc->createCharacteristic(
    SLIDEPOD_LED_LEVEL_UUID,
    NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR
  );
  {
    const uint8_t level = g_ledLevel;
    levelChr->setValue(&level, 1);
  }
  levelChr->setCallbacks(&ledLevelWriteCb);
  auto* nameChr = svc->createCharacteristic(
    SLIDEPOD_NAME_UUID,
    NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::WRITE
  );
  nameChr->setValue(g_name);
  nameChr->setCallbacks(&nameWriteCb);
  // Who this pod is, as JSON. A custom characteristic rather than Device
  // Information's serial number, which Web Bluetooth blocks.
  // "btn": how many buttons the app can give actions to.
  // "pitch": 1 when the pod hears the notes itself (the accelerometer is up),
  // so the app takes pitch from here and leaves the phone's mic off.
  // "tof": the distance sensor found at boot (VL53L1X or VL53L4CD on rev
  // 0.2), so the app can record what each round was played with.
  char info[160];
  snprintf(info, sizeof info,
           "{\"serial\":\"%s\",\"fw\":\"%s\",\"hw\":%d,\"ota\":1,\"btn\":%d,\"pitch\":%d,"
           "\"tof\":\"%s\"}",
           g_serial, SLIDEPOD_FW, SLIDEPOD_REV, SLIDEPOD_BUTTONS, pitch_pickup() ? 1 : 0,
           TOF_NAME);
  svc->createCharacteristic(SLIDEPOD_INFO_UUID, NIMBLE_PROPERTY::READ)
     ->setValue(std::string(info));
  // Battery: see battery_update().
  powerChr = svc->createCharacteristic(
    SLIDEPOD_POWER_UUID,
    NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::NOTIFY
  );
  // Button gestures: see ble_button().
  buttonChr = svc->createCharacteristic(
    SLIDEPOD_BUTTON_UUID,
    NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::NOTIFY
  );
  // Page-turn keys: see KeysWrite.
  keysChr = svc->createCharacteristic(
    SLIDEPOD_KEYS_UUID,
    NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::NOTIFY
  );
  keysChr->setCallbacks(&keysWriteCb);
  keys_publish(false);
  // Firmware updates: see OtaCtrlWrite.
  otaCtrlChr = svc->createCharacteristic(
    SLIDEPOD_OTA_CTRL_UUID,
    NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::NOTIFY
  );
  otaCtrlChr->setCallbacks(&otaCtrlCb);
  svc->createCharacteristic(
    SLIDEPOD_OTA_DATA_UUID,
    NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR
  )->setCallbacks(&otaDataCb);
  svc->start();
  if (keys_on()) hid_init(srv);  // only with keys: see "Page-turn keys"

  ble_adv_update();  // see there for what's in it
  NimBLEDevice::getAdvertising()->start();  // starts the GATT server too
  // The layout's changed since the last start (the keyboard added or
  // dropped, or the first start of firmware that drops it): tell paired
  // devices to look again, now or when they next connect (NimBLE keeps it
  // for them). Else an iPhone keeps the layout it saw, keyboard and all,
  // and goes on connecting to the pod as a keyboard.
  {
    Preferences prefs;
    prefs.begin("slidepod", false);
    const uint8_t layout = g_hidUp ? 1 : 0;
    if (prefs.getUChar("gatt", 0xFF) != layout) {
      ble_svc_gatt_changed(0x0001, 0xFFFF);
      prefs.putUChar("gatt", layout);
      Serial.printf("# gatt: layout changed (keyboard %s): told paired devices\n",
                    g_hidUp ? "on" : "off");
    }
    prefs.end();
  }
  Serial.printf("# %s, serial %s, firmware %s\n", g_name.c_str(), g_serial,
                SLIDEPOD_FW);
}

// 10-byte LE payload: raw_mm(u16) + filt_mm(u16) + position(u16, 0–10000)
//   raw_mm = filt_mm = 0xFFFF: no ToF reading this cycle.
//   filt_mm now repeats raw_mm (filtering moved to the app); the slot is
//   kept so older app builds still parse the packet.
//                    + pitch(u16, 0.1 Hz units, 0 = none)
//                    + level(u16, 0.1 mg units): how hard the tube vibrates,
//                      the window pitch was found in (0.6.8+; Long Tones
//                      scores the volume's steadiness by it). Older apps read
//                      the first 8 bytes and ignore the rest.
//                    + gravity x, y, z (i16 each, mg, the accelerometer's
//                      axes; all 0 = none), which way is down (0.6.9+).
// [tofMs]: when the ToF reading was taken (millis()). The packet ends with
// it and the pitch's moment, each the low 16 bits of millis(): the app
// knows the time to within a minute and fills in the rest.
static void ble_notify(uint16_t raw, uint16_t filt, uint16_t pos10k,
                       uint16_t pitch10, uint16_t lvl10, uint32_t tofMs,
                       uint32_t pitchMs) {
  if (!posChr || !app_connected()) return;
  if (g_otaActive) return;  // the link is busy with the update
  uint8_t buf[20];
  buf[0] = raw;       buf[1] = raw >> 8;
  buf[2] = filt;      buf[3] = filt >> 8;
  buf[4] = pos10k;    buf[5] = pos10k >> 8;
  buf[6] = pitch10;   buf[7] = pitch10 >> 8;
  buf[8] = lvl10;     buf[9] = lvl10 >> 8;
  for (int k = 0; k < 3; k++) {
    const float g = g_grav[k];
    const int16_t v = g >= 32767.0f ? 32767 : g <= -32767.0f ? -32767 : (int16_t)lroundf(g);
    buf[10 + 2 * k] = (uint16_t)v;
    buf[11 + 2 * k] = (uint16_t)v >> 8;
  }
  buf[16] = tofMs;    buf[17] = tofMs >> 8;
  buf[18] = pitchMs;  buf[19] = pitchMs >> 8;
  posChr->setValue(buf, sizeof(buf));
  // To each app, not every subscriber: see app_sub (a restored one isn't).
  uint16_t subs[kMaxSubs];
  portENTER_CRITICAL(&g_subsMux);
  for (int i = 0; i < kMaxSubs; i++) subs[i] = g_subs[i];
  portEXIT_CRITICAL(&g_subsMux);
  for (int i = 0; i < kMaxSubs; i++) {
    if (subs[i] == 0xFFFF) continue;
    os_mbuf* om = ble_hs_mbuf_from_flat(buf, sizeof buf);
    if (om) ble_gattc_notify_custom(subs[i], posChr->getHandle(), om);
  }
}
// Button gesture for the app: [gesture, seq]. gesture 1 = press, 2 = double
// press, 3 = hold; seq counts up per gesture so the app can drop repeats.
static void ble_button(uint8_t gesture) {
  static uint8_t seq = 0;
  if (!buttonChr) return;
  const uint8_t buf[2] = {gesture, ++seq};
  buttonChr->setValue(buf, sizeof buf);
  if (buttonChr->getSubscribedCount()) buttonChr->notify();
}
#else
enum KeyResult : uint8_t { NOT_A_KEY, KEY_SENT, KEY_NO_HOST };
static KeyResult ble_key_gesture(uint8_t) { return NOT_A_KEY; }
static void keys_tick() {}
static void ble_button(uint8_t) {}
static void ble_init() {}
static void ble_keep_fast() {}
static void load_led_level() {}
static void led_level_save() {}
static bool ota_busy() { return false; }
static bool ble_connected() { return false; }
static bool app_connected() { return false; }
static void ota_poll() {}
static void ota_confirm() {}
static void ble_notify(uint16_t, uint16_t, uint16_t, uint16_t, uint16_t, uint32_t,
                       uint32_t) {}
#endif

// ── Slide geometry (mm) — calibrate with cal_offset / cal_len over BLE ──
static constexpr float DIST_CLOSED = 50.0f;    // ToF reading at position 0
static constexpr float DIST_OPEN   = 550.0f;   // ToF reading at position 7


// The LED PWM is 12-bit, so dim levels keep their colour (at 8 bits, 5 %
// brightness would leave most colours a step or two of PWM).
static constexpr int LED_PWM_BITS = 12;
static constexpr int LED_PWM_MAX = (1 << LED_PWM_BITS) - 1;

// One channel's PWM duty for a 0–1 level at the brightness.
static int led_duty(float v, float gain) {
  if (v <= 0) return 0;
  const int d = (int)(v * gain * LED_PWM_MAX + 0.5f);
  return d < 1 ? 1 : d;  // dim, not off
}

// The three LEDs aren't equally bright: red runs at ~1.3 mA (1k), green and
// blue at several mA (33 R), and green looks brightest to the eye. Each
// channel's weight, so a mix comes out the colour asked for (all three on
// reads white, not cyan). Set on the bench by eye ("led gain" on serial).
static float g_ledWeight[3] = {1.0f, 0.18f, 0.30f};

// Shows (r, g, b) at the brightness: weighted for the LEDs, then scaled
// back up so the colour's strongest channel is where it asked (a single
// LED stays at full; a mix is limited by its dimmest part, red).
// Brightness goes through a 2.2 gamma so the app's slider looks even.
static void setRgb8(uint8_t r, uint8_t g, uint8_t b) {
  const float gain = powf(g_ledLevel / 100.0f, 2.2f);
  float c[3] = {r * g_ledWeight[0], g * g_ledWeight[1], b * g_ledWeight[2]};
  const float top = max(c[0], max(c[1], c[2]));
  const float want = max(r, max(g, b)) / 255.0f;
  int d[3] = {0, 0, 0};
  for (int i = 0; i < 3 && top > 0; i++) d[i] = led_duty(c[i] / top * want, gain);
  // Only touch the PWM when a duty changes.
  static int last[3] = {-1, -1, -1};
  if (d[0] == last[0] && d[1] == last[1] && d[2] == last[2]) return;
  for (int i = 0; i < 3; i++) last[i] = d[i];
  // Active-low: full scale minus the duty (full scale = steady high = off).
  analogWrite(PIN_LED_R, LED_PWM_MAX - d[0]);
  analogWrite(PIN_LED_G, LED_PWM_MAX - d[1]);
  analogWrite(PIN_LED_B, LED_PWM_MAX - d[2]);
}

// Bench tuning over USB serial, a line at a time:
//   led rgb R G B     show that colour (0–255) over everything, until
//   led off           gives the LED back
//   led gain R G B    set the channel weights (e.g. led gain 1 0.18 0.3)
static bool g_ledBench = false;
static uint8_t g_benchRgb[3] = {0, 0, 0};
static void led_serial_tick() {
  static char line[48];
  static uint8_t n = 0;
  while (Serial.available()) {
    const char ch = (char)Serial.read();
    if (ch != '\n' && ch != '\r') {
      if (n < sizeof line - 1) line[n++] = ch;
      continue;
    }
    line[n] = 0;
    n = 0;
    int r, g, b;
    float wr, wg, wb;
    if (sscanf(line, "led rgb %d %d %d", &r, &g, &b) == 3) {
      g_benchRgb[0] = constrain(r, 0, 255);
      g_benchRgb[1] = constrain(g, 0, 255);
      g_benchRgb[2] = constrain(b, 0, 255);
      g_ledBench = true;
    } else if (strcmp(line, "led off") == 0) {
      g_ledBench = false;
    } else if (sscanf(line, "led gain %f %f %f", &wr, &wg, &wb) == 3) {
      g_ledWeight[0] = wr;
      g_ledWeight[1] = wg;
      g_ledWeight[2] = wb;
    } else {
      continue;
    }
    Serial.printf("# led: weights %.3f %.3f %.3f%s\n", g_ledWeight[0],
                  g_ledWeight[1], g_ledWeight[2], g_ledBench ? ", bench colour" : "");
  }
}

static void setRgb(bool r, bool g, bool b) {
  setRgb8(r ? 255 : 0, g ? 255 : 0, b ? 255 : 0);
}

// A slow breath, 0–1, for the pulsing lights (searching, charging).
static constexpr uint32_t PULSE_MS = 2000;
static float breath(uint32_t now) {
  return 0.5f - 0.5f * cosf(2 * PI * (now % PULSE_MS) / PULSE_MS);
}

// Plugged in, no app: white, pulsing while it charges, steady once (by the
// estimate) it's full. Never quite out, so it's plainly on.
static void charge_light(uint32_t now, bool full) {
  const uint8_t w = full ? 255 : (uint8_t)(25 + 230 * breath(now));
  setRgb8(w, w, w);
}

// ── Battery ─────────────────────────────────────────────────────────────
// 1S LiPo, read through a 1M/1M divider every 2 s and smoothed. Off USB the
// level comes from the resting-voltage curve. On USB it's an estimate: the
// charger's STAT pin isn't wired to us, and charging lifts the voltage.
//  - constant current (~300 mA, below 4.18 V): the cell reads about
//    CHARGE_LIFT_MV high, so take that off before the curve.
//  - constant voltage (held at 4.2 V while the current tapers): the voltage
//    says nothing more, so ramp from there to 100 % over CV_MINUTES, then
//    call it full.
static constexpr uint8_t BATTERY_UNKNOWN = 0xFF;
static uint8_t g_batteryPct = BATTERY_UNKNOWN;
static uint16_t g_batteryMv = 0;
static bool g_usbPower = false;
static bool g_charged = false;  // on USB, and (by the estimate) full
static constexpr float CHARGE_LIFT_MV = 120;
static constexpr float CV_ENTRY_MV = 4180;
static constexpr float CV_MINUTES = 40;

// Percent for a resting cell voltage (mV), from a typical LiPo curve.
static uint8_t lipo_percent(float mv) {
  static const float curve[][2] = {
    {3300, 0}, {3500, 5}, {3600, 10}, {3700, 25}, {3750, 35}, {3800, 45},
    {3850, 55}, {3900, 63}, {4000, 78}, {4100, 90}, {4200, 100},
  };
  constexpr int n = sizeof curve / sizeof curve[0];
  if (mv <= curve[0][0]) return 0;
  if (mv >= curve[n - 1][0]) return 100;
  for (int i = 1; i < n; i++) {
    if (mv <= curve[i][0]) {
      const float t = (mv - curve[i - 1][0]) / (curve[i][0] - curve[i - 1][0]);
      return (uint8_t)(curve[i - 1][1] + t * (curve[i][1] - curve[i - 1][1]) + 0.5f);
    }
  }
  return 100;
}

#if !defined(WOKWI_SIM)
// Returns true when the reading changed enough to tell the app.
static bool battery_update() {
  static uint32_t last = 0;
  static float smooth = 0;
  if (last && millis() - last < 2000) return false;
  last = millis();
  uint32_t sum = 0;
  for (int i = 0; i < 16; i++) sum += analogReadMilliVolts(PIN_VBAT_SENSE);
  const float mv = 2.0f * sum / 16;  // undo the 1M/1M divider
  smooth = smooth == 0 ? mv : smooth + 0.2f * (mv - smooth);
  const bool usb = analogReadMilliVolts(PIN_VBUS_SENSE) > 1500;  // 2.5 V on USB
  static uint32_t cvSince = 0;  // when charging reached constant voltage
  static uint8_t cvFrom = 0;    // the estimate then
  uint8_t pct;
  bool charged = false;
  if (smooth < 2500) {
    // No cell (or a dead one behind its protection).
    pct = BATTERY_UNKNOWN;
    cvSince = 0;
  } else if (!usb) {
    pct = lipo_percent(smooth);
    cvSince = 0;
  } else if (smooth < CV_ENTRY_MV) {
    pct = lipo_percent(smooth - CHARGE_LIFT_MV);
    cvSince = 0;
  } else {
    if (!cvSince) {
      cvSince = millis() | 1;
      cvFrom = lipo_percent(CV_ENTRY_MV - CHARGE_LIFT_MV);
    }
    const float mins = (millis() - cvSince) / 60000.0f;
    pct = (uint8_t)min(100.0f, cvFrom + (100 - cvFrom) * mins / CV_MINUTES + 0.5f);
    charged = mins >= CV_MINUTES;
  }
  // The estimate only rises while charging (the voltage jitters).
  if (usb && g_usbPower && pct != BATTERY_UNKNOWN && g_batteryPct != BATTERY_UNKNOWN &&
      pct < g_batteryPct)
    pct = g_batteryPct;
  const bool changed =
      pct != g_batteryPct || usb != g_usbPower || charged != g_charged;
  g_charged = charged;
  g_batteryPct = pct;
  g_batteryMv = (uint16_t)smooth;
  g_usbPower = usb;
  return changed;
}
#else
static bool battery_update() { return false; }
#endif

#if !defined(WOKWI_SIM) && !defined(SLIDEPOD_NO_BLE)
// 6 bytes: percent (0–100, 0xFF = unknown; on USB, an estimate), flags
// (bit 0: on USB power, bit 1: charged), battery mV (u16 LE), and from
// 0.6.7 the board's temperature in 0.01 °C (i16 LE, INT16_MIN = unknown).
static int16_t g_tempSent = INT16_MIN;
static void ble_power(bool notify) {
  if (!powerChr) return;
  if (g_hid && g_batteryPct != BATTERY_UNKNOWN) g_hid->setBatteryLevel(g_batteryPct);
  g_tempSent = pod_temp_centi();
  const uint16_t t = (uint16_t)g_tempSent;
  const uint8_t v[6] = {g_batteryPct,
                        (uint8_t)((g_usbPower ? 1 : 0) | (g_charged ? 2 : 0)),
                        (uint8_t)g_batteryMv, (uint8_t)(g_batteryMv >> 8),
                        (uint8_t)t, (uint8_t)(t >> 8)};
  powerChr->setValue(v, sizeof v);
  if (notify && powerChr->getSubscribedCount()) powerChr->notify();
}
// The temperature moved enough (0.2 °C) to tell the app.
static bool temp_changed() {
  const int16_t t = pod_temp_centi();
  if (t == g_tempSent) return false;
  return t == INT16_MIN || g_tempSent == INT16_MIN || abs(t - g_tempSent) >= 20;
}
#else
static void ble_power(bool) {}
static bool temp_changed() { return false; }
#endif

// ── Auto-off ─────────────────────────────────────────────────────────────
// A pod left on (a student forgetting the switch in the case) would run its
// battery flat in about 6 h. After AUTO_OFF_MS on battery with the slide
// still, no app connected and no update coming in, it turns itself off:
// deep sleep with no wake source (a few hundred µA for the whole board).
// The switch is the way back on. Rev 0.3 has no switch, so there the side
// button wakes it instead (a deep-sleep wake restarts from setup()).
#if !defined(WOKWI_SIM) && SLIDEPOD_REV >= 3
  #define AUTO_OFF_HOW_ON "press the button"
#else
  #define AUTO_OFF_HOW_ON "switch off and on"
#endif
#ifndef SLIDEPOD_AUTO_OFF_MIN
#define SLIDEPOD_AUTO_OFF_MIN 10
#endif
static constexpr uint32_t AUTO_OFF_MS = SLIDEPOD_AUTO_OFF_MIN * 60UL * 1000UL;
static constexpr int AUTO_OFF_MOVE_MM = 15;   // smaller changes are noise

static uint32_t g_lastActivityMs = 0;
static int g_activityMm = -1;   // the reading at the last movement

static bool button_down();
static void sleep_now();

// Rev 0.3 has no power switch: off is deep sleep, and plugged in while off
// it wakes to show it charging, Bluetooth and sensors off (charge_mode).
// Earlier revisions' switch cuts the chip's power: off is off.
#if !defined(WOKWI_SIM) && !defined(SLIDEPOD_NO_BLE) && SLIDEPOD_REV >= 3
#define CHARGE_WHILE_OFF 1
// Turned off while plugged in: the wake that follows is to show charging.
RTC_DATA_ATTR static bool g_offOnUsb = false;
static bool usb_present() { return analogReadMilliVolts(PIN_VBUS_SENSE) > 1500; }
#else
#define CHARGE_WHILE_OFF 0
#endif

// Turns the pod off: deep sleep until the switch (rev 0.3: the button).
static void power_off() {
  tof_stop();
  imu_off();
  // Three blue blinks, so it's clear the pod turned itself off.
  for (int i = 0; i < 3; i++) {
    setRgb(false, false, true);
    delay(150);
    setRgb(false, false, false);
    delay(150);
  }
  sleep_now();
}

// Deep sleep, the pod off. Rev 0.3: the button wakes it, and so does USB
// plugged in, to show it charging (see charge_mode); turned off while on
// USB, it comes straight back to show that.
static void sleep_now() {
  // High-Z the LED pins so nothing sinks current through the LEDs asleep.
  pinMode(PIN_LED_R, INPUT);
  pinMode(PIN_LED_G, INPUT);
  pinMode(PIN_LED_B, INPUT);
  // Off by the button: wait for it to be let go, or (rev 0.3) the held
  // button would wake the pod straight back up.
  while (button_down()) delay(10);
  // Not Serial.flush(): on USB-Serial-JTAG it waits, with no timeout, for a
  // host to read what's queued, and on battery or a wall charger none ever
  // does. The pod hung here awake (LEDs off, Bluetooth still connected, the
  // button dead) until a computer drained it. This pause lets the button
  // settle and gives a monitor that is reading the last lines.
  delay(50);
  esp_sleep_disable_wakeup_source(ESP_SLEEP_WAKEUP_ALL);
#if CHARGE_WHILE_OFF
  if (usb_present()) {
    // Plugged in: back in a moment, only to show it charging.
    g_offOnUsb = true;
    esp_sleep_enable_timer_wakeup(10 * 1000);
  } else {
    // SW1 pulls IO14 to GND against its 100k board pull-up: wake on low.
    esp_sleep_enable_ext0_wakeup((gpio_num_t)PIN_BUTTON, 0);
    // VBUS through 100k/100k on IO10 (an RTC GPIO): wake when plugged in.
    esp_sleep_enable_ext1_wakeup(1ULL << PIN_VBUS_SENSE, ESP_EXT1_WAKEUP_ANY_HIGH);
  }
#elif !defined(WOKWI_SIM) && SLIDEPOD_REV >= 3
  // SW1 pulls IO14 to GND against its 100k board pull-up: wake on low.
  esp_sleep_enable_ext0_wakeup((gpio_num_t)PIN_BUTTON, 0);
#endif
  esp_deep_sleep_start();   // doesn't return: a power cycle (rev 0.3: the button) wakes it
}

static void auto_off() {
  Serial.printf("# auto-off: idle %d min on battery; " AUTO_OFF_HOW_ON " to start\n",
                SLIDEPOD_AUTO_OFF_MIN);
  power_off();
}

// ── Button ───────────────────────────────────────────────────────────────
// Gestures for the app, like a Flic: press, double press, hold. A press
// waits DOUBLE_GAP_MS after it's let go to be sure it isn't the first of a
// double. A hold counts once the button has been down HOLD_MS, and goes to
// the app when it's let go; held POWER_OFF_MS, the pod turns off instead
// (whatever the app has the hold do). The LED flashes white when a gesture
// registers, and once when a hold is long enough to let go; held on past
// OFF_FADE_FROM_MS, it shines white and fades out by the time the pod turns
// off, so it's plain what holding on does.
enum : uint8_t { BTN_PRESS = 1, BTN_DOUBLE = 2, BTN_HOLD = 3 };
static constexpr uint32_t BTN_DEBOUNCE_MS = 25;
static constexpr uint32_t BTN_DOUBLE_GAP_MS = 300;
static constexpr uint32_t BTN_HOLD_MS = 600;
static constexpr uint32_t BTN_POWER_OFF_MS = 5000;
static constexpr uint32_t BTN_FLASH_MS = 90;
// Held this long, the LED starts counting down to off (a hold for the app
// is let go well before).
static constexpr uint32_t OFF_FADE_FROM_MS = 1500;

#if SLIDEPOD_BUTTONS
static bool button_down() { return digitalRead(PIN_USER_BUTTON) == LOW; }

static void button_gesture(uint8_t g) {
  static const char* const names[] = {"", "press", "double", "hold"};
  Serial.printf("# button %s\n", names[g]);
  // A page-turn key goes to the keyboard host; the app hears of every
  // gesture anyway (its button screen shows them, and it warns when a key
  // had nowhere to go). A key with no host flashes red.
  const KeyResult k = ble_key_gesture(g);
  g_ledFlashRed = k == KEY_NO_HOST;
  g_ledFlashUntil = millis() + (g_ledFlashRed ? 3 * BTN_FLASH_MS : BTN_FLASH_MS);
  ble_button(g);
  g_lastActivityMs = millis();  // pressing it is using the pod
}

static void button_tick() {
  static bool down = false;          // debounced
  static uint32_t changedAt = 0;     // raw level last changed
  static bool raw = false;
  static uint32_t downAt = 0;
  static uint32_t upAt = 0;
  static uint8_t presses = 0;        // short presses waiting to be told
  static bool held = false;          // this press is already a hold
  static bool ignore = true;         // the press that woke the pod
  const uint32_t now = millis();

  const bool r = button_down();
  if (ignore) {
    // Down at boot (rev 0.3: it's what woke the pod): not a gesture, and
    // holding on doesn't turn it straight back off. Wait for it to go up.
    if (!r) { ignore = false; raw = down = false; changedAt = now; }
    return;
  }
  if (r != raw) { raw = r; changedAt = now; }
  if (raw != down && now - changedAt >= BTN_DEBOUNCE_MS) {
    down = raw;
    if (down) {
      downAt = now;
      held = false;
      if (presses == 1) {           // second press inside the gap: a double
        presses = 0;
        held = true;                // its release is not a gesture of its own
        button_gesture(BTN_DOUBLE);
      }
    } else {
      upAt = now;
      if (!held) {
        if (now - downAt >= BTN_HOLD_MS) button_gesture(BTN_HOLD);
        else presses = 1;
      }
      held = false;
    }
  }
  g_btnDownAt = down ? (downAt | 1) : 0;  // | 1: never 0 while down
  if (down && !held && now - downAt >= BTN_HOLD_MS && presses == 0) {
    // Long enough for a hold: flash once so the player knows to let go.
    static uint32_t flashedFor = 0;
    if (flashedFor != downAt) {
      flashedFor = downAt;
      g_ledFlashUntil = now + BTN_FLASH_MS;
    }
  }
  if (down && now - downAt >= BTN_POWER_OFF_MS) {
    Serial.println("# button held 5 s: off; " AUTO_OFF_HOW_ON " to start");
    power_off();
  }
  if (!down && presses == 1 && now - upAt >= BTN_DOUBLE_GAP_MS) {
    presses = 0;
    button_gesture(BTN_PRESS);
  }
}
#else
static bool button_down() { return false; }
static void button_tick() {}
#endif

// Once per loop, with the reading (-1 when there was no valid one).
static void auto_off_tick(int mm) {
  const uint32_t now = millis();
  const bool moved = mm >= 0 &&
      (g_activityMm < 0 || abs(mm - g_activityMm) > AUTO_OFF_MOVE_MM);
  if (moved) g_activityMm = mm;
  // On USB the battery isn't used: stay on, ready for the app.
  if (moved || ble_connected() || ota_busy() || g_usbPower) g_lastActivityMs = now;
  if (now - g_lastActivityMs > AUTO_OFF_MS) auto_off();
}

#if CHARGE_WHILE_OFF
// Woken by USB plugged in, or turned off while on it: show it charging,
// nothing else running. Unplugged, back to sleep; the button starts the
// pod (returns, and setup goes on).
static bool charge_only_wake() {
  const esp_sleep_wakeup_cause_t cause = esp_sleep_get_wakeup_cause();
  const bool yes = cause == ESP_SLEEP_WAKEUP_EXT1 ||
                   (cause == ESP_SLEEP_WAKEUP_TIMER && g_offOnUsb);
  g_offOnUsb = false;
  return yes;
}

static void charge_mode() {
  Serial.println("# off, charging: the button starts it");
  while (true) {
    battery_update();
    if (!g_usbPower) {
      Serial.println("# unplugged: off");
      sleep_now();
    }
    if (button_down()) return;  // button_tick ignores the press itself
    charge_light(millis(), g_charged);
    delay(20);
  }
}
#endif

void setup() {
#if defined(SLIDEPOD_IMU_CAPTURE) || defined(SLIDEPOD_IMU_TAP)
  // The capture stream (~43 KB/s) overflows the default 256-byte buffer,
  // and the USB CDC drops what doesn't fit.
  Serial.setTxBufferSize(16384);
#endif
  Serial.begin(115200);
#if ARDUINO_USB_CDC_ON_BOOT && ARDUINO_USB_MODE
  // USB-Serial-JTAG: once a host has enumerated us, the core waits up to
  // 100 ms per write when nobody is reading the port. With the cable in a
  // PC but no monitor open, that stalled loop() to ~1 update / 1.6 s.
  // Never block: drop serial output instead.
  Serial.setTxTimeoutMs(0);
#endif

  pinMode(PIN_LED_R, OUTPUT);
  pinMode(PIN_LED_G, OUTPUT);
  pinMode(PIN_LED_B, OUTPUT);
  pinMode(PIN_BOOT, INPUT_PULLUP);
#if SLIDEPOD_BUTTONS
  pinMode(PIN_USER_BUTTON, INPUT_PULLUP);  // rev 0.3 also has a 100k on the board
#endif
  analogWriteResolution(LED_PWM_BITS);
  load_led_level();
#if CHARGE_WHILE_OFF
  if (charge_only_wake()) charge_mode();
#endif

  setRgb(true, false, false);   // red = booting

  Serial.println("# SlidePod booting...");
  Serial.printf("# reset reason %d\n", (int)esp_reset_reason());

#ifndef WOKWI_SIM
  Wire.begin(PIN_SDA, PIN_SCL);
  // Power-cycle the ToF sensor via XSHUT.
  pinMode(PIN_TOF_XSHUT, OUTPUT);
  digitalWrite(PIN_TOF_XSHUT, LOW);
  delay(10);
  digitalWrite(PIN_TOF_XSHUT, HIGH);
  delay(10);
#endif

  if (!tof_init()) {
    Serial.printf("# ERROR: %s sensor not found\n", TOF_NAME);
    while (1) {
      setRgb(true, false, false);
      delay(200);
      setRgb(false, false, false);
      delay(200);
    }
  }

  tof_start();

  piezo_init();
  imu_init();
  ble_init();
#ifdef SLIDEPOD_CRASH_TEST
  // Tests rollback: a firmware that dies once BLE is up.
  delay(2000);
  abort();
#endif
  battery_update();
  ble_power(false);
  Serial.printf("# battery %u mV, %u%%, usb=%d\n", g_batteryMv, g_batteryPct, g_usbPower);

  setRgb(false, true, false);   // green = ready
  g_lastActivityMs = millis();
  Serial.printf("# SlidePod ready (ToF %s)\n", TOF_NAME);
  Serial.println("# dist_raw_mm,position,pitch_hz,piezo_rms");
}

void loop() {
#if defined(SLIDEPOD_TOF_SWEEP) && !defined(WOKWI_SIM)
  ble_keep_fast();
  tof_sweep();
  return;
#endif
#ifdef WOKWI_SIM
  // BOOT button toggles between sweep and hold-at-closed.
  static bool prev_btn = LOW;
  bool btn = digitalRead(PIN_BOOT);
  if (prev_btn == HIGH && btn == LOW) {
    mock_sweep = !mock_sweep;
    if (!mock_sweep) mock_dist = 50;
  }
  prev_btn = btn;
#endif

  ble_keep_fast();
  ota_poll();
  ota_confirm();
  led_level_save();
  button_tick();
  keys_tick();
  if (battery_update()) {
    ble_power(true);
    Serial.printf("# battery %u mV, %u%%, usb=%d\n", g_batteryMv, g_batteryPct, g_usbPower);
  }
  else if (temp_changed()) {
    ble_power(true);
  }

  uint16_t raw = tof_read();
  // When the reading was taken, as the sensor's backend stamped it (a
  // switch to the other range, in the read, would change the budget).
  const uint32_t tofMs = tof_taken_ms();
  if (!tof_ok()) {
    // No valid reading (often far out in Medium mode, where the crossbar
    // is a weak return). Still tell the app, with raw_mm = 0xFFFF, so it
    // keeps updating (it places the slide from the pitch meanwhile)
    // instead of freezing until the sensor sees the slide again.
    const PitchNow p = pitch_now();
    ble_notify(TOF_NO_READING, TOF_NO_READING, 0,
               (uint16_t)(p.hz * 10.0f + 0.5f), level10(p.rms), tofMs, p.ms);
    Serial.printf("# no reading status=%u mode=%s\n", tof_status_code(),
                  tof_mode_name());
    auto_off_tick(-1);
    return;
  }
  auto_off_tick(raw);

  float pos  = constrain(
    ((float)raw - DIST_CLOSED) / (DIST_OPEN - DIST_CLOSED),
    0.0f, 1.0f);

  // LED: a white flash when a button gesture registers; the button held
  // past a hold, white fading out to the pod turning off; purple, blinking,
  // while an update comes in; with no app connected, white, pulsing, on USB
  // (steady once full), else blue, pulsing (searching); else the app's
  // colour if it set one (Easy mode), otherwise green at rest and blue when
  // the slide is out.
  const uint32_t nowMs = millis();
  const uint32_t downAt = g_btnDownAt;
  const uint32_t heldMs = downAt ? nowMs - downAt : 0;
  led_serial_tick();
  if (g_ledBench) {
    setRgb8(g_benchRgb[0], g_benchRgb[1], g_benchRgb[2]);
  } else if (nowMs < g_ledFlashUntil) {
    setRgb8(255, g_ledFlashRed ? 0 : 255, g_ledFlashRed ? 0 : 255);  // a gesture
  } else if (heldMs >= OFF_FADE_FROM_MS) {
    // Turning off: white, dimming to nothing as the 5 s come up.
    const float left = 1.0f - (float)(heldMs - OFF_FADE_FROM_MS) /
                                  (BTN_POWER_OFF_MS - OFF_FADE_FROM_MS);
    const uint8_t w = (uint8_t)(255 * constrain(left, 0.0f, 1.0f));
    setRgb8(w, w, w);
  } else if (ota_busy()) {
    setRgb8((nowMs / 250) % 2 ? 120 : 0, 0, (nowMs / 250) % 2 ? 255 : 0);
  } else if (!app_connected() && g_usbPower) {
    charge_light(nowMs, g_charged);  // charging beats searching
  } else if (!app_connected()) {
    // Searching: a slow breath, never quite out (so it's plainly on).
    setRgb8(0, 0, (uint8_t)(25 + 230 * breath(nowMs)));
  } else if (g_ledFromApp)
    setRgb8(g_ledR, g_ledG, g_ledB);
  else if (pos > 0.03f)
    setRgb(false, false, true);
  else
    setRgb(false, true, false);

  const PitchNow pn = pitch_now();
  const float pitch = pn.hz;
  ble_notify(raw, raw, (uint16_t)(pos * 10000.0f),
             (uint16_t)(pitch * 10.0f + 0.5f), level10(pn.rms), tofMs, pn.ms);

#if !defined(SLIDEPOD_IMU_CAPTURE) && !defined(SLIDEPOD_IMU_TAP)   // the capture stream has the port to itself
  Serial.print(raw);
  Serial.print(",");
  Serial.print(pos, 3);
  Serial.print(",");
  Serial.print(pitch, 1);
  Serial.print(",");
  Serial.println(g_piezoRms, 1);
#endif

#ifdef WOKWI_SIM
  delay(18);  // mock sensor returns instantly; pace it like the real one
#endif
  // Real hardware: no delay. tof_read() blocks until the sensor's next
  // reading, so the loop runs at the sensor's rate.
}
