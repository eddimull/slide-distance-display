import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slidepod/flash_card_game.dart';
import 'package:slidepod/flash_card_screen.dart';
import 'package:slidepod/staff_note.dart';
import 'package:slidepod/gliss_take.dart';
import 'package:slidepod/high_scores.dart';
import 'package:slidepod/high_scores_screen.dart';
import 'package:slidepod/learn_screen.dart';
import 'package:slidepod/pod_info.dart';
import 'package:slidepod/note_diagnosis.dart';
import 'package:slidepod/slide_calibration.dart';

import 'account_test.dart' show account, signedIn;

Future<HighScores> freshScores([Map<String, Object> init = const {}]) async {
  SharedPreferences.setMockInitialValues(init);
  return HighScores.open();
}

ScoreEntry entry(int score, [int day = 1]) =>
    ScoreEntry(score: score, at: DateTime(2026, 11, day), detail: 'd$score');

void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  group('high scores', () {
    test('kept highest first, top ten, place returned', () async {
      final s = await freshScores();
      expect(await s.submit('g', entry(500)), 1);
      expect(await s.submit('g', entry(900)), 1);
      expect(await s.submit('g', entry(700)), 2);
      expect(await s.submit('g', entry(700, 2)), 3); // a tie goes below
      expect(s.top('g').map((e) => e.score), [900, 700, 700, 500]);
      expect(s.top('g')[1].at.day, 1);
      for (var i = 0; i < 10; i++) {
        await s.submit('g', entry(1000 + i));
      }
      expect(s.top('g'), hasLength(HighScores.keep));
      expect(await s.submit('g', entry(10)), isNull); // didn't make it
      expect(s.best('g')!.score, 1009);
      expect(s.top('other'), isEmpty);
    });

    test('a damaged table starts again', () async {
      final s = await freshScores({'scores_g': '{nope'});
      expect(s.top('g'), isEmpty);
      expect(await s.submit('g', entry(5)), 1);
    });

    test('dates read as Today / Yesterday / Nov 18', () {
      final now = DateTime(2026, 11, 21, 10);
      expect(HighScoresScreen.dateLabel(DateTime(2026, 11, 21, 8), now: now), 'Today');
      expect(HighScoresScreen.dateLabel(DateTime(2026, 11, 20, 23), now: now), 'Yesterday');
      expect(HighScoresScreen.dateLabel(DateTime(2026, 11, 18), now: now), 'Nov 18');
    });
  });

  group('unlocking', () {
    LearnGame game(String title) => learnGames.firstWhere((g) => g.title == title);

    test('the level after: only one the horn plays', () {
      final tz = game('Trigger Zone');
      final last = tz.levels.lastWhere((l) => l.playableOn(Horn.tenorF));
      final gb = tz.levels[tz.levels.indexOf(last) + 1]; // the G♭ level
      expect(gb.playableOn(Horn.tenorF), isFalse);
      expect(tz.after(last, Horn.tenorF), isNull);
      expect(tz.after(last, Horn.bass), gb);
      expect(game('Position Flash').after(positionFlash), positionFlashAll);
      expect(game('Position Flash').after(positionFlashAll), isNull);
    });

    test('each game is its own ladder, opened at 15,000 a level', () async {
      final s = await freshScores();
      final pos = game('Position Flash'), notes = game('Note Flash'),
          play = game('Play the Note');
      // Every game's Level 1 is open from the start.
      expect(pos.open(s), [true, false]);
      expect(notes.open(s), [true, false]);
      expect(play.open(s), [true, false]);
      expect(notes.current(s), noteFlash);

      await s.submit(positionFlash.id, entry(14999));
      expect(pos.open(s), [true, false]);
      await s.submit(positionFlash.id, entry(15000));
      expect(pos.open(s), [true, true]);
      expect(pos.current(s), positionFlashAll);
      // Position Flash doesn't open anything in the other games.
      await s.submit(positionFlashAll.id, entry(15000));
      expect(notes.open(s), [true, false]);
      expect(play.open(s), [true, false]);

      // Note Flash's levels don't open Play the Note's, nor the other way.
      await s.submit(noteFlashLevels[0].id, entry(16000));
      expect(notes.open(s), [true, true]);
      expect(notes.current(s), noteFlashLevels[1]);
      expect(play.open(s), [true, false]);
      await s.submit(playTheNoteLevels[0].id, entry(15000));
      expect(play.open(s), [true, true]);
    });

    test('paths: Fundamentals, Advanced and Valves, each open from the start',
        () async {
      final s = await freshScores();
      expect(learnPathsFor(Horn.tenor).map((p) => p.title),
          ['Fundamentals', 'Advanced', 'Valves']);
      final adv = learnPathsFor(Horn.tenor)[1];
      final notes = adv.games.first;
      // Full range onwards, numbered from 1 here, scored as before.
      expect([for (final l in notes.levels) l.id],
          ['note_flash_wide', 'note_flash_tenor', 'note_flash_alto', 'note_flash_mixed']);
      expect([for (final l in notes.levels) l.level], [1, 2, 3, 4]);
      expect(notes.open(s), [true, false, false, false]);
      expect(adv.levels(Horn.tenor), hasLength(8));
      expect(learnPathsFor(Horn.tenor)[0].levels(Horn.tenor), hasLength(10));
      // Valves: listed for every horn, playable with a trigger.
      final valves = learnPathsFor(Horn.tenor)[2];
      expect(valves.playableOn(Horn.tenor), isFalse);
      expect(valves.playableOn(Horn.tenorF), isTrue);
      expect(learnPathsFor(Horn.alto).map((p) => p.title),
          ['Fundamentals', 'Advanced', 'Valves']);
      expect(learnPathsFor(Horn.alto)[0].games.first.title, 'Alto Position Flash');
    });

    test('the levels: ids, ranges and names', () {
      expect({for (final l in allGameSpecs) l.id}, hasLength(32));
      expect(positionFlash.deck().cards.map((c) => c.label), ['1', '2', '3', '4']);
      expect(positionFlashAll.deck().cards, hasLength(7));
      final octave = noteFlashLevels[0].deck().cards;
      expect([octave.first.label, octave.last.label], ['B♭2', 'B♭3']);
      expect(noteFlashLevels[0].showNames, isTrue);
      expect(noteFlashLevels[1].showNames, isFalse);
      final wide = noteFlashLevels[2].deck().cards;
      expect([wide.first.label, wide.last.label], ['E2', 'B♭4']);
      // Every note has a position, E2 only 7th and B♭4 only 1st.
      expect(wide.every((c) => c.positions.isNotEmpty), isTrue);
      expect(wide.first.positions, {7});
      expect(wide.last.positions, {1});
      expect(wide.firstWhere((c) => c.label == 'F4').positions, {1, 4, 6});
      expect(noteFlashLevels[3].deck().cards.first.clef, Clef.tenor);
      expect(noteFlashLevels[4].deck().cards.first.clef, Clef.alto);
      for (final (i, l) in playTheNoteLevels.indexed) {
        expect(l.needsPitch, isTrue);
        expect(l.levelName, noteFlashLevels[i].levelName);
      }
    });

    test('All clefs deals every clef', () {
      final deck = noteFlashLevels[5].deck();
      final rng = math.Random(1);
      FlashCard? last;
      final seen = <Clef>{};
      for (var i = 0; i < 60; i++) {
        last = deck.deal(1, last, rng);
        seen.add(last.clef);
      }
      expect(seen, Clef.values.toSet());
    });

    test('clef levels keep to their staff: tenor D3–B♭4, alto F3–D♭5', () {
      String span(FlashGameSpec l, Clef c) {
        final m = (l.deck() as NoteDeck).midisIn(c);
        return '${NoteDeck.noteName(m.first)}–${NoteDeck.noteName(m.last)}';
      }
      expect(span(noteFlashLevels[3], Clef.tenor), 'D3–B♭4');
      expect(span(noteFlashLevels[4], Clef.alto), 'F3–D♭5');
      final mixed = noteFlashLevels[5];
      expect(span(mixed, Clef.bass), 'E2–B♭4');
      expect(span(mixed, Clef.tenor), 'D3–B♭4');
      expect(span(mixed, Clef.alto), 'F3–D♭5');
      // Above B♭4 take partials 9 and 10: C5 in 1st, D♭5 in 2nd.
      final alto = noteFlashLevels[4].deck().cards;
      expect(alto.firstWhere((c) => c.label == 'C5').positions, contains(1));
      expect(alto.last.positions, contains(2));
      expect(alto.every((c) => c.positions.isNotEmpty), isTrue);
      // All clefs deals each clef only its own notes.
      for (final l in [noteFlashLevels[3], noteFlashLevels[4], mixed]) {
        final deck = l.deck() as NoteDeck;
        final rng = math.Random(7);
        FlashCard? last;
        for (var i = 0; i < 2000; i++) {
          last = deck.deal(1 + i % 7, last, rng);
          expect(deck.midisIn(last.clef), contains(last.midi), reason: l.id);
        }
      }
      expect([for (final l in noteFlashLevels) l.rulesVersion], [4, 2, 2, 3, 3, 3]);
    });

    Widget tab(HighScores s) => MaterialApp(
          home: LearnScreen(
            learn: LearnContext(
                frames: const Stream.empty(), cal: SlideCalibration(), scores: s),
          ),
        );

    testWidgets('the tab: up next, the paths, and the lessons', (tester) async {
      tall(tester);
      final s = await freshScores();
      await s.submit(positionFlash.id, entry(16000));
      await s.submit(positionFlashAll.id, entry(10800));
      await tester.pumpWidget(tab(s));
      // No rank.
      expect(find.text('Sub List'), findsNothing);
      // Up next: the level being played in the path last played.
      expect(find.text('CONTINUE · FUNDAMENTALS'), findsOneWidget);
      expect(find.text('Position Flash · All seven'), findsOneWidget);
      expect(find.text('Best 10,800 · 4,200 to pass'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Play'), findsOneWidget);
      // A row per path; Valves greyed out on a plain tenor.
      expect(find.text('1 of 10'), findsOneWidget); // Fundamentals
      expect(find.text('0 of 8'), findsOneWidget);
      expect(find.text('Needs an F attachment or a bass'), findsOneWidget);
      expect(find.text('Alto Note Flash'), findsNothing);
      expect(find.text('Harmonic series'), findsOneWidget);
      expect(find.text('Intonation'), findsOneWidget);

      // A path's games and levels: passed, current, locked.
      await tester.tap(find.byKey(const Key('path-fundamentals')));
      await tester.pumpAndSettle();
      expect(find.byType(LearnPathScreen), findsOneWidget);
      expect(find.text('LEVEL 2 · NOW'), findsOneWidget);
      expect(find.text('16,000'), findsOneWidget);
      expect(find.text('Play Position Flash · All seven'), findsOneWidget);
      expect(find.text('NEW'), findsNothing); // played already
      // Note Flash's and Play the Note's Level 2: locked.
      expect(find.text('15,000 in Level 1 opens it'), findsWidgets);
    });

    testWidgets('a first visit starts with Fundamentals', (tester) async {
      tall(tester);
      await tester.pumpWidget(tab(await freshScores()));
      expect(find.text('FIRST TIME ON THE SLIDE?'), findsOneWidget);
      expect(find.text('Start with Fundamentals'), findsOneWidget);
      expect(find.text('Position Flash · First four'), findsOneWidget);
    });

    testWidgets('Advanced is open from the start, and up next once played',
        (tester) async {
      tall(tester);
      final s = await freshScores();
      await s.submit(positionFlash.id, entry(3000, 1));
      await s.submit('note_flash_wide', entry(5000, 5));
      await tester.pumpWidget(tab(s));
      expect(find.text('CONTINUE · ADVANCED'), findsOneWidget);
      expect(find.text('Note Flash · Full range'), findsOneWidget);
      await tester.tap(find.byKey(const Key('path-advanced')));
      await tester.pumpAndSettle();
      expect(find.text('Play Note Flash · Full range'), findsOneWidget);
      expect(find.text('LEVEL 1 · NOW'), findsOneWidget);
      expect(find.text('5,000'), findsOneWidget);
    });

    testWidgets('a game\'s last level passed: on to the next game',
        (tester) async {
      tall(tester);
      final s = await freshScores();
      await s.submit(positionFlash.id, entry(16000));
      await s.submit(positionFlashAll.id, entry(15500));
      await tester.pumpWidget(tab(s));
      expect(find.text('2 of 10'), findsOneWidget);
      // Up next moves on to the next game.
      expect(find.text('Note Flash · One octave'), findsOneWidget);
      await tester.tap(find.byKey(const Key('path-fundamentals')));
      await tester.pumpAndSettle();
      expect(find.text('Play Note Flash · One octave'), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is Icon && w.semanticLabel == 'Passed'),
          findsNWidgets(2));
    });

    testWidgets('a level just opened is NEW, and up next', (tester) async {
      tall(tester);
      final s = await freshScores();
      await s.submit(noteFlash.id, entry(15200));
      await tester.pumpWidget(tab(s));
      expect(find.text('NEW LEVEL · FUNDAMENTALS'), findsOneWidget);
      expect(find.text('Note Flash · No names'), findsOneWidget);
      await tester.tap(find.byKey(const Key('path-fundamentals')));
      await tester.pumpAndSettle();
      expect(find.text('NEW'), findsOneWidget);
    });

    testWidgets('the lessons play their notes', (tester) async {
      tall(tester);
      await tester.pumpWidget(tab(await freshScores()));
      await tester.tap(find.byKey(const Key('lesson-harmonics')));
      await tester.pumpAndSettle();
      expect(find.text('2nd partial · B♭2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('partial-4')));
      await tester.pump();
      expect(find.text('4th partial · B♭3'), findsOneWidget);
      expect(find.textContaining('two places'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lesson-intonation')));
      await tester.pumpAndSettle();
      expect(find.textContaining('F3 three ways'), findsOneWidget);
      expect(find.byKey(const Key('open-tuner')), findsNothing); // no Tuner here
    });

    testWidgets('not connected: no playing', (tester) async {
      tall(tester);
      final s = await freshScores();
      await tester.pumpWidget(MaterialApp(
        home: LearnScreen(
          connected: false,
          learn: LearnContext(
              frames: const Stream.empty(), cal: SlideCalibration(), scores: s),
        ),
      ));
      expect(find.text('Connect the slide pod to play.'), findsOneWidget);
      for (final b in tester.widgetList<FilledButton>(find.widgetWithText(FilledButton, 'Play'))) {
        expect(b.onPressed, isNull);
      }
    });

    testWidgets('not connected: the prompt connects, and Play turns on',
        (tester) async {
      tall(tester);
      final s = await freshScores();
      final connection = ValueNotifier(false);
      final searching = ValueNotifier(false);
      var connects = 0;
      final learn = LearnContext(
          frames: const Stream.empty(),
          cal: SlideCalibration(),
          scores: s,
          connection: connection,
          searching: searching,
          connect: () {
            connects++;
            searching.value = true;
          });
      await tester.pumpWidget(MaterialApp(
          home: LearnScreen(connected: false, learn: learn)));
      await tester.tap(find.text('Connect the slide pod to play'));
      expect(connects, 1);
      // Searching: it says so, and doesn't start another search.
      await tester.pump();
      expect(find.text('Searching for the slide pod…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.text('Searching for the slide pod…'));
      expect(connects, 1);
      searching.value = false; // nothing found
      await tester.pump();
      expect(find.text('Connect the slide pod to play'), findsOneWidget);

      // On a path, the same; then the pod connects.
      await tester.tap(find.byKey(const Key('path-fundamentals')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Connect the slide pod to play'));
      expect(connects, 2);
      FilledButton play() =>
          tester.widget(find.widgetWithText(FilledButton, 'Play Position Flash · First four'));
      expect(play().onPressed, isNull);
      connection.value = true;
      await tester.pump();
      expect(find.text('Connect the slide pod to play'), findsNothing);
      expect(play().onPressed, isNotNull);
    });
  });

  testWidgets('passing a level: it says what opened',
      (tester) async {
    tall(tester);
    final scores = await freshScores();
    final cal = SlideCalibration();
    final frames = StreamController<CalFrame>.broadcast();
    var now = 0;
    FlashGameSpec? played;
    await tester.pumpWidget(MaterialApp(
      home: FlashCardScreen(
          frames: frames.stream,
          cal: cal,
          scores: scores,
          clock: () => now,
          next: positionFlashAll,
          onPlay: (l) => played = l),
    ));
    Future<void> slideTo(double semis) async {
      frames.add((t: DateTime.now(), mm: mmAtSemis(cal, semis), freq: null, freqT: null, level: null));
      await tester.pump();
    }

    int target() => int.parse(tester
        .widgetList<Text>(find.byType(Text))
        .firstWhere((t) => t.style?.fontSize == 140)
        .data!);
    await slideTo(0);
    await tester.tap(find.text('Start'));
    await tester.pump();
    now += 3100;
    await slideTo(0);
    bool done() => find.text('Play Level 1 again').evaluate().isNotEmpty ||
        find.text('Play again').evaluate().isNotEmpty;
    var cards = 0;
    while (!done() && cards++ < 60) {
      final t = target();
      now += 250;
      await slideTo(t - 1.0);
      now += 320;
      await slideTo(t - 1.0);
      now += 520;
      await slideTo(t - 1.0);
    }
    await tester.pump();
    expect(find.text('Level 1 passed'), findsOneWidget);
    expect(find.byKey(const Key('unlocked')), findsOneWidget);
    expect(find.text('Level 2 · All seven'), findsOneWidget);
    // The new level is the big button; this one again is the small one.
    expect(find.text('Play again'), findsNothing);
    await tester.ensureVisible(find.text('Play Level 2'));
    await tester.tap(find.text('Play Level 2'));
    expect(played, positionFlashAll);
    await frames.close();
  });

  testWidgets('a round posts the pod it started with, though it drops out',
      (tester) async {
    tall(tester);
    final scores = await freshScores();
    final (a, server) = await account();
    server.routes['POST /api/auth/google'] = (200, signedIn);
    await tester.runAsync(() => a.signInWithGoogle('t'));
    server.routes['POST /api/rounds'] = (201, {'score': 0, 'all': null, 'week': null});
    const pod = PodInfo(
        serial: '90DA725F6B10', name: 'P', firmware: '0.6.6', hardware: 2, sensor: 'VL53L4CD');
    PodInfo? connected = pod;
    a.podInUse = () => connected;
    final cal = SlideCalibration();
    final frames = StreamController<CalFrame>.broadcast();
    var now = 0;
    await tester.pumpWidget(MaterialApp(
      home: FlashCardScreen(
          frames: frames.stream, cal: cal, scores: scores, clock: () => now, account: a),
    ));
    Future<void> slideTo(double semis) async {
      frames.add((t: DateTime.now(), mm: mmAtSemis(cal, semis), freq: null, freqT: null, level: null));
      await tester.pump();
    }

    int target() => int.parse(tester
        .widgetList<Text>(find.byType(Text))
        .firstWhere((t) => t.style?.fontSize == 140)
        .data!);
    await slideTo(0);
    await tester.tap(find.text('Start'));
    await tester.pump();
    connected = null; // Bluetooth drops mid-round; the round goes on
    now += 3100;
    await slideTo(0);
    bool done() => find.text('Play again').evaluate().isNotEmpty ||
        find.textContaining('Play Level').evaluate().isNotEmpty;
    var cards = 0;
    while (!done() && cards++ < 60) {
      final t = target();
      now += 250;
      await slideTo(t - 1.0);
      now += 320;
      await slideTo(t - 1.0);
      now += 520;
      await slideTo(t - 1.0);
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(server.bodyOf('POST', '/rounds')['pod'], {
      'serial': '90DA725F6B10', 'firmware': '0.6.6', 'hardware': 2, 'sensor': 'VL53L4CD',
    });
    await frames.close();
  });

  testWidgets('a whole round: fast answers, ×4, a new high score',
      (tester) async {
    tall(tester);
    final scores = await freshScores();
    final cal = SlideCalibration();
    final frames = StreamController<CalFrame>.broadcast();
    var now = 0;
    await tester.pumpWidget(MaterialApp(
      home: FlashCardScreen(
          frames: frames.stream, cal: cal, scores: scores, clock: () => now),
    ));

    Future<void> slideTo(double semis) async {
      frames.add((t: DateTime.now(), mm: mmAtSemis(cal, semis), freq: null, freqT: null, level: null));
      await tester.pump();
    }

    int target() => int.parse(tester
        .widgetList<Text>(find.byType(Text))
        .firstWhere((t) => t.style?.fontSize == 140)
        .data!);

    // Start is waiting for the pod until it hears from it.
    expect(find.text('Waiting for the slide pod…'), findsOneWidget);
    await slideTo(0);
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(find.text('Get ready'), findsOneWidget);

    now += 3100;
    await slideTo(0);
    bool done() => find.text('Play again').evaluate().isNotEmpty;
    expect(find.text('0:30'), findsOneWidget); // the round clock
    var cards = 0;
    while (!done() && cards++ < 60) {
      final t = target();
      now += 250;
      await slideTo(t - 1.0);
      now += 320; // held
      await slideTo(t - 1.0);
      now += 520;
      await slideTo(t - 1.0);
    }
    await tester.pump();
    expect(done(), isTrue);
    expect(cards, greaterThan(20));
    // Over 15,000 the first time: passed (no next level outside a game).
    expect(find.text('Level 1 passed'), findsOneWidget);
    expect(find.byKey(const Key('unlocked')), findsNothing);
    final best = scores.best(FlashCardScreen.gameId)!;
    expect(best.detail, matches(RegExp(r'^\d+ found · combo \d+')));
    expect(find.text(thousands(best.score)), findsOneWidget);
    // The analysis is a menu: each row opens its page.
    expect(find.text('Best combo'), findsNothing);
    await tester.tap(find.text('Speed and combo'));
    await tester.pumpAndSettle();
    expect(find.text('Best combo'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Each card'));
    await tester.pumpAndSettle();
    expect(find.text('×4'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Scores'));
    await tester.pumpAndSettle();
    expect(find.byType(HighScoresScreen), findsOneWidget);
    expect(find.text('Best'), findsOneWidget);
    await frames.close();
  });

  testWidgets('Note Flash: a note on the staff; any position that plays it',
      (tester) async {
    tall(tester);
    final scores = await freshScores();
    final cal = SlideCalibration();
    final frames = StreamController<CalFrame>.broadcast();
    var now = 0;
    await tester.pumpWidget(MaterialApp(
      home: FlashCardScreen(
          frames: frames.stream,
          cal: cal,
          scores: scores,
          spec: noteFlash,
          clock: () => now),
    ));
    expect(find.text('LEVEL 1 · ONE OCTAVE'), findsOneWidget);

    Future<void> slideTo(double semis) async {
      frames.add((t: DateTime.now(), mm: mmAtSemis(cal, semis), freq: null, freqT: null, level: null));
      await tester.pump();
    }

    final deck = noteFlash.deck();
    FlashCard shown() => deck.cards.firstWhere((c) => tester
        .widgetList<Text>(find.byType(Text))
        .any((t) => t.style?.fontSize == 30 && t.data == c.label));

    await slideTo(0);
    await tester.tap(find.text('Start'));
    await tester.pump();
    now += 3100;
    await slideTo(0);
    expect(find.byType(StaffNote), findsOneWidget);
    expect(find.text('Any position that plays it counts.'), findsOneWidget);

    bool done() => find.text('Play again').evaluate().isNotEmpty;
    var cards = 0;
    while (!done() && cards++ < 60) {
      final c = shown();
      final p = (c.positions.toList()..sort()).last; // the far one is fine too
      now += 400;
      await slideTo(p - 1.0);
      now += 320;
      await slideTo(p - 1.0);
      if (!done()) {
        expect(find.textContaining(ordinalPos(p)), findsWidgets, reason: c.label);
      }
      now += 520;
      await slideTo(p - 1.0);
    }
    await tester.pump();
    expect(done(), isTrue);
    await tester.tap(find.text('Slowest notes'));
    await tester.pumpAndSettle();
    expect(find.text('NOTES THAT TOOK LONGEST'), findsOneWidget);
    expect(scores.best(noteFlash.id)!.detail, contains('found'));
    expect(scores.best(FlashCardScreen.gameId), isNull); // its own table
    await frames.close();
  });

  testWidgets('No names: the name shows once the card is answered or missed',
      (tester) async {
    tall(tester);
    final scores = await freshScores();
    final cal = SlideCalibration();
    final frames = StreamController<CalFrame>.broadcast();
    var now = 0;
    final spec = noteFlashLevels[1];
    await tester.pumpWidget(MaterialApp(
      home: FlashCardScreen(
          frames: frames.stream,
          cal: cal,
          scores: scores,
          spec: spec,
          rng: math.Random(4),
          clock: () => now),
    ));
    Future<void> slideTo(double semis) async {
      frames.add((t: DateTime.now(), mm: mmAtSemis(cal, semis), freq: null, freqT: null, level: null));
      await tester.pump();
    }

    final deck = spec.deck();
    bool named(FlashCard c) => tester
        .widgetList<Text>(find.byType(Text))
        .any((t) => t.style?.fontSize == 30 && t.data == c.label);
    FlashCard? shown() => deck.cards.where(named).firstOrNull;

    await slideTo(0);
    await tester.tap(find.text('Start'));
    await tester.pump();
    now += 3100;
    await slideTo(0);
    expect(find.byType(StaffNote), findsOneWidget);
    expect(shown(), isNull, reason: 'no name while the card is up');

    // Miss it: the name, and where it is.
    now += spec.rules.timeoutMs + 40;
    await slideTo(0);
    final missed = shown();
    expect(missed, isNotNull);
    expect(find.textContaining("Missed · it's in "), findsOneWidget);
    expect(find.textContaining(ordinalPos((missed!.positions.toList()..sort()).first)),
        findsWidgets);

    // The next card: unnamed again until it's found.
    now += spec.rules.feedbackMs + 40;
    await slideTo(0);
    expect(shown(), isNull);
    await frames.close();
  });

  testWidgets('the combo strip: in a row, the next multiplier, and lost',
      (tester) async {
    Future<void> show(ComboStrip c) => tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: c))));
    await show(const ComboStrip(combo: 2, step: 3, max: 4, multiplier: 1));
    expect(find.text('×1'), findsOneWidget);
    expect(find.text('2 in a row'), findsOneWidget);
    expect(find.text('1 more for ×2'), findsOneWidget);
    await show(const ComboStrip(combo: 6, step: 3, max: 4, multiplier: 3));
    expect(find.text('×3'), findsOneWidget);
    expect(find.text('3 more for ×4'), findsOneWidget);
    await show(const ComboStrip(combo: 10, step: 3, max: 4, multiplier: 4));
    expect(find.text('Top multiplier'), findsOneWidget);
    await show(const ComboStrip(combo: 0, step: 3, max: 4, multiplier: 1, lost: 8));
    expect(find.text('Combo lost'), findsOneWidget);
    expect(find.text('was ×3 · 8 in a row'), findsOneWidget);
  });

  testWidgets('a new multiplier pulses; the same one doesn\'t', (tester) async {
    Future<void> show(int m) => tester.pumpWidget(MaterialApp(
        home: Pulse(trigger: m, child: const SizedBox(width: 10, height: 10))));
    double scale() => tester
        .widget<ScaleTransition>(find.byType(ScaleTransition))
        .scale
        .value;
    await show(1);
    await show(1);
    await tester.pump(const Duration(milliseconds: 100));
    expect(scale(), 1.0);
    await show(2);
    await tester.pump(const Duration(milliseconds: 150));
    expect(scale(), greaterThan(1.03));
    await tester.pumpAndSettle();
    expect(scale(), 1.0);
  });
}
