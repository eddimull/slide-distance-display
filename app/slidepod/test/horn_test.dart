import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/flash_card_game.dart';
import 'package:slidepod/flash_card_screen.dart';
import 'package:slidepod/learn_screen.dart';
import 'package:slidepod/live_position.dart';
import 'package:slidepod/live_view.dart';
import 'package:slidepod/slide_calibration.dart';
import 'package:slidepod/trombone_chart.dart';

double hz(int midi) => 440.0 * math.pow(2, (midi - 69) / 12);

void main() {
  group('horns', () {
    test('kinds match the account\'s instruments', () {
      expect(Horn.ofKind('tenor_f'), Horn.tenorF);
      expect(Horn.ofKind('alto'), Horn.alto);
      expect(Horn.ofKind('other'), isNull);
    });

    test('alto: E♭3, B♭3, E♭4 in 1st; A2 in 7th', () {
      expect(TromboneChart.noteName(Horn.alto.midiAt(2, 1)), 'Eb3');
      expect(TromboneChart.noteName(Horn.alto.midiAt(3, 1)), 'Bb3');
      expect(TromboneChart.noteName(Horn.alto.midiAt(4, 1)), 'Eb4');
      expect(TromboneChart.noteName(Horn.alto.midiAt(2, 7)), 'A2');
      expect(Horn.alto.f0, closeTo(77.78, 0.01));
    });

    test('trigger positions sit further apart than open ones', () {
      expect(Tubing.f.slideSemis(1), 0);
      expect(Tubing.f.slideSemis(2), closeTo(1.32, 0.01));
      expect(Tubing.f.slideSemis(6), closeTo(6.40, 0.01)); // C2, past 7th
      expect(Tubing.f.positions, 6);
      expect(Tubing.gb.positions, 6);
      expect(Tubing.both.positions, 5);
      // T6 on the F side plays C2; both valves in 5th, B♭1.
      expect(TromboneChart.noteName(Horn.bass.midiAt(2, 6, Tubing.f)), 'C2');
      expect(TromboneChart.noteName(Horn.bass.midiAt(2, 5, Tubing.both)), 'Bb1');
      expect(const Spot(12).label, 'T2');
      expect(Spot.of(Tubing.gb, 3).code, 23);
      expect(const Spot(12).nearest, 2);
    });

    test('the pitch says the trigger is down', () {
      // C3 with the slide in 1st: only the F trigger gives it there.
      final t = Horn.tenorF.resolve(hz(48), 0.1)!;
      expect(t.tubing, Tubing.f);
      expect(t.partial, 3);
      // The same note with the slide in 6th is open.
      expect(Horn.tenorF.resolve(hz(48), 5.0)!.tubing, Tubing.open);
      // A tenor without a trigger has nothing for C3 in 1st.
      expect(Horn.tenor.resolve(hz(48), 0.1), isNull);
      // F3 in 1st, open or with the trigger: taken as open.
      expect(Horn.tenorF.resolve(hz(53), 0.0)!.tubing, Tubing.open);
      // C2 with the trigger is played nearly off the end (about 7, not the
      // ideal 6.4): still T6.
      final c2 = Horn.tenorF.resolve(hz(36), 7.1)!;
      expect((c2.tubing, c2.partial), (Tubing.f, 2));
      final live = LivePosition(horn: Horn.tenorF);
      live.update(7.1, freq: hz(36));
      expect(live.spot, const Spot(16));
      expect(const Spot(16).contains(7.6, 0.6), isTrue);
      expect(const Spot(16).contains(5.7, 0.6), isFalse);
      // E3 in open 7th stays open, though T6 reaches that far.
      expect(Horn.tenorF.resolve(hz(52), 6.0)!.tubing, Tubing.open);
      final open7 = LivePosition(horn: Horn.tenorF)..update(6.0, freq: hz(52));
      expect(open7.spot, const Spot(7));
      // B1 on a bass: both valves, 4th.
      final b = Horn.bass.resolve(hz(35), Tubing.both.slideSemis(4))!;
      expect((b.tubing, b.partial), (Tubing.both, 2));
    });

    test('the calibration keeps its horn', () {
      final cal = SlideCalibration(horn: Horn.alto);
      final back = SlideCalibration()..loadJson(cal.toJson());
      expect(back.horn, Horn.alto);
      // An old one without a horn keeps the current one.
      final old = SlideCalibration(horn: Horn.bass)
        ..loadJson(cal.toJson().replaceFirst('"horn":"alto",', ''));
      expect(old.horn, Horn.bass);
    });

    test('live: a trigger note shows its T position', () {
      final live = LivePosition(horn: Horn.tenorF);
      expect(live.update(1.35, freq: hz(47)), 2); // B2 at T2
      expect(live.spot, const Spot(12));
      expect(live.update(1.35), 2); // silent: back to the open position
      expect(live.spot, const Spot(2));
      // Without a trigger the same reading is just 2nd.
      final plain = LivePosition();
      plain.update(1.35, freq: hz(47));
      expect(plain.spot, const Spot(2));
    });
  });

  group('games', () {
    test('alto games for the alto only; Trigger Zone listed for all', () {
      final alto = learnGamesFor(Horn.alto).map((g) => g.title);
      expect(alto, ['Alto Position Flash', 'Alto Note Flash', 'Alto Play the Note',
          'Trigger Zone']);
      expect(learnGamesFor(Horn.bass).map((g) => g.title),
          ['Position Flash', 'Note Flash', 'Play the Note', 'Trigger Zone']);
      final tz = learnGames.firstWhere((g) => g.title == 'Trigger Zone');
      expect(tz.playableOn(Horn.alto), isFalse);
      expect(tz.playableOn(Horn.tenor), isFalse);
      expect(tz.playableOn(Horn.tenorF), isTrue);
    });

    test('alto Note Flash answers on the alto\'s positions', () {
      final cards = altoNoteFlashLevels[0].deck().cards;
      expect([cards.first.label, cards.last.label], ['E♭3', 'E♭4']);
      // B♭3: 1st on the 3rd partial, 6th on the 4th (E♭4 in 1st).
      expect(cards.firstWhere((c) => c.label == 'B♭3').positions, {1, 6});
      expect(cards.firstWhere((c) => c.label == 'A♭3').positions, {3}); // 3rd partial
    });

    test('Trigger Zone: only the valve positions answer', () {
      final cards = triggerZoneLevels[0].deck().cards;
      expect(cards.map((c) => c.label), ['E2', 'F2', 'B2', 'C3']);
      expect(cards.firstWhere((c) => c.label == 'C3').positions, {11}); // T1, not 6th
      // The G♭ and both-valve levels need a bass.
      final tz = learnGames.firstWhere((g) => g.title == 'Trigger Zone');
      final s = triggerZoneLevels.map((l) => l.playableOn(Horn.tenorF)).toList();
      expect(s, [true, true, true, false, false]);
      expect(tz.levels.every((l) => l.playableOn(Horn.bass)), isTrue);
    });

    test('a trigger card is hit played at T2, not in open 7th', () {
      final deck = NoteDeck(
          horn: Horn.bass, tubings: const [Tubing.f], lowMidi: 47, highMidi: 47,
          maxPartial: 3);
      const rules = FlashCardRules(pitchGateCents: 25, tolerance: 0.6);
      FlashCardRound round0() => FlashCardRound(rules: rules, deck: deck)..start(0);
      // B2 in 7th, open: the right note, the wrong place.
      // Dealt with the slide in 1st, then the slide goes to [semis].
      FlashCardRound play(double semis, int until) {
        final r = round0();
        for (var t = 0; t <= until; t += 20) {
          r.update(t, t <= 3000 ? 0.0 : semis, freq: hz(47));
        }
        return r;
      }

      // B2 in 7th, open: the right note, the wrong place.
      expect(play(6.0, 3000 + 6100).results.first.hit, isFalse);
      // At T2 it counts, and logs as position 12, 1 position from 1st.
      final hit = play(1.35, 3000 + 800).results.first;
      expect(hit.position, 12);
      expect(hit.from, 1);
      expect(hit.distance, 1);
    });
  });

  testWidgets('Live: a trigger position doesn\'t move the layout',
      (tester) async {
    // Where the playing card starts, below the position and the rail.
    Future<double> cardTop(Spot? spot) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: LiveView(
        connected: true,
        status: '',
        onConnect: null,
        reading: LiveReading(
            position: 1 / 6, at: 2, spot: spot, horn: Horn.tenorF, freq: hz(47)),
        detail: false,
        micActive: true,
        isMock: false,
        onMicToggle: () {},
        onPractice: null,
        onHidePractice: () {},
        calibrated: true,
        upperLearned: 0,
        onCalibrate: () {},
        positionHistory: const [],
        pitchHistory: const [],
      ))));
      return tester.getTopLeft(find.text('PLAYING')).dy;
    }

    final open = await cardTop(null);
    expect(find.text('2'), findsWidgets);
    final trigger = await cardTop(const Spot(12));
    expect(find.text('T2'), findsOneWidget);
    expect(trigger, open);
  });

  test('the right note played the wrong way gets a hint', () {
    const rules = FlashCardRules(pitchGateCents: 25, tolerance: 0.6);
    // Dealt from 1st; the slide goes to [semis] playing the card's note.
    FlashCardRound play(FlashDeck deck, Horn horn, double semis, int midi) {
      final r = FlashCardRound(rules: rules, deck: deck, horn: horn)..start(0);
      for (var t = 0; t <= 3500; t += 20) {
        r.update(t, t <= 3000 ? 0.0 : semis, freq: hz(midi));
      }
      return r;
    }

    // Trigger Zone: B2 in open 7th.
    final tz = NoteDeck(
        horn: Horn.bass, tubings: const [Tubing.f], lowMidi: 47, highMidi: 47,
        maxPartial: 3);
    expect(play(tz, Horn.tenorF, 6.0, 47).hint, TriggerHint.useTrigger);
    // At T2 it's answered: no hint.
    final ok = play(tz, Horn.tenorF, 1.35, 47);
    expect(ok.hint, isNull);
    // Play the Note: C3 with the trigger in 1st, not open 6th.
    final open = NoteDeck(lowMidi: 48, highMidi: 48, maxPartial: 4);
    final r = FlashCardRound(rules: rules, deck: open, horn: Horn.tenorF)..start(0);
    for (var t = 0; t <= 3500; t += 20) {
      r.update(t, t <= 3000 ? 3.0 : 0.0, freq: t <= 3000 ? null : hz(48));
    }
    expect(r.hint, TriggerHint.noTrigger);
    // A horn without a trigger can't be using one.
    final plain = FlashCardRound(rules: rules, deck: open)..start(0);
    for (var t = 0; t <= 3500; t += 20) {
      plain.update(t, t <= 3000 ? 3.0 : 0.0, freq: t <= 3000 ? null : hz(48));
    }
    expect(plain.hint, isNull);
  });

  test('C2 in tune with the trigger counts at T6, however the sensor jumps', () {
    const rules = FlashCardRules(pitchGateCents: 25, tolerance: 0.6);
    final deck = NoteDeck(
        horn: Horn.bass, tubings: const [Tubing.f], lowMidi: 36, highMidi: 36,
        maxPartial: 2);
    final r = FlashCardRound(rules: rules, deck: deck, horn: Horn.tenorF)..start(0);
    final rng = math.Random(3);
    for (var t = 0; t <= 4000 && r.results.isEmpty; t += 20) {
      // Far out: no reading half the time, the rest anywhere from 4.5 to 7.
      final semis = t <= 3000 ? 3.0 : (rng.nextBool() ? null : 4.5 + rng.nextDouble() * 2.5);
      r.update(t, semis, freq: t <= 3000 ? null : hz(36));
    }
    final hit = r.results.first;
    expect(hit.position, 16);
    expect(hit.ms, lessThan(200));
    expect(Horn.tenorF.placeByPitch(36), const Spot(16));
    // On a bass C2 is T6 or both valves in 3rd: the reading picks.
    expect(Horn.bass.placeByPitch(36), isNull);
    expect(Horn.bass.placeByPitch(36, near: 6.8), const Spot(16));
    // Live too.
    final live = LivePosition(horn: Horn.tenorF)..update(4.6, freq: hz(36));
    expect(live.spot, const Spot(16));
  });

  test('G2 in T6 counts with a jumpy sensor, and open 4th still warns', () {
    const rules = FlashCardRules(pitchGateCents: 25, tolerance: 0.6);
    final deck = NoteDeck(
        horn: Horn.bass, tubings: const [Tubing.f], lowMidi: 43, highMidi: 43,
        maxPartial: 3);
    FlashCardRound play(double? Function(math.Random) reading) {
      final r = FlashCardRound(rules: rules, deck: deck, horn: Horn.tenorF)..start(0);
      final rng = math.Random(5);
      for (var t = 0; t <= 4500 && r.results.isEmpty; t += 20) {
        r.update(t, t <= 3000 ? 1.0 : reading(rng), freq: t <= 3000 ? null : hz(43));
      }
      return r;
    }

    // Far out: nothing half the time, else anywhere from 4.3 to 7.
    final far = play((rng) => rng.nextBool() ? null : 4.3 + rng.nextDouble() * 2.7);
    expect(far.results.single.position, 16);
    // Open 4th, read steadily: not a hit, and told to use the trigger.
    final open = play((rng) => 3.0 + (rng.nextDouble() - 0.5) * 0.2);
    expect(open.results, isEmpty);
    expect(open.hint, TriggerHint.useTrigger);
    // Live: T6 while far, 4th when it reads 4th.
    final live = LivePosition(horn: Horn.tenorF);
    live.update(6.0, freq: hz(43), blind: true);
    expect(live.spot, const Spot(16));
    final live4 = LivePosition(horn: Horn.tenorF)..update(3.0, freq: hz(43));
    expect(live4.spot, const Spot(4));
  });

  group('review fixes', () {
    const rules = FlashCardRules(pitchGateCents: 25, tolerance: 0.6);
    FlashCardRound round(NoteDeck deck, Horn horn) =>
        FlashCardRound(rules: rules, deck: deck, horn: horn)..start(0);
    void hold(FlashCardRound r, double semis, int midi, {int from = 0, int to = 4500}) {
      for (var t = from; t <= to && r.results.isEmpty; t += 20) {
        r.update(t, t <= 3000 ? 5.0 : semis, freq: t <= 3000 ? null : hz(midi));
      }
    }

    test('E3: open 2nd and T2 are told apart by the slide', () {
      final deck = NoteDeck(
          horn: Horn.bass, tubings: const [Tubing.f], lowMidi: 52, highMidi: 52,
          maxPartial: 4);
      expect(deck.cards.single.positions, {12});
      final open = round(deck, Horn.tenorF);
      hold(open, 1.0, 52);
      expect(open.results, isEmpty);
      expect(open.hint, TriggerHint.useTrigger);
      final t2 = round(deck, Horn.tenorF);
      hold(t2, 1.4, 52);
      expect(t2.results.single.position, 12);

      // Play the Note on a tenor with F: E3 at T2 isn't open 2nd.
      final plain = NoteDeck(lowMidi: 52, highMidi: 52);
      final wrong = round(plain, Horn.tenorF);
      hold(wrong, 1.4, 52);
      expect(wrong.results, isEmpty);
      expect(wrong.hint, TriggerHint.noTrigger);

      // Live too.
      expect((LivePosition(horn: Horn.tenorF)..update(1.4, freq: hz(52))).spot,
          const Spot(12));
      expect((LivePosition(horn: Horn.tenorF)..update(1.0, freq: hz(52))).spot,
          const Spot(2));
    });

    test('F3 in T1 and G2 in TT3 aren\'t dealt: they look like open', () {
      expect(NoteDeck(horn: Horn.bass, tubings: const [Tubing.f], lowMidi: 53,
              highMidi: 53, maxPartial: 4).cards, isEmpty);
      expect(NoteDeck(horn: Horn.bass, tubings: const [Tubing.both], lowMidi: 43,
              highMidi: 43, maxPartial: 3).cards, isEmpty);
    });

    test('back in from T6 to open 4th, G2 reads open 4th straight away', () {
      final deck = NoteDeck(lowMidi: 43, highMidi: 43, maxPartial: 3);
      final r = round(deck, Horn.tenorF);
      // Far out (blind), then in to 4th: the hold starts on arrival.
      for (var t = 0; t <= 3200; t += 20) {
        r.update(t, t <= 3000 ? 5.0 : null, freq: t <= 3000 ? null : hz(43));
      }
      hold(r, 3.0, 43, from: 3220);
      expect(r.results.single.position, 4);
      expect(r.results.single.ms, lessThan(400));

      final live = LivePosition(horn: Horn.tenorF)
        ..update(6.0, freq: hz(43), blind: true);
      expect(live.spot, const Spot(16));
      live.update(3.0, freq: hz(43));
      expect(live.spot, const Spot(4));
    });

    test('resolve: a match out of reach doesn\'t hide one in reach', () {
      final f3 = 440.0 * math.pow(2, (53 - 69) / 12);
      final h = Horn.tenorF.resolve(f3, -0.99);
      expect(h?.tubing, Tubing.f);
    });

    test('lip cents on a valve count the longer horn', () {
      expect(SlideCalibration.travelCents(Tubing.open, 0, 1), closeTo(100, 1e-9));
      // T5 to one semitone further: less than a semitone of pitch.
      final t5 = Spot.of(Tubing.f, 5).semis;
      expect(SlideCalibration.travelCents(Tubing.f, t5, t5 + 1), lessThan(85));
    });
  });
}
