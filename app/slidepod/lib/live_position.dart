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
  static const tolerance = positionHold;

  /// The horn: on one with valves, a note the open horn doesn't give
  /// where the slide is, but a valve does, shows that valve's position
  /// ("T2"): the trigger is told by the pitch.
  Horn horn;

  /// Where the calibrated horn plays [midi] in tune at [spot] (open-horn
  /// semitones; [SlideCalibration.expectedSemis]), as the games centre
  /// their windows (see [FlashCardRound.centre]); [midi] null for the
  /// position itself (the horn's overall tuning). Positions are judged
  /// against there, not the chart: a horn whose 6th partial plays 63¢
  /// sharp plays an in-tune E♭4 in 3rd at 2.65, nearer the chart's 4th.
  /// Null: the chart.
  double Function(Spot spot, int? midi)? centre;

  LivePosition({this.horn = Horn.tenor, this.centre});

  /// How far out of the chart [centre] puts [midi] at [s].
  double _shift(Spot s, int? midi) =>
      centre == null ? 0 : centre!(s, midi) - s.semis;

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
    // Silent: by the horn's overall tuning (its 1st, taken as the shift
    // for every position).
    _held = holdPosition(_held, semis - _shift(const Spot(1), null));
    _valve = null;
    if (freq != null && freq > 30) {
      // A note only one place gives, in tune: it's there (far out the
      // reading jumps, and C2 with the trigger is T6 whatever it says).
      final midi = (69 + 12 * math.log(freq / 440) / math.ln2).round();
      final cents = 1200 * math.log(freq / TromboneChart.frequency(midi)) / math.ln2;
      // A fresh reading in an open spot's calibrated window for the note
      // says it's there, before the pitch can pin a valve: back in from
      // T3 to a sharp horn's 1st for B♭2, the history still says far out.
      final freshOpen = !blind &&
          horn.spots.any((s) =>
              s.tubing == Tubing.open &&
              horn.plays(s, midi) &&
              s.contains(semis - _shift(s, midi), tolerance));
      if (cents.abs() <= pinnedCents && !freshOpen) {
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
        final (note, c) = TromboneChart.closestAtSpot(s, freq, horn: horn);
        if (note.partial < 2 || c.abs() >= 100) continue;
        if (!Horn.valveNote(s.tubing, note.midi)) continue;
        if (!Horn.valvePartial(s.tubing, note.partial)) continue;
        final shift = _shift(s, note.midi);
        if (!s.contains(semis - shift, tolerance)) continue;
        final score = c.abs() + (s.tubing == Tubing.open ? 0 : openBiasCents);
        if (bestScore == null || score < bestScore) {
          best = s;
          bestMidi = note.midi;
          bestScore = score;
        }
      }
      // The same note open and on a valve (E3: open 2nd and T2) sounds
      // the same: the slide says which (each spot judged by its own
      // calibrated centre for the note).
      if (best != null && horn.hasValves) {
        final m = bestMidi!;
        best = horn.spotFor(m, semis, tolerance, shift: (s) => _shift(s, m)) ?? best;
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
