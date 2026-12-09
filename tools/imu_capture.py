#!/usr/bin/env python3
"""Record and analyse the accelerometer stream from a SlidePod capture build.

Flash the capture build (pio run -e slidepod-rev2-imucap -t upload), then:

  imu_capture.py record out.csv --port /dev/ttyACM1 --seconds 20
  imu_capture.py analyse out.csv [--hop 0.1] [--window 1024]

record   writes index,x_mg,y_mg,z_mg rows, and reports the sample rate, any
         gaps in the sample index, and FIFO overruns.
analyse  prints, every hop, each axis's strongest frequency between 50 and
         1000 Hz (gravity and slow motion removed), its nearest note and
         level in mg, to show whether the slide tube's vibration carries
         the note being played and on which axis.

Needs numpy and pyserial.
"""
import argparse
import sys
import time

import numpy as np

MG_PER_LSB = 0.122   # ±4 g; must match imu::kMgPerLsb in src/slidepod/imu_lsm6.h
NOTES = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]


def note_name(hz):
    if hz <= 0:
        return "-"
    m = 69 + 12 * np.log2(hz / 440.0)
    n = int(round(m))
    cents = int(round((m - n) * 100))
    return f"{NOTES[n % 12]}{n // 12 - 1}{cents:+d}"


def s16(h):
    v = int(h, 16)
    return v - 0x10000 if v & 0x8000 else v


def record(args):
    import serial

    ser = serial.Serial(args.port, 115200, timeout=0.2)
    rows, expect, gaps, overruns, bad = [], None, 0, 0, 0
    block, block_n = [], 0   # samples of the block being read, and its stated count

    def close_block():
        nonlocal bad
        if len(block) == block_n:
            rows.extend(block)
        elif block_n:
            bad += 1   # bytes lost on the way: drop the whole block
        block.clear()

    t0 = time.time()
    first_t = None
    buf = b""
    print(f"recording {args.seconds} s from {args.port} ...", file=sys.stderr)
    while time.time() - t0 < args.seconds:
        buf += ser.read(8192)
        *lines, buf = buf.split(b"\n")
        for raw in lines:
            line = raw.decode("ascii", "replace").strip()
            if not line:
                continue
            if line.startswith("#"):
                print(line, file=sys.stderr)
            elif line.startswith("b") and line.count(",") == 2:
                close_block()
                try:
                    idx, block_n, ov = (int(x) for x in line[1:].split(","))
                except ValueError:
                    block_n = 0
                    continue
                if expect is not None and idx != expect:
                    if time.time() - first_t < 0.5:
                        # stale data the port held from before we opened it
                        rows.clear()
                        first_t, first_idx = time.time(), idx
                    else:
                        gaps += 1
                        print(f"gap: expected sample {expect}, got {idx}", file=sys.stderr)
                expect = idx
                overruns = ov
                if first_t is None:
                    first_t = time.time()
                    first_idx = idx
            elif len(line) == 12 and expect is not None:
                try:
                    block.append((expect, s16(line[0:4]), s16(line[4:8]), s16(line[8:12])))
                except ValueError:
                    block_n = -1   # a corrupt line: drop this block
                expect += 1
            else:
                block_n = -1       # a line of the wrong length: drop this block
    close_block()
    ser.close()
    if not rows:
        sys.exit("no samples: is the capture build flashed (# imu capture in the boot log)?")
    span = time.time() - first_t
    with open(args.out, "w") as f:
        f.write("index,x_mg,y_mg,z_mg\n")
        for i, x, y, z in rows:
            f.write(f"{i},{x * MG_PER_LSB:.3f},{y * MG_PER_LSB:.3f},{z * MG_PER_LSB:.3f}\n")
    rate = (rows[-1][0] - first_idx) / span if span > 0 else 0
    print(f"{len(rows)} samples, ~{rate:.0f} Hz by host clock, {gaps} gaps, "
          f"{overruns} FIFO overruns, {bad} damaged blocks dropped -> {args.out}", file=sys.stderr)


def analyse(args):
    d = np.loadtxt(args.csv, delimiter=",", skiprows=1)
    fs = args.rate
    xyz = d[:, 1:4]
    print(f"{len(d)} samples ({len(d) / fs:.1f} s at {fs:.0f} Hz); "
          f"mean (gravity) x {xyz[:, 0].mean():.0f} y {xyz[:, 1].mean():.0f} "
          f"z {xyz[:, 2].mean():.0f} mg")
    w = args.window
    hop = int(args.hop * fs)
    win = np.hanning(w)
    freqs = np.fft.rfftfreq(w, 1 / fs)
    band = (freqs >= 50) & (freqs <= 1000)
    print(f"window {w} ({w / fs * 1000:.0f} ms), hop {hop / fs * 1000:.0f} ms; "
          "per axis: peak Hz (note) peak mg / band rms mg")
    print(f"{'t s':>6}  " + "  ".join(f"{a:^34}" for a in "XYZ"))
    for start in range(0, len(d) - w, hop):
        cols = []
        for a in range(3):
            seg = xyz[start:start + w, a]
            seg = seg - seg.mean()
            spec = np.abs(np.fft.rfft(seg * win)) * 2 / win.sum()   # amplitude in mg
            sb = spec[band]
            k = int(np.argmax(sb))
            # parabolic interpolation around the peak bin
            kk = np.flatnonzero(band)[k]
            if 0 < kk < len(spec) - 1:
                a0, a1, a2 = spec[kk - 1], spec[kk], spec[kk + 1]
                off = 0.5 * (a0 - a2) / (a0 - 2 * a1 + a2) if (a0 - 2 * a1 + a2) else 0
            else:
                off = 0
            hz = (kk + off) * fs / w
            rms = np.sqrt(np.sum(sb ** 2) / 2)
            cols.append(f"{hz:6.1f} ({note_name(hz):>7}) {sb[k]:6.2f}/{rms:6.2f}")
        print(f"{start / fs:6.2f}  " + "  ".join(cols))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("record")
    r.add_argument("out")
    r.add_argument("--port", default="/dev/ttyACM1")
    r.add_argument("--seconds", type=float, default=20)
    a = sub.add_parser("analyse")
    a.add_argument("csv")
    a.add_argument("--rate", type=float, default=3330.0, help="sample rate, Hz (record prints it)")
    a.add_argument("--window", type=int, default=1024)
    a.add_argument("--hop", type=float, default=0.1, help="seconds")
    args = p.parse_args()
    record(args) if args.cmd == "record" else analyse(args)


if __name__ == "__main__":
    main()
