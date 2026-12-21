import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/gliss_take.dart' show CalFrame;
import 'package:slidepod/pod_info.dart';
import 'package:slidepod/seventh_api.dart';
import 'package:slidepod/slide_calibration.dart';
import 'package:slidepod/slidepod_ble.dart';
import 'package:slidepod/target_practice.dart';
import 'package:slidepod/target_screen.dart';
import 'package:slidepod/take_style.dart' show noteName;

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

void main() {
  group('the target', () {
    test('rings match the Live screen: 10 in tune (±10), 9 close (±25)', () {
      expect(TargetRules.points(0, 0), 10);
      expect(TargetRules.isX(3, 2), isTrue);
      expect(TargetRules.ring(3, 2), 'X');
      expect(TargetRules.points(6, 8), 10); // 10 off
      expect(TargetRules.points(0, 25), 9);
      expect(TargetRules.points(28, 0), 8);
      expect(TargetRules.points(0, 34), 7);
      expect(TargetRules.points(39, 0), 6);
      expect(TargetRules.points(30, 30), 0); // 42 off: a miss
      expect(TargetRules.ring(30, 30), '–');
    });

    test('a group: how far the shots sit from their own middle', () {
      // Every shot 20 mm long, in one hole: a group of 0, all 9s.
      final tight = [for (var i = 0; i < 5; i++) (mm: 20.0, cents: 0.0)];
      expect(TargetRound.groupOf(tight), 0);
      final loose = <Shot>[
        (mm: 6, cents: 0),
        (mm: -6, cents: 0),
        (mm: 0, cents: 6),
        (mm: 0, cents: -6),
        (mm: 0, cents: 0),
      ];
      expect(TargetRound.groupOf(loose), closeTo(4.8, 1e-9));
      final r = TargetRound(TargetRange.m18, [
        (53, tight),
        (52, loose),
        (50, tight),
      ]);
      expect(r.score, 9 * 5 + 10 * 5 + 9 * 5);
      expect(r.group, 1.6);
    });

    test('3 different notes of the range', () {
      final rng = math.Random(4);
      for (var i = 0; i < 20; i++) {
        final n = pickNotes(TargetRange.m25, rng);
        expect(n.toSet().length, 3);
        expect(TargetRange.m25.notes, containsAll(n));
      }
      expect(TargetRange.m25.notes, [58, 57, 56, 55, 54, 49, 48, 47]);
      expect(TargetRange.m70.notes.last, 34);
      expect(TargetRange.low92.notes.length, 19);
    });

    test('ranges and their boards; the low ones need triggers', () {
      expect(TargetRange.m18.game, 'target_18');
      expect(TargetRange.low91.game, 'target_low_91');
      expect(TargetRange.low91.playableOn(SlideCalibration().horn), isFalse);
    });

    test('held still: more room for the pitch the lower the note', () {
      expect(TargetRules.settleCents(29), 30); // F1, a pedal
      expect(TargetRules.settleCents(34), 30); // B♭1
      expect(TargetRules.settleCents(40), 15); // E2
      expect(TargetRules.settleCents(53), 8); // F3
    });

    test('the wrong note held still is a miss; a lost slide isn\'t a shot',
        () {
      final sharp = TargetRules.shotAt(12, 480)!; // a 4th up
      expect(sharp, (mm: 12.0, cents: 100.0));
      expect(TargetRules.points(sharp.mm, sharp.cents), 0);
      expect(TargetRules.wrongNote(sharp), isTrue);
      expect(TargetRules.shotAt(null, -1200), (mm: 0.0, cents: -100.0));
      expect(TargetRules.shotAt(900, 300)!.mm, TargetRules.maxMm);
      // The right note: as played; with no position near, no shot.
      expect(TargetRules.shotAt(-6, 8), (mm: -6.0, cents: 8.0));
      expect(TargetRules.shotAt(null, 8), isNull);
    });

    test('mm off: the slide against where the horn plays the note', () {
      final cal = SlideCalibration();
      // F3 in 1st; E3 in 2nd.
      expect(mmOff(cal, 53, mmAt(cal, 0)), closeTo(0, 0.5));
      expect(mmOff(cal, 53, mmAt(cal, 0) + 12), closeTo(12, 1));
      expect(mmOff(cal, 52, mmAt(cal, 1) - 8), closeTo(-8, 1));
    });
  });

  group('the reset between shots', () {
    test('shake two positions from the shot, lower, raise: in that order',
        () {
      final r = ResetTracker(from: 6); // shot in 7th
      r.feed(semis: 6, tiltDeg: 60); // lowered first: doesn't count
      expect(r.step, ResetStep.shake);
      r.feed(semis: 5.5); // noise at 7th
      r.feed(semis: 4.6); // 6th: one position
      expect(r.step, ResetStep.shake);
      r.feed(semis: 4.4); // into 5th
      expect(r.step, ResetStep.lower);
      r.feed(tiltDeg: 25);
      expect(r.step, ResetStep.lower);
      r.feed(tiltDeg: 32);
      expect(r.step, ResetStep.raise);
      r.feed(tiltDeg: 28);
      expect(r.done, isFalse);
      r.feed(tiltDeg: 23); // up, not quite as played
      expect(r.done, isTrue);
    });

    test('from 1st the shake goes out: two positions either way', () {
      final r = ResetTracker(from: 0);
      r.feed(semis: 1.3);
      expect(r.step, ResetStep.shake);
      r.feed(semis: 1.6);
      expect(r.step, ResetStep.lower);
    });

    test('from 3rd in to 1st counts, the slide closed (as played)', () {
      final r = ResetTracker(from: 1.97);
      r.feed(semis: -0.02);
      expect(r.step, ResetStep.lower);
    });

    test('the tilt: from how the horn points while it\'s played', () {
      final t = TiltTracker();
      t.feed([0, 0, 1000], playing: false);
      expect(t.tiltDeg, isNull); // not played yet
      t.feed([0, 0, 1000], playing: true);
      expect(t.tiltDeg, closeTo(0, 1e-6));
      t.feed([0, 866, 500], playing: false);
      expect(t.tiltDeg, closeTo(60, 0.1));
      t.feed(null, playing: false);
      expect(t.tiltDeg, isNull);
    });

    test('0.6.9 sends which way is down', () {
      final d = SlideData.fromBytes([
        0x2c, 0x01, 0x2c, 0x01, 0x10, 0x27, 0xe8, 0x03, 0xd2, 0x04, //
        0x00, 0x00, 0x18, 0xfc, 0xe8, 0x03,
      ]);
      expect(d.gravityMg, [0, -1000, 1000]);
      expect(SlideData.fromBytes(List.filled(16, 0)).gravityMg, isNull);
      expect(SlideData.fromBytes(List.filled(10, 0)).gravityMg, isNull);
    });

    test('shooting needs a pod on 0.6.9', () {
      expect(targetCantShoot(null), isNotNull);
      const old = PodInfo(
        serial: 'A1B2C3D4E5F6',
        name: 'p',
        firmware: '0.6.8',
        pitch: true,
      );
      const now = PodInfo(
        serial: 'A1B2C3D4E5F6',
        name: 'p',
        firmware: '0.6.9',
        pitch: true,
      );
      expect(old.tilt, isFalse);
      expect(targetCantShoot(old), isNotNull);
      expect(targetCantShoot(now), isNull);
    });
  });

  group('screens', () {
    testWidgets('a round shot: settle, land, reset, 15 times', (tester) async {
      tester.view.physicalSize = const Size(400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final cal = SlideCalibration();
      final frames = StreamController<CalFrame>.broadcast();
      final gravity = ValueNotifier<List<double>?>([0, 0, 1000]);
      var now = 0;
      TargetRound? round;
      var closed = false;
      // F3 in 1st, E3 in 2nd, E♭3 in 3rd.
      const notes = [53, 52, 51];
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                round = await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => TargetShootScreen(
                      input: TargetInput(
                        frames: frames.stream,
                        cal: cal,
                        gravity: gravity,
                      ),
                      range: TargetRange.m18,
                      notes: notes,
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

      Future<void> send(double semis, double? freq, {int ms = 40}) async {
        now += ms;
        frames.add((t: DateTime.now(), mm: mmAt(cal, semis), freq: freq, freqT: null, level: null));
        // The frame's delivered, then the screen rebuilt.
        await tester.pump();
        await tester.pump();
      }

      for (final (i, midi) in notes.indexed) {
        for (var shot = 0; shot < 5; shot++) {
          // Land: in, a little long (+0.1 semitones) and 3¢ sharp; hold.
          // The very first shot is held on the wrong note (a 4th up).
          final wrong = i == 0 && shot == 0;
          for (var k = 0; k < 20 && !closed; k++) {
            await send(i + 0.1, hz(wrong ? midi + 5 : midi, 3));
          }
          if (closed) break;
          expect(find.byKey(const Key('target-ring')), findsOneWidget);
          if (shot == 4) {
            // The note's done: no reset; its score, then the next note.
            expect(find.byKey(const Key('reset-shake-now')), findsNothing);
            expect(find.byKey(const Key('target-note-done')), findsOneWidget);
            expect(
              find.text('Next: ${noteName(notes[i + 1])}'),
              findsOneWidget,
            );
            // Shots don't land while it shows.
            for (var k = 0; k < 20; k++) {
              await send(i + 0.1, hz(midi, 3));
            }
            if (i == 0) {
              await tester.tap(find.byKey(const Key('target-next')));
            } else {
              await tester.pump(const Duration(seconds: 5)); // it runs out
            }
            await tester.pump();
            expect(find.byKey(const Key('target-note-done')), findsNothing);
            expect(
              tester.widget<Text>(find.byKey(const Key('target-header'))).data,
              contains('NOTE ${i + 2} OF 3 · SHOT 1 OF 5'),
            );
            continue;
          }
          expect(find.byKey(const Key('reset-shake-now')), findsOneWidget);
          if (wrong) {
            expect(find.text('Wrong note'), findsOneWidget);
            expect(
              tester.widget<Text>(find.byKey(const Key('target-ring'))).data,
              '–',
            );
          }
          // Shake two positions away; lower; raise.
          await send(i + 2.2, null);
          await send(0.3, null);
          expect(find.byKey(const Key('reset-lower-now')), findsOneWidget);
          gravity.value = [0, 866, 500];
          await send(0.3, null);
          expect(find.byKey(const Key('reset-raise-now')), findsOneWidget);
          gravity.value = [0, 0, 1000];
          await send(0.3, null);
        }
      }
      await tester.pump(const Duration(milliseconds: 500));
      expect(closed, isTrue);
      expect(round!.notes.map((n) => n.$1), notes);
      for (final (n, (_, shots)) in round!.notes.indexed) {
        expect(shots, hasLength(5));
        for (final (k, s) in shots.indexed) {
          if (n == 0 && k == 0) {
            // The wrong note: a miss, logged at the limit.
            expect(s.cents, TargetRules.notTheNoteCents);
            expect(TargetRules.points(s.mm, s.cents), 0);
            continue;
          }
          expect(s.cents, closeTo(3, 0.5));
          expect(s.mm, greaterThan(0)); // long
          expect(TargetRules.points(s.mm, s.cents), 10);
        }
      }
      expect(round!.score, 140);
      await frames.close();
    });

    testWidgets('done: the score, the group, posted', (tester) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final shots = [for (var i = 0; i < 5; i++) (mm: 20.0, cents: 0.0)];
      int? posted;
      await tester.pumpWidget(
        MaterialApp(
          home: TargetDoneScreen(
            round: TargetRound(TargetRange.m18, [
              (53, shots),
              (52, shots),
              (50, shots),
            ]),
            post: (score) async {
              posted = score;
              return const PostedRound(135, Standing(3, 135), Standing(1, 135));
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('135'), findsOneWidget);
      expect(find.text('0 mm'), findsOneWidget);
      expect(posted, 135);
      expect(find.text('1st this week · 3rd all time'), findsOneWidget);
    });

    testWidgets('ranges: without a pod, says why and won\'t shoot', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: TargetLevelsScreen(
            input: TargetInput(
              frames: const Stream.empty(),
              cal: SlideCalibration(),
            ),
            pod: () => null,
            best: const {'target_18': 9.4},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('9 mm'), findsOneWidget);
      expect(find.textContaining('needs the F trigger'), findsWidgets);
      expect(find.text(targetCantShoot(null)!), findsOneWidget);
      final b = tester.widget<FilledButton>(
        find.byKey(const Key('target-shoot')),
      );
      expect(b.onPressed, isNull);
      expect(find.text('Shoot 18 m'), findsOneWidget);
    });
  });
}
