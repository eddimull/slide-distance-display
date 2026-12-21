import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/calibration_keeper.dart';
import 'package:slidepod/gliss_take.dart' show CalFrame;
import 'package:slidepod/pitch_drift.dart';

import 'sim_horn.dart';

/// Frames of [partial] held at [pos] (1–7) for [secs], [sharp] cents off
/// the calibration, then silence; the slide moving at [speed] semitones/s
/// if given.
List<CalFrame> held(DateTime t0, int partial, int pos,
    {double sharp = 0, double secs = 1, double speed = 0, int seed = 0}) {
  final rng = math.Random(seed);
  final frames = <CalFrame>[];
  var t = 0.0;
  for (; t < secs; t += 0.0176) {
    // A moving slide sweeps back and forth around the position.
    final s = (pos - 1.0) + (speed == 0 ? 0 : 0.3 * math.sin(speed * t / 0.3));
    frames.add((
      t: t0.add(Duration(microseconds: (t * 1e6).round())),
      mm: mmAt(s.clamp(0, 6)) + (rng.nextDouble() - 0.5) * 3,
      freq: freqAt(partial, s.clamp(0, 6), sharp + (rng.nextDouble() - 0.5) * 6),
      freqT: null, level: null,
    ));
  }
  frames.add((
    t: t0.add(Duration(microseconds: (t * 1e6).round())),
    mm: mmAt(pos - 1.0),
    freq: null,
    freqT: null, level: null,
  ));
  return frames;
}

void main() {
  test('learns from the reading stream itself, with no screen involved',
      () async {
    final cal = glissCalibrated();
    final frames = StreamController<CalFrame>.broadcast();
    final drifts = <DriftNote>[];
    var learned = 0;
    final k = CalibrationKeeper(cal,
        frames: frames.stream,
        onLearned: () => learned++,
        onDrift: drifts.add);
    var t = DateTime(2026, 12, 10);
    for (var i = 0; i < 12; i++) {
      held(t, 3 + i % 2, 1, sharp: 15, seed: i).forEach(frames.add);
      t = t.add(const Duration(seconds: 2));
    }
    // An upper partial too.
    held(t, 6, 2, seed: 99).forEach(frames.add);
    await pumpEventQueue();
    expect(drifts, hasLength(12));
    expect(cal.driftCents, closeTo(15, 2));
    expect(learned, 1);
    expect(cal.notesHeard(6), 1);
    k.dispose();
    // Unsubscribed: nothing more is learned.
    held(t.add(const Duration(seconds: 5)), 3, 1, sharp: 15, seed: 50)
        .forEach(frames.add);
    await pumpEventQueue();
    expect(drifts, hasLength(12));
    await frames.close();
  });

  test('it tells a still slide from a moving one by itself', () {
    final cal = glissCalibrated();
    final k = CalibrationKeeper(cal, frames: const Stream.empty());
    final t = DateTime(2026, 12, 10);
    held(t, 3, 1, sharp: 15, speed: 3).forEach(k.feed);
    expect(cal.driftCents, 0);
    held(t.add(const Duration(seconds: 2)), 3, 1, sharp: 15).forEach(k.feed);
    expect(cal.driftCents, greaterThan(3));
  });

  test('blind readings end a note and teach nothing', () {
    final cal = glissCalibrated();
    final k = CalibrationKeeper(cal, frames: const Stream.empty());
    final t = DateTime(2026, 12, 10);
    for (final f in held(t, 3, 1, sharp: 15)) {
      k.feed((t: f.t, mm: null, freq: f.freq, freqT: null, level: null));
    }
    expect(cal.driftCents, 0);
  });

  test('restart: learning starts over, with no drift', () {
    final cal = glissCalibrated();
    final k = CalibrationKeeper(cal, frames: const Stream.empty());
    final t = DateTime(2026, 12, 10);
    held(t, 3, 1, sharp: 15).forEach(k.feed);
    expect(cal.driftCents, isNot(0));
    final at = t.add(const Duration(seconds: 2));
    // A new calibration: the horn is still as warm.
    k.restart();
    expect(cal.driftCents, 0);
    expect(k.drift.notes, isEmpty);
    expect(k.drift.playedSeconds(at), closeTo(1, 0.1));
    // From the mock to the pod: its notes weren't played.
    k.restart(newSource: true);
    expect(k.drift.playedSeconds(at), 0);
  });
}
