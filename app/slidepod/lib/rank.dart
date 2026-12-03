import 'package:flutter/material.dart';

import 'flash_card_screen.dart';
import 'high_scores.dart';
import 'learn_screen.dart';
import 'slide_calibration.dart';
import 'take_style.dart';

/// The seats a player moves up through, by levels passed.
enum Seat {
  subList('Sub List', 'Sub List'),
  third('Third chair', 'Third'),
  second('Second chair', 'Second'),
  principal('Principal', 'Principal');

  final String label, short;
  const Seat(this.label, this.short);
}

/// Where a player sits: levels passed (at [levelUpScore]) in the games that
/// count for their horn, out of how many there are.
class SeatStanding {
  final int passed, total;
  const SeatStanding(this.passed, this.total);

  /// Levels passed for each seat: Third chair at 4, Second at 8, Principal
  /// at every one.
  int atLeast(Seat s) => switch (s) {
        Seat.subList => 0,
        Seat.third => 4,
        Seat.second => 8,
        Seat.principal => total,
      };

  Seat get seat =>
      Seat.values.lastWhere((s) => passed >= atLeast(s), orElse: () => Seat.subList);

  /// The seat after this one; null at Principal.
  Seat? get next => seat == Seat.principal ? null : Seat.values[seat.index + 1];

  /// Levels still to pass for [next].
  int get toNext => next == null ? 0 : atLeast(next!) - passed;

  /// 0–1 of the way from this seat to the next (1 at Principal).
  double get progress {
    final n = next;
    if (n == null) return 1;
    final from = atLeast(seat), to = atLeast(n);
    return to <= from ? 1 : (passed - from) / (to - from);
  }
}

/// Whether [level] is passed: scored [levelUpScore] in it.
bool passed(HighScores s, FlashGameSpec level) =>
    (s.best(level.id)?.score ?? 0) >= levelUpScore;

/// The player's standing on [horn]: the games listed for it that count for
/// rank (not Trigger Zone), the levels it can play.
SeatStanding standingFor(HighScores s, Horn horn) {
  var n = 0, total = 0;
  for (final g in learnGamesFor(horn)) {
    if (!g.countsForRank) continue;
    for (final l in g.levels) {
      if (!l.playableOn(horn)) continue;
      total++;
      if (passed(s, l)) n++;
    }
  }
  return SeatStanding(n, total);
}

/// The four seats in a row, the ones reached filled, the current ringed.
class SeatLadder extends StatelessWidget {
  final SeatStanding standing;

  /// The current seat's colour.
  final Color color;
  const SeatLadder(this.standing, {super.key, this.color = TakeStyle.accent});

  @override
  Widget build(BuildContext context) {
    final at = standing.seat.index;
    return Semantics(
      label: 'Seat: ${standing.seat.label}',
      child: ExcludeSemantics(
        child: Row(
          children: [
            for (final s in Seat.values)
              Expanded(
                child: Column(
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: s.index < at
                            ? TakeStyle.good
                            : s.index == at
                                ? color
                                : null,
                        border: s.index > at
                            ? Border.all(color: TakeStyle.line, width: 2)
                            : null,
                        boxShadow: s.index == at
                            ? [BoxShadow(color: color.withValues(alpha: 0.3), spreadRadius: 4)]
                            : null,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(s.short,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: s.index == at ? FontWeight.w600 : FontWeight.w400,
                            color: s.index == at ? TakeStyle.text : TakeStyle.muted)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
