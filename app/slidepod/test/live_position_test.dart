import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/flash_card_game.dart';
import 'package:slidepod/flash_card_screen.dart';
import 'package:slidepod/live_position.dart';
import 'package:slidepod/trombone_chart.dart';

/// The 4th partial in [position], in tune.
double inTune(int position) =>
    TromboneChart.notesAt(position).firstWhere((n) => n.partial == 4).freq;

double hz(int m) => 440.0 * math.pow(2, (m - 69) / 12);

void main() {
  group('live position', () {
    test('silent: stays put within ±0.6, then moves', () {
      final live = LivePosition();
      expect(live.update(2.0), 3);
      expect(live.update(2.55), 3); // past halfway, still 3rd
      expect(live.update(2.59), 3);
      expect(live.update(2.65), 4); // more than 0.6 out
      expect(live.update(2.45), 4); // and back in, 4th holds too
      expect(live.update(2.35), 3);
    });

    test('an in-tune 3rd at 2.55 reads 3rd, not a sharp 4th', () {
      final live = LivePosition();
      // Coming in from 4th, where rounding alone would keep it 4th.
      expect(live.update(3.0), 4);
      expect(live.update(2.55, freq: inTune(3)), 3);
      // And the 4th's own note there reads 4th.
      expect(live.update(2.55, freq: inTune(4)), 4);
    });

    test('a note never pulls it more than 0.6 away', () {
      final live = LivePosition();
      expect(live.update(2.0, freq: inTune(5)), 3);
    });

    test('a horn that plays the 6th partial sharp: E♭4 in 3rd reads 3rd', () {
      // One horn, 2026-12-09: partials 2–4 about +0.35, the 6th +0.63, so
      // an in-tune E♭4 in 3rd is at 2.63 and D4 in 4th at 3.63.
      double off(int? midi) => switch (midi) {
        null => 0.35,
        final m => (m == 63 || m == 62 || m == 65) ? 0.63 : 0.35,
      };
      LivePosition live() =>
          LivePosition(centre: (s, midi) => s.semis + off(midi));
      double hz(int m) => 440.0 * math.pow(2, (m - 69) / 12);
      expect(live().update(2.63, freq: hz(63)), 3); // E♭4
      expect(live().update(3.63, freq: hz(62)), 4); // D4
      expect(live().update(0.63, freq: hz(65)), 1); // F4
      // B3 in 7th (6th partial) is past 6: at 6.63 it's 7th, 20¢ sharp
      // too, not 6th's C4 played flat (the app doesn't cap the slide at 6
      // for Live).
      final b3 = hz(59) * math.pow(2, 20 / 1200);
      double off6(int? m) => m == 59 || m == 60 ? 0.63 : off(m);
      LivePosition sharp6() =>
          LivePosition(centre: (s, midi) => s.semis + off6(midi));
      expect(sharp6().update(6.5, freq: b3), 7);
      // Capped at 6 it would read 6th.
      expect(sharp6().update(6.0, freq: b3), 6);
      // Without the calibration: the chart's 4th and 5th.
      expect(LivePosition().update(2.63, freq: hz(63)), 4);
      // Silent, by the horn's overall tuning: 2.63 is still 3rd.
      expect((live()..update(2.0)).update(2.63), 3);
      expect(live().update(2.8), 3);
    });

    test('a fresh calibrated open reading beats the far history', () {
      // Back in from T3 to 1st on a horn that plays 0.63 sharp: B♭2 at
      // 0.63 is open 1st, though the chart's own 1st window misses it.
      final live = LivePosition(horn: Horn.tenorF, centre: (s, m) => s.semis + 0.63);
      live.update(2.6);
      live.update(0.63, freq: hz(46));
      expect(live.spot, const Spot(1));
    });

    test('open and valve spots are each judged by their own centre', () {
      // A2 on a bass: open 2nd (2nd partial, +0.35 here, so at 1.35) or
      // TT1 (3rd partial, +0.2). At 0.68 it's TT1: open 2nd's calibrated
      // window doesn't reach.
      final live = LivePosition(
          horn: Horn.bass,
          centre: (s, m) => s.semis + (s.tubing == Tubing.open ? 0.35 : 0.2));
      live.update(0.68, freq: hz(45));
      expect(live.spot, const Spot(31));
    });

    test('reset forgets the held position', () {
      final live = LivePosition()..update(2.55);
      live.reset();
      expect(live.update(2.55), 4);
    });
  });

  test('Note Flash: within ±0.6 too', () {
    expect(noteFlash.rulesVersion, 4);
    expect(noteFlash.rules.tolerance, 0.6);
  });

  test('Position Flash: within ±0.6 counts (7th landed at 5.45)', () {
    expect(positionFlash.rulesVersion, 4);
    expect(positionFlash.rules.tolerance, 0.6);
    final round = FlashCardRound(rules: positionFlash.rules, deck: _Seventh());
    var now = 0;
    round.start(now);
    while (round.phase != FlashPhase.card) {
      round.update(now += 20, 0);
    }
    final shown = now;
    while (round.phase == FlashPhase.card) {
      round.update(now += 20, 5.45);
    }
    expect(round.results.single.hit, isTrue);
    expect(round.results.single.ms, 20);
    expect(now - shown, greaterThanOrEqualTo(positionFlash.rules.holdMs));
  });
}

class _Seventh extends FlashDeck {
  @override
  List<FlashCard> get cards => [
    const FlashCard(id: 'p7', label: '7', positions: {7}),
  ];
  @override
  FlashCard deal(
    int from,
    FlashCard? last,
    math.Random rng, {
    bool Function(FlashCard)? answered,
  }) => cards.single;
}
