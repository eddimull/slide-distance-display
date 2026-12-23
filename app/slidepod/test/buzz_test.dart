import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slidepod/buzz_game.dart';
import 'package:slidepod/buzz_screen.dart';
import 'package:slidepod/gliss_take.dart';
import 'package:slidepod/high_scores.dart';
import 'package:slidepod/note_diagnosis.dart';
import 'package:slidepod/slide_calibration.dart';
import 'package:slidepod/staff_note.dart';

double hz(int midi, [double cents = 0]) =>
    440.0 * math.pow(2, (midi - 69 + cents / 100) / 12);

void main() {
  group('notes', () {
    test('open notes, then the octave in 1st to 4th', () {
      expect(buzzNotes(Horn.tenor, octave: false), [46, 53, 58]); // B♭2 F3 B♭3
      // B♭2, D3, E♭3, E3, F3, G3, A♭3, A3, B♭3: no B, C, D♭ or G♭.
      expect(buzzNotes(Horn.tenor, octave: true), [46, 50, 51, 52, 53, 55, 56, 57, 58]);
      expect([for (final m in [46, 50, 51, 52, 53, 55, 56, 57, 58]) buzzPosition(Horn.tenor, m)],
          [1, 4, 3, 2, 1, 4, 3, 2, 1]);
      expect(buzzPosition(Horn.tenor, 47), isNull); // B2: 7th
      expect(buzzNotes(Horn.alto, octave: false), [51, 58, 63]); // E♭3 B♭3 E♭4
    });
  });

  group('moves', () {
    test('next door: one position apart on a partial, both ways', () {
      final small = buzzMoves(Horn.tenor, big: false);
      expect(small, hasLength(12));
      expect(small, containsAll([[53, 52], [52, 53], [58, 57], [56, 55], [51, 50]]));
      expect(small, isNot(contains([53, 51]))); // two positions apart
    });

    test('bigger: the rest, up to a fifth, that move the slide', () {
      final big = buzzMoves(Horn.tenor, big: true);
      expect(big, containsAll([[58, 51], [53, 56], [46, 50]]));
      expect(big, isNot(contains([46, 53]))); // both 1st: a lip slur
      expect(big, isNot(contains([53, 52]))); // next door
      expect(big, isNot(contains([46, 55]))); // past a fifth
      for (final m in big) {
        expect(buzzPosition(Horn.tenor, m[0]), isNot(buzzPosition(Horn.tenor, m[1])));
      }
      expect(buzzMoves(Horn.alto, big: false), isNotEmpty);
    });

    test('buzz both, then play the first, move, play the second', () {
      final r = BuzzRound(
          pool: const [[53, 52]], centre: (p, m) => p - 1.0, rng: math.Random(1))
        ..start(0);
      expect(r.moves, isTrue);
      expect((r.midi, r.position), (53, 1));
      var t = 0;
      for (; t <= 1100; t += 50) {
        r.update(t, mic: hz(53), semis: 0);
      }
      expect((r.step, r.midi), (BuzzStep.buzz, 52)); // now the second
      for (var i = 0; i < 23; i++, t += 50) {
        r.update(t, mic: hz(52, 20), semis: 0);
      }
      expect((r.step, r.index), (BuzzStep.horn, 0));
      expect(r.buzzCents, closeTo(10, 1)); // both notes' mean
      // The mouthpiece out and into the horn: a break in the sound.
      for (var i = 0; i < 6; i++, t += 50) {
        r.update(t, semis: 0);
      }
      // The second note first doesn't count: F3 is wanted, in 1st.
      for (var i = 0; i < 12; i++, t += 50) {
        r.update(t, horn: hz(52), semis: 1);
      }
      expect(r.index, 0);
      for (var i = 0; i < 12; i++, t += 50) {
        r.update(t, horn: hz(53), semis: 0);
      }
      expect((r.step, r.midi, r.position), (BuzzStep.horn, 52, 2));
      // Still in 1st: move the slide.
      for (var i = 0; i < 12; i++, t += 50) {
        r.update(t, horn: hz(52), semis: 0);
      }
      expect(r.step, BuzzStep.horn);
      for (var i = 0; i < 12; i++, t += 50) {
        r.update(t, horn: hz(52), semis: 1);
      }
      expect(r.step, BuzzStep.got);
      expect(r.done, 1);
    });
  });

  group('a note', () {
    BuzzRound round() => BuzzRound(
        pool: const [[53]], centre: (p, m) => p - 1.0, rng: math.Random(1))
      ..start(0);

    test('buzzed a second, then played in its position: got, and scored', () {
      final r = round();
      expect(r.step, BuzzStep.buzz);
      expect(r.position, 1);
      var t = 0;
      for (; t <= 1100; t += 50) {
        r.update(t, mic: hz(53, 10), semis: 0);
      }
      expect(r.step, BuzzStep.horn);
      expect(r.buzzCents, closeTo(10, 0.5));
      for (var i = 0; i < 6; i++, t += 50) {
        r.update(t, semis: 0); // the mouthpiece into the horn
      }
      // The right note, the slide in 4th: not yet.
      for (var i = 0; i < 20; i++, t += 50) {
        r.update(t, horn: hz(53, -5), semis: 3);
      }
      expect(r.step, BuzzStep.horn);
      expect(r.slideIn, isFalse);
      // Within ¾ of a semitone of 1st: got it.
      for (var i = 0; i < 12; i++, t += 50) {
        r.update(t, horn: hz(53, -5), semis: 0.6);
      }
      expect(r.step, BuzzStep.got);
      expect(r.points, closeTo(2000 + 750 + 875, 1.5)); // ±10¢ buzz, ±5¢ horn
      expect(r.score, r.points);
      // On to the next note.
      r.update(t + 1500, semis: 0);
      expect(r.step, BuzzStep.buzz);
      expect(r.done, 1);
    });

    test('heard by the mic, the buzz going on is not the horn', () {
      final r = round();
      var t = 0;
      for (; t <= 1100; t += 50) {
        r.update(t, mic: hz(53), semis: 0);
      }
      expect(r.step, BuzzStep.horn);
      // Buzzing on: the mic's pitch is the horn's too. Not the horn.
      for (var i = 0; i < 30; i++, t += 50) {
        r.update(t, mic: hz(53), horn: hz(53), semis: 0);
      }
      expect(r.step, BuzzStep.horn);
      // A break, then the horn.
      for (var i = 0; i < 6; i++, t += 50) {
        r.update(t, semis: 0);
      }
      for (var i = 0; i < 12; i++, t += 50) {
        r.update(t, horn: hz(53), semis: 0);
      }
      expect(r.step, BuzzStep.got);
    });

    test('sharp on one note and flat on the other do not cancel', () {
      final r = BuzzRound(
          pool: const [[53, 52]], centre: (p, m) => p - 1.0, rng: math.Random(1))
        ..start(0);
      var t = 0;
      for (; r.step == BuzzStep.buzz && t < 5000; t += 50) {
        r.update(t, mic: hz(r.midi, r.index == 0 ? 30 : -30), semis: 0);
      }
      for (var i = 0; i < 6; i++, t += 50) {
        r.update(t, semis: 0);
      }
      for (; r.step == BuzzStep.horn && t < 10000; t += 50) {
        r.update(t, horn: hz(r.midi), semis: r.position - 1.0);
      }
      expect(r.step, BuzzStep.got);
      expect(r.buzzCents, closeTo(0, 2)); // the readout: signed
      expect(r.points, lessThan(2000 + 1000 + 1000 - 400)); // 30¢ off both
    });

    test('a wobble eats into the hold, not the whole of it', () {
      final r = round();
      r.update(0, mic: hz(53));
      r.update(200, mic: hz(53));
      r.update(400, mic: hz(53));
      r.update(450, mic: hz(53, 80)); // out of the window
      expect(r.hold, closeTo(0.35, 0.01));
    });

    test('the pod hearing the note while buzzing: the horn came too soon', () {
      final r = round();
      r.update(0, horn: hz(53), hornIsPod: true);
      expect(r.hornTooSoon, isTrue);
      expect(r.step, BuzzStep.buzz);
    });

    test('the horn played while buzzing never counts as the buzz', () {
      final r = round();
      for (var t = 0; t <= 3000; t += 100) {
        // The phone's mic hears the horn too.
        r.update(t, mic: hz(53), horn: hz(53), hornIsPod: true);
      }
      expect(r.step, BuzzStep.buzz);
      expect(r.hold, 0);
      expect(r.hornTooSoon, isTrue);
    });

    test('a round is five notes', () {
      final r = BuzzRound(pool: const [[46], [53], [58]], centre: (p, m) => p - 1.0)
        ..start(0);
      var t = 0;
      while (r.step != BuzzStep.done && t < 200000) {
        t += 50;
        final f = hz(r.midi);
        r.update(t,
            mic: r.step == BuzzStep.buzz ? f : null,
            horn: r.step == BuzzStep.horn ? f : null,
            hornIsPod: true,
            semis: r.position - 1.0);
      }
      expect(r.step, BuzzStep.done);
      expect(r.done, 5);
      expect(r.score, 20000);
    });
  });

  testWidgets('the screen: buzz, then the horn in its position', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final scores = await HighScores.open();
    final cal = SlideCalibration();
    final frames = StreamController<CalFrame>.broadcast();
    final mic = StreamController<double?>.broadcast();
    var now = 0, holds = 0, released = 0;
    await tester.pumpWidget(MaterialApp(
      home: BuzzScreen(
        frames: frames.stream,
        cal: cal,
        scores: scores,
        spec: buzzLevels.first,
        micPitch: mic.stream,
        holdMic: () async {
          holds++;
          return () => released++;
        },
        clock: () => now,
      ),
    ));
    expect(find.text('Open notes'), findsOneWidget);
    await tester.tap(find.byKey(const Key('buzz-start')));
    await tester.pump();
    expect(holds, 1);
    final note = tester.widget<Text>(find.byKey(const Key('buzz-note'))).data!;
    final midi = {'B♭2': 46, 'F3': 53, 'B♭3': 58}[note]!;
    expect(find.text('1st position'), findsOneWidget);

    Future<void> frame({double? semis, double? freq, bool pod = false}) async {
      now += 50;
      frames.add((
        t: DateTime.now(),
        mm: semis == null ? null : mmAtSemis(cal, semis),
        freq: freq,
        freqT: pod ? DateTime.now() : null,
        level: null,
      ));
      await tester.pump();
    }

    // The tone plays first: the mic isn't listened to.
    mic.add(hz(midi));
    await frame(semis: 1);
    expect(find.text('Listening…'), findsOneWidget);
    expect(find.text('You\'re in 2nd · move to 1st'), findsOneWidget);
    now += 2000;
    await tester.pump(const Duration(milliseconds: 1800)); // the tone ends
    expect(holds, 2); // woken again
    for (var i = 0; i < 25; i++) {
      await frame(semis: 0);
    }
    expect(find.text('Now play it on the horn'), findsOneWidget);
    expect(find.text('You\'re in 1st ✓'), findsOneWidget);
    mic.add(null);
    for (var i = 0; i < 12; i++) {
      await frame(semis: 0, freq: hz(midi), pod: true);
    }
    expect(find.byKey(const Key('buzz-got')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(released, 2);
    await frames.close();
    await mic.close();
  });

  testWidgets('a move: two notes on the staff, buzzed then played in turn',
      (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final scores = await HighScores.open();
    final cal = SlideCalibration();
    final frames = StreamController<CalFrame>.broadcast();
    final mic = StreamController<double?>.broadcast();
    var now = 0;
    await tester.pumpWidget(MaterialApp(
      home: BuzzScreen(
        frames: frames.stream,
        cal: cal,
        scores: scores,
        spec: buzzLevels[2],
        micPitch: mic.stream,
        holdMic: () async => () {},
        clock: () => now,
      ),
    ));
    expect(find.text('Next door'), findsOneWidget);
    expect(find.textContaining('5 moves'), findsOneWidget);
    await tester.tap(find.byKey(const Key('buzz-start')));
    await tester.pump();
    expect(find.text('LEVEL 3 · MOVE 1 OF 5'), findsOneWidget);
    final names = tester.widget<Text>(find.byKey(const Key('buzz-note'))).data!.split(' → ');
    expect(names, hasLength(2));
    expect(find.byType(StaffNote), findsOneWidget); // both notes, one staff
    expect(find.text('Buzz ${names[0]} on the mouthpiece'), findsOneWidget);
    now += 4000;
    await tester.pump(const Duration(milliseconds: 2700)); // both tones
    const midis = {'D3': 50, 'E♭3': 51, 'E3': 52, 'F3': 53, 'G3': 55, 'A♭3': 56, 'A3': 57, 'B♭3': 58};
    Future<void> frame() async {
      now += 50;
      frames.add((t: DateTime.now(), mm: null, freq: null, freqT: null, level: null));
      await tester.pump();
    }

    mic.add(hz(midis[names[0]]!));
    for (var i = 0; i < 25; i++) {
      await frame();
    }
    expect(find.text('Now buzz ${names[1]}'), findsOneWidget);
    mic.add(hz(midis[names[1]]!));
    for (var i = 0; i < 25; i++) {
      await frame();
    }
    expect(find.textContaining('Play ${names[0]} in'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await frames.close();
    await mic.close();
  });
}
