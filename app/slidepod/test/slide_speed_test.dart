import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/gliss_take.dart' show CalFrame;
import 'package:slidepod/long_tones_screen.dart' show LongTonesInput;
import 'package:slidepod/metronome.dart';
import 'package:slidepod/scrolling_staff.dart';
import 'package:slidepod/seventh_api.dart';
import 'package:slidepod/slide_calibration.dart';
import 'package:slidepod/slide_speed.dart';
import 'package:slidepod/slide_speed_screen.dart';
import 'package:slidepod/target_practice.dart' show mmOff;

/// The slide reading (mm) where [cal] puts [semis] out.
double mmAt(SlideCalibration cal, double semis) {
  var lo = 0.0, hi = 1500.0;
  for (var i = 0; i < 60; i++) {
    final mid = (lo + hi) / 2;
    cal.semitonesFromMm(mid) < semis ? lo = mid : hi = mid;
  }
  return (lo + hi) / 2;
}

double hz(int midi, [double cents = 0]) =>
    440.0 * math.pow(2, (midi - 69 + cents / 100) / 12);

SpeedNote note(
  int? arrive, [
  double? mm = 0,
  double? cents = 0,
  int? left,
]) => (arriveMs: arrive, mm: mm, cents: cents, leftMs: left);

/// Positions 1–7 of [midi] on a B♭ tenor, open (the lowest partial that
/// has it).
int positionOf(int midi) {
  for (final first in [46, 53, 58, 62, 65]) {
    final d = first - midi;
    if (d >= 0 && d <= 6) return d + 1;
  }
  throw ArgumentError(midi);
}

/// A figure's biggest move between notes, in positions.
int biggestMove(List<int> f) {
  var most = 0;
  for (var i = 1; i < f.length; i++) {
    most = math.max(most, (positionOf(f[i]) - positionOf(f[i - 1])).abs());
  }
  return most;
}

void main() {
  group('the rules', () {
    test('a tempo step: 60 bpm counts 4, 150 counts 10', () {
      expect(SpeedRules.ladder.first, 60);
      expect(SpeedRules.ladder.last, 150);
      for (final b in SpeedRules.ladder) {
        expect(b % 15, 0);
      }
      expect(SpeedRules.step(60), 4);
      expect(SpeedRules.step(150), 10);
    });

    test('the timing ring: X and 10 to 50 ms, early or late; then 9 to 6', () {
      expect(SpeedRules.timingRing(0), 10);
      expect(SpeedRules.timingRing(-25), 10);
      expect(SpeedRules.timingRing(50), 10);
      expect(SpeedRules.timingRing(51), 9);
      expect(SpeedRules.timingRing(-75), 9);
      expect(SpeedRules.timingRing(100), 8);
      expect(SpeedRules.timingRing(125), 7);
      expect(SpeedRules.timingRing(126), 6);
      expect(SpeedRules.timingRing(-240), 6);
    });

    group('a tongued note arrives at its attack', () {
      // Hops 20 ms apart ending at [end] (the pitch found there): levels
      // (mg) and pitches (cents off the note; null: none).
      List<SpeedSound> hops(int end, List<double> l, List<double?> c) => [
        for (var i = 0; i < l.length; i++)
          (ms: end - 20 * (l.length - 1 - i), level: l[i], cents: c[i]),
      ];

      test('the rise from the dip: an F3 tongued after a G3 (12-20)', () {
        // G3 (+330 cents off F3) dies away, then the tongue: a spike 3x the
        // note, and the pitch held back by the pod until 3.44 s.
        final s = hops(
          100,
          [110, 111, 120, 650, 914, 981, 452, 296, 274, 255, 254, 272, 274],
          [330, null, null, null, null, null, null, null, null, null, null,
            null, -5],
        );
        // The dip is 111 (at -120); 650 (at -80) is the first hop past
        // half again: stamped early, so the attack's 39 ms on.
        expect(attackOf(s, 100), -80 + SpeedRules.attackStampedEarlyMs);
      });

      test('the pitch found 40 ms after the rise: the rise', () {
        final s = hops(
          50,
          [284, 203, 122, 66, 35, 18, 10, 8, 9, 8, 6, 6, 33, 100, 167],
          [-200, -200, -200, -200, -200, null, null, null, null, null, null,
            null, null, null, 4],
        );
        // The rise at 10, stamped early; but no later than the pitch.
        expect(attackOf(s, 50), 49);
        expect(attackOf(s, 40), 40);
      });

      test('a slur: no dip, the pitch found', () {
        final s = hops(
          50,
          [300, 290, 280, 285, 290, 300],
          [-300, -250, -180, -120, -60, -20],
        );
        expect(attackOf(s, 50), 50);
      });

      test('the old note tongued and slid from: the pitch found', () {
        // The attack is the old note's (300 cents off): the walk back
        // stops at its pitch.
        final s = hops(
          50,
          [8, 6, 200, 220, 210, 200, 205],
          [null, null, -300, -300, -250, -90, -30],
        );
        expect(attackOf(s, 50), 50);
      });

      test('a half step down, slurred: not the note before\'s attack', () {
        // F3 tongued at -160, a little flat (+98 cents from E3), then slurred
        // to E3: F3's attack isn't E3's.
        final s = hops(
          0,
          [8, 300, 300, 300, 300, 300, 300, 300, 300],
          [null, 98, 98, 98, 98, 98, 98, 98, 0],
        );
        expect(attackOf(s, 0), lessThan(0));
        expect(attackOf(s, 0, prev: 100), 0);
      });

      test('swelling up from beyond the lookback: the pitch found', () {
        final s = hops(
          100,
          [for (var i = 0; i < 16; i++) 10.0 + 12 * i],
          [for (var i = 0; i < 16; i++) i == 15 ? 0 : null],
        );
        expect(attackOf(s, 100), 100);
      });

      test('not before the window opens', () {
        final readings = [
          for (var ms = -250; ms <= 500; ms += 20)
            (ms: ms, mm: 0.0, cents: ms >= -150 ? 0.0 : null),
        ];
        final sound = hops(
          -150,
          [100, 5, 5, 5, 5, 5, 200, 200, 200, 200, 200],
          [-300, null, null, null, null, null, null, null, null, null, 0],
        );
        // The rise at -230: the attack at -191.
        expect(measureSpeedNote(readings, sound: sound).arriveMs, -191);
        // An attack before the window: from the window.
        final early = hops(
          -150,
          [5, 5, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200, 200],
          [null, null, null, null, null, null, null, null, null, null, null,
            null, 0],
        );
        expect(measureSpeedNote(readings, sound: early).arriveMs, -250);
        // No sound known: the pitch found.
        expect(measureSpeedNote(readings).arriveMs, -150);
      });
    });

    test("a note's points: timing ring times ring times the step, if it "
        'landed in time', () {
      expect(SpeedRules.points(note(0), 60), 10 * 10 * 4);
      // 80 ms early: 8; 20 mm off: 9; at 90, step 6.
      expect(SpeedRules.points(note(-80, 20, 0), 90), 8 * 9 * 6);
      // A quarter beat late at 60 bpm is 250 ms: in (a 6); a millisecond
      // more, out.
      expect(SpeedRules.points(note(250), 60), 6 * 10 * 4);
      expect(SpeedRules.points(note(251), 60), 0);
      // At 120 bpm the same 200 ms is late.
      expect(SpeedRules.points(note(200), 60), 6 * 10 * 4);
      expect(SpeedRules.points(note(200), 120), 0);
      // Never landed, didn't sound, or off the target.
      expect(SpeedRules.points(note(null, null, null), 60), 0);
      expect(SpeedRules.points(note(0, 0, null), 60), 0);
      expect(SpeedRules.points(note(0, 30, 30), 60), 0);
      // Let go before its window closed.
      expect(SpeedRules.points(note(0, 0, 0, 500), 60), 0);
    });

    test('two notes are two half notes; the others quarters', () {
      expect(SpeedLevel.twoNotes.pass(0), [53, 52]);
      expect(SpeedLevel.twoNotes.noteBeats, 2);
      // Two notes in: Two notes' pairs turned round, the slide coming in.
      expect(SpeedLevel.values[1], SpeedLevel.twoNotesIn);
      expect(SpeedLevel.twoNotesIn.noteBeats, 2);
      expect(SpeedLevel.twoNotesIn.game, 'speed_two_notes_in');
      for (final (k, t) in SpeedLevel.twoNotes.tiers.indexed) {
        expect(SpeedLevel.twoNotesIn.tiers[k], [
          for (final f in t) f.reversed.toList(),
        ]);
      }
      expect(SpeedLevel.boomerang.noteBeats, 1);
      expect(SpeedLevel.boomerang.pass(0), [53, 52, 53]);
      expect(SpeedLevel.arpeggios.pass(0).length, 4);
      expect(SpeedLevel.fourNote.pass(0).length, 4);
      for (final l in SpeedLevel.values) {
        expect(l.figures.length, greaterThanOrEqualTo(SpeedRules.patterns));
        for (var i = 0; i < l.figures.length; i++) {
          expect(
            l.pass(i).length * l.noteBeats,
            lessThanOrEqualTo(SpeedRules.beatsPerBar),
          );
        }
      }
      expect(SpeedLevel.twoNotes.game, 'speed_two_notes');
      expect(SpeedLevel.fourNote.game, 'speed_four_note');
    });

    test('a round: one figure of each tier, small moves first', () {
      final rng = math.Random(3);
      for (final l in SpeedLevel.values) {
        expect(l.tiers.length, SpeedRules.patterns);
        for (var i = 0; i < 20; i++) {
          final f = pickFigures(l, rng);
          expect(f.length, SpeedRules.patterns);
          expect([for (final x in f) l.tierOf(x)], [0, 1, 2, 3]);
        }
      }
    });

    test("each tier's moves: 1–2 positions, then 2–3, 3–4, 4–6", () {
      const bands = [(1, 2), (2, 3), (3, 4), (4, 6)];
      for (final l in SpeedLevel.values) {
        for (final (k, t) in l.tiers.indexed) {
          for (final f in t) {
            final m = biggestMove(f);
            expect(
              m,
              inInclusiveRange(bands[k].$1, bands[k].$2),
              reason: '${l.name} tier $k $f',
            );
          }
        }
      }
    });

    test('arpeggios go one way: up or down, never back', () {
      for (final f in SpeedLevel.arpeggios.figures) {
        final up = f[1] > f[0];
        for (var i = 1; i < f.length; i++) {
          expect(f[i] > f[i - 1], up, reason: '$f');
          expect(f[i], isNot(f[i - 1]));
        }
      }
    });
  });

  group('a note measured', () {
    test('lands at the first of two readings near; pitch from the beat', () {
      final n = measureSpeedNote([
        (ms: -240, mm: 120.0, cents: -300.0), // still on the last note
        (ms: -200, mm: 18.0, cents: null), // passing through: one reading
        (ms: -180, mm: 60.0, cents: null),
        (ms: -150, mm: 12.0, cents: 40.0), // landed here
        (ms: -120, mm: 6.0, cents: 30.0), // pitch before the beat: not used
        (ms: 0, mm: 4.0, cents: 5.0),
        (ms: 40, mm: 2.0, cents: -3.0),
        (ms: 80, mm: 2.0, cents: 900.0), // a crack: not the note
        (ms: 120, mm: null, cents: 1.0),
      ]);
      expect(n.arriveMs, -150);
      expect(n.mm, 4.0); // median of 12, 6, 4, 2, 2
      expect(n.cents, 1.0); // median of 5, −3, 1
    });

    test('another note: missed; in tune: landed, wherever the slide reads; '
        'near but silent: no pitch', () {
      final missed = measureSpeedNote([
        for (var t = -200; t < 600; t += 40) (ms: t, mm: 0.0, cents: 300.0),
      ]);
      expect(missed.arriveMs, isNull);
      // The pitch says it's there: the slide's reading (80 mm off: a
      // calibration drifted) doesn't stop it landing.
      final tuned = measureSpeedNote([
        for (var t = -200; t < 600; t += 40) (ms: t, mm: 80.0, cents: 0.0),
      ]);
      expect(tuned.arriveMs, -200);
      final silent = measureSpeedNote([
        for (var t = -200; t < 600; t += 40) (ms: t, mm: 0.0, cents: null),
      ]);
      expect(silent.arriveMs, -200);
      expect(silent.cents, isNull);
      expect(SpeedRules.clean(silent, 60), isFalse);
    });

    test('the slide moved on before the window closed: let go', () {
      final n = measureSpeedNote([
        for (var t = -200; t < 400; t += 40) (ms: t, mm: 2.0, cents: 3.0),
        // An eighth early at 60 bpm: off to the next note.
        for (var t = 400; t < 750; t += 40)
          (ms: t, mm: double.infinity, cents: 700.0),
      ]);
      expect(n.arriveMs, -200);
      expect(n.leftMs, 400);
      expect(n.mm, 2.0);
      expect(n.cents, 3.0);
      expect(SpeedRules.clean(n, 60), isFalse);
    });

    test('the same position, the next note early: let go by the pitch', () {
      // F3 to B♭3, both 1st: the slide never moves.
      final n = measureSpeedNote([
        for (var t = -200; t < 0; t += 40) (ms: t, mm: 1.0, cents: -500.0),
        for (var t = 0; t < 500; t += 40) (ms: t, mm: 1.0, cents: 2.0),
        for (var t = 500; t < 750; t += 40) (ms: t, mm: 1.0, cents: 500.0),
      ]);
      // Landed when B♭3 sounded, not when the slide (never moving) was.
      expect(n.arriveMs, 0);
      expect(n.leftMs, 500);
      expect(n.cents, 2.0);
    });

    test('landing, the slide overshoots and settles: held', () {
      // F3 at 90 bpm (2026-12-19): 23 mm, past to −30, back to −13; the
      // pitch on F3 throughout (so landed from the first reading).
      const mms = [138.0, 69.0, 23.0, 14.0, 0.0, -12.0, -25.0, -29.0, -31.0];
      final n = measureSpeedNote([
        for (final (i, mm) in mms.indexed)
          (ms: -40 + i * 20, mm: mm, cents: 20.0),
        for (var t = 140; t < 500; t += 20) (ms: t, mm: -16.0, cents: 18.0),
      ]);
      expect(n.arriveMs, -40);
      expect(n.leftMs, isNull);
      expect(SpeedRules.clean(n, 90), isTrue);
    });

    test('held to the end; a dropped reading, a crack, a breath: held', () {
      final n = measureSpeedNote([
        for (var t = -100; t < 740; t += 20)
          (
            ms: t,
            mm: t == 200 || t == 220 ? null : 3.0,
            cents: t == 300
                ? 900.0
                : t >= 400 && t < 480
                ? null
                : 1.0,
          ),
      ]);
      expect(n.leftMs, isNull);
      expect(SpeedRules.clean(n, 60), isTrue);
    });
  });

  group('where a note is', () {
    test('on a bass, B2 is open 7th: not the valve spot near 3rd', () {
      final cal = SlideCalibration(horn: Horn.bass);
      // Out of E♭3 in 3rd, toward 7th: B2 with the G♭ valve sits right
      // there, about 2½ semitones out (2026-12-19: it landed on the way).
      final near3rd = mmAt(cal, 2.5), at7th = mmAt(cal, 6.0);
      expect(mmOff(cal, 47, near3rd)!.abs(), lessThan(5));
      expect(mmOff(cal, 47, near3rd, openOnly: true), isNull);
      expect(mmOff(cal, 47, at7th, openOnly: true), closeTo(0, 2));
    });
  });

  group('travel times', () {
    test('from letting one note go to landing on the next', () {
      // 60 bpm: on 100 mm, off at 900 ms, on 300 mm at 1,000.
      final track = [
        for (var t = -200; t < 900; t += 20) (ms: t, mm: 100.0),
        (ms: 920, mm: 180.0),
        (ms: 940, mm: 250.0),
        for (var t = 960; t < 2000; t += 20) (ms: t, mm: 300.0),
      ];
      final t = travelTimes(track, 1000, [
        note(-200),
        note(-40), // 960: 1,000 − 40
      ]);
      expect(t, [80]); // 880 to 960
    });

    test('out and back: where the middle note sat ends at the last', () {
      // A B A at 60 bpm: 100 mm, 300 mm from 1,000, 100 mm from 2,000 to
      // 4,000 (held through the rest). B's place is its own readings,
      // not B's and the last A's together.
      final track = [
        for (var t = -200; t < 900; t += 20) (ms: t, mm: 100.0),
        for (var t = 960; t < 1900; t += 20) (ms: t, mm: 300.0),
        for (var t = 1960; t < 4000; t += 20) (ms: t, mm: 100.0),
      ];
      final t = travelTimes(track, 1000, [note(-200), note(-40), note(-40)]);
      expect(t, [80, 80]);
    });

    test("the same place, or a note missed: can't tell", () {
      final track = [for (var t = -200; t < 2000; t += 20) (ms: t, mm: 100.0)];
      expect(travelTimes(track, 1000, [note(-200), note(-200)]), [null]);
      expect(travelTimes(track, 1000, [note(-200), note(null)]), [null]);
    });
  });

  group('the practice bar', () {
    /// The practice bar played [late] ms behind the click (as the app
    /// hears it), every 20 ms, F3 E3 F3 E3.
    List<({int ms, double? freq})> heard(int late) => [
      for (var t = -500; t < 4000 + maxDelayMs; t += 20)
        (
          ms: t,
          freq: t - late < 0 || t - late >= 4000
              ? null
              : hz(practiceNotes[(t - late) ~/ 1000], 4),
        ),
    ];

    test('measures how late the notes reach the app', () {
      expect(practiceDelayMs(heard(300), practiceNotes, 1000), 300);
      expect(practiceDelayMs(heard(0), practiceNotes, 1000), 0);
      expect(practiceDelayMs(heard(580), practiceNotes, 1000), 580);
    });

    test('nothing heard, or a note held through: not enough to go on', () {
      expect(
        practiceDelayMs(
          [for (var t = -500; t < 4600; t += 20) (ms: t, freq: null)],
          practiceNotes,
          1000,
        ),
        isNull,
      );
      // F3 held the whole bar, its first reading just inside the window:
      // no onset.
      expect(
        practiceDelayMs(
          [for (var t = -490; t < 4600; t += 20) (ms: t, freq: hz(53))],
          practiceNotes,
          1000,
        ),
        isNull,
      );
      // F3 held through the count-in into its beat, 580 ms late, and the
      // last E3 not played: the second F3's window opens on the E3 held
      // over, its onset still found.
      expect(
        practiceDelayMs(
          [
            for (final f in heard(580))
              (
                ms: f.ms,
                freq: f.ms < 580
                    ? hz(53, 4)
                    : f.ms >= 3580
                    ? null
                    : f.freq,
              ),
          ],
          practiceNotes,
          1000,
        ),
        580,
      );
      // F3 held the whole bar: only its first beat, already sounding.
      expect(
        practiceDelayMs(
          [for (var t = -500; t < 4600; t += 20) (ms: t, freq: hz(53))],
          practiceNotes,
          1000,
        ),
        isNull,
      );
    });

    testWidgets('the screen: a bar, then the delay', (tester) async {
      tester.view.physicalSize = const Size(400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final frames = StreamController<CalFrame>.broadcast();
      final m = Metronome();
      var now = 0;
      int? delay;
      var closed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                delay = await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SpeedPracticeScreen(
                      input: LongTonesInput(
                        frames: frames.stream,
                        cal: SlideCalibration(),
                      ),
                      metronome: m,
                      click: ({required bool accent}) {},
                      clock: () => now,
                    ),
                  ),
                );
                closed = true;
              },
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('A note on each click.'), findsOneWidget);
      for (var i = 0; i < 1000 && !closed; i++) {
        now += 20;
        // 60 bpm, 4 counted in: the bar's first beat at 4,000 ms; heard
        // 250 ms late.
        final t = now - 4000 - 250;
        frames.add((
          t: DateTime.now(),
          mm: null,
          freq: t < 0 || t >= 4000 ? null : hz(practiceNotes[t ~/ 1000]),
          freqT: null, level: null,
        ));
        await tester.pump();
        await tester.pump();
      }
      expect(closed, isTrue);
      expect(delay, inInclusiveRange(240, 280));
    });
  });

  group('practice, then the round', () {
    testWidgets('the round keeps the metronome the practice bar hands it', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final m = Metronome();
      final input = LongTonesInput(
        frames: const Stream.empty(),
        cal: SlideCalibration(),
      );
      void click({required bool accent}) {}
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final nav = Navigator.of(context);
                // As the levels screen does: the practice bar popped, the
                // round pushed straight after.
                final route = MaterialPageRoute<int>(
                  builder: (_) => SpeedPracticeScreen(
                    input: input,
                    metronome: m,
                    click: click,
                  ),
                );
                unawaited(nav.push(route));
                await Future<void>.delayed(Duration.zero);
                nav.pop(250);
                await nav.push(
                  MaterialPageRoute<SpeedRound>(
                    builder: (_) => SpeedPlayScreen(
                      input: input,
                      level: SpeedLevel.twoNotes,
                      figures: const [0, 4, 8, 12],
                      metronome: m,
                      click: click,
                      delayMs: 250,
                    ),
                  ),
                );
              },
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump();
      // The practice bar's pop transition done: it's disposed.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(SpeedPracticeScreen), findsNothing);
      expect(find.byType(SpeedPlayScreen), findsOneWidget);
      expect(m.running, isTrue);
      expect(m.click, isNotNull);
    });
  });

  group('the speedometer', () {
    test('mm a ms is m/s; the fastest held a while', () {
      final s = SlideSpeedometer();
      for (var t = 0; t <= 100; t += 20) {
        s.add(t, 100);
      }
      expect(s.now, 0);
      s.add(120, 160); // 60 mm in 60 ms (from 60 ms)
      expect(s.now, closeTo(1.0, 1e-9));
      for (var t = 140; t <= 300; t += 20) {
        s.add(t, 160);
      }
      expect(s.now, 0);
      expect(s.peak, closeTo(1.0, 1e-9));
      for (var t = 320; t <= 1700; t += 20) {
        s.add(t, 160);
      }
      expect(s.peak, 0);
    });
  });

  group('a round', () {
    test('a figure goes up the ladder until a pass isn\'t clean', () {
      final clean = [note(-50), note(-30), note(-40), note(0)];
      final f = SpeedFigure(0, [clean, clean]);
      expect(f.goesOn, isTrue);
      expect(f.top, 75);
      final g = SpeedFigure(0, [
        clean,
        clean,
        [note(0), note(null, null, null), note(0), note(0)],
      ]);
      expect(g.goesOn, isFalse);
      expect(g.top, 75);
      // All within 50 ms and on the note: 10 x 10, times steps 4, 5, 6.
      expect(g.score, 4 * 100 * 4 + 4 * 100 * 5 + 3 * 100 * 6);
      final top = SpeedFigure(0, [for (final _ in SpeedRules.ladder) clean]);
      expect(top.goesOn, isFalse);
      expect(top.top, 150);
    });

    test('the log, rounded, scores the same', () {
      final r = SpeedRound(SpeedLevel.boomerang, [
        SpeedFigure(2, [
          [note(-61, 3.14, -2.06), note(12, 21.0, 4.0), note(-5, 0.0, 9.96)],
          [note(-40), note(300, 0, 0), note(0)],
        ]),
      ]);
      final log = r.log;
      expect(log.single['figure'], 2);
      expect((log.single['passes'] as List).first, [
        [-61, 3.1, -2.1, null],
        [12, 21.0, 4.0, null],
        [-5, 0.0, 10.0, null],
      ]);
      final back = SpeedRound.fromLog(SpeedLevel.boomerang, log);
      expect(back.score, r.score);
      // At 60: 61 ms early (9) on the X; on time 21 mm off (9); on time in
      // the 10. At 75: two on time on the note; one late.
      expect(
        back.score,
        9 * 10 * 4 + 10 * 9 * 4 + 10 * 10 * 4 + 10 * 10 * 5 + 10 * 10 * 5,
      );
      expect(back.top, 60);
      expect(back.cleared, 1);
      expect(back.notes, 6);
      expect(back.inTune, 4);
      expect(back.meanArrive, closeTo((-61 + 12 - 5 - 40 + 300 + 0) / 6, 1e-9));
    });
  });

  group('the screens', () {
    /// Plays [figures] of Two notes, the slide [lead] beats ahead of each
    /// note; the first figure in tune, the rest without a sound. Returns
    /// the round.
    Future<SpeedRound> play(
      WidgetTester tester,
      List<int> figures, {
      required double lead,
      int heardLate = 0,
      int pitchLate = 0,
      bool pitchStamped = false,
      int? tongued,
      int? allowed,
      List<int>? clicks,
      ClickScheduler? scheduler,
      void Function(int now)? clock,
      Horn horn = Horn.tenor,
      Map<int, double> semisFor = const {},
      Set<String>? said,
    }) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final cal = SlideCalibration(horn: horn);
      final frames = StreamController<CalFrame>.broadcast();
      final m = Metronome();
      var now = 0;
      SpeedRound? round;
      var closed = false;
      final semis = {
        53: 0.0,
        52: 1.0,
        51: 2.0,
        50: 3.0,
        47: 6.0,
        ...semisFor,
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                round = await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SpeedPlayScreen(
                      input: LongTonesInput(frames: frames.stream, cal: cal),
                      level: SpeedLevel.twoNotes,
                      figures: figures,
                      metronome: m,
                      click: ({required bool accent}) => clicks?.add(now),
                      clock: () => now,
                      delayMs: allowed ?? heardLate,
                      scheduleClicks: scheduler == null
                          ? null
                          : (_) => scheduler,
                    ),
                  ),
                );
                closed = true;
              },
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('speed-bpm')), findsOneWidget);

      var figure = 0;
      var lastBpm = m.bpm;
      // What the player played when (ms): the note, and in which figure.
      final played = <int, (int, int)>{};
      for (var i = 0; i < 20000 && !closed; i++) {
        now += 20;
        clock?.call(now);
        final notes = SpeedLevel.twoNotes.pass(figures[figure]);
        final j = ((m.beatAt(now) + lead) / 2).floor().clamp(
          0,
          notes.length - 1,
        );
        played[now] = (notes[j], figure);
        // What the app hears now: what the player played [heardLate] ago.
        final first = (SpeedLevel.twoNotes.pass(figures[0])[0], 0);
        final (midi, fig) = played[now - heardLate] ?? first;
        // The pitch: [pitchLate] behind the slide, as a pod's is (found
        // over a window of sound); [pitchStamped]: saying when it was.
        final (pMidi, pFig) = played[now - heardLate - pitchLate] ?? first;
        // [tongued]: each note tongued, as the pod hears it: silent for
        // 60 ms before it, and its pitch found [tongued] ms after the
        // attack (the pod's window filling), loud all the while.
        var freq = pFig == 0 ? hz(pMidi, 2) : null;
        double? level;
        if (tongued != null) {
          int noteAt(int ms) => ((m.beatAt(ms) + lead) / 2).floor();
          // Stamped as the pod does, at the middle of its window: the
          // rise seen [SpeedRules.attackStampedEarlyMs] before the attack.
          level = 200;
          if (noteAt(now + SpeedRules.attackStampedEarlyMs) != noteAt(now) &&
              noteAt(now + 60) != noteAt(now)) {
            freq = null;
          } else if (noteAt(now + 60) != noteAt(now)) {
            level = 5;
            freq = null;
          } else if (noteAt(now - tongued) != noteAt(now)) {
            freq = null;
          }
        }
        final t = DateTime.now();
        frames.add((
          t: t,
          mm: mmAt(cal, semis[midi]! + 0.05),
          freq: freq,
          freqT: pitchStamped || tongued != null
              ? t.subtract(Duration(milliseconds: pitchLate))
              : null,
          level: level,
        ));
        await tester.pump();
        await tester.pump();
        if (said != null) {
          for (final w in tester.widgetList<Text>(
            find.byKey(const Key('speed-trigger')),
          )) {
            said.add(w.data!);
          }
        }
        // A new figure starts back at 60.
        if (m.bpm < lastBpm) figure++;
        lastBpm = m.bpm;
      }
      expect(closed, isTrue);
      return round!;
    }

    testWidgets('a round played: one figure to the top, three that miss', (
      tester,
    ) async {
      // A fifth of a beat ahead: inside the sixteenth.
      final r = await play(tester, const [0, 4, 8, 12], lead: 0.2);
      expect(r.figures.map((f) => f.figure), [0, 4, 8, 12]);
      expect(r.figures.first.passes.length, SpeedRules.ladder.length);
      expect(r.figures.first.top, 150);
      for (final f in r.figures.skip(1)) {
        expect(f.passes.length, 1);
        expect(f.top, isNull);
      }
      expect(r.top, 150);
      expect(r.cleared, SpeedRules.ladder.length);
      // Every note of the clean figure landed early and in the X or 10.
      for (final p in r.figures.first.passes) {
        for (final n in p) {
          expect(n.arriveMs, lessThan(0));
          expect(n.leftMs, isNull);
          expect(SpeedRules.ring(n.mm!, n.cents!), 10);
        }
      }
      expect(r.score, onTheNote(r));
    });

    testWidgets("on the trigger: doesn't count, and says so", (tester) async {
      // E♭3–B2 on a tenor with an F trigger, B2 with the trigger in 2nd:
      // in tune there, but Movement's figures are open-slide moves.
      final said = <String>{};
      final r = await play(
        tester,
        const [12],
        lead: 0.2,
        horn: Horn.tenorF,
        semisFor: const {47: 1.0},
        said: said,
      );
      expect(r.figures.single.passes.length, 1);
      expect(r.figures.single.top, isNull);
      expect(said, {
        'Note 2 was on the trigger. Movement takes open positions only.',
      });
      // Played open (7th), the same figure counts, and nothing's said.
      said.clear();
      final open = await play(tester, const [12], lead: 0.2, said: said);
      expect(open.figures.single.top, isNotNull);
      expect(said, isEmpty);
    });

    testWidgets('tongued: arrives at the attack, not when the pitch is found', (
      tester,
    ) async {
      // F3-D3, 1st to 4th, every note tongued and its pitch found 80 ms
      // after its attack: the note moved to arrives when it was played, as
      // slurred (without the attack, 80 ms later). (Each pass's first note
      // starts from the count-in, played differently here.)
      final slurred = await play(tester, const [8], lead: 0.2);
      final r = await play(tester, const [8], lead: 0.2, tongued: 80);
      final a = r.figures.single.passes, b = slurred.figures.single.passes;
      expect(a.length, b.length);
      for (var i = 0; i < a.length; i++) {
        // Within a reading.
        expect(
          (a[i][1].arriveMs! - b[i][1].arriveMs!).abs(),
          lessThanOrEqualTo(20),
          reason: 'pass $i',
        );
      }
    });

    test('the slide moving off early is not letting go; another note is', () {
      // E♭3 in tune from 0; the slide off at 550 for a big move, the pitch
      // fading (none) as it goes.
      final readings = [
        for (var ms = -200; ms <= 600; ms += 10)
          (
            ms: ms,
            mm: ms < 550 ? 6.0 : 80.0,
            cents: ms < 0 ? null : (ms < 550 ? 8.0 : null),
          ),
      ];
      final n = measureSpeedNote(readings);
      expect(n.leftMs, isNull);
      expect(n.mm, 6.0);
      // Moved off and played the next note (C3, 300 cents down) early:
      // let go.
      final early = [
        for (final r in readings)
          (ms: r.ms, mm: r.mm, cents: r.ms < 550 ? r.cents : -300.0),
      ];
      expect(measureSpeedNote(early, next: -300).leftMs, 550);
      // Nonsense from the pod while the slide moves (G2 left for B♭2,
      // 2026-12-20): not the next note, not letting go.
      final noise = [
        for (final r in readings)
          (
            ms: r.ms,
            mm: r.mm,
            cents: r.ms < 550 ? r.cents : (r.ms < 580 ? -972.0 : -870.0),
          ),
      ];
      expect(measureSpeedNote(noise, next: 300).leftMs, isNull);
    });

    test('a moment with no pitch neither counts nor restarts arriving', () {
      // C3 scooping in: 38 cents at 131, the pod losing it, then in tune.
      final readings = [
        (ms: 97, mm: -100.0, cents: 113.0),
        (ms: 118, mm: -36.0, cents: 81.0),
        (ms: 131, mm: -36.0, cents: 38.0),
        (ms: 144, mm: -36.0, cents: null),
        (ms: 160, mm: -36.0, cents: null),
        (ms: 213, mm: -34.0, cents: 8.0),
        (ms: 230, mm: null, cents: 22.0),
      ];
      expect(measureSpeedNote(readings).arriveMs, 131);
    });

    test('the pod slipping to a harmonic mid-note is not letting go', () {
      // A3 held, in tune, the slide still; from 240 ms the pod hears A2.
      final readings = [
        for (var ms = -250; ms <= 700; ms += 10)
          (
            ms: ms,
            mm: 7.0,
            cents: ms < 80 ? null : (ms < 240 ? 9.0 : -1191.0),
          ),
      ];
      final n = measureSpeedNote(readings);
      expect(n.leftMs, isNull);
      expect(n.cents, 9.0);
      // A G2 read as its 3rd harmonic for 60 ms (+1942), then back.
      final third = [
        for (final r in readings)
          (
            ms: r.ms,
            mm: r.mm,
            cents: r.ms >= 240 && r.ms < 300 ? 1942.0 : r.cents,
          ),
      ];
      expect(measureSpeedNote(third).leftMs, isNull);
      // Another note (a third away) still lets it go.
      final other = [
        for (final r in readings)
          (ms: r.ms, mm: r.mm, cents: r.ms < 240 ? r.cents : -400.0),
      ];
      expect(measureSpeedNote(other).leftMs, 240);
      // The last note's next is the figure's first again, an octave down
      // in an arpeggio: a slip to it is still the pod.
      expect(measureSpeedNote(readings, next: -1200).leftMs, isNull);
    });

    test('a half step on, the next note a little sharp is the next note', () {
      // F3 held, then E3 2 cents sharp from 550 ms: 98 cents from F3,
      // nearer E3 (100 down).
      final readings = [
        for (var ms = -200; ms <= 900; ms += 10)
          (ms: ms, mm: 6.0, cents: ms < 0 ? null : (ms < 550 ? 4.0 : -98.0)),
      ];
      final n = measureSpeedNote(readings, next: -100);
      expect(n.leftMs, 550);
      expect(n.cents, 4.0);
    });

    test('a pitch every other reading: the next note still lets it go', () {
      // The pitch comes every 20 ms, the slide every 10: a reading with
      // the pitch already given to the one before has none.
      final readings = [
        for (var ms = -200; ms <= 900; ms += 10)
          (
            ms: ms,
            mm: 6.0,
            cents: ms < 0 || ms % 20 != 0 ? null : (ms < 550 ? 4.0 : -100.0),
          ),
      ];
      expect(measureSpeedNote(readings, next: -100).leftMs, 560);
    });

    test('the log rounds to a tenth, and so does the round', () {
      final n = SpeedRound.asLogged((
        arriveMs: 12,
        mm: 3.04,
        cents: 40.05,
        leftMs: null,
      ));
      expect(n, (arriveMs: 12, mm: 3.0, cents: 40.1, leftMs: null));
    });

    test('past where the slide is judged: by the pitch alone', () {
      // F2 at 6th, in tune to 2 cents, the slide unread out there.
      final readings = [
        for (var ms = -250; ms <= 700; ms += 20)
          (ms: ms, mm: null, cents: ms >= 0 ? -2.0 : null),
      ];
      final n = measureSpeedNote(readings);
      expect(n.arriveMs, 10);
      expect(n.mm, isNull);
      expect(n.leftMs, isNull);
      expect(SpeedRules.points(n, 60), 10 * 10 * 4);
      // Sharp out there: by the pitch.
      const sharp = (arriveMs: 0, mm: null, cents: 30.0, leftMs: null);
      expect(SpeedRules.ring(null, 30), 8);
      expect(SpeedRules.points(sharp, 60), 10 * 8 * 4);
      const way = (arriveMs: 0, mm: null, cents: 45.0, leftMs: null);
      expect(noteBoxText(way, 60), ('too high', 'slide out'));
    });

    test("a note too far off to score says what to do, not 'off'", () {
      SpeedNote n(double mm, double c) =>
          (arriveMs: 0, mm: mm, cents: c, leftMs: null);
      // C3 played 45 cents sharp, the slide 40 mm short.
      expect(noteBoxText(n(-40, 45), 60), ('too high', 'slide out'));
      expect(noteBoxText(n(40, -45), 60), ('too low', 'slide in'));
      // In tune by the lip, the slide far off.
      expect(noteBoxText(n(-60, 10), 60), ('too far in', 'slide out'));
      expect(noteBoxText(n(60, -10), 60), ('too far out', 'slide in'));
      // Scored: the two rings, nothing under them but the time.
      expect(noteBoxText(n(0, 0), 60), ('X · X', null));
    });

    testWidgets('pitch found late but stamped: as if found at once', (
      tester,
    ) async {
      // F3-D3, 1st to 4th; the pitch 200 ms behind the slide, saying when
      // it was played: judged at that time, the round is the same as with
      // the pitch found at once.
      final now = await play(tester, const [8], lead: 0.2);
      final r = await play(
        tester,
        const [8],
        lead: 0.2,
        pitchLate: 200,
        pitchStamped: true,
      );
      expect(r.score, now.score);
      final a = r.figures.single.passes, b = now.figures.single.passes;
      expect(a.length, b.length);
      for (var i = 0; i < a.length; i++) {
        for (var j = 0; j < a[i].length; j++) {
          expect(a[i][j].arriveMs, b[i][j].arriveMs);
          expect(a[i][j].cents, b[i][j].cents);
          expect(a[i][j].leftMs, b[i][j].leftMs);
        }
      }
    });

    testWidgets('between figures: 5 s to see how it went, counting down', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final m = Metronome();
      var now = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: SpeedPlayScreen(
            input: LongTonesInput(
              frames: const Stream.empty(),
              cal: SlideCalibration(),
            ),
            level: SpeedLevel.twoNotes,
            figures: const [0, 4, 8, 12],
            metronome: m,
            click: ({required bool accent}) {},
            clock: () => now,
          ),
        ),
      );
      // Nothing played: the first pass, at 60, isn't clean; the figure ends.
      // Judged at the bar's end: no count-in, the click stops.
      while (now < 4000 + 4000) {
        now += 20;
        await tester.pump();
      }
      expect(m.running, isFalse);
      expect(find.text('FIGURE 1 OF 4 DONE'), findsOneWidget);
      expect(find.text('No clean pass'), findsOneWidget);
      Text count() =>
          tester.widget<Text>(find.byKey(const Key('speed-countdown')));
      expect(count().data, '5');
      now += 1000;
      await tester.pump();
      expect(count().data, '4');
      now += 3800;
      await tester.pump();
      expect(count().data, '1');
      expect(
        find.text('Next: ${figureNotes(SpeedLevel.twoNotes.pass(4))}'),
        findsOneWidget,
      );
      // Then the next figure counts in, at 60.
      now += 300;
      await tester.pump();
      expect(find.byKey(const Key('speed-countdown')), findsNothing);
      expect(m.running, isTrue);
      expect(m.beat, lessThan(0));
      expect(m.bpm, 60);
    });

    testWidgets('the last figure: 5 s to see how it went, then the score', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final m = Metronome();
      var now = 0;
      SpeedRound? round;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                round = await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SpeedPlayScreen(
                      input: LongTonesInput(
                        frames: const Stream.empty(),
                        cal: SlideCalibration(),
                      ),
                      level: SpeedLevel.twoNotes,
                      figures: const [0],
                      metronome: m,
                      click: ({required bool accent}) {},
                      clock: () => now,
                    ),
                  ),
                );
              },
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      // Nothing played: the only figure ends at 60. Its pass, and how it
      // went, stay up; no next figure.
      while (now < 4000 + 4000) {
        now += 20;
        await tester.pump();
      }
      expect(find.text('FIGURE 1 OF 1 DONE'), findsOneWidget);
      expect(find.text('missed'), findsNWidgets(2));
      expect(find.textContaining('Next: '), findsNothing);
      expect(round, isNull);
      now += 5000;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(round, isNotNull);
      expect(round!.figures.single.top, isNull);
    });

    testWidgets('the trainer: the figure again and again, − and + set the bpm', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final m = Metronome();
      var now = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: SpeedPlayScreen(
            input: LongTonesInput(
              frames: const Stream.empty(),
              cal: SlideCalibration(),
            ),
            level: SpeedLevel.twoNotes,
            figures: const [3],
            metronome: m,
            click: ({required bool accent}) {},
            clock: () => now,
            freeBpm: 60,
          ),
        ),
      );
      Future<void> run(int ms) async {
        final end = now + ms;
        while (now < end) {
          now += 20;
          await tester.pump();
        }
      }

      expect(find.text('TWO NOTES · PRACTICE'), findsOneWidget);
      expect(find.byKey(const Key('speed-bpm')), findsOneWidget);
      // Missed, and missed again: never over, still at 60, no pause.
      await run(8000 * 3);
      expect(find.textContaining('DONE'), findsNothing);
      expect(m.running, isTrue);
      expect(m.bpm, 60);
      expect(find.text('Not clean at 60. Again at 60…'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('speed-streak'))).data,
        '0',
      );
      // Faster: from the next count-in.
      await tester.tap(find.byKey(const Key('speed-free-up')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('speed-free-up')));
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('speed-bpm'))).data,
        '70',
      );
      // The pass at 60 counting in already plays out; then 70.
      await run(8000 + 500);
      expect(m.bpm, 70);
      expect(find.text('Not clean at 60. Again at 70…'), findsOneWidget);
      await run(8 * 60000 ~/ 70);
      expect(find.text('Not clean at 70. Again at 70…'), findsOneWidget);
    });

    testWidgets('the trainer picker: a level, a figure, a tempo', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      (SpeedLevel, int, int)? got;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => got = await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      const SpeedTrainerScreen(level: SpeedLevel.twoNotes),
                ),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('trainer-twoNotesIn')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('trainer-figure-2')));
      await tester.tap(find.byKey(const Key('speed-free-down')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('trainer-start')));
      await tester.tap(find.byKey(const Key('trainer-start')));
      await tester.pumpAndSettle();
      expect(got, (SpeedLevel.twoNotesIn, 2, 55));
    });

    testWidgets('heard 300 ms late, with the delay measured: still clean', (
      tester,
    ) async {
      final r = await play(
        tester,
        const [0, 4, 8, 12],
        lead: 0.2,
        heardLate: 300,
      );
      expect(r.figures.first.top, 150);
      expect(r.score, onTheNote(r));
    });

    testWidgets('pass to pass, the click keeps time: no double click', (
      tester,
    ) async {
      // Heard 300 ms late: each pass is judged after its bar is over, the
      // next tempo counting in meanwhile.
      final clicks = <int>[];
      final r = await play(
        tester,
        const [0],
        lead: 0.2,
        heardLate: 300,
        clicks: clicks,
      );
      expect(r.figures.first.top, 150);
      // A bar played and a bar counted in at each of the 7 tempos.
      expect(clicks.length, 7 * 8);
      for (var k = 1; k < clicks.length; k++) {
        // Never two clicks closer than a beat at 150: 400 ms, give or
        // take a 20 ms tick.
        expect(
          clicks[k] - clicks[k - 1],
          greaterThanOrEqualTo(380),
          reason: 'click $k',
        );
      }
    });

    testWidgets('scheduled clicks: each on its beat, handed over ahead', (
      tester,
    ) async {
      var now = 0;
      final fake = _FakeScheduler(() => now);
      final r = await play(
        tester,
        const [0],
        lead: 0.2,
        scheduler: fake,
        clock: (n) => now = n,
      );
      expect(r.figures.first.top, 150);
      final played = fake.played;
      // A bar counted in and a bar played at each of the 7 tempos: every
      // click once, on the grid of its tempo.
      expect(played.length, 7 * 8);
      for (var k = 1; k < played.length; k++) {
        expect(played[k].at - played[k - 1].at, greaterThanOrEqualTo(399),
            reason: 'click $k');
      }
      // Each handed over before it was due, most a lookahead ahead.
      for (final c in played) {
        expect(c.at - c.asked, greaterThanOrEqualTo(0), reason: '${c.at}');
      }
      expect(
        played.where((c) => c.at - c.asked >= 100).length,
        greaterThan(played.length * 0.9),
      );
      // Each tempo's count-in starts on the bar after the last: no gap.
      final mpb = [for (final b in SpeedRules.ladder) 60000 / b];
      for (var t = 1; t < 7; t++) {
        final lastOfBar = played[t * 8 - 1].at, first = played[t * 8].at;
        expect(first - lastOfBar, closeTo(mpb[t - 1], 2));
      }
    });

    testWidgets('the staff: the count-in a bar\'s rest, then the figure', (
      tester,
    ) async {
      final m = Metronome();
      await tester.pumpWidget(
        MaterialApp(
          home: SpeedPlayScreen(
            input: LongTonesInput(
              frames: const Stream.empty(),
              cal: SlideCalibration(),
            ),
            level: SpeedLevel.boomerang,
            figures: const [0, 3, 6, 10],
            metronome: m,
            click: ({required bool accent}) {},
            clock: () => 0,
          ),
        ),
      );
      final staff = tester.widget<ScrollingStaff>(find.byType(ScrollingStaff));
      final e = staff.events;
      expect((e.first.midi, e.first.start, e.first.beats), (null, 0.0, 4.0));
      // The figure from the bar line on; its last beat a rest.
      expect([for (final x in e.skip(1)) (x.midi, x.start)], [
        for (final (j, n) in SpeedLevel.boomerang.pass(0).indexed)
          (n, 4.0 + j),
        (null, 7.0),
      ]);
      // Counting in from the rest's start.
      expect(staff.beat, 0);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('heard 300 ms late, not allowed for: not clean', (
      tester,
    ) async {
      final r = await play(
        tester,
        const [0, 4, 8, 12],
        lead: 0.2,
        heardLate: 300,
        allowed: 0,
      );
      // 300 ms late fits a quarter beat at 60 and 75; not at 90.
      expect(r.figures.first.top, 75);
    });

    testWidgets('an eighth ahead of every note: each stopped early, not clean', (
      tester,
    ) async {
      final r = await play(tester, const [8], lead: 0.5);
      final f = r.figures.single;
      expect(f.passes.length, 1);
      expect(f.top, isNull);
      final p = f.passes.single;
      // The first is let go for the second; the second is held.
      for (final n in p.take(1)) {
        expect(n.leftMs, isNotNull);
        expect(SpeedRules.clean(n, 60), isFalse);
      }
      expect(p.last.leftMs, isNull);
    });

    testWidgets('holding: the box fills; moved on early, stopped early', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final cal = SlideCalibration();
      final frames = StreamController<CalFrame>.broadcast();
      final m = Metronome();
      var now = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: SpeedPlayScreen(
            input: LongTonesInput(frames: frames.stream, cal: cal),
            level: SpeedLevel.twoNotes,
            figures: const [8], // F3–D3, 1st–4th
            metronome: m,
            click: ({required bool accent}) {},
            clock: () => now,
          ),
        ),
      );
      await tester.pump();
      Finder hold(int j) => find.byKey(Key('speed-hold-$j'));
      String? value(int j) => tester.getSemantics(hold(j)).value;
      // F3 from the count-in on, then D3 a beat early: at beat 1.
      while (now < 4000 + 1750) {
        now += 20;
        final b = m.beatAt(now);
        final midi = b < 1 ? 53 : 50;
        frames.add((
          t: DateTime.now(),
          mm: mmAt(cal, midi == 53 ? 0.02 : 3.02),
          freq: hz(midi, 3),
          freqT: null, level: null,
        ));
        await tester.pump();
        await tester.pump();
        if (now == 4000 + 500) {
          // Half way to where F3 can stop (beat 1.75), holding.
          expect(value(0), '29%');
          expect(find.text('STOPPED\nEARLY'), findsNothing);
        }
      }
      expect(value(0), 'Stopped early');
      expect(find.text('STOPPED\nEARLY'), findsOneWidget);
      // D3 not due yet: empty.
      expect(value(1), '0%');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('live: the position, the speed, each move timed', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final cal = SlideCalibration();
      final frames = StreamController<CalFrame>.broadcast();
      final m = Metronome();
      var now = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: SpeedPlayScreen(
            input: LongTonesInput(frames: frames.stream, cal: cal),
            level: SpeedLevel.twoNotes,
            figures: const [8], // F3–D3, 1st–4th
            metronome: m,
            click: ({required bool accent}) {},
            clock: () => now,
          ),
        ),
      );
      await tester.pump();
      // One pass at 60: the count-in (4 beats), then F3 and D3 as half
      // notes, the slide moving 100 ms before D3's beat (passing through).
      const notes = [53, 50];
      const semis = {53: 0.0, 50: 3.0};
      while (now < 4000 + 3750) {
        now += 20;
        final b = m.beatAt(now);
        final j = b < 0 ? 0 : (b / 2).floor().clamp(0, 1);
        final into = b - j * 2;
        double at = semis[notes[j]]!;
        if (j == 0 && into > 1.9) {
          // Moving: the last tenth of a beat.
          at += (semis[notes[1]]! - at) * (into - 1.9) / 0.1;
        }
        frames.add((
          t: DateTime.now(),
          mm: mmAt(cal, at + 0.02),
          freq: hz(notes[j], 3),
          freqT: null, level: null,
        ));
        await tester.pump();
        await tester.pump();
        if (now == 4000 + 200) {
          expect(
            tester.widget<Text>(find.byKey(const Key('speed-position'))).data,
            '1',
          );
        }
        if (now == 6000 + 200) {
          expect(
            tester.widget<Text>(find.byKey(const Key('speed-position'))).data,
            '4',
          );
          // F3 held to the end of its window: its box full, checked.
          expect(
            find.descendant(
              of: find.byKey(const Key('speed-hold-0')),
              matching: find.byIcon(Icons.check_rounded),
            ),
            findsOneWidget,
          );
        }
      }
      while (now < 4000 + 4000) {
        now += 20;
        await tester.pump();
      }
      // The bar's over: the pass judged, the move took the tenth of a beat (~100 ms).
      final t = tester.widget<Text>(find.byKey(const Key('speed-travel-0')));
      expect(int.parse(t.data!.split(' ').first), inInclusiveRange(80, 140));
      // Each note's two rings: on the note, then timing. F3 sounded from
      // the count-in (its window opened a quarter beat early: a 6); D3 on
      // its beat (an X).
      final verdicts = [
        for (final v in tester.widgetList<Text>(
          find.byKey(const Key('speed-note-verdict')),
        ))
          v.data!,
      ];
      expect(verdicts.length, 2, reason: '$verdicts');
      expect(verdicts[0], endsWith(' · 6'));
      expect(verdicts[1], endsWith(' · X'));
      expect(find.text('note · timing'), findsOneWidget);
      expect(find.byKey(const Key('speed-last-move')), findsOneWidget);
      expect(find.byKey(const Key('speed-now')), findsOneWidget);
    });

    testWidgets('the end: the score, the fastest clean pass, posted', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final clean = [note(-50), note(-30), note(-40), note(0)];
      int? posted;
      await tester.pumpWidget(
        MaterialApp(
          home: SpeedEndScreen(
            round: SpeedRound(SpeedLevel.twoNotes, [
              SpeedFigure(0, [
                clean,
                clean,
                [note(null, null, null), ...clean.skip(1)],
              ]),
            ]),
            before: 60,
            post: (score) async {
              posted = score;
              return PostedRound(score, const Standing(2, 1), null);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Clean at 75 bpm'), findsOneWidget);
      expect(find.byKey(const Key('speed-best')), findsOneWidget);
      final score = tester.widget<Text>(find.byKey(const Key('speed-score')));
      expect(score.data, '${4 * 100 * 4 + 4 * 100 * 5 + 3 * 100 * 6}');
      expect(posted, 4 * 100 * 4 + 4 * 100 * 5 + 3 * 100 * 6);
      expect(find.text('2nd all time'), findsOneWidget);
    });

    testWidgets("levels: each one's best; without a pod, won't start", (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: SpeedLevelsScreen(
            input: LongTonesInput(
              frames: const Stream.empty(),
              cal: SlideCalibration(),
            ),
            pod: () => null,
            best: const {'speed_boomerang': 105},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('105'), findsOneWidget);
      expect(find.text(speedCantPlay(null)!), findsOneWidget);
      final b = tester.widget<FilledButton>(
        find.byKey(const Key('speed-start')),
      );
      expect(b.onPressed, isNull);
      await tester.tap(find.byKey(const Key('speed-arpeggios')));
      await tester.pump();
      expect(find.text('Play arpeggios'), findsOneWidget);
    });
  });
}

/// Records the clicks a screen schedules: a click counts once its time has
/// come without it being taken back.
class _FakeScheduler implements ClickScheduler {
  final int Function() now;
  _FakeScheduler(this.now);

  final _all = <({int at, int asked, bool accent})>[];

  List<({int at, int asked, bool accent})> get played =>
      [..._all]..sort((a, b) => a.at.compareTo(b.at));

  @override
  void at(int atMs, {required bool accent}) =>
      _all.add((at: atMs, asked: now(), accent: accent));

  @override
  void cancelFrom(int fromMs) {
    final t = now();
    _all.removeWhere((c) => c.at >= fromMs && c.at > t);
  }
}

/// [r]'s score with every note that scored in the X or 10 for pitch and
/// slide: its timing ring times 10 times the step.
int onTheNote(SpeedRound r) {
  var s = 0;
  for (final f in r.figures) {
    for (final (k, pass) in f.passes.indexed) {
      final bpm = SpeedRules.ladder[k];
      for (final n in pass) {
        if (SpeedRules.points(n, bpm) == 0) continue;
        s += SpeedRules.timingRing(n.arriveMs!) * 10 * SpeedRules.step(bpm);
      }
    }
  }
  return s;
}
