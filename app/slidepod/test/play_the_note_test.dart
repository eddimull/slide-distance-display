import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slidepod/flash_card_game.dart';
import 'package:slidepod/flash_card_screen.dart';
import 'package:slidepod/gliss_take.dart';
import 'package:slidepod/high_scores.dart';
import 'package:slidepod/note_diagnosis.dart';
import 'package:slidepod/slide_calibration.dart';

/// A deck of one note, for pinning a card.
class OnlyDeck extends FlashDeck {
  final String label;
  OnlyDeck(this.label);
  @override
  List<FlashCard> get cards =>
      [NoteDeck().cards.firstWhere((c) => c.label == label)];
  @override
  FlashCard deal(int from, FlashCard? last, math.Random rng,
          {bool Function(FlashCard)? answered}) =>
      cards.single;
}

/// Two notes, dealt by the base deck's rules.
class _TwoCards extends FlashDeck {
  final String a, b;
  _TwoCards(this.a, this.b);
  @override
  List<FlashCard> get cards => [
        for (final c in NoteDeck(maxPartial: 8, highMidi: 70).cards)
          if (c.label == a || c.label == b) c
      ];
}

double hz(FlashCard c, double cents) => c.freq * math.pow(2, cents / 1200);

void main() {
  final rules = playTheNote.rules;

  group('Play the Note round', () {
    late FlashCardRound round;
    late FlashCard card;
    var now = 0;

    /// Run [ms] of readings with the slide at [pos] (1–7, null = blind)
    /// and the pitch [cents] off the card's note (null = silence).
    void play(int ms, num? pos, double? cents) {
      final end = now + ms;
      while (now < end) {
        now += 20;
        round.update(now, pos == null ? null : pos - 1.0,
            freq: cents == null ? null : hz(card, cents));
      }
    }

    setUp(() {
      now = 0;
      round = FlashCardRound(rules: rules, deck: OnlyDeck('D3'));
      round.start(0);
      play(rules.countdownMs + 20, 1, null);
      expect(round.phase, FlashPhase.card);
      card = round.card!; // D3: 4th only
    });

    test('the slide alone isn\'t enough: it has to sound', () {
      play(1000, 4, null);
      expect(round.phase, FlashPhase.card);
      expect(round.heardCents, isNull);
      play(400, 4, 3);
      expect(round.phase, FlashPhase.feedback);
      final r = round.results.single;
      expect(r.position, 4);
      expect(r.cents, closeTo(3, 0.5));
      expect(r.inTune, isTrue);
      expect(r.bonus, rules.inTuneBonus);
      expect(r.points, (r.base + r.bonus) * r.multiplier);
    });

    test('played in tune, the slide counts within ±0.6 of the position', () {
      // Where this horn plays D3 in tune, a little out from the chart's 4th
      // (E3 and E4 sat at 2.4 on a test horn and ±0.3 turned them away).
      void at(int ms, double position) {
        final end = now + ms;
        while (now < end) {
          now += 20;
          round.update(now, position - 1, freq: hz(card, 0));
        }
      }
      at(400, 4.7); // past ±0.6: not there
      expect(round.phase, FlashPhase.card);
      at(400, 4.45);
      expect(round.phase, FlashPhase.feedback);
      expect(round.results.single.position, 4);
    });

    test('the note alone isn\'t enough: the slide has to be there', () {
      play(1000, 1, 0); // lipped from 1st? still not in a position for D3
      expect(round.phase, FlashPhase.card);
    });

    test('within ±25¢ counts without the bonus; past it, no', () {
      play(400, 4, 40);
      expect(round.phase, FlashPhase.card);
      play(400, 4, -18);
      final r = round.results.single;
      expect(r.cents, closeTo(-18, 0.5));
      expect(r.inTune, isFalse);
      expect(r.bonus, 0);
    });

    test('an octave off, or a breath, longer than a blip breaks the hold', () {
      play(200, 4, 0);
      play(200, 4, 1200); // D4: wrong note
      play(200, 4, 0);
      play(200, 4, null); // a breath
      play(200, 4, 0);
      expect(round.phase, FlashPhase.card);
      play(200, 4, 0);
      expect(round.phase, FlashPhase.feedback);
    });

    test('a pitch blip on a steady note doesn\'t break the hold', () {
      // What the pod hears on a held note: a reading an octave up, one a
      // few cents past the gate, one with nothing.
      play(100, 4, 0);
      play(100, 4, 1200);
      play(40, 4, 0);
      play(20, 4, 27);
      play(40, 4, 0);
      play(40, 4, null);
      expect(round.phase, FlashPhase.card);
      play(20, 4, 0); // 340 ms on: it finishes on an in-tune reading
      expect(round.phase, FlashPhase.feedback);
      // The blips aren't in the hold's pitch.
      expect(round.results.single.cents, closeTo(0, 0.5));
    });

    test('a hold doesn\'t finish on a blip', () {
      play(240, 4, 0);
      play(120, 4, 1200);
      expect(round.phase, FlashPhase.card);
      play(20, 4, 0);
      expect(round.phase, FlashPhase.feedback);
    });

    test('far-out sensor jumps just outside the window don\'t break an in-tune hold', () {
      // A B2 held in tune in 7th, 2026-12-09: the reading kept dipping a
      // little below the window. Here D3's 4th (window 3.4–4.6), dipping to
      // 3.25 and 3.15 between readings in it.
      play(100, 4, 0);
      play(60, 3.25, 0);
      play(80, 4, 0);
      play(60, 3.15, 0);
      expect(round.phase, FlashPhase.card);
      play(20, 4, 0); // 320 ms on, back in the window
      expect(round.phase, FlashPhase.feedback);
    });

    test('a slide dip breaks the hold if long, far, out of tune or last', () {
      // Longer than slideDipMs.
      play(100, 4, 0);
      play(300, 3.25, 0);
      play(200, 4, 0);
      expect(round.phase, FlashPhase.card);
      // Further than slideDipSemis out.
      play(100, 4, 0);
      play(40, 2.95, 0);
      play(200, 4, 0);
      expect(round.phase, FlashPhase.card);
      // Out of tune while out (pitchGapMs would carry it in the window).
      play(100, 4, 0);
      play(40, 3.25, 40);
      play(200, 4, 0);
      expect(round.phase, FlashPhase.card);
      // It doesn't finish on a dip.
      play(100, 4, 0);
      play(240, 3.25, 0);
      expect(round.phase, FlashPhase.card);
      play(20, 4, 0);
      expect(round.phase, FlashPhase.feedback);
    });

    test('blind gaps between dips don\'t stretch slideDipMs', () {
      // Neither a blind reading nor a dip sees the slide in the window,
      // so they can't carry the hold past slideDipMs between them.
      play(100, 4, 0);
      for (var i = 0; i < 3; i++) {
        play(60, null, 0);
        play(40, 3.25, 0);
      }
      play(20, 4, 0);
      expect(round.phase, FlashPhase.card);
    });

    test('par allows time to start the note', () {
      expect(rules.parMs(3), 1300);
      expect(rules.parMs(0), 1000);
    });
  });

  testWidgets('Play the Note: mic on at start, meter, in-tune results',
      (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final scores = await HighScores.open();
    final cal = SlideCalibration();
    final frames = StreamController<CalFrame>.broadcast();
    var now = 0;
    var micOn = 0;
    await tester.pumpWidget(MaterialApp(
      home: FlashCardScreen(
          frames: frames.stream,
          cal: cal,
          scores: scores,
          spec: playTheNote,
          ensureMic: () async => micOn++,
          clock: () => now),
    ));
    expect(find.text('LEVEL 1 · ONE OCTAVE'), findsOneWidget);
    expect(find.textContaining('within ±25¢'), findsOneWidget);

    Future<void> send(double semis, double? freq) async {
      frames.add((t: DateTime.now(), mm: mmAtSemis(cal, semis), freq: freq, freqT: null, level: null));
      await tester.pump();
    }

    final deck = NoteDeck();
    FlashCard shown() => deck.cards.firstWhere((c) => tester
        .widgetList<Text>(find.byType(Text))
        .any((t) => t.style?.fontSize == 30 && t.data == c.label));

    await send(0, null);
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(micOn, 1);
    now += 3100;
    await send(0, null);
    expect(find.text('Listening…'), findsOneWidget);

    bool done() => find.text('Play again').evaluate().isNotEmpty;
    var n = 0;
    while (!done() && n++ < 60) {
      final c = shown();
      final p = c.positions.first;
      now += 300;
      await send(p - 1.0, hz(c, n.isEven ? 4 : 18)); // every other in tune
      now += 320;
      await send(p - 1.0, hz(c, n.isEven ? 4 : 18));
      now += 520;
      await send(p - 1.0, null);
    }
    await tester.pump();
    expect(done(), isTrue);
    await tester.tap(find.text('In tune and combo'));
    await tester.pumpAndSettle();
    expect(find.text('In tune (±10¢)'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Each card'));
    await tester.pumpAndSettle();
    expect(find.text('+4¢'), findsWidgets); // on the cards
    expect(scores.best(playTheNote.id), isNotNull);
    await frames.close();
  });

  group('windows centred on the calibrated horn', () {
    // A horn that plays sharp with the slide closed: in tune, E♭4 (6th
    // partial in 3rd) sits 0.6 further out than the chart, the rest 0.3.
    double centre(Spot spot, int? midi) =>
        spot.semis + (midi == 63 ? 0.6 : 0.3);

    FlashCardRound roundFor(String label, {bool calibrated = true}) {
      final r = FlashCardRound(
          rules: rules,
          deck: OnlyDeck(label),
          centre: calibrated ? centre : null)
        ..start(0);
      r.update(rules.countdownMs + 20, 0, freq: null);
      expect(r.phase, FlashPhase.card);
      return r;
    }

    void hold(FlashCardRound r, double semis, {int from = 4000}) {
      for (var t = from; t <= from + 400; t += 20) {
        r.update(t, semis, freq: hz(r.card!, 0));
      }
    }

    test('E♭4 (3rd, 6th partial) played in tune at 2.65 counts', () {
      final r = roundFor('E♭4');
      hold(r, 2.65);
      expect(r.phase, FlashPhase.feedback);
      expect(r.results.single.position, 3);
    });

    test('uncalibrated, the chart window still turns 2.65 away', () {
      final r = roundFor('E♭4', calibrated: false);
      hold(r, 2.65);
      expect(r.phase, FlashPhase.card);
    });

    test('the window moves, it doesn\'t widen: at the chart\'s 2.0 minus 0.6 it\'s out', () {
      // E♭4's window here is 2.6 ± 0.6: 1.9 is outside it (inside the
      // chart's 1.4–2.6).
      final r = roundFor('E♭4');
      hold(r, 1.9);
      expect(r.phase, FlashPhase.card);
    });

    test('position cards (no note) use the horn\'s overall tuning', () {
      final r = FlashCardRound(
          rules: const FlashCardRules(tolerance: 0.6),
          deck: PositionDeck(maxPosition: 4),
          rng: math.Random(1),
          centre: centre)
        ..start(0);
      r.update(3020, 0);
      final p = r.card!.positions.single;
      // The window is 0.3 out (partials 2–4 all +0.3) ± 0.6: 0.4 in from
      // the chart's position is outside it (though inside the chart's);
      // 0.3 out is in.
      for (var t = 3040; t <= 3500; t += 20) {
        r.update(t, p - 1 - 0.4);
      }
      expect(r.phase, FlashPhase.card);
      for (var t = 3520; t <= 4000; t += 20) {
        r.update(t, p - 1 + 0.3);
      }
      expect(r.phase, FlashPhase.feedback);
    });

    test('a card whose window the slide is already in isn\'t dealt', () {
      // At 2.65, E♭4's window here (3rd, 2.0–3.2) already has the slide,
      // though the chart's 3rd (1.4–2.6) doesn't: it would count without
      // moving. Of E♭4 and B♭3 (1st), only B♭3 may come up.
      final deck = _TwoCards('E♭4', 'B♭3');
      for (var seed = 0; seed < 40; seed++) {
        final r = FlashCardRound(
            rules: rules, deck: deck, rng: math.Random(seed), centre: centre)
          ..start(0);
        r.update(1000, 2.65);
        r.update(rules.countdownMs + 20, 2.65);
        expect(r.card!.label, 'B♭3', reason: 'seed $seed');
      }
    });
  });
}
