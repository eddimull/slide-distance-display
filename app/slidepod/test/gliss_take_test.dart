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
