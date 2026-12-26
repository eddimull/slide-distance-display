import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/gliss_take.dart' show CalFrame;
import 'package:slidepod/long_tones_screen.dart' show LongTonesInput;
import 'package:slidepod/metronome.dart';
import 'package:slidepod/multitrack.dart';
import 'package:slidepod/multitrack_screen.dart';
import 'package:slidepod/multitrack_store.dart';
import 'package:slidepod/slide_calibration.dart';
import 'package:slidepod/scrolling_staff.dart';
import 'package:slidepod/slide_speed.dart';
import 'package:slidepod/training.dart';
import 'package:slidepod/ui/seventh.dart';

/// The slide reading (mm) where [cal] puts [semis] out.
double mmAt(SlideCalibration cal, double semis) {
  var lo = 0.0, hi = 1500.0;
  for (var i = 0; i < 60; i++) {
    final mid = (lo + hi) / 2;
    cal.semitonesFromMm(mid) < semis ? lo = mid : hi = mid;
  }
  return (lo + hi) / 2;
}

double hz(int midi) => 440.0 * math.pow(2, (midi - 69) / 12);

/// The take the server's tests/Unit/MultitrackScorerTest scores too: 400 +
/// 324 + 256 + 400 + 216 = 1596 at 60 bpm, two notes in the 10.
const List<SpeedNote> take = [
  (arriveMs: -20, mm: 3.0, cents: 4.0, leftMs: null),
  (arriveMs: 60, mm: 0.0, cents: 12.0, leftMs: null),
  (arriveMs: 100, mm: null, cents: 30.0, leftMs: null),
  (arriveMs: 0, mm: 2.0, cents: 1.0, leftMs: null),
  (arriveMs: 130, mm: 20.0, cents: 15.0, leftMs: null),
];

void main() {
  group('rules', () {
    test('the chorale: four parts of five, on an open tenor', () {
      final c = Chorale.bFlat;
      expect(c.parts.length, 4);
      expect(c.parts.every((p) => p.length == MultitrackRules.notes), isTrue);
      expect(c.partNotes(0), 'F4 G4 E♭4 D4 D4');
      expect(c.partNotes(3), 'B♭2 E♭3 F3 G3 B♭2');
      // No lower than E2 (7th), no higher than G4.
      for (final p in c.parts) {
        expect(p.every((m) => m >= 40 && m <= 67), isTrue);
      }
    });

    test('four quarters, then a half note: each note\'s window', () {
      expect(
        [for (var j = 0; j < 5; j++) MultitrackRules.startOf(j)],
        [0, 1, 2, 3, 4],
      );
      expect(MultitrackRules.length, 6);
      // From a sixteenth before its beat to a sixteenth before the next.
      expect(MultitrackRules.noteAt(-0.3), isNull);
      expect(MultitrackRules.noteAt(-0.25), 0);
      expect(MultitrackRules.noteAt(0.74), 0);
      expect(MultitrackRules.noteAt(0.75), 1);
      // The half note: held through its second beat.
      expect(MultitrackRules.noteAt(3.75), 4);
      expect(MultitrackRules.noteAt(5.5), 4);
      expect(MultitrackRules.noteAt(5.75), isNull);
    });

    test('a take: its points at 60 bpm; passed only if every note scores', () {
      expect(takePoints(take), 1596);
      expect(takePassed(take), isTrue);
      final missed = [...take]..[2] = missedNote;
      expect(takePassed(missed), isFalse);
      // Landed, but later than a quarter beat.
      final late = [...take]
        ..[0] = (arriveMs: 260, mm: 0.0, cents: 0.0, leftMs: null);
      expect(takePassed(late), isFalse);
    });

    test('the session: every take a try, the better passing take kept', () {
      final s = MultitrackSession();
      final missed = [...take]..[4] = missedNote;
      expect(s.add(0, missed), isFalse);
      expect(s.passed(0), isFalse);
      expect(s.add(0, take), isTrue);
      expect(s.pointsOf(0), 1596);
      // A worse clean take doesn't replace it.
      final worse = [...take]
        ..[0] = (arriveMs: 200, mm: 0.0, cents: 0.0, leftMs: null);
      expect(takePassed(worse), isTrue);
      expect(s.add(0, worse), isFalse);
      expect(s.pointsOf(0), 1596);
      // A better one does.
      final better = [
        for (final _ in take) (arriveMs: 0, mm: 0.0, cents: 0.0, leftMs: null),
      ];
      expect(s.add(0, better), isTrue);
      expect(s.pointsOf(0), 2000);
      expect(s.tries[0], 4);
      expect(s.done, isFalse);
    });

    test('the log: what the server scores', () {
      final s = MultitrackSession();
      const tries = [1, 3, 2, 5];
      for (var i = 0; i < 4; i++) {
        for (var k = 1; k < tries[i]; k++) {
          s.add(i, [...take]..[0] = missedNote);
        }
        s.add(i, take);
      }
      expect(s.done, isTrue);
      expect(s.score, 4 * 1596);
      expect(s.totalTries, 11);
      expect(s.inTune, 8);
      final log = s.log;
      expect(log[1], {
        'part': 1,
        'tries': 3,
        'notes': [
          for (final n in take) [n.arriveMs, n.mm, n.cents, n.leftMs],
        ],
      });
      final back = MultitrackSession.fromLog(log);
      expect(back.score, s.score);
      expect(back.totalTries, 11);
      expect(back.done, isTrue);
    });
  });

  group('audio', () {
    test('the mix: summed, its loudest just under full scale', () {
      final a = Int16List.fromList([1000, -1000, 0]);
      final b = Int16List.fromList([1000, 0, 0, 500]);
      final m = mixTracks([a, b]);
      expect(m.length, 4);
      expect(m[0], (0.9 * 32767).round());
      expect(m[1], -(0.9 * 32767 / 2).round());
      expect(m[2], 0);
      expect(mixTracks([Int16List(3)]), Int16List(3));
    });

    test(
      'a take\'s sound: cut around beat 0, silence where there was none',
      () {
        // 1 kHz: a sample a ms. The mic started at 1000 ms, beat 0 at 1200.
        final pcm = Int16List.fromList(List.generate(2000, (i) => i + 1));
        final a = takeAudio(pcm, 1000, 1000, 1200);
        expect(a.length, takeAudioToMs - takeAudioFromMs);
        // 300 ms before beat 0 is 900: 100 ms before the mic started.
        expect(a.sublist(0, 100).every((v) => v == 0), isTrue);
        expect(a[100], 1);
        // Past the mic's last sample (at 3000 ms): silence again.
        expect(a[2099], 2000);
        expect(a[2100], 0);
      },
    );
  });

  group('the take screen', () {
    /// A take's breakdown, its staff, was shown once it was judged.
    var sawBreakdown = false;

    /// Takes the mic missed, as the screen said.
    var micMissed = 0;

    /// Plays part 4 (B♭2 E♭3 F3 G3 B♭2) [lead] beats ahead of the click,
    /// the first [silent] takes not at all; until it's passed. The takes
    /// handed over, and their sound.
    Future<List<(List<SpeedNote>, Int16List?)>> play(
      WidgetTester tester, {
      double lead = 0.03,
      int silent = 0,
      String? playBackThen,
      Chorale chorale = Chorale.bFlat,
      Horn horn = Horn.tenor,
      Map<int, double> semis = const {46: 0.0, 51: 2.0, 53: 0.0, 55: 3.0},
      int micOffFrom = -1,
      int micOffTo = -1,
    }) async {
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final cal = SlideCalibration(horn: horn);
      final frames = StreamController<CalFrame>.broadcast();
      final pcm = StreamController<Uint8List>.broadcast();
      final m = Metronome();
      final session = MultitrackSession(chorale);
      final takes = <(List<SpeedNote>, Int16List?)>[];
      const part = 3;
      var now = 0;
      var closed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => MultitrackTakeScreen(
                      input: MultitrackInput(
                        notes: LongTonesInput(frames: frames.stream, cal: cal),
                        pcm: pcm.stream,
                      ),
                      part: part,
                      session: session,
                      metronome: m,
                      click: ({required bool accent}) {},
                      clock: () => now,
                      onTake: (notes, audio) {
                        takes.add((notes, audio));
                        return session.add(part, notes);
                      },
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
      expect(find.byKey(const Key('multitrack-take')), findsOneWidget);
      final notes = chorale.parts[part];
      int? heldAt;
      micMissed = 0;
      for (var i = 0; i < 5000 && !closed; i++) {
        now += 20;
        final b = m.running ? m.beatAt(now) + lead : -1.0;
        final j = b.floor();
        final on = takes.length >= silent && j >= 0 && j < notes.length;
        final midi = notes[j.clamp(0, notes.length - 1)];
        frames.add((
          t: DateTime.now(),
          mm: mmAt(cal, semis[midi]! + 0.05),
          freq: on ? hz(midi) : null,
          freqT: null,
          level: null,
        ));
        // 20 ms of sound a frame, at 16 kHz.
        if (i < micOffFrom || i >= micOffTo) pcm.add(Uint8List(640));
        await tester.pump();
        await tester.pump();
        if (find
            .byKey(Key('multitrack-breakdown-$part'))
            .evaluate()
            .isNotEmpty) {
          sawBreakdown = true;
        }
        // Heard back after the first take: held there, 5 s on still the
        // first take, until 'again' or 'back' is tapped.
        // The mic missed a take: held until 'Record again'.
        final again = find.byKey(const Key('multitrack-take-again'));
        if (playBackThen == null &&
            find.textContaining("mic didn't record").evaluate().isNotEmpty &&
            again.evaluate().isNotEmpty) {
          micMissed++;
          await tester.tap(again);
        }
        if (playBackThen != null) {
          final play = find.byKey(const Key('multitrack-take-play'));
          if (heldAt == null &&
              takes.length == 1 &&
              play.evaluate().isNotEmpty) {
            await tester.tap(play);
            heldAt = i;
          } else if (heldAt != null && i == heldAt + 250) {
            expect(find.textContaining('TAKE 1'), findsOneWidget);
            expect(takes.length, 1);
            await tester.tap(find.byKey(Key('multitrack-take-$playBackThen')));
            playBackThen = null;
          }
        }
      }
      expect(closed, isTrue);
      return takes;
    }

    testWidgets('a clean take: kept, with its sound, and back', (tester) async {
      sawBreakdown = false;
      final takes = await play(tester);
      expect(sawBreakdown, isTrue);
      expect(takes.length, 1);
      final (notes, audio) = takes.single;
      expect(takePassed(notes), isTrue);
      for (final n in notes) {
        // 30 ms early: the timing's X or 10.
        expect(n.arriveMs, lessThanOrEqualTo(0));
        expect(SpeedRules.timingRing(n.arriveMs!), 10);
      }
      expect(audio, isNotNull);
      expect(audio!.length, (takeAudioToMs - takeAudioFromMs) * 16);
    });

    testWidgets('not clean: the same part again, until it is', (tester) async {
      final takes = await play(tester, silent: 2);
      expect(takes.length, 3);
      expect(takePassed(takes[0].$1), isFalse);
      expect(takePassed(takes[1].$1), isFalse);
      expect(takePassed(takes[2].$1), isTrue);
    });

    testWidgets('the mic missed some of a take: not counted, held', (
      tester,
    ) async {
      // 2 s of the first take's notes lost.
      final takes = await play(tester, micOffFrom: 300, micOffTo: 400);
      expect(micMissed, 1);
      // Only the take after, recorded whole, was handed over and kept.
      expect(takes.length, 1);
      expect(takePassed(takes.single.$1), isTrue);
      expect(takes.single.$2, isNotNull);
    });

    testWidgets('a note with the trigger lands as well as one without', (
      tester,
    ) async {
      // The F chorale's part 4, G2 A2 B♭2 C3 F2, on an F horn: C3 and F2
      // with the trigger in 1st.
      final takes = await play(
        tester,
        chorale: Chorale.f,
        horn: Horn.tenorF,
        semis: const {43: 3.0, 45: 1.0, 46: 0.0, 48: 0.0, 41: 0.0},
      );
      expect(takes.length, 1);
      expect(takePassed(takes.single.$1), isTrue);
    });

    testWidgets('played back: held, then again', (tester) async {
      final takes = await play(tester, silent: 1, playBackThen: 'again');
      expect(takes.length, 2);
      expect(takePassed(takes[1].$1), isTrue);
    });

    testWidgets('played back: held, then back', (tester) async {
      final takes = await play(tester, silent: 1, playBackThen: 'back');
      expect(takes.length, 1);
    });
  });

  group('the breakdown', () {
    test('a saved mix keeps each part\'s notes', () {
      final s = MultitrackSession();
      for (var i = 0; i < 4; i++) {
        s.add(i, take);
      }
      final m = (
        id: 'x',
        chorale: 'bflat',
        made: DateTime.utc(2026, 12, 24),
        score: s.score,
        tries: s.totalTries,
        parts: s.log,
      );
      final back = mixFromJson(mixToJson(m));
      expect(back.parts, isNotNull);
      expect(back.chorale, 'bflat');
      final again = MultitrackSession.fromLog(
        back.parts!,
        Chorale.byId(back.chorale)!,
      );
      expect(again.score, s.score);
      expect(again.best[3]![1].arriveMs, 60);
      expect(again.best[3]![1].cents, 12.0);
      // Saved before the notes were: none.
      final old = mixFromJson(
        '{"id":"y","made":"2026-12-24T00:00:00Z","score":1,"tries":4}',
      );
      expect(old.parts, isNull);
      // Saved before the chorale was: the B♭, the only one then.
      expect(old.chorale, 'bflat');
    });

    test('each chorale: its id and its own game', () {
      expect(Chorale.byId('bflat'), Chorale.bFlat);
      expect(Chorale.byId('nope'), isNull);
      // The B♭ posts as the game the server already has.
      expect(Chorale.bFlat.game, 'multitrack');
      expect(Chorale.isGame('multitrack'), isTrue);
      expect(Chorale.isGame('movement'), isFalse);
      final ids = Chorale.all.map((c) => c.id).toSet();
      final games = Chorale.all.map((c) => c.game).toSet();
      expect(ids.length, Chorale.all.length);
      expect(games.length, Chorale.all.length);
    });

    test('the F chorale: Bach\'s, on one tenor, its own board', () {
      final c = Chorale.f;
      expect(c.game, 'multitrack_f');
      expect(c.parts.length, 4);
      for (final p in c.parts) {
        expect(p.length, MultitrackRules.notes);
        // E2 to B♭4.
        expect(p.every((m) => m >= 40 && m <= 70), isTrue);
      }
      // No part crosses the one below it.
      for (var j = 0; j < 5; j++) {
        for (var i = 0; i < 3; i++) {
          expect(c.parts[i][j], greaterThanOrEqualTo(c.parts[i + 1][j]));
        }
      }
      // It ends on F major, F in the bass.
      expect(c.parts.map((p) => p.last % 12).toSet(), {5, 9, 0});
      expect(c.parts[3].last % 12, 5);
      expect(TrainDrill.multitrack.inDefaultRoutine, isFalse);
    });

    test('every key: a chorale on one tenor, ending on its tonic', () {
      expect(Chorale.all.map((c) => c.keyName), [
        'C', 'F', 'B♭', 'E♭', 'A♭', 'D♭', 'G♭', 'G', 'D', 'A', 'E', 'B', //
      ]);
      for (final c in Chorale.all) {
        final tonic = (7 * c.keySig.fifths) % 12;
        expect(c.chords.length, MultitrackRules.notes, reason: c.id);
        expect(c.parts.length, 4, reason: c.id);
        for (final p in c.parts) {
          expect(p.length, MultitrackRules.notes, reason: c.id);
          // E2 to B♭4.
          expect(p.every((m) => m >= 40 && m <= 70), isTrue, reason: c.id);
        }
        for (var j = 0; j < 5; j++) {
          for (var i = 0; i < 3; i++) {
            expect(
              c.parts[i][j],
              greaterThanOrEqualTo(c.parts[i + 1][j]),
              reason: '${c.id}: part ${i + 1}, note ${j + 1}',
            );
          }
        }
        // The tonic's major triad, the tonic in the bass.
        expect(
          c.parts.map((p) => (p.last - tonic) % 12).toSet().difference({
            0,
            4,
            7,
          }),
          isEmpty,
          reason: c.id,
        );
        expect(c.parts[3].last % 12, tonic, reason: c.id);
        // Its own game: multitrack_<id> (the B♭ was first: multitrack).
        expect(c.game, c == Chorale.bFlat ? 'multitrack' : 'multitrack_${c.id}');
      }
    });

    test('spelled in the key: sharps in sharp keys, flats in flat ones', () {
      expect(Chorale.d.partNotes(0), 'E4 F♯4 G4 G4 F♯4');
      expect(Chorale.b.partNotes(1), 'F♯3 E♯3 F♯3 A♯3 B3');
      expect(Chorale.gFlat.partNotes(1), 'C♭4 C♭4 B♭3 D♭4 D♭4');
      // V of vi in C: G♯, not A♭.
      expect(Chorale.c.partNotes(3), 'G2 G♯2 A2 B2 C3');
    });

    testWidgets('one drill: choose your key, then its chorale', (
      tester,
    ) async {
      Chorale? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: MultitrackKeysScreen(
            open: (c) {
              opened = c;
              return Text('open ${c.id}');
            },
          ),
        ),
      );
      expect(find.text('CHOOSE YOUR KEY'), findsOneWidget);
      for (final c in Chorale.all) {
        expect(find.byKey(Key('multitrack-key-${c.id}')), findsOneWidget);
      }
      expect(find.text('B♭'), findsOneWidget);
      expect(find.text('F'), findsOneWidget);
      await tester.tap(find.byKey(const Key('multitrack-key-f')));
      await tester.pumpAndSettle();
      expect(opened, Chorale.f);
      expect(find.text('open f'), findsOneWidget);
    });

    test('sharp or flat, by the cent', () {
      expect(MultitrackBreakdown.centsLabel(12.4), '♯12¢');
      expect(MultitrackBreakdown.centsLabel(-7.6), '♭8¢');
      expect(MultitrackBreakdown.centsLabel(0.3), '0¢');
      expect(MultitrackBreakdown.centsLabel(null), '–');
      expect(MultitrackBreakdown.timingColor(-20), Seventh.inTune);
      expect(MultitrackBreakdown.timingColor(100), Seventh.close);
      expect(MultitrackBreakdown.timingColor(200), Seventh.off);
    });

    testWidgets('the mix playing: a blue line through every part', (
      tester,
    ) async {
      final s = MultitrackSession();
      for (var i = 0; i < 4; i++) {
        s.add(i, take);
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MultitrackBreakdown(session: s, cursor: 1.5),
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        final st = tester.widget<ScrollingStaff>(
          find.byKey(Key('multitrack-breakdown-$i')),
        );
        expect(st.marks.last, (
          beat: 5.5,
          color: MultitrackBreakdown.cursorColor,
        ));
      }
    });

    testWidgets('a line where each note landed, its cents under it', (
      tester,
    ) async {
      final s = MultitrackSession()..add(3, take);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MultitrackBreakdown(session: s)),
        ),
      );
      // Only the part recorded.
      expect(find.byKey(const Key('multitrack-breakdown-0')), findsNothing);
      final st = tester.widget<ScrollingStaff>(
        find.byKey(const Key('multitrack-breakdown-3')),
      );
      expect(st.playhead, isFalse);
      // Note 2 (beat 1 of the part, the 5th counting the count-in) landed
      // 60 ms late: 0.06 of a beat at 60.
      expect(st.marks[1].beat, closeTo(5.06, 1e-9));
      expect(st.marks[0].beat, closeTo(3.98, 1e-9));
      // The half note's at beat 4 of the part.
      expect(st.labels.map((l) => l.beat), [4, 5, 6, 7, 8]);
      expect(st.labels.map((l) => l.text), [
        '♯4¢',
        '♯12¢',
        '♯30¢',
        '♯1¢',
        '♯15¢',
      ]);
      expect(tester.takeException(), isNull);
    });
  });
}
