import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/gliss_take.dart' show CalFrame;
import 'package:slidepod/long_tones_screen.dart' show LongTonesInput;
import 'package:slidepod/metronome.dart';
import 'package:slidepod/seventh_api.dart';
import 'package:slidepod/slide_calibration.dart';
import 'package:slidepod/slide_speed.dart';
import 'package:slidepod/slide_speed_screen.dart';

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

SpeedNote note(int? arrive, [double? mm = 0, double? cents = 0]) =>
    (arriveMs: arrive, mm: mm, cents: cents);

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

    test("a note's points: its ring times the step, if it landed in time", () {
      expect(SpeedRules.points(note(0), 60), 40);
      expect(SpeedRules.points(note(-80, 20, 0), 90), 9 * 6);
      // A quarter beat late at 60 bpm is 250 ms: in; a millisecond more, out.
      expect(SpeedRules.points(note(250), 60), 40);
      expect(SpeedRules.points(note(251), 60), 0);
      // At 120 bpm the same 200 ms is late.
      expect(SpeedRules.points(note(200), 60), 40);
      expect(SpeedRules.points(note(200), 120), 0);
      // Never landed, didn't sound, or off the target.
      expect(SpeedRules.points(note(null, null, null), 60), 0);
      expect(SpeedRules.points(note(0, 0, null), 60), 0);
      expect(SpeedRules.points(note(0, 30, 30), 60), 0);
    });

    test('two notes are played A B A B; the others as written', () {
      expect(SpeedLevel.twoNotes.pass(0), [53, 50, 53, 50]);
      expect(SpeedLevel.boomerang.pass(0), [53, 50, 53]);
      expect(SpeedLevel.arpeggios.pass(0).length, 4);
      expect(SpeedLevel.fourNote.pass(0).length, 4);
      for (final l in SpeedLevel.values) {
        expect(l.figures.length, greaterThanOrEqualTo(SpeedRules.patterns));
        for (var i = 0; i < l.figures.length; i++) {
          expect(l.pass(i).length, lessThanOrEqualTo(SpeedRules.beatsPerBar));
        }
      }
      expect(SpeedLevel.twoNotes.game, 'speed_two_notes');
      expect(SpeedLevel.fourNote.game, 'speed_four_note');
    });

    test('4 different figures a round', () {
      final rng = math.Random(3);
      for (var i = 0; i < 20; i++) {
        final f = pickFigures(SpeedLevel.arpeggios, rng);
        expect(f.length, SpeedRules.patterns);
        expect(f.toSet().length, SpeedRules.patterns);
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

    test('never near: missed; near but silent: no pitch', () {
      final missed = measureSpeedNote([
        for (var t = -200; t < 600; t += 40) (ms: t, mm: 80.0, cents: 0.0),
      ]);
      expect(missed.arriveMs, isNull);
      final silent = measureSpeedNote([
        for (var t = -200; t < 600; t += 40) (ms: t, mm: 0.0, cents: null),
      ]);
      expect(silent.arriveMs, -200);
      expect(silent.cents, isNull);
      expect(SpeedRules.clean(silent, 60), isFalse);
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
      expect(g.score, 4 * 40 + 4 * 50 + 3 * 60);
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
        [-61, 3.1, -2.1],
        [12, 21.0, 4.0],
        [-5, 0.0, 10.0],
      ]);
      final back = SpeedRound.fromLog(SpeedLevel.boomerang, log);
      expect(back.score, r.score);
      expect(back.score, 10 * 4 + 9 * 4 + 10 * 4 + 10 * 5 + 10 * 5);
      expect(back.top, 60);
      expect(back.cleared, 1);
      expect(back.notes, 6);
      expect(back.inTune, 4);
      expect(back.meanArrive, closeTo((-61 + 12 - 5 - 40 + 300 + 0) / 6, 1e-9));
    });
  });

  group('the screens', () {
    testWidgets('a round played: one figure to the top, three that miss', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final cal = SlideCalibration();
      final frames = StreamController<CalFrame>.broadcast();
      final m = Metronome();
      var now = 0;
      SpeedRound? round;
      var closed = false;
      // Two notes: F3–D3, F3–C3, B♭2–G2, B♭2–F2.
      const semis = {53: 0.0, 50: 3.0, 48: 5.0, 46: 0.0, 43: 3.0, 41: 5.0};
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
                      figures: const [0, 1, 2, 3],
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
      expect(find.byKey(const Key('speed-bpm')), findsOneWidget);

      var figure = 0;
      var lastBpm = m.bpm;
      for (var i = 0; i < 20000 && !closed; i++) {
        now += 20;
        // The note coming up: the slide gets there half a beat early.
        final level = SpeedLevel.twoNotes;
        final notes = level.pass(figure);
        final j = (m.beatAt(now) + 0.5).floor().clamp(0, notes.length - 1);
        final midi = notes[j];
        // The first figure is played in tune; the rest, not a sound.
        frames.add((
          t: DateTime.now(),
          mm: mmAt(cal, semis[midi]! + 0.05),
          freq: figure == 0 ? hz(midi, 2) : null,
        ));
        await tester.pump();
        await tester.pump();
        // A new figure starts back at 60.
        if (m.bpm < lastBpm) figure++;
        lastBpm = m.bpm;
      }
      expect(closed, isTrue);
      final r = round!;
      expect(r.figures.map((f) => f.figure), [0, 1, 2, 3]);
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
          expect(SpeedRules.ring(n.mm!, n.cents!), 10);
        }
      }
      // 4 notes a pass, 10 points each, times each step 4..10.
      expect(r.score, 4 * 10 * (4 + 5 + 6 + 7 + 8 + 9 + 10));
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
      expect(score.data, '${4 * 40 + 4 * 50 + 3 * 60}');
      expect(posted, 4 * 40 + 4 * 50 + 3 * 60);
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
