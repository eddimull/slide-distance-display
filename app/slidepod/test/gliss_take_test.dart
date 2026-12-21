import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/gliss_take.dart';
import 'package:slidepod/slide_calibration.dart';

import 'sim_horn.dart';

void main() {
  List<double> fills(GlissTake t) => [for (var p = 1; p <= 7; p++) t.boxFill(p)];

  test('sliding in and out fills every box', () {
    final take = runTake(3, pathFrames(3, inAndOut()));
    expect(take.started, isTrue);
    expect(fills(take), everyElement(1.0));
    expect(take.done, isTrue);
    expect(take.closedMm, closeTo(mmAnchors[0], 2));
  });

  test('in and out maps the positions as well as one slow gliss did', () {
    final take = runTake(3, pathFrames(3, inAndOut()));
    final cal = SlideCalibration()..addGliss(3, take.fitSamples, take.closedMm!);
    for (final p in [2, 4, 6]) {
      expect(cal.semitonesFromMm(mmAt(p - 1.0)), closeTo(p - 1.0, 0.03),
          reason: 'position $p');
    }
  });

  test('no rest in 1st, just turning there: 1st is still found', () {
    final path = inAndOut().skip(1).map((p) => (p.$1 - 0.5, p.$2)).toList();
    final take = runTake(3, pathFrames(3, path));
    expect(take.done, isTrue);
    expect(take.closedMm, closeTo(mmAnchors[0], 3));
    final cal = SlideCalibration()..addGliss(3, take.fitSamples, take.closedMm!);
    for (final p in [1, 2, 4, 6]) {
      expect(cal.semitonesFromMm(mmAt(p - 1.0)), closeTo(p - 1.0, 0.04),
          reason: 'position $p');
    }
  });

  test('one slow gliss out only part-fills the boxes', () {
    final take = runTake(3, glissFrames(3));
    expect(take.started, isTrue);
    expect(take.done, isFalse);
    for (var p = 2; p <= 6; p++) {
      expect(take.boxFill(p), inInclusiveRange(0.3, 0.8), reason: 'box $p');
    }
  });

  test('a breath keeps what was filled, and the next starts anywhere', () {
    // Breaths at 3rd on the way out and at 5th on the way back: two stops,
    // two restarts away from 1st.
    final path = inAndOut();
    final steady = runTake(3, pathFrames(3, path));
    final breaths = runTake(
      3,
      pathFrames(3, path,
          quiet: (t) => (t > 2.2 && t < 2.6) || (t > 6.5 && t < 6.9)),
    );
    expect(breaths.done, isTrue);
    // Only the silent bits are missing.
    expect(breaths.samples.length, greaterThan(steady.samples.length * 0.9));
  });

  test('the first breath has to start in 1st; later ones anywhere', () {
    // Starts in 4th: nothing counts.
    final take = runTake(3, pathFrames(3, [(0.0, 3.0), (2.0, 0.0), (4.0, 3.0)]));
    expect(take.started, isFalse);
    expect(take.samples, isEmpty);
    // A breath from 1st starts it.
    for (final f in pathFrames(3, inAndOut(passes: 1),
        start: DateTime(2026, 11, 20, 0, 1))) {
      take.feed(f);
    }
    expect(take.started, isTrue);
    final before = take.samples.length;
    // Then one from 4th counts.
    for (final f in pathFrames(3, [(0.0, 3.0), (2.0, 0.0)],
        start: DateTime(2026, 11, 20, 0, 2))) {
      take.feed(f);
    }
    expect(take.samples.length, greaterThan(before + 80));
  });

  // A real player: a few cents of wobble frame to frame, and vibrato.
  double? wobbly(double t, double? f) => f == null
      ? null
      : f *
          math.pow(
              2,
              ((math.sin(t * 2 * math.pi * 5) * 15) +
                      ((t * 7919).remainder(1) - 0.5) * 20) /
                  1200);

  test('holding in each box fills it, wobble and all', () {
    // Hold each position 1.7 s, moving between them in a third of a second.
    final path = <(double, double)>[(0, 0)];
    var t = 0.0;
    for (var p = 0; p < 7; p++) {
      if (p > 0) path.add((t += 0.33, p.toDouble()));
      path.add((t += 1.7, p.toDouble()));
    }
    final take = runTake(3, pathFrames(3, path, tamper: wobbly));
    expect(fills(take), everyElement(1.0));
    expect(take.done, isTrue);
    final cal = SlideCalibration()..addGliss(3, take.fitSamples, take.closedMm!);
    for (final p in [1, 2, 4, 6]) {
      expect(cal.semitonesFromMm(mmAt(p - 1.0)), closeTo(p - 1.0, 0.05),
          reason: 'position $p');
    }
  });

  test('in and out with wobble fills as fast as without it', () {
    final take = runTake(3, pathFrames(3, inAndOut(), tamper: wobbly));
    expect(take.done, isTrue);
  });

  test('too fast doesn\'t fill the boxes, and says so', () {
    final take = GlissTake(3);
    var tooFastSeen = false;
    for (final f in pathFrames(3, inAndOut(passes: 3, seconds: 1))) {
      take.feed(f);
      tooFastSeen |= take.tooFast;
    }
    expect(tooFastSeen, isTrue);
    expect(take.started, isTrue);
    for (var p = 2; p <= 6; p++) {
      expect(take.boxFill(p), lessThan(0.3), reason: 'box $p');
    }
    // Slowing down fills them.
    for (final f in pathFrames(3, inAndOut(),
        start: DateTime(2026, 11, 20, 0, 1))) {
      take.feed(f);
    }
    expect(take.done, isTrue);
  });

  test('a player who can\'t reach 6th finishes on 1st–5th', () {
    final take = runTake(3, pathFrames(3, inAndOut(passes: 4, to: 4.4)));
    expect(take.boxFill(6), 0);
    expect(take.boxFill(7), 0);
    expect(take.done, isTrue);
  });

  test('a half-reached 6th waits a little, then finishes without it', () {
    // Just into 6th each pass: it never fills.
    final take = GlissTake(3);
    var doneAt = -1.0;
    final frames = pathFrames(3, inAndOut(passes: 8, seconds: 3, to: 4.6));
    var full = -1.0;
    for (final f in frames) {
      take.feed(f);
      final t = f.t.difference(frames.first.t).inMicroseconds / 1e6;
      if (full < 0 && [1, 2, 3, 4, 5].every((p) => take.boxFill(p) == 1)) {
        full = t;
        expect(take.done, isFalse); // 6th started, not full
      }
      if (doneAt < 0 && take.done) doneAt = t;
    }
    expect(take.boxFill(6), inExclusiveRange(0, 1));
    expect(doneAt - full,
        inInclusiveRange(GlissTake.graceSeconds, GlissTake.graceSeconds + 1));
  });

  test('the ToF losing the slide far out still finishes', () {
    // No readings past 480 mm (about 5th½): 6th and 7th get no samples.
    final take =
        runTake(3, pathFrames(3, inAndOut(), blind: (mm) => mm > 480));
    expect(take.samples.map((p) => p.$1), everyElement(lessThan(490)));
    expect(take.done, isTrue);
  });

  test('the wrong note never starts', () {
    // Asked for F3 (3rd partial), playing the 4th partial instead.
    final take = runTake(3, pathFrames(4, inAndOut()));
    expect(take.started, isFalse);
    expect(take.samples, isEmpty);
  });

  test('a later breath on another partial is dropped', () {
    final take = runTake(3, pathFrames(3, inAndOut(passes: 1)));
    final before = take.samples.length;
    // The 4th partial from 5th out to 7th: on the 3rd partial's scale it
    // reads as 1st–2nd, but the ToF says the slide is far out.
    for (final f in pathFrames(4, [(0, 4.5), (3, 6.0)],
        start: DateTime(2026, 11, 20, 0, 1))) {
      take.feed(f);
    }
    expect(take.samples.length, before);
  });

  test('cracking to another partial skips the crack, then carries on', () {
    final take = runTake(
      3,
      pathFrames(3, inAndOut(),
          tamper: (t, f) => t > 3.0 && t < 3.6 && f != null ? f * 4 / 3 : f),
    );
    expect(take.done, isTrue);
    // Nothing a partial off got in.
    for (final (mm, s) in take.samples) {
      expect(s, closeTo(semisNear(mm), 0.6));
    }
  });

  test('a one-frame pitch glitch is ignored', () {
    final take = runTake(
      3,
      pathFrames(3, inAndOut(),
          tamper: (t, f) => t > 3.0 && t < 3.02 && f != null ? f * 2 : f),
    );
    expect(take.done, isTrue);
  });

  group('a wrong note', () {
    // F3 (3rd partial) in 1st sounds like B♭3 (4th) in 6th.
    List<CalFrame> f3InFirst(DateTime start) =>
        pathFrames(3, [(0, 0), (2, 0)], start: start);
    final t0 = DateTime(2026, 11, 20), later = DateTime(2026, 11, 21);

    test('once the note is known: says so, no marker, nothing fills', () {
      final take = GlissTake(4);
      pathFrames(4, inAndOut(passes: 1), start: t0).forEach(take.feed);
      final before = fills(take);
      var marker = false, wrong = false;
      for (final f in f3InFirst(later)) {
        take.feed(f);
        marker |= take.semis != null;
        wrong |= take.wrongNote;
      }
      expect(wrong, isTrue);
      expect(marker, isFalse);
      expect(fills(take), before);
    });

    test('first thing, the notes already done tell it apart', () {
      final cal = glissCalibrated();
      final take = GlissTake(4, slideAt: cal.semitonesFromMm);
      var marker = false, wrong = false;
      for (final f in f3InFirst(t0)) {
        take.feed(f);
        marker |= take.semis != null;
        wrong |= take.wrongNote;
      }
      expect(wrong, isTrue);
      expect(marker, isFalse);
      expect(take.started, isFalse);
      expect(take.wrongNote, isFalse, reason: 'cleared by the quiet after');
    });

    test('first thing, with nothing to go on: just "start in 1st"', () {
      final take = GlissTake(4);
      for (final f in f3InFirst(t0)) {
        take.feed(f);
        expect(take.wrongNote, isFalse);
      }
      expect(take.started, isFalse);
    });

    test('the right note further out, first thing, isn\'t a wrong note', () {
      final take = GlissTake(4, slideAt: glissCalibrated().semitonesFromMm);
      for (final f in pathFrames(4, [(0, 5), (2, 5)], start: t0)) {
        take.feed(f);
        expect(take.wrongNote, isFalse);
      }
      expect(take.started, isFalse);
    });

    test('nowhere on this partial (F2 for B♭3)', () {
      final take = GlissTake(4);
      final frames = pathFrames(2, [(0, 5), (1, 5)], start: t0);
      for (final f in frames.take(10)) {
        take.feed(f);
      }
      expect(take.wrongNote, isTrue);
      expect(take.semis, isNull);
    });

    test('stop, play the right one, and it clears and fills', () {
      final take = GlissTake(4);
      pathFrames(4, inAndOut(passes: 1), start: t0).forEach(take.feed);
      f3InFirst(later).forEach(take.feed); // ends with 0.4 s quiet
      expect(take.wrongNote, isFalse);
      final before = take.boxFill(1);
      final right = pathFrames(4, [(0, 0), (1, 0)],
          start: later.add(const Duration(minutes: 1)));
      for (final f in right.take(30)) {
        take.feed(f);
      }
      expect(take.wrongNote, isFalse);
      expect(take.semis, isNotNull);
      expect(take.boxFill(1), greaterThan(before));
    });

    test('never flagged on the right note, wobble, breaths and all', () {
      final take = GlissTake(3);
      for (final f in pathFrames(3, inAndOut(),
          tamper: wobbly, quiet: (t) => (t > 2.2 && t < 2.6) || (t > 6.5 && t < 6.9))) {
        take.feed(f);
        expect(take.wrongNote, isFalse, reason: '${f.t}');
      }
      expect(take.done, isTrue);
    });
  });

  group('review fixes', () {
    final t0 = DateTime(2026, 11, 20);
    DateTime at(double sec) =>
        t0.add(Duration(microseconds: (sec * 1e6).round()));

    test('a sensor stuck mid-take empties the boxes and says so', () {
      final take = GlissTake(3);
      final frames = pathFrames(3, inAndOut());
      var stuck = false;
      for (final f in frames) {
        final sec = f.t.difference(t0).inMicroseconds / 1e6;
        take.feed(sec > 6 ? (t: f.t, mm: 2.0, freq: f.freq, freqT: null, level: null) : f);
        stuck |= take.sensorStuck;
        expect(take.done, isFalse);
      }
      expect(stuck, isTrue);
      expect(take.sensorStuck, isTrue);
      expect(fills(take), everyElement(0.0));
      // Reading again: a fresh take from 1st completes.
      for (final f in pathFrames(3, inAndOut(), start: at(60))) {
        take.feed(f);
      }
      expect(take.sensorStuck, isFalse);
      expect(take.done, isTrue);
      final cal = SlideCalibration()..addGliss(3, take.fitSamples, take.closedMm!);
      expect(cal.semitonesFromMm(mmAt(3)), closeTo(3, 0.05));
    });

    test('holding in order finishes at 5th: 6th and 7th are estimated', () {
      // A young player may not reach them, and shouldn't have to wait.
      final path = <(double, double)>[(0, 0)];
      var t = 0.0;
      for (var p = 0; p < 7; p++) {
        if (p > 0) path.add((t += 0.33, p.toDouble()));
        path.add((t += 1.7, p.toDouble()));
      }
      final take = GlissTake(3);
      for (final f in pathFrames(3, path)) {
        take.feed(f);
        if (take.done) break;
      }
      expect(take.done, isTrue);
      expect(take.boxFill(6), 0.0);
      expect(take.boxFill(7), 0.0);
      // Estimated out there from how the spacing shrank along 1st–5th
      // (a straight line read 7th at 5.5). This pod's spacing shrinks a
      // little faster out there than along the rest: 7th reads ~5.85.
      final cal = SlideCalibration()..addGliss(3, take.fitSamples, take.closedMm!);
      for (final p in [6, 7]) {
        expect(cal.semitonesFromMm(mmAt(p - 1.0)), closeTo(p - 1.0, 0.2),
            reason: 'position $p');
      }
    });

    test('in and out short of 6th: 6th and 7th estimated close', () {
      final take = runTake(3, pathFrames(3, inAndOut(to: 4.4)));
      expect(take.done, isTrue);
      final cal = SlideCalibration()..addGliss(3, take.fitSamples, take.closedMm!);
      for (final p in [6, 7]) {
        expect(cal.semitonesFromMm(mmAt(p - 1.0)), closeTo(p - 1.0, 0.15),
            reason: 'position $p');
      }
    });

    test("short fast breaths don't fill the boxes", () {
      final take = GlissTake(3);
      pathFrames(3, [(0, 0), (1, 0)]).forEach(take.feed); // started in 1st
      final before = fills(take);
      // 0.25 s breaths sweeping 1.5 semitones (6 a second), 0.3 s apart.
      for (var i = 0; i < 20; i++) {
        final from = 1.0 + (i % 3);
        pathFrames(3, [(0, from), (0.25, from + 1.5)],
                start: at(10 + i * 0.6))
            .take(15)
            .forEach(take.feed);
        take.feed((t: at(10 + i * 0.6 + 0.45), mm: null, freq: null, freqT: null, level: null));
      }
      for (var p = 3; p <= 5; p++) {
        expect(take.boxFill(p), lessThan(before[p - 1] + 0.1), reason: 'box $p');
      }
    });

    test("the next partial up in 6th, first thing, doesn't start the F3 note", () {
      final take = GlissTake(3, slideAt: glissCalibrated().semitonesFromMm);
      // B♭3 (4th partial) in 6th: F3's pitch, with the slide out.
      var wrong = false;
      for (final f in pathFrames(4, [(0, 5), (2, 5)])) {
        take.feed(f);
        wrong |= take.wrongNote;
      }
      expect(take.started, isFalse);
      expect(fills(take), everyElement(0.0));
      expect(wrong, isTrue);
    });

    test('a first breath that starts blind waits for the sensor to check it',
        () {
      // B♭3 in 6th during the F3 note, the sensor coming back after 0.3 s.
      final take = GlissTake(3, slideAt: glissCalibrated().semitonesFromMm);
      var wrong = false;
      for (final f in pathFrames(4, [(0, 5), (2, 5)])) {
        final sec = f.t.difference(t0).inMicroseconds / 1e6;
        take.feed(sec < 0.3 ? (t: f.t, mm: null, freq: f.freq, freqT: null, level: null) : f);
        wrong |= take.wrongNote;
      }
      expect(take.started, isFalse);
      expect(take.samples, isEmpty);
      expect(wrong, isTrue);
      // The right note, starting blind the same way, does start.
      final right = GlissTake(3, slideAt: glissCalibrated().semitonesFromMm);
      for (final f in pathFrames(3, [(0, 0), (1, 0)])) {
        final sec = f.t.difference(t0).inMicroseconds / 1e6;
        right.feed(sec < 0.3 ? (t: f.t, mm: null, freq: f.freq, freqT: null, level: null) : f);
      }
      expect(right.started, isTrue);
    });

    test("a first breath with the sensor blind doesn't count as the start", () {
      final take = GlissTake(3);
      pathFrames(3, [(0, 0), (1, 0)], blind: (_) => true).forEach(take.feed);
      expect(take.started, isFalse);
      pathFrames(3, inAndOut(), start: at(10)).forEach(take.feed);
      expect(take.done, isTrue);
    });

    test('a breath with nothing to check it against says go back to 1st', () {
      final take = GlissTake(3);
      pathFrames(3, [(0, 0), (1, 0)]).forEach(take.feed);
      var lost = false;
      for (final f in pathFrames(3, [(0, 1), (1.5, 1)], start: at(5))) {
        take.feed(f);
        lost |= take.lost;
      }
      expect(lost, isTrue);
    });

    test('a gap with no quiet frame (a dropped link) still ends the breath', () {
      final take = GlissTake(3);
      pathFrames(3, inAndOut(passes: 1)).forEach(take.feed);
      // A breath held at 3rd...
      final f3 = freqAt(3, 2);
      for (var i = 0; i < 40; i++) {
        final t = at(20 + i * 0.0176);
        take.feed((t: t, mm: mmAt(2), freq: f3, freqT: null, level: null));
      }
      final n = take.samples.length;
      // ...then nothing for 2 s, and the same pitch with the slide at 6th.
      var counted = false;
      for (var i = 0; i < 40; i++) {
        final t = at(23 + i * 0.0176);
        take.feed((t: t, mm: mmAt(5), freq: f3, freqT: null, level: null));
        counted |= take.samples.length > n;
      }
      expect(counted, isFalse);
      expect(take.wrongNote, isTrue);
    });
  });

  test('start over empties the boxes', () {
    final take = runTake(3, pathFrames(3, inAndOut()));
    take.restart();
    expect(take.started, isFalse);
    expect(fills(take), everyElement(0.0));
    expect(take.samples, isEmpty);
  });
}

/// The true slide extension (semitones) at [mm], inverting [mmAt].
double semisNear(double mm) {
  for (var i = 0; i < mmAnchors.length - 1; i++) {
    if (mm <= mmAnchors[i + 1]) {
      return i + (mm - mmAnchors[i]) / (mmAnchors[i + 1] - mmAnchors[i]);
    }
  }
  return 6;
}
