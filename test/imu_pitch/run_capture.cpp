// Runs the firmware's accelerometer pitch path (src/slidepod/imu_pitch.h) on a
// capture recorded with tools/imu_capture.py, 20 ms hops as on the pod.
//   g++ -O2 -std=c++17 -I src/slidepod test/imu_pitch/run_capture.cpp -o /tmp/imu_pitch
//   /tmp/imu_pitch capture.csv [sample_rate_hz] [print_every_hops]
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#include "imu_pitch.h"

static const char* kNotes[] = {"C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"};

int main(int argc, char** argv) {
  if (argc < 2) { fprintf(stderr, "usage: %s capture.csv [rate] [every]\n", argv[0]); return 2; }
  FILE* f = fopen(argv[1], "r");
  if (!f) { perror(argv[1]); return 1; }
  ImuPitch p;
  if (argc > 2) p.rateHz = atof(argv[2]);
  if (getenv("SUSTAIN")) p.sustainRatio = atof(getenv("SUSTAIN"));
  const int every = argc > 3 ? atoi(argv[3]) : 1;
  const int hop = (int)lroundf(p.rateHz / 50);   // 20 ms of samples
  char line[128];
  if (!fgets(line, sizeof line, f)) return 1;  // header
  long n = 0;
  int hops = 0;
  double idx, x, y, z;
  while (fscanf(f, "%lf,%lf,%lf,%lf", &idx, &x, &y, &z) == 4) {
    p.push(x, y, z);
    if (++n % hop) continue;
    const float hz = p.detect();
    if (hops++ % every) continue;
    char note[16] = "-";
    if (hz > 0) {
      const float m = 69 + 12 * log2f(hz / 440);
      const int k = (int)lroundf(m);
      snprintf(note, sizeof note, "%s%d%+d", kNotes[((k % 12) + 12) % 12], k / 12 - 1,
               (int)lroundf((m - k) * 100));
    }
    printf("%6.2f  %6.1f Hz  %-8s axis %c  rms %6.1f mg\n", n / p.rateHz, hz, note,
           "XYZ"[p.axis()], p.rms());
  }
  return 0;
}
