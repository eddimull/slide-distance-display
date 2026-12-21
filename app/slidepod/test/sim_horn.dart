import 'dart:math' as math;

import 'package:slidepod/gliss_take.dart';
import 'package:slidepod/slide_calibration.dart';

// Simulated pod + horn, shaped like the real one measured on 2026-11-19:
// the ToF spacing shrinks with distance (no formula fits it), and the horn
// plays its partials off the ideal harmonic series.
const mmAnchors = [5.5, 125.0, 238.7, 335.0, 421.7, 495.0, 558.2]; // 1st–7th
const hornCents = {2: -9.0, 3: 3.0, 4: -8.0, 5: 1.0, 6: 13.0, 7: 20.0, 8: 5.0};

double mmAt(double semis) {
  final i = semis.floor().clamp(0, 5);
  return mmAnchors[i] + (mmAnchors[i + 1] - mmAnchors[i]) * (semis - i);
}

/// What the horn sounds on [partial] with the slide out [semis], plus lipping.
double freqAt(int partial, double semis, [double lipCents = 0]) =>
    partial *
    Horn.tenor.f0 /
    math.pow(2, (semis * 100 - hornCents[partial]! - lipCents) / 1200);

/// Frames of one gliss on [partial]: hold 1st for [hold], sweep to [toSemis]
/// over [sweep], hold [endHold], then silence. ToF every 17.6 ms; the pitch
/// describes the slide [pitchLag] earlier, like the phone mic.
List<CalFrame> glissFrames(
  int partial, {
  Duration hold = const Duration(milliseconds: 800),
  Duration sweep = const Duration(seconds: 5),
  Duration endHold = const Duration(milliseconds: 400),
  double toSemis = 6.1,
  Duration pitchLag = const Duration(milliseconds: 40),
  int seed = 1,
  DateTime? start,
  double? Function(double t, double? f)? tamper,
  bool Function(double mm)? blind,
}) {
  final rng = math.Random(seed);
  final t0 = start ?? DateTime(2026, 11, 20);
  final h = hold.inMicroseconds / 1e6,
      sw = sweep.inMicroseconds / 1e6,
      eh = endHold.inMicroseconds / 1e6,
      lag = pitchLag.inMicroseconds / 1e6;
  double semisAt(double t) => t < h
      ? 0
      : t < h + sw
      ? toSemis * (t - h) / sw
      : toSemis;
  final frames = <CalFrame>[];
  final end = h + sw + eh + 0.4;
  for (var t = 0.0; t < end; t += 0.0176) {
    final trueMm = mmAt(semisAt(t));
    final double? mm = blind != null && blind(trueMm)
        ? null
        : trueMm + (rng.nextDouble() - 0.5) * 3;
    double? f = t < h + sw + eh
        ? freqAt(
            partial,
            semisAt(math.max(0, t - lag)),
            (rng.nextDouble() - 0.5) * 6,
          )
        : null;
    if (tamper != null) f = tamper(t, f);
    frames.add((
      t: t0.add(Duration(microseconds: (t * 1e6).round())),
      mm: mm,
      freq: f,
      freqT: null, level: null,
    ));
  }
  return frames;
}

/// Frames of playing [partial] along [path]: (seconds, semitones out)
/// waypoints joined by straight lines, silent while [quiet] says so (a
/// breath). ToF every 17.6 ms; the pitch lags the slide by [pitchLag].
List<CalFrame> pathFrames(
  int partial,
  List<(double, double)> path, {
  bool Function(double t)? quiet,
  Duration pitchLag = const Duration(milliseconds: 40),
  int seed = 1,
  DateTime? start,
  double? Function(double t, double? f)? tamper,
  bool Function(double mm)? blind,
  double Function(double semis)? mmOf,
}) {
  final rng = math.Random(seed);
  final t0 = start ?? DateTime(2026, 11, 20);
  final lag = pitchLag.inMicroseconds / 1e6;
  double semisAt(double t) {
    if (t <= path.first.$1) return path.first.$2;
    for (var i = 1; i < path.length; i++) {
      final (ta, sa) = path[i - 1];
      final (tb, sb) = path[i];
      if (t <= tb) return sa + (sb - sa) * (t - ta) / (tb - ta);
    }
    return path.last.$2;
  }

  final frames = <CalFrame>[];
  final end = path.last.$1 + 0.4;
  for (var t = 0.0; t < end; t += 0.0176) {
    final trueMm = (mmOf ?? mmAt)(semisAt(t));
    final double? mm = blind != null && blind(trueMm)
        ? null
        : trueMm + (rng.nextDouble() - 0.5) * 3;
    double? f = t < path.last.$1 && !(quiet?.call(t) ?? false)
        ? freqAt(partial, semisAt(math.max(0, t - lag)),
            (rng.nextDouble() - 0.5) * 6)
        : null;
    if (tamper != null) f = tamper(t, f);
    frames.add((
      t: t0.add(Duration(microseconds: (t * 1e6).round())),
      mm: mm,
      freq: f,
      freqT: null, level: null,
    ));
  }
  return frames;
}

/// A path from 1st out to [to] semitones and back, [passes] times, each
/// way taking [seconds].
List<(double, double)> inAndOut(
    {int passes = 3, double seconds = 4, double to = 6.1}) {
  final path = <(double, double)>[(0, 0), (0.5, 0)];
  var t = 0.5;
  for (var i = 0; i < passes; i++) {
    t += seconds;
    path.add((t, to));
    t += seconds;
    path.add((t, 0));
  }
  return path;
}

/// Runs [frames] through a fresh take and returns it.
GlissTake runTake(int partial, List<CalFrame> frames) {
  final take = GlissTake(partial);
  frames.forEach(take.feed);
  return take;
}

/// A calibration from one slow gliss on each guided partial (not enough to
/// fill the boxes, but every sample counts).
SlideCalibration glissCalibrated() {
  final cal = SlideCalibration();
  for (final (i, n) in SlideCalibration.glissPartials.indexed) {
    final take = runTake(n, glissFrames(n, seed: i + 1));
    if (!take.started) throw StateError('take $n never started');
    cal.addGliss(n, take.fitSamples, take.closedMm!);
  }
  return cal;
}
