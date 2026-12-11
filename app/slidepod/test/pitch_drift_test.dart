import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/pitch_drift.dart';
import 'package:slidepod/slide_calibration.dart';
import 'package:slidepod/upper_partials.dart';

import 'sim_horn.dart';

/// Holds [partial] at [pos] (1–7) for [secs], the horn [sharp] cents off
/// its calibration, then a moment of silence. Returns the note taken.
DriftNote? hold(
  DriftTracker d,
  DateTime t0,
  int partial,
  int pos, {
  double sharp = 0,
  double secs = 1.0,
  double wobble = 6,
  int seed = 0,
}) {
  final rng = math.Random(seed);
  final s = pos - 1.0;
  DriftNote? taken;
  var t = 0.0;
  for (; t < secs; t += 0.0176) {
    taken ??= d.feed(
      t0.add(Duration(microseconds: (t * 1e6).round())),
      mmAt(s) + (rng.nextDouble() - 0.5) * 3,
      freqAt(partial, s, sharp + (rng.nextDouble() - 0.5) * wobble),
      still: true,
    );
  }
  return taken ??
      d.feed(t0.add(Duration(microseconds: (t * 1e6).round())), mmAt(s), null,
          still: true);
}

void main() {
  test('a horn warming up is followed, a few notes at a time', () {
    final cal = glissCalibrated();
    final d = DriftTracker(cal);
    var t = DateTime(2026, 12, 10);
    // In tune with the calibration: nothing moves.
    for (var i = 0; i < 5; i++) {
      expect(hold(d, t, 3, 1, seed: i), isNotNull);
      t = t.add(const Duration(seconds: 2));
    }
    expect(cal.driftCents, closeTo(0, 2));
    final bb3 = cal.expectedSemis(Spot(0), midi: 58);
    // Warmed up 15¢ sharp: Bb's and F's in 1st.
    final moves = <double>[];
    for (var i = 0; i < 12; i++) {
      final before = cal.driftCents;
      hold(d, t, i.isEven ? 3 : 4, 1, sharp: 15, seed: 10 + i);
      moves.add(cal.driftCents - before);
      t = t.add(const Duration(seconds: 2));
    }
    // The first note moves it about a third of the way, not all of it.
    expect(moves.first, closeTo(0.3 * 15, 2));
    expect(cal.driftCents, closeTo(15, 2));
    // The note's in-tune spot moves out with it, and a note played that
    // sharp in 1st now reads as 1st.
    expect(cal.expectedSemis(Spot(0), midi: 58) - bb3, closeTo(0.15, 0.02));
    final (_, lip) = cal.lipCents(mmAt(0), freqAt(3, 0, 15))!;
    expect(lip, closeTo(0, 3));
  });

  test('cooling down goes back the other way', () {
    final cal = glissCalibrated()..drift = 0.15;
    final d = DriftTracker(cal);
    var t = DateTime(2026, 12, 10);
    for (var i = 0; i < 14; i++) {
      hold(d, t, 2 + i % 3, 1, sharp: -5, seed: i);
      t = t.add(const Duration(seconds: 2));
    }
    expect(cal.driftCents, closeTo(-5, 2));
  });

  test('one lipped note moves it little; a bend not at all', () {
    final cal = glissCalibrated();
    final d = DriftTracker(cal);
    final t = DateTime(2026, 12, 10);
    hold(d, t, 3, 1, sharp: 35);
    expect(cal.driftCents, closeTo(DriftTracker.maxStep, 0.5));
    final after = cal.driftCents;
    expect(hold(d, t.add(const Duration(seconds: 2)), 3, 1, sharp: 70), isNull);
    expect(cal.driftCents, after);
  });

  test('the tuning slide pulled: notes far off that agree are followed', () {
    final cal = glissCalibrated();
    final d = DriftTracker(cal);
    var t = DateTime(2026, 12, 10);
    // 60¢ flat: too far for one note, but three in a row agree.
    for (var i = 0; i < 2; i++) {
      expect(hold(d, t, 3, 1, sharp: -60, seed: i), isNull);
      t = t.add(const Duration(seconds: 2));
    }
    expect(hold(d, t, 4, 1, sharp: -60, seed: 2), isNotNull);
    expect(cal.driftCents, closeTo(-DriftTracker.maxStep, 0.5));
    for (var i = 0; i < 30; i++) {
      t = t.add(const Duration(seconds: 2));
      hold(d, t, 2 + i % 3, 1, sharp: -60, seed: 3 + i);
    }
    expect(cal.driftCents, closeTo(-60, 3));
  });

  test('out on the slide a note counts for less', () {
    final first = glissCalibrated(), out = glissCalibrated();
    final t = DateTime(2026, 12, 10);
    hold(DriftTracker(first), t, 3, 1, sharp: 15);
    hold(DriftTracker(out), t, 3, 4, sharp: 15);
    expect(out.driftCents, closeTo(first.driftCents * DriftTracker.outWeight, 1));
  });

  test('upper partials, short notes, a moving slide and the pedal are not used',
      () {
    final cal = glissCalibrated();
    final d = DriftTracker(cal);
    final t = DateTime(2026, 12, 10);
    expect(hold(d, t, 6, 1, sharp: 15), isNull);
    expect(hold(d, t, 3, 1, sharp: 15, secs: 0.4), isNull);
    expect(cal.driftCents, 0);
    // Moving: fed as not still.
    for (var x = 0.0; x < 1; x += 0.0176) {
      d.feed(t.add(Duration(milliseconds: (x * 1000).round())), mmAt(0),
          freqAt(3, 0, 15), still: false);
    }
    expect(cal.driftCents, 0);
  });

  test('the upper partials are learned without the drift', () {
    double learned(double drift) {
      final cal = glissCalibrated()..drift = drift / 100;
      final l = UpperPartialListener(cal);
      var t = DateTime(2026, 12, 10);
      final rng = math.Random(1);
      for (var i = 0; i < 6; i++) {
        for (var x = 0.0; x < 1; x += 0.0176) {
          l.feed(t.add(Duration(microseconds: (x * 1e6).round())),
              mmAt(2) + (rng.nextDouble() - 0.5) * 3,
              freqAt(6, 2, drift + (rng.nextDouble() - 0.5) * 6),
              still: true);
        }
        l.feed(t.add(const Duration(seconds: 1)), mmAt(2), null, still: true);
        t = t.add(const Duration(seconds: 2));
      }
      expect(cal.notesHeard(6), 6);
      return cal.partialOffsetCents(6);
    }

    // The horn 20¢ sharp all over, and known to be: the 6th partial's own
    // tuning comes out the same as with none.
    expect(learned(20), closeTo(learned(0), 1));
  });

  test('how much was played in the last five minutes', () {
    final cal = glissCalibrated();
    final d = DriftTracker(cal);
    final t0 = DateTime(2026, 12, 10);
    // 30 s of sound, then 30 s of rest, 50 readings a second.
    for (var i = 0; i < 3000; i++) {
      d.feed(t0.add(Duration(milliseconds: 20 * i)), mmAt(1),
          i < 1500 ? freqAt(3, 1) : null, still: true);
    }
    expect(d.playedSeconds(t0.add(const Duration(minutes: 1))), closeTo(30, 0.5));
    // A gap in the readings isn't playing.
    d.feed(t0.add(const Duration(minutes: 2)), mmAt(1), freqAt(3, 1), still: true);
    expect(d.playedSeconds(t0.add(const Duration(minutes: 2))), closeTo(30, 0.5));
    // Five minutes on, it's gone.
    expect(d.playedSeconds(t0.add(const Duration(minutes: 6))), 0);
  });

  test('reset goes back to the calibration', () {
    final cal = glissCalibrated();
    final d = DriftTracker(cal);
    hold(d, DateTime(2026, 12, 10), 3, 1, sharp: 15);
    expect(d.notes, hasLength(1));
    expect(cal.driftCents, isNot(0));
    d.reset();
    expect(cal.driftCents, 0);
    expect(d.notes, isEmpty);
  });

  test('a calibration loaded starts with no drift', () {
    final cal = glissCalibrated()..drift = 0.2;
    final json = cal.toJson();
    expect((SlideCalibration()..loadJson(json)).drift, 0);
  });
}
