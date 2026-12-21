import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/live_position.dart';
import 'package:slidepod/slide_calibration.dart';
import 'package:slidepod/upper_partials.dart';

import 'sim_horn.dart';

/// Plays a steady note on [partial] at [pos] (1–7) for [secs] through the
/// listener, then a moment of silence.
void playNote(
  UpperPartialListener l,
  DateTime t0,
  int partial,
  int pos, {
  double lip = 0,
  double wobble = 6,
  double secs = 1.0,
  int seed = 0,
}) {
  final rng = math.Random(seed);
  final s = pos - 1.0;
  var t = 0.0;
  for (; t < secs; t += 0.0176) {
    l.feed(
      t0.add(Duration(microseconds: (t * 1e6).round())),
      mmAt(s) + (rng.nextDouble() - 0.5) * 3,
      freqAt(partial, s, lip + (rng.nextDouble() - 0.5) * wobble),
      still: true,
    );
  }
  l.feed(
    t0.add(Duration(microseconds: (t * 1e6).round())),
    mmAt(s),
    null,
    still: true,
  );
}

void main() {
  test('resolves partial from pitch near the sensed position', () {
    // F4 is 6th partial in 1st, but 8th partial in ~6th position.
    const f4 = 349.23;
    expect(SlideCalibration().resolvePitch(f4, 0.2)!.$1, 6);
    expect(SlideCalibration().resolvePitch(f4, 4.8)!.$1, 8);
    // C4 on 5th partial in 3rd: the 5th partial is ~14¢ flat of ET, so an
    // in-tune C needs the slide ~0.14 semitone short of exactly 3rd.
    final (n, s) = SlideCalibration().resolvePitch(261.63, 2.0)!;
    expect(n, 5);
    expect(s, closeTo(1.86, 0.02));
  });

  test('past B♭4: up to B♭5, on the 8th partial\'s tuning', () {
    // C5, F5 and B♭5 in 1st: the 9th, 12th and 16th partials.
    final cal = SlideCalibration();
    expect(cal.resolvePitch(523.25, 0)!.$1, 9);
    expect(cal.resolvePitch(698.46, 0)!.$1, 12);
    expect(cal.resolvePitch(932.33, 0)!.$1, 16);
    expect(
      cal.partialOffsetCents(12),
      cal.partialOffsetCents(SlideCalibration.maxPartial),
    );
  });

  test('three glisses map every position', () {
    final cal = glissCalibrated();
    expect(cal.calibrated, isTrue);
    expect(cal.glissedPartials, [2, 3, 4]);
    for (var p = 1; p <= 7; p++) {
      expect(
        cal.semitonesFromMm(mmAt(p - 1.0)),
        closeTo(p - 1.0, 0.08),
        reason: 'position $p',
      );
    }
  });

  test('past the far end, a squeezed last bit of gliss doesn\'t send 7th off the scale', () {
    // A gliss whose last half semitone the ToF read only ~10 mm apart (the
    // far end, where it's noisiest), as a calibration did on 2026-12-09:
    // continuing that last, nearly vertical, stretch put 7th at 9-13.
    final cal = SlideCalibration();
    final samples = <(double, double)>[
      for (var s = 0.0; s <= 5.5; s += 0.05) (mmAt(s), s),
      for (var s = 5.55; s <= 6.0; s += 0.05) (mmAt(5.5) + (s - 5.5) * 20, s),
    ];
    cal.addGliss(2, samples, mmAt(0));
    expect(cal.calibrated, isTrue);
    // The slide in 7th, read past where the gliss's squeezed end got to.
    final seventh = cal.semitonesFromMm(mmAt(6.0));
    expect(seventh, inInclusiveRange(5.6, 6.6));
    expect(cal.semitonesFromMm(mmAt(6.0) + 40), lessThan(7.2));
  });

  for (final rising in [true, false]) {
    test('stopped short of 6th: 6th and 7th follow the shrinking spacing '
        '(sensor reading ${rising ? 'rises' : 'falls'} going out)', () {
      double read(double semis) => rising ? mmAt(semis) : 700 - mmAt(semis);
      final cal = SlideCalibration()
        ..addGliss(2, [for (var s = 0.0; s <= 4.2; s += 0.05) (read(s), s)],
            read(0));
      for (final p in [6, 7]) {
        expect(cal.semitonesFromMm(read(p - 1.0)), closeTo(p - 1.0, 0.2),
            reason: 'position $p');
      }
      // Past 7th it carries on, without running away.
      expect(cal.semitonesFromMm(read(6) + (rising ? 60 : -60)),
          inInclusiveRange(6.3, 7.5));
    });
  }

  test('past a dropped last anchor, the estimate starts where the curve ends',
      () {
    // A gliss to 4.2 whose last bit the ToF read back in (not monotone):
    // that anchor is dropped, and the estimate past the end must start
    // from the one kept, not jump.
    final cal = SlideCalibration()
      ..addGliss(2, [
        for (var s = 0.0; s <= 4.0; s += 0.05) (mmAt(s), s),
        for (var s = 4.05; s <= 4.25; s += 0.05) (mmAt(3.6), s),
      ], mmAt(0));
    var prev = cal.semitonesFromMm(mmAt(3.0));
    for (var mm = mmAt(3.0) + 1; mm <= mmAt(6.0); mm += 1) {
      final now = cal.semitonesFromMm(mm);
      // (Taken from the dropped anchor, it jumped 0.7 here.)
      expect(now - prev, inInclusiveRange(0, 0.2), reason: 'at $mm mm');
      prev = now;
    }
  });

  test('one gliss is already enough to map the slide', () {
    final cal = SlideCalibration();
    final take = runTake(3, glissFrames(3));
    cal.addGliss(3, take.fitSamples, take.closedMm!);
    expect(cal.calibrated, isTrue);
    for (var p = 1; p <= 7; p++) {
      expect(
        cal.semitonesFromMm(mmAt(p - 1.0)),
        closeTo(p - 1.0, 0.1),
        reason: 'position $p',
      );
    }
  });

  test('a pedal is centred by the horn\'s overall tuning', () {
    // Not a resonance of the horn, so no partial's offset: B♭1 in 1st,
    // F1 in 6th, where the horn's tuned overall.
    final cal = glissCalibrated();
    final overall = cal.expectedSemis(const Spot(1));
    expect(cal.expectedSemis(const Spot(1), midi: 34), overall);
    expect(cal.expectedSemis(const Spot(6), midi: 29),
        cal.expectedSemis(const Spot(6)));
  });

  test('blind, the pitch places a pedal: F1 in 6th to E1 in 7th', () {
    // The sensor reads nothing far out, so the slide comes from the pitch:
    // a pedal has to place it too, or Live stays in 6th.
    final cal = glissCalibrated();
    double hz(int m) => 440.0 * math.pow(2, (m - 69) / 12);
    final f1 = cal.semitonesFromPitchNear(hz(29), 5.0)!;
    expect(f1, closeTo(cal.expectedSemis(const Spot(6), midi: 29), 0.02));
    final e1 = cal.semitonesFromPitchNear(hz(28), f1)!;
    expect(e1, closeTo(cal.expectedSemis(const Spot(7), midi: 28), 0.02));
    final live = LivePosition(centre: (s, m) => cal.expectedSemis(s, midi: m));
    expect(live.update(f1, freq: hz(29), blind: true), 6);
    expect(live.update(e1, freq: hz(28), blind: true), 7);
  });

  test('learns the gliss partials\' tuning', () {
    final cal = glissCalibrated();
    for (final n in [2, 3, 4]) {
      expect(
        cal.partialOffsetCents(n),
        closeTo(hornCents[n]!, 4),
        reason: 'partial $n',
      );
    }
  });

  test('upper partials start from the educated guess', () {
    final cal = glissCalibrated();
    final lower =
        [2, 3, 4].map(cal.partialOffsetCents).reduce((a, b) => a + b) / 3;
    SlideCalibration.upperPrior.forEach((n, c) {
      expect(
        cal.partialOffsetCents(n),
        closeTo(lower + c, 1e-6),
        reason: 'partial $n',
      );
      expect(cal.notesHeard(n), 0);
    });
    expect(cal.learnedUpper, isEmpty);
  });

  test('upper partials are learned from steady notes while playing', () {
    final cal = glissCalibrated();
    final l = UpperPartialListener(cal);
    var t = DateTime(2026, 11, 20);
    var seed = 0;
    for (var rep = 0; rep < 4; rep++) {
      for (final (n, pos) in [(5, 1), (5, 4), (6, 2), (6, 5), (7, 1), (8, 3)]) {
        playNote(l, t, n, pos, seed: seed++);
        t = t.add(const Duration(seconds: 2));
      }
    }
    expect(cal.learnedUpper, [5, 6, 7, 8]);
    // Blended with the guess (3 notes' worth), so not all the way there yet.
    for (final n in [5, 6, 7, 8]) {
      final guess = cal.partialOffsetCents(n);
      expect(guess, closeTo(hornCents[n]!, 8), reason: 'partial $n');
    }
    expect(cal.notesHeard(6), 8);
  });

  test('bends, wrong partials and short notes are not learned', () {
    final cal = glissCalibrated();
    final l = UpperPartialListener(cal);
    final before = cal.partialOffsetCents(6);
    final t = DateTime(2026, 11, 20);
    // Short.
    playNote(l, t, 6, 3, secs: 0.4);
    // A wide bend: spreads ±40¢ across the note.
    playNote(l, t.add(const Duration(seconds: 2)), 6, 3, wobble: 80);
    // Lipped 70¢ off the estimate.
    playNote(l, t.add(const Duration(seconds: 4)), 6, 3, lip: -70);
    expect(cal.notesHeard(6), 0);
    expect(cal.partialOffsetCents(6), before);
  });

  test('nothing is learned before the slide is calibrated', () {
    final cal = SlideCalibration();
    final l = UpperPartialListener(cal);
    playNote(l, DateTime(2026, 11, 20), 6, 1, secs: 2);
    expect(cal.notesHeard(6), 0);
  });

  test('with no ToF reading, the pitch places the slide', () {
    final cal = glissCalibrated();
    // B2 on the 3rd partial in 7th, last seen in 6th.
    expect(cal.semitonesFromPitchNear(freqAt(3, 6.0), 5.0), closeTo(6.0, 0.05));
    // F3: 3rd partial in 1st or 4th partial in ~5th; the slide was in 5th.
    expect(cal.semitonesFromPitchNear(freqAt(4, 3.95), 4.0), closeTo(3.95, 0.05));
    // Fast moves while blind: still found 2½ semitones from where it was.
    expect(cal.semitonesFromPitchNear(freqAt(2, 6.0), 3.5), closeTo(6.0, 0.05));
    expect(cal.semitonesFromPitchNear(null, 3.0), isNull);
  });

  test('reads lipping as the pitch vs where the slide is', () {
    final cal = glissCalibrated();
    for (final (pos, partial) in [(1, 4), (3, 2), (5, 3), (7, 4), (4, 3)]) {
      final s = pos - 1.0;
      for (final lip in [0.0, 20.0, -25.0]) {
        final (n, cents) = cal.lipCents(mmAt(s), freqAt(partial, s, lip))!;
        expect(n, partial);
        expect(
          cents,
          closeTo(lip, 8),
          reason: 'pos $pos partial $partial lip $lip',
        );
      }
    }
  });

  test('round-trips through JSON, heard notes included', () {
    final cal = glissCalibrated();
    final l = UpperPartialListener(cal);
    playNote(l, DateTime(2026, 11, 20), 6, 2);
    expect(cal.notesHeard(6), 1);
    final restored = SlideCalibration()..loadJson(cal.toJson());
    expect(restored.calibrated, isTrue);
    expect(restored.notesHeard(6), 1);
    for (final mm in [0.0, 100.0, 300.0, 600.0]) {
      expect(
        restored.semitonesFromMm(mm),
        closeTo(cal.semitonesFromMm(mm), 1e-9),
      );
    }
    for (var n = 2; n <= 8; n++) {
      expect(
        restored.partialOffsetCents(n),
        closeTo(cal.partialOffsetCents(n), 1e-9),
      );
    }

    // Garbage or an unknown format leaves a clean, uncalibrated state.
    for (final bad in ['{"v":3,"cells":"nope"}', '{"v":1,"buckets":[]}', 'x']) {
      final c = SlideCalibration()..loadJson(bad);
      expect(c.calibrated, isFalse);
    }
  });

  test('carries over a calibration from the held-note flow (v2)', () {
    // v2: per position (1st–7th) × partial (2–8), [sum mm, sum semis, n].
    // Held notes in 1st, 3rd, 5th, 7th on partials 2–6.
    final cells = [
      for (var p = 0; p < 7; p++)
        [
          for (var n = 2; n <= 8; n++)
            p.isEven && n <= 6
                ? [mmAt(p.toDouble()) * 20, (p - hornCents[n]! / 100) * 20, 20]
                : [0, 0, 0],
        ],
    ];
    final cal = SlideCalibration()
      ..loadJson(jsonEncode({'v': 2, 'cells': cells}));
    expect(cal.calibrated, isTrue);
    for (final p in [1, 3, 5, 7]) {
      expect(
        cal.semitonesFromMm(mmAt(p - 1.0)),
        closeTo(p - 1.0, 0.02),
        reason: 'position $p',
      );
    }
    // Partials that were played keep what was measured; 7th and 8th get the
    // guess.
    expect(cal.partialOffsetCents(6), closeTo(hornCents[6]!, 1));
    final lower =
        [2, 3, 4].map(cal.partialOffsetCents).reduce((a, b) => a + b) / 3;
    expect(
      cal.partialOffsetCents(7),
      closeTo(lower + SlideCalibration.upperPrior[7]!, 1e-6),
    );
  });

  test('where a calibrated horn plays a note: its harmonic, plus its offset', () {
    final cal = glissCalibrated();
    final h = cal.horn;
    // The 7th partial in 1st is ~31¢ flat of the equal-tempered note: an
    // in-tune one is played ~0.31 in from the chart's 1st, before the
    // horn's own offset.
    const spot = Spot(1);
    final midi = h.midiAtSpot(7, spot);
    final freq = 440.0 * math.pow(2, (midi - 69) / 12);
    final harmonic = 12 * math.log(7 * h.f0 / freq) / math.ln2;
    expect(harmonic, closeTo(-0.31, 0.01));
    expect(cal.expectedSemis(spot, midi: midi),
        closeTo(harmonic + cal.partialOffsetCents(7) / 100, 1e-9));
    // Uncalibrated: the chart.
    expect(SlideCalibration().expectedSemis(spot, midi: midi), 0);
    // A position, no note: the horn's overall tuning (partials 2–4).
    final overall = (cal.partialOffsetCents(2) +
            cal.partialOffsetCents(3) +
            cal.partialOffsetCents(4)) /
        300;
    expect(cal.expectedSemis(const Spot(4)), closeTo(3 + overall, 1e-9));
  });
}
