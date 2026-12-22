import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/clef.dart';
import 'package:slidepod/clef_reading.dart';
import 'package:slidepod/clef_reading_screen.dart';
import 'package:slidepod/gliss_take.dart';

double hzOf(int midi) => 440 * math.pow(2, (midi - 69) / 12).toDouble();

void main() {
  group('deck', () {
    test('eight notes; mixed clefs change every note; no note twice running',
        () {
      for (var seed = 0; seed < 50; seed++) {
        final deck = clefReadingDeck([Clef.bass, Clef.tenor], math.Random(seed));
        expect(deck, hasLength(8));
        for (var i = 1; i < deck.length; i++) {
          expect(deck[i].clef, isNot(deck[i - 1].clef));
          expect(deck[i].midi, isNot(deck[i - 1].midi));
        }
        for (final c in deck) {
          expect(clefReadingNotes(c.clef), contains(c.midi));
        }
      }
    });

    test('each clef: its staff and a ledger line, naturals plus B♭ and E♭', () {
      expect(clefReadingNotes(Clef.bass).first, 40);
      expect(clefReadingNotes(Clef.bass).last, 60);
      expect(clefReadingNotes(Clef.tenor).first, 47);
      expect(clefReadingNotes(Clef.tenor).last, 67);
      expect(clefReadingNotes(Clef.alto).first, 50);
      expect(clefReadingNotes(Clef.alto).last, 70);
      for (final c in Clef.values) {
        for (final m in clefReadingNotes(c)) {
          expect({1, 6, 8}, isNot(contains(m % 12)));
        }
      }
    });
  });

  group('held note', () {
    test('the first note held 0.3 s is the answer; passing notes are not', () {
      final h = HeldNote();
      // Slides through C3 on the way.
      for (var ms = 0; ms < 200; ms += 20) {
        h.add(ms, hzOf(48));
      }
      expect(h.answer, isNull);
      for (var ms = 200; ms <= 520; ms += 20) {
        h.add(ms, hzOf(50) * 1.01); // a little sharp, still D3
      }
      expect(h.answer, 50);
      h.add(600, hzOf(53));
      expect(h.answer, 50);
    });

    test('a short gap does not break it; a long one does', () {
      final h = HeldNote();
      h.add(0, hzOf(50));
      h.add(150, hzOf(50));
      h.add(200, null); // 50 ms after the last
      h.add(320, hzOf(50));
      expect(h.answer, 50);

      final g = HeldNote();
      g.add(0, hzOf(50));
      g.add(100, hzOf(50));
      g.add(250, null); // 150 ms
      g.add(260, hzOf(50));
      g.add(400, hzOf(50));
      expect(g.answer, isNull);
    });

    test('the log judges the same; nothing after the limit counts', () {
      final r = [
        for (var ms = 0; ms <= 400; ms += 50) [ms, hzOf(55)],
      ];
      expect(answerOf(r, 3000), 55);
      expect(answerOf(r, 200), isNull);
    });
  });

  testWidgets('a round: played right, wrong, then out of time', (tester) async {
    final frames = StreamController<CalFrame>.broadcast();
    var now = 0;
    ClefRound? done;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            done = await Navigator.of(context).push<ClefRound>(MaterialPageRoute(
              builder: (_) => ClefRoundScreen(
                input: ClefReadingInput(frames: frames.stream),
                clefs: const [Clef.tenor],
                seconds: 3,
                rng: math.Random(1),
                clock: () => now,
              ),
            ));
          },
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    final deck = clefReadingDeck(const [Clef.tenor], math.Random(1));

    Future<void> play(int midi) async {
      for (var i = 0; i < 8; i++) {
        now += 50;
        frames.add((t: DateTime(2026), mm: 0, freq: hzOf(midi), freqT: null, level: 0.5));
        await tester.pump();
      }
    }

    expect(find.text('NOTE 1 OF 8'), findsOneWidget);
    expect(find.text('Play the written note'), findsOneWidget);
    await play(deck[0].midi);
    expect(find.textContaining('✓'), findsOneWidget);
    await tester.tap(find.byKey(const Key('clef-next')));
    await tester.pump();

    await play(deck[1].midi + 2);
    expect(find.textContaining('That was'), findsOneWidget);
    await tester.tap(find.byKey(const Key('clef-next')));
    await tester.pump();

    now += 3100;
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.textContaining('Time’s up'), findsOneWidget);

    for (var i = 3; i < 8; i++) {
      await tester.tap(find.byKey(const Key('clef-next')));
      await tester.pump();
      now += 3100;
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('See results'), findsOneWidget);
    await tester.tap(find.byKey(const Key('clef-next')));
    await tester.pumpAndSettle();
    expect(done!.score, 1);
    expect(done!.notes.map((n) => n.mark).take(3),
        [ClefMark.right, ClefMark.wrong, ClefMark.late]);
    expect(done!.log.first['limit_ms'], 3000);
    await frames.close();
  });

  testWidgets('setup: the clefs picked say how the round goes', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: ClefReadingScreen(
            input: ClefReadingInput(frames: const Stream.empty()))));
    await tester.pumpAndSettle();
    expect(find.text('Mixed: Bass and Tenor, switching every note · 5\u00a0s a note'),
        findsOneWidget);
    await tester.tap(find.byKey(const Key('clef-bass')));
    await tester.tap(find.byKey(const Key('seconds-8')));
    await tester.pump();
    expect(find.text('Tenor clef only · 8\u00a0s a note'), findsOneWidget);
    // The last one stays.
    await tester.tap(find.byKey(const Key('clef-tenor')));
    await tester.pump();
    expect(find.text('Tenor clef only · 8\u00a0s a note'), findsOneWidget);
  });

  testWidgets('result and study fit a 360-wide phone', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 760 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final notes = [
      for (final (i, c) in clefReadingDeck(const [Clef.bass, Clef.alto], math.Random(2)).indexed)
        ClefNotePlayed(c, i.isEven ? c.midi : (i == 3 ? null : c.midi + 1), const []),
    ];
    await tester.pumpWidget(MaterialApp(
        home: ClefResultScreen(
            round: ClefRound(const [Clef.bass, Clef.alto], 5, notes), best: 3)));
    expect(find.text('ROUND COMPLETE · MIXED CLEFS · 5 S'), findsOneWidget);
    expect(find.text('Best yet at this setting · before 3 / 8'), findsOneWidget);
    expect(find.text('MISSED'), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(home: ClefStudyScreen()));
    expect(find.text('♪ C4'), findsOneWidget);
    await tester.tap(find.byKey(const Key('study-higher')));
    await tester.pump();
    expect(find.text('♪ D4'), findsOneWidget);
    await tester.tap(find.byKey(const Key('study-clef-alto')));
    await tester.pump();
    expect(find.textContaining('middle line'), findsOneWidget);
  });
}
