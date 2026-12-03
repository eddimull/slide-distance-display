import 'dart:math' as math;

import 'horn.dart';
import 'trombone_chart.dart';

/// Which position (1–7) the Live view shows for the slide.
///
/// Rounding to the nearest position flips at the halfway point (2.50
/// between 3rd and 4th), but a horn plays a note in tune where it plays
/// it, which can be ~0.4 from the chart: an in-tune 3rd at 2.55 would
/// show as a very sharp 4th. So, like the Learn games (rules version 2), a
/// position counts within [tolerance] of it:
///
/// - the shown position stays until the slide is more than [tolerance]
///   from it (so it doesn't flicker at the boundary), and
/// - while a note sounds, of the positions within [tolerance], the one
///   that note is in tune for wins (so coming in from 4th, a 3rd played
///   in tune at 2.55 shows as 3rd too).
class LivePosition {
  static const tolerance = 0.6;

  /// The horn: on one with valves, a note the open horn doesn't give
  /// where the slide is, but a valve does, shows that valve's position
  /// ("T2"): the trigger is told by the pitch.
  Horn horn;

  LivePosition({this.horn = Horn.tenor});

  /// A valve's match has to be this many cents better than the open
  /// horn's (they tie where both give the note at the same slide).
  static const double openBiasCents = 15;

  /// How close to a note the pitch has to be for it to place the slide.
  static const double pinnedCents = 35;

  int? _held;
  Spot? _valve;

  /// The position shown last; null before any reading.
  int? get position => _held;

  /// Where the note is played: the open [position], or a valve's while a
  /// note on it sounds.
  Spot? get spot => _valve ?? (_held == null ? null : Spot(_held!));

  /// [semis] is the slide's extension (0 = 1st, 6 = 7th); [freq] the pitch
  /// heard (null or ≤ 30 Hz = silence).
  ///
  /// [blind]: the sensor had no reading ([semis] is from the pitch), which
  /// happens far out. [dtSec]: time since the last update.
  int update(double semis, {double? freq, bool blind = false, double dtSec = 0.02}) {
    final far = _far.update(blind ? null : semis, dtSec);
    final held = _held;
    if (held == null || (semis - (held - 1)).abs() > tolerance) {
      _held = (1 + semis.round()).clamp(1, 7);
    }
    _valve = null;
    if (freq != null && freq > 30) {
      // A note only one place gives, in tune: it's there (far out the
      // reading jumps, and C2 with the trigger is T6 whatever it says).
      final midi = (69 + 12 * math.log(freq / 440) / math.ln2).round();
      final cents = 1200 * math.log(freq / TromboneChart.frequency(midi)) / math.ln2;
      if (cents.abs() <= pinnedCents) {
        if (horn.placeByPitch(midi, near: far, fresh: blind ? null : semis)
            case final s?) {
          _valve = s;
          _held = s.nearest;
          return _held!;
        }
      }
      Spot? best;
      int? bestMidi;
      double? bestScore;
      for (final s in horn.spots) {
        if (!s.contains(semis, tolerance)) continue;
        final (note, c) = TromboneChart.closestAtSpot(s, freq, horn: horn);
        if (note.partial < 2 || c.abs() >= 100) continue;
        if (s.tubing != Tubing.open && note.midi > Horn.triggerTop) continue;
        final score = c.abs() + (s.tubing == Tubing.open ? 0 : openBiasCents);
        if (bestScore == null || score < bestScore) {
          best = s;
          bestMidi = note.midi;
          bestScore = score;
        }
      }
      // The same note open and on a valve (E3: open 2nd and T2) sounds
      // the same: the slide says which.
      if (best != null && horn.hasValves) {
        best = horn.spotFor(bestMidi!, semis, tolerance) ?? best;
      }
      if (best != null) {
        if (best.tubing == Tubing.open) {
          _held = best.position;
        } else {
          _valve = best;
          _held = best.nearest;
        }
      }
    }
    return _held!;
  }

  final _far = FarReading();

  void reset() {
    _far.reset();
    _held = null;
    _valve = null;
  }
}
