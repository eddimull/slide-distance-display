import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slidepod/gliss_take.dart' show CalFrame;
import 'package:slidepod/long_tones.dart';
import 'package:slidepod/long_tones_screen.dart';
import 'package:slidepod/metronome.dart';
import 'package:slidepod/pod_info.dart';
import 'package:slidepod/seventh_api.dart';
import 'package:slidepod/slide_calibration.dart';
import 'package:slidepod/slidepod_ble.dart';

/// A tone's readings every 40 ms over [ms]: [cents] (by time), lip and
/// level as given.
List<ToneReading> tone(double? Function(int t) cents,
        {int ms = 8000, double? lip = 0, double? level = 200}) =>
    [
      for (var t = 0; t < ms; t += 40)
        (ms: t, cents: cents(t), lip: lip, level: level)
    ];

void main() {
  group('a tone measured', () {
    test('held steady and in tune, not lipped, even: 100', () {
      final r = scoreLongTones([measureTone(50, tone((_) => 0), 8000)]);
      expect(r.tones.single.points, 100);
      expect(r.score, 100);
    });

    test('the attack is left out', () {
      final t = measureTone(50, tone((t) => t < 300 ? -40 : 2), 8000);
      expect(t.inTune, 2);
      expect(t.steadiness, 0);
    });

    test('held: dropped for half the tone, half the held points', () {
      final t = measureTone(
          50, tone((t) => t >= 4000 ? null : 0), 8000);
      expect(t.held, closeTo(0.5, 0.01));
    });

    test('a crack (another partial) isn\'t the note', () {
      final t = measureTone(
          50, tone((t) => t > 2000 && t < 2100 ? 1200 : 0), 8000);
      expect(t.inTune, 0);
      expect(t.steadiness, 0);
      expect(t.held, closeTo(0.99, 0.01));
    });

    test('a wobble costs steadiness, on a straight line to ±15¢', () {
      // ±9¢ square wave: 25 × (15 − 9) / 12 = 12.5 of 25.
      final t = measureTone(50, tone((t) => (t ~/ 200).isEven ? 9 : -9), 8000);
      expect(t.steadiness, closeTo(9, 0.01));
      final p = scoreLongTones([t]).tones.single.points;
      // Steady 12.5 + held 15 + volume 10 + same 10 + in tune (its median
      // is one side: 9¢, 25 × 16 / 22) + lipping 15.
      expect(t.inTune!.abs(), 9);
      expect(p, (12.5 + 15 + 10 + 10 + 25 * 16 / 22 + 15).round());
    });

    test('no steady slide reading: scored without lipping, out of 100', () {
      final t = measureTone(50, tone((_) => 0, lip: null), 8000);
      expect(t.mostLipped, isNull);
      expect(scoreLongTones([t]).tones.single.points, 100);
      // Without volume too: 75 of the other 85, scaled: 88.2.
      final u = measureTone(50, tone((_) => 0, lip: null, level: null), 8000);
      expect(scoreLongTones([u]).tones.single.points, 88);
    });

    test('no level (an older pod): no volume points', () {
      final t = measureTone(50, tone((_) => 0, level: null), 8000);
      expect(t.volume, isNull);
      expect(scoreLongTones([t]).tones.single.points, 90);
    });

    test('lipped: the most, over 5 readings in a row', () {
      final rs = [
        for (var t = 0; t < 8000; t += 40)
          (ms: t, cents: 0.0, lip: t >= 4000 && t < 4400 ? 18.0 : 1.0, level: 200.0)
      ];
      final t = measureTone(50, rs, 8000);
      expect(t.mostLipped, 18);
      // 15 × (30 − 18) / 25 = 7.2 of 15.
      expect(scoreLongTones([t]).tones.single.points, 92);
    });

    test('a swelling volume costs its points', () {
      final rs = [
        for (var t = 0; t < 8000; t += 40)
          (
            ms: t,
            cents: 0.0,
            lip: 0.0,
            level: 100 * math.pow(10, (t / 8000 * 12) / 20).toDouble(),
          )
      ];
      final t = measureTone(50, rs, 8000);
      expect(t.volume, greaterThan(3));
      expect(scoreLongTones([t]).tones.single.points, lessThan(97));
    });

    test('same across tones: one tone off from the rest loses its 10', () {
      final r = scoreLongTones([
        for (final c in [2.0, 2.0, 2.0, 2.0, 20.0])
          measureTone(50, tone((_) => c), 8000),
      ]);
      // The 20¢ tone: 18¢ from the set's typical 2¢ (≥ 15: none), and in
      // tune 25 × (25 − 20) / 22 ≈ 5.7.
      expect(r.tones.map((t) => t.points), [100, 100, 100, 100, 71]);
    });
  });

  group('registers', () {
    test('the notes, top down, and their boards', () {
      expect(LongTonesRegister.high.notes.length, 13);
      expect(LongTonesRegister.high.notes.first, 65);
      expect(LongTonesRegister.low.notes, [46, 45, 44, 43, 42, 41, 40]);
      expect(LongTonesRegister.extraLow.notes.last, 28);
      expect(LongTonesRegister.extraLow.game, 'long_tones_extra_low');
    });

    test('the log reads back as written', () {
      final log = longTonesLog([
        (50, [(ms: 0, cents: 1.234, lip: null, level: 200.06)])
      ]);
      expect(log.single['r'], [
        [0, 1.2, null, 200.1]
      ]);
      final back = readLongTonesLog(log).single;
      expect(back.$1, 50);
      expect(back.$2.single.cents, 1.2);
    });
  });

  group('the pod', () {
    test('0.6.8 sends the level after the pitch', () {
      final d = SlideData.fromBytes(
          [0x2c, 0x01, 0x2c, 0x01, 0x10, 0x27, 0xe8, 0x03, 0xd2, 0x04]);
      expect(d.pitchHz, 100.0);
      expect(d.levelMg, 123.4);
      expect(SlideData.fromBytes([0, 0, 0, 0, 0, 0, 0xe8, 0x03]).levelMg,
          isNull);
    });

    test('firmware versions compare as numbers', () {
      expect(firmwareAtLeast('0.6.8', '0.6.8'), isTrue);
      expect(firmwareAtLeast('0.6.10', '0.6.8'), isTrue);
      expect(firmwareAtLeast('0.7.0', '0.6.8'), isTrue);
      expect(firmwareAtLeast('0.6.7', '0.6.8'), isFalse);
      expect(firmwareAtLeast(null, '0.6.8'), isFalse);
    });
  });

  group('screens', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    testWidgets('a set played through: counts in, each note, then its log',
        (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final frames = StreamController<CalFrame>.broadcast();
      final level = ValueNotifier<double?>(200);
      var now = 0;
      var clicks = 0;
      final m = Metronome(bpm: 120);
      List<Map<String, Object?>>? log;
      var closed = false;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              log = await Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => LongTonesPlayScreen(
                  input: LongTonesInput(
                      frames: frames.stream,
                      cal: SlideCalibration(),
                      level: level),
                  register: LongTonesRegister.low,
                  metronome: m,
                  click: ({required accent}) => clicks++,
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
      expect(find.text('LOW · COUNT-IN'), findsOneWidget);

      // 120 bpm: 500 ms a beat. Play each note in tune while it's held.
      final notes = LongTonesRegister.low.notes;
      while (!closed) {
        now += 40;
        final beat = (now - 2000) / 500; // after the 4-beat count-in
        final i = beat < 0 ? -1 : beat ~/ 12;
        final held = beat >= 0 && beat - i * 12 < 8 && i < notes.length;
        frames.add((
          t: DateTime.now(),
          mm: null,
          freq: held ? 440.0 * math.pow(2, (notes[i] - 69) / 12) : null,
          freqT: null, level: null,
        ));
        await tester.pump(const Duration(milliseconds: 40));
        if (now == 2000 + 1000) {
          expect(find.text('LOW · TONE 1 OF 7'), findsOneWidget);
          expect(find.byKey(const Key('count-3-now')), findsOneWidget);
        }
        if (now == 2000 + 9 * 500) {
          expect(find.text('LOW · REST AFTER TONE 1'), findsOneWidget);
        }
        if (now > 60000) fail('the set never ended');
      }
      // Ends after the last note's 8 counts: 6 × 12 + 8 beats in.
      expect(now, closeTo(2000 + 80 * 500, 80));
      expect(clicks, greaterThan(80));
      expect(log, hasLength(7));
      final scored = scoreLongTonesLog(log!, 120);
      // In tune, steady, held, even; no slide readings, so no lipping.
      for (final t in scored.tones) {
        expect(t.points, greaterThanOrEqualTo(83), reason: '${t.midi}');
      }
      await frames.close();
    });

    testWidgets('stopped early: nothing', (tester) async {
      List<Map<String, Object?>>? log = [];
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              log = await Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => LongTonesPlayScreen(
                  input: LongTonesInput(
                      frames: const Stream.empty(), cal: SlideCalibration()),
                  register: LongTonesRegister.medium,
                  metronome: Metronome(),
                  click: ({required accent}) {},
                  clock: () => 0,
                ),
              ));
            },
            child: const Text('go'),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500)); // slid in
      await tester.tap(find.byKey(const Key('long-tones-stop')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('long-tones-stop')), findsNothing);
      expect(log, isNull);
    });

    List<Map<String, Object?>> perfectLog(LongTonesRegister r) => longTonesLog([
          for (final m in r.notes) (m, tone((_) => 0, ms: 8000)),
        ]);

    testWidgets('the set kept: its score, posted, and its places',
        (tester) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      int? posted;
      await tester.pumpWidget(MaterialApp(
        home: LongTonesDoneScreen(
          register: LongTonesRegister.medium,
          bpm: 60,
          log: perfectLog(LongTonesRegister.medium),
          keep: LongTonesKeep.kept,
          post: (score) async {
            posted = score;
            return const PostedRound(700, Standing(4, 700), Standing(1, 700));
          },
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('700'), findsOneWidget);
      expect(find.text('of 700'), findsOneWidget);
      expect(posted, 700);
      expect(find.text('1st this week · 4th all time'), findsOneWidget);
      expect(find.text('Steadiest'), findsOneWidget);
    });

    testWidgets('not kept: says why, posts nothing', (tester) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: LongTonesDoneScreen(
          register: LongTonesRegister.medium,
          bpm: 60,
          log: perfectLog(LongTonesRegister.medium),
          keep: LongTonesKeep.noPod,
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text(LongTonesKeep.noPod.note!), findsOneWidget);
    });

    testWidgets('setup: pick a register (kept), and why a set won\'t be kept',
        (tester) async {
      tester.view.physicalSize = const Size(400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(MaterialApp(
        home: LongTonesSetupScreen(
          input: LongTonesInput(
              frames: const Stream.empty(), cal: SlideCalibration()),
          prefs: prefs,
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('13 tones · 2:36 at 60'), findsOneWidget);
      expect(find.text('Start high'), findsOneWidget);
      expect(find.text(LongTonesKeep.signedOut.note!), findsOneWidget);
      await tester.tap(find.byKey(const Key('register-low')));
      await tester.pump();
      expect(find.text('Start low'), findsOneWidget);
      expect(prefs.getString('training_long_tones_register'), 'low');
    });

    test('kept only signed in, with a pod that sends its level', () async {
      expect(longTonesKeep(null, null), LongTonesKeep.signedOut);
    });
  });
}
