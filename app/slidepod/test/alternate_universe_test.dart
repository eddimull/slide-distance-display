import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slidepod/flash_card_game.dart';
import 'package:slidepod/flash_card_screen.dart';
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
      expect(t.playableRoutine, [TrainDrill.alternateUniverse]);
      expect(t.dot, isTrue);
      await t.markDoneToday();
      expect(t.dot, isFalse);
    });

    test('taken out of the routine: nothing to play, no dot', () async {
      final (a, _) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a);
      await t.setInRoutine(TrainDrill.alternateUniverse, false);
      expect(t.dot, isFalse);
    });
  });
}
