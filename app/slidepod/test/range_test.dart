import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slidepod/gliss_take.dart' show CalFrame;
import 'package:slidepod/long_tones_screen.dart' show LongTonesInput;
import 'package:slidepod/metronome.dart';
import 'package:slidepod/range_expansion.dart';
import 'package:slidepod/range_screen.dart';
import 'package:slidepod/seventh_api.dart';
import 'package:slidepod/slide_calibration.dart';

/// A note held in tune for its 2 beats (or, [cut], for a quarter of them).
List<ToneReading> held({double cents = 0, bool cut = false}) => [
      for (var t = 0; t < RangeRules.noteMs; t += 40)
        (ms: t, cents: cut && t >= 500 ? null : cents, lip: 0.0, level: null)
    ];

List<Map<String, Object?>> logOf(RangeLevel l, {int? upTo, bool cutLast = false}) {
  final notes = l.notes.take(upTo ?? l.notes.length).toList();
  return longTonesLog([
    for (final (i, m) in notes.indexed)
      (m, held(cut: cutLast && i == notes.length - 1)),
  ]);
}

void main() {
  group('levels', () {
    test('climbing: the octave below, the new note, the octave below', () {
      expect(RangeLevel.testFlight.targets, [58, 59, 60, 61, 62, 63, 64]);
      expect(RangeLevel.testFlight.step(58), [46, 58, 46]); // from B♭2
      expect(RangeLevel.stratosphere.notes,
          [58, 70, 58, 59, 71, 59, 60, 72, 60]);
    });

    test('diving: the octave above, down, and back', () {
      expect(RangeLevel.sunlit.targets, [46, 45, 44, 43, 42, 41, 40]);
      expect(RangeLevel.sunlit.step(46), [58, 46, 58]);
      expect(RangeLevel.abyss.targets, [23, 22]);
    });

    test('the next level the same way; none past the top or bottom', () {
      expect(RangeLevel.testFlight.next, RangeLevel.troposphere);
      expect(RangeLevel.outerSpace.next, isNull);
      expect(RangeLevel.sunlit.next, RangeLevel.twilight);
      expect(RangeLevel.abyss.next, isNull);
    });

    test('the deep levels need their triggers', () {
      expect(RangeLevel.midnight.playableOn(Horn.tenor), isFalse);
      expect(RangeLevel.midnight.playableOn(Horn.tenorF), isTrue);
      expect(RangeLevel.abyss.playableOn(Horn.tenorF), isFalse);
      expect(RangeLevel.abyss.playableOn(Horn.bass), isTrue);
      expect(RangeLevel.twilight.playableOn(Horn.tenor), isTrue);
    });

    test('their boards', () {
      expect(RangeLevel.outerSpace.game, 'range_outer_space');
      expect(RangeLevel.testFlight.game, 'range_test_flight');
    });
  });

  group('scoring', () {
    test('a note held, in tune, steady, not lipped: 100', () {
      final n = measureRangeNote(58, held());
      expect(n.points, 100);
      expect(n.reached, isTrue);
    });

    test('sounded under half its 2 beats: not reached', () {
      final n = measureRangeNote(58, held(cut: true));
      expect(n.held, closeTo(0.26, 0.001)); // the reading at 480 lasts to 520
      expect(n.reached, isFalse);
    });

    test('in tune counts most: 35 of 100, to ±30¢', () {
      // 17.5¢ off: halfway to nothing.
      final n = measureRangeNote(58, held(cents: 17.5));
      expect(n.points, (100 - 35 / 2).round());
    });

    test('a level cleared; and one that ran out at a new note', () {
      final cleared = scoreRangeLog(
          RangeLevel.stratosphere, logOf(RangeLevel.stratosphere));
      expect(cleared.cleared, isTrue);
      expect(cleared.score, 900);
      expect(cleared.found, 3);
      expect(cleared.reach, 72);

      // B♭3 B♭4 B♭3, B3, then B4 cut short.
      final out = scoreRangeLog(RangeLevel.stratosphere,
          logOf(RangeLevel.stratosphere, upTo: 5, cutLast: true));
      expect(out.cleared, isFalse);
      expect(out.found, 1);
      expect(out.reach, 70);
      expect(out.targets.map((t) => t.midi), [70, 71]);
    });
  });

  group('screens', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<List<Map<String, Object?>>?> play(WidgetTester tester,
        RangeLevel level, double? Function(int note, int midi) cents) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final frames = StreamController<CalFrame>.broadcast();
      var now = 0;
      List<Map<String, Object?>>? log;
      var closed = false;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              log = await Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => RangePlayScreen(
                  input: LongTonesInput(
                      frames: frames.stream, cal: SlideCalibration()),
                  level: level,
                  metronome: Metronome(),
                  click: ({required accent}) {},
                  clock: () => now,
                ),
              ));
              closed = true;
            },
            child: const Text('go'),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump();
      final notes = level.notes;
      while (!closed) {
        now += 40;
        final beat = (now - 4000) / 1000; // 60 bpm, after a 4-beat count-in
        final k = beat < 0 ? -1 : beat ~/ 8;
        final j = beat < 0 ? -1 : (beat - k * 8) ~/ 2;
        final n = k * 3 + j;
        final sounding = beat >= 0 && j < 3 && n < notes.length;
        final c = sounding ? cents(n, notes[n]) : null;
        frames.add((
          t: DateTime.now(),
          mm: null,
          freq: c == null
              ? null
              : 440.0 * math.pow(2, (notes[n] - 69 + c / 100) / 12),
          freqT: null, level: null,
        ));
        await tester.pump(const Duration(milliseconds: 40));
        if (now > 120000) fail('the round never ended');
      }
      await frames.close();
      return log;
    }

    testWidgets('a level climbed to the top: every note, cleared',
        (tester) async {
      final log = await play(tester, RangeLevel.stratosphere, (_, _) => 2);
      final r = scoreRangeLog(RangeLevel.stratosphere, log!);
      expect(r.notes.length, 9);
      expect(r.cleared, isTrue);
    });

    testWidgets('out of range: the round ends at the note not reached',
        (tester) async {
      // B4 (the 5th note) never speaks.
      final log = await play(
          tester, RangeLevel.stratosphere, (n, _) => n == 4 ? null : 0);
      final r = scoreRangeLog(RangeLevel.stratosphere, log!);
      expect(r.notes.length, 5);
      expect(r.notes.last.reached, isFalse);
      expect(r.found, 1);
    });

    testWidgets('cleared: score, posted, onward to the next level',
        (tester) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      int? posted;
      bool? onward;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              onward = await Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => RangeEndScreen(
                  round: scoreRangeLog(
                      RangeLevel.stratosphere, logOf(RangeLevel.stratosphere)),
                  before: 1,
                  post: (score) async {
                    posted = score;
                    return const PostedRound(900, Standing(2, 900), null);
                  },
                ),
              ));
            },
            child: const Text('go'),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.text('STRATOSPHERE · CLEARED'), findsOneWidget);
      expect(find.text('Up to C5'), findsOneWidget);
      expect(find.text('Your highest yet'), findsOneWidget);
      expect(find.text('900'), findsOneWidget);
      expect(posted, 900);
      expect(find.text('2nd all time'), findsOneWidget);
      expect(find.text('Keep climbing'), findsOneWidget);
      expect(find.text('Mesosphere, from D♭5'), findsOneWidget);
      await tester.tap(find.byKey(const Key('range-onward')));
      await tester.pumpAndSettle();
      expect(onward, isTrue);
    });

    testWidgets('a dive cleared: keep diving, if the horn has the trigger',
        (tester) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final round =
          scoreRangeLog(RangeLevel.twilight, logOf(RangeLevel.twilight));
      await tester.pumpWidget(MaterialApp(
          home: RangeEndScreen(round: round, horn: Horn.tenorF)));
      await tester.pumpAndSettle();
      expect(find.text('Down to E1'), findsOneWidget);
      expect(find.text('Keep diving'), findsOneWidget);
      expect(find.text('Midnight, from E♭1 · F trigger'), findsOneWidget);
      expect(find.text('Surface'), findsOneWidget);

      await tester.pumpWidget(MaterialApp(
          home: RangeEndScreen(round: round, horn: Horn.tenor)));
      await tester.pumpAndSettle();
      expect(find.text('Keep diving'), findsNothing);
    });

    testWidgets('levels: climbs above sea level, dives below; picked to go',
        (tester) async {
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: RangeLevelsScreen(
          input: LongTonesInput(
              frames: const Stream.empty(), cal: SlideCalibration()),
          prefs: await SharedPreferences.getInstance(),
          best: const {'range_test_flight': 7, 'range_troposphere': 3},
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('SEA LEVEL'), findsOneWidget);
      // Test flight cleared; the troposphere is where the climb is.
      expect(find.text('cleared'), findsOneWidget);
      expect(find.text('Climb the troposphere'), findsOneWidget);
      // A tenor has no triggers: the deep end shows what it needs.
      expect(find.text('F trigger'), findsWidgets);
      expect(find.text('Both triggers'), findsWidgets);
      await tester.tap(find.byKey(const Key('range-twilight')));
      await tester.pump();
      expect(find.text('Dive into the twilight zone'), findsOneWidget);
      expect(find.text(rangeKeepNote(null)!), findsOneWidget);
    });
  });
}
