import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slidepod/flash_card_game.dart';
import 'package:slidepod/flash_card_screen.dart';
import 'package:slidepod/slide_calibration.dart';
import 'package:slidepod/train_screen.dart';
import 'package:slidepod/training.dart';

import 'training_test.dart' show signedInAccount;

/// The Alternate Universe deck, dealing only [label].
class _OnlyAlternate extends AlternateDeck {
  final String label;
  _OnlyAlternate(this.label);
  @override
  FlashCard deal(int from, FlashCard? last, math.Random rng,
          {bool Function(FlashCard)? answered}) =>
      cards.firstWhere((c) => c.label == label);
}

double hz(FlashCard c, double cents) => c.freq * math.pow(2, cents / 1200);

void main() {
  group('AlternateDeck', () {
    final deck = AlternateDeck();
    Set<int>? at(String label) {
      for (final c in deck.cards) {
        if (c.label == label) return c.positions;
      }
      return null;
    }

    test('only notes with another position: E3 to A♭4', () {
      expect(deck.cards.map((c) => c.label), [
        'E3', 'F3', 'A♭3', 'A3', 'B♭3', 'B3', 'C4', 'D♭4', 'D4', 'E♭4', //
        'E4', 'F4', 'G♭4', 'G4', 'A♭4',
      ]);
      for (final none in ['E2', 'B♭2', 'D3', 'E♭3', 'G3', 'A4', 'B♭4']) {
        expect(at(none), isNull, reason: none);
      }
    });

    test('the usual (lowest) position never counts', () {
      expect(at('E3'), {7});
      expect(at('F3'), {6});
      expect(at('B♭3'), {5});
      expect(at('D4'), {4, 7});
      expect(at('F4'), {4, 6});
      expect(at('G4'), {4});
      // A♭4: 1st is its usual position (flat on the 7th partial); 3rd counts.
      expect(at('A♭4'), {3});
      final f3 = deck.cards.firstWhere((c) => c.label == 'F3');
      expect(deck.offLimits(f3), {1});
    });

    test('dealt as Play the Note, not a Learn level', () {
      expect(alternateUniverse.training, isTrue);
      expect(alternateUniverse.rules, playTheNote.rules);
      expect(alternateUniverse.levelLabel, 'TRAINING · FULL RANGE');
      expect(allGameSpecs, contains(alternateUniverse));
    });
  });

  group('the round', () {
    final rules = alternateUniverse.rules;
    late FlashCardRound round;
    late FlashCard card;
    var now = 0;

    void play(int ms, num pos, double? cents) {
      final end = now + ms;
      while (now < end) {
        now += 20;
        round.update(now, pos - 1.0, freq: cents == null ? null : hz(card, cents));
      }
    }

    setUp(() {
      now = 0;
      round = FlashCardRound(rules: rules, deck: _OnlyAlternate('F3'));
      round.start(0);
      play(rules.countdownMs + 20, 3, null);
      card = round.card!;
    });

    test('F3 in 1st: no hit, and the usual-position hint', () {
      play(1500, 1, 2);
      expect(round.phase, FlashPhase.card);
      expect(round.hint, TriggerHint.usualPosition);
    });

    test('a horn that plays sharp: the hint in its calibrated window too', () {
      // This horn plays every note 0.8 further out than the chart: F3's 1st
      // is at 0.8, outside the chart's ±0.6 but inside its own window.
      round = FlashCardRound(
          rules: rules,
          deck: _OnlyAlternate('F3'),
          centre: (spot, midi) => spot.semis + 0.8);
      now = 0;
      round.start(0);
      play(rules.countdownMs + 20, 4, null);
      card = round.card!;
      play(1500, 1.8, 2); // the slide 0.8 out: this horn's F3 in 1st
      expect(round.phase, FlashPhase.card);
      expect(round.hint, TriggerHint.usualPosition);
    });

    test('F3 in 6th: a hit, scored as Play the Note', () {
      play(1200, 6, 3);
      expect(round.phase, FlashPhase.feedback);
      final r = round.results.first;
      expect(r.position, 6);
      expect(r.inTune, isTrue);
    });
  });

  group('Training', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('with Alternate Universe in the routine: the dot until it\'s done',
        () async {
      final (a, _) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a);
      for (final d in TrainDrill.values) {
        if (d != TrainDrill.alternateUniverse) await t.setInRoutine(d, false);
      }
      expect(t.playableRoutine, [TrainDrill.alternateUniverse]);
      expect(t.dot, isTrue);
      await t.markDoneToday();
      expect(t.dot, isFalse);
    });

    test('on an alto: not playable, no dot', () async {
      final (a, _) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a,
          horn: () => Horn.alto);
      expect(TrainDrill.alternateUniverse.playableOn(Horn.alto), isFalse);
      expect(TrainDrill.alternateUniverse.playableOn(Horn.bass), isTrue);
      expect(t.playableRoutine, isEmpty);
      expect(t.dot, isFalse);
    });

    testWidgets('on an alto the row says so, and doesn\'t open', (tester) async {
      final (a, _) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a,
          horn: () => Horn.alto);
      var opened = 0;
      await tester.pumpWidget(MaterialApp(
          home: TrainScreen(
              train: TrainContext(
                  frames: const Stream.empty(),
                  cal: SlideCalibration(),
                  training: t,
                  account: a,
                  horn: Horn.alto),
              onDrill: (d, {required kept}) => opened++)));
      expect(find.text('Not on alto'), findsWidgets);
      // The list builds its rows as they scroll in.
      await tester.scrollUntilVisible(
          find.byKey(const Key('drill-alternateUniverse')), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const Key('drill-alternateUniverse')));
      expect(opened, 0);
    });

    test('taken out of the routine: nothing to play, no dot', () async {
      final (a, _) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a);
      for (final d in TrainDrill.values) {
        await t.setInRoutine(d, false);
      }
      expect(t.dot, isFalse);
    });
  });
}
