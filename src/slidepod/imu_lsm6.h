// LSM6DS3TR-C accelerometer on its own I2C bus (rev 0.2+: Wire1, address 0x6A).
// Included by main.cpp for SLIDEPOD_REV >= 2.
//
// It replaces rev 0.1's piezo as the pitch pickup: the slide tube vibrates
// at the note being played. The accelerometer runs at 3.33 kHz into its FIFO
// (Nyquist 1.66 kHz, above a high Bb5 at 932 Hz) with the 1.5 kHz analog
// anti-alias filter, ±4 g (0.122 mg/LSB). The gyro is off. ±2 g clipped on
// note attacks (a capture on the horn, 2026-12-08: held notes peak ~500 mg,
// attacks passed 2 g); the noise at rest (~3 mg) is far above either step.
//
// I2C budget: 3 axes x 2 bytes x 3330 Hz = 20 KB/s, about half of what a
// 400 kHz bus carries (the part is rated for 400 kHz). The FIFO holds 2048
// words (~200 ms of X/Y/Z here), so a 10 ms poll has plenty of slack.
//
// imu::init()          clear the bus, probe (WHO_AM_I) and configure
// imu::read_samples()  copy whole X/Y/Z samples out of the FIFO
// imu::power_down()    accelerometer off, for deep sleep
#pragma once

#include <Wire.h>

namespace imu {

static constexpr uint8_t ADDR = 0x6A;
static constexpr float kSampleRate = 3330.0f;   // nominal; the part's clock is ±a few %
static constexpr float kMgPerLsb = 0.122f;       // ±4 g

enum : uint8_t {
  FIFO_CTRL1 = 0x06, FIFO_CTRL2 = 0x07, FIFO_CTRL3 = 0x08, FIFO_CTRL5 = 0x0A,
  WHO_AM_I = 0x0F, CTRL1_XL = 0x10, CTRL2_G = 0x11, CTRL3_C = 0x12,
  OUT_TEMP_L = 0x20,
  FIFO_STATUS1 = 0x3A, FIFO_STATUS3 = 0x3C, FIFO_DATA_OUT_L = 0x3E,
};

static TwoWire &bus = Wire1;
static uint32_t overruns = 0;   // FIFO filled up before we read it

static bool write(uint8_t reg, uint8_t val) {
  bus.beginTransmission(ADDR);
  bus.write(reg);
  bus.write(val);
  return bus.endTransmission() == 0;
}
static bool read(uint8_t reg, uint8_t *dst, size_t n) {
  bus.beginTransmission(ADDR);
  bus.write(reg);
  if (bus.endTransmission(false) != 0) return false;
  if (bus.requestFrom(ADDR, (uint8_t)n) != n) return false;
  for (size_t i = 0; i < n; i++) dst[i] = bus.read();
  return true;
}

// If the ESP32 resets in the middle of a read (a flash, a crash, an OTA
// reboot), the LSM6 keeps power and can be left holding SDA low, waiting to
// clock out the rest of a byte. Then nothing on the bus answers. Clocking SCL
// until SDA is released, then a STOP, frees it (I2C spec 3.1.16, bus clear).
// Returns SDA's level before the clear, for the boot log.
static bool bus_clear(int sda, int scl) {
  pinMode(sda, INPUT_PULLUP);
  pinMode(scl, OUTPUT_OPEN_DRAIN);
  digitalWrite(scl, HIGH);
  delayMicroseconds(5);
  const bool sdaWasHigh = digitalRead(sda);
  for (int i = 0; i < 9 && !digitalRead(sda); i++) {
    digitalWrite(scl, LOW);
    delayMicroseconds(5);
    digitalWrite(scl, HIGH);
    delayMicroseconds(5);
  }
  // STOP: SDA low -> high while SCL is high
  pinMode(sda, OUTPUT_OPEN_DRAIN);
  digitalWrite(sda, LOW);
  delayMicroseconds(5);
  digitalWrite(sda, HIGH);
  delayMicroseconds(5);
  pinMode(sda, INPUT);
  pinMode(scl, INPUT);
  return sdaWasHigh;
}

static bool init(int sda, int scl) {
  if (!bus_clear(sda, scl)) Serial.println("# imu: SDA was held low, bus cleared");
  bus.begin(sda, scl, 400000);
  uint8_t id = 0;
  if (!read(WHO_AM_I, &id, 1) || id != 0x6A) return false;
  // Every write has to land: a part left half set up would still be
  // reported as a pitch pickup, and the app would turn the mic off for it.
  if (!write(CTRL3_C, 0x01)) return false;   // SW_RESET
  delay(2);
  return write(CTRL3_C, 0x44) &&                  // BDU, IF_INC (address auto-increment)
         write(CTRL2_G, 0x00) &&                  // gyro off
         write(CTRL1_XL, 0x98) &&                 // ODR 3.33 kHz, ±4 g, 1.5 kHz analog AA
         write(FIFO_CTRL5, 0x00) &&               // bypass: clears the FIFO
         write(FIFO_CTRL3, 0x01) &&               // accel into the FIFO, no decimation
         write(FIFO_CTRL5, (0x9 << 3) | 0x6);     // FIFO ODR 3.33 kHz, continuous mode
}

// Accelerometer and FIFO off (power-down, a few µA).
static void power_down() {
  write(FIFO_CTRL5, 0x00);
  write(CTRL1_XL, 0x00);
}

// The part's own temperature, in hundredths of a degree C (256 LSB/°C,
// 0 = 25 °C; it runs while the accelerometer does). It's the board's
// temperature, inside the pod's case, not the horn's: logged next to the
// app's pitch drift to see how they go together. INT16_MIN on a bus error.
static int16_t temp_centi() {
  uint8_t b[2];
  if (!read(OUT_TEMP_L, b, 2)) return INT16_MIN;
  const int16_t raw = (int16_t)(b[0] | (b[1] << 8));
  return (int16_t)(2500 + (int32_t)raw * 100 / 256);
}

// Unread FIFO words (16-bit each) and the overrun flag.
static int fifo_words(bool *overrun) {
  uint8_t s[2];
  if (!read(FIFO_STATUS1, s, 2)) return -1;
  if (overrun) *overrun = s[1] & 0x40;
  return ((s[1] & 0x07) << 8) | s[0];
}
// Which axis the next FIFO word holds (0 = X, 1 = Y, 2 = Z).
static int fifo_pattern() {
  uint8_t p[2];
  if (!read(FIFO_STATUS3, p, 2)) return -1;
  return ((p[1] & 0x03) << 8) | p[0];
}

// Reads up to maxSamples whole X/Y/Z samples into xyz (3 x int16 each).
// If the FIFO isn't at an X word (after an overrun), words are dropped
// until it is. Returns the number of samples, or -1 on a bus error.
// [left]: how many whole samples were still queued after these (the
// newest of them is the newest sample, not these).
static int read_samples(int16_t *xyz, int maxSamples, int *left = nullptr) {
  bool over = false;
  int words = fifo_words(&over);
  if (words < 0) return -1;
  if (over) overruns++;
  int pat = fifo_pattern();
  if (pat < 0) return -1;
  uint8_t b[120];   // Wire's buffer is 128 bytes: 20 samples a read
  while (pat != 0 && words > 0) {   // realign to X
    if (!read(FIFO_DATA_OUT_L, b, 2)) return -1;
    words--;
    pat = (pat + 1) % 3;
  }
  int samples = min(words / 3, maxSamples);
  if (left) *left = words / 3 - samples;
  int done = 0;
  while (done < samples) {
    const int n = min(samples - done, (int)(sizeof b / 6));
    // A failed transfer is a bus error even after some samples: returning
    // those would look like a drained FIFO (fewer than asked for), start the
    // rate clock with samples still queued, and skip the error's reset.
    if (!read(FIFO_DATA_OUT_L, b, n * 6)) return -1;
    for (int i = 0; i < n * 3; i++)
      xyz[done * 3 + i] = (int16_t)(b[2 * i] | (b[2 * i + 1] << 8));
    done += n;
  }
  return done;
}

}  // namespace imu
