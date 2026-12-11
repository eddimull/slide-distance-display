import 'dart:collection';
import 'dart:math' as math;

import 'slide_calibration.dart';

/// One note the drift was learned from, with what was going on around it:
/// what to correlate the drift with (the pod's temperature, how much has
/// been played lately).
typedef DriftNote = ({
  DateTime t,
  int partial,

  /// How far the note sat from the calibrated horn, drift included, before
  /// this note moved it (cents, positive = sharp).
  double residualCents,

  /// [SlideCalibration.driftCents] after the note.
  double driftCents,
});

/// Keeps [SlideCalibration.drift] up to date from normal playing: the horn
/// warming up or cooling, the tuning slide moved.
///
/// The ToF says where the slide is, so every held note says how sharp the
/// horn plays there against its calibration ([SlideCalibration.lipCents]).
/// That difference shared across notes is the drift; one note on its own is
/// as much the player's lip. So:
///
/// - Only long, steady notes with the slide still count, the middle of each
///   (no attack or release), as [UpperPartialListener] takes them, and on
///   partials 2–4, the ones the calibration measured.
/// - In 1st the slide is on its stops and where it is is certain; out on the
///   slide the ToF's own error comes in, so those notes count for less.
/// - Each note moves the drift a fraction of the way ([gain]), at most
///   [maxStep], so a few notes are needed and one lipped note does little.
/// - A note further than [maxResidual] off is a bend or a wrong partial, and
///   isn't taken. Unless [agreeing] of them in a row agree: then the horn
///   really has moved (the tuning slide was pulled), and it follows, still
///   [maxStep] at a time.
///
/// It also keeps how much has been played in the last [activeWindow]
/// ([playedSeconds]), which warms the horn as much as the room does.
class DriftTracker {
  final SlideCalibration cal;
  DriftTracker(this.cal);

  static const minNote = Duration(milliseconds: 600);

  /// A note whose middle spreads wider than this (cents) is a bend or a
  /// shaky note.
  static const double maxSpread = 20;

  /// Further than this from the calibrated horn (cents): not drift.
  static const double maxResidual = 40;

  /// This many notes past [maxResidual] in a row, within [maxSpread] of
  /// each other, are taken: the horn moved.
  static const int agreeing = 3;

  /// Fraction of a note's residual the drift moves by (1st position).
  static const double gain = 0.3;

  /// Out on the slide a note counts this much of one in 1st.
  static const double outWeight = 0.5;

  /// Most a single note moves the drift (cents).
  static const double maxStep = 8;

  /// The drift is kept within this (cents): a horn more than this off its
  /// calibration wants calibrating again.
  static const double maxDrift = 80;

  /// Slide nearer 1st than this (semitones) counts as on the stops.
  static const double firstPosition = 0.4;

  /// How far back [playedSeconds] looks.
  static const activeWindow = Duration(minutes: 5);

  int? _midi;
  DateTime? _start;
  double _sensed = 0;
  int _partial = 0;
  final _d = <double>[];
  final _outliers = <double>[];

  /// Seconds with a note sounding, per wall-clock second (epoch s).
  final _played = SplayTreeMap<int, double>();
  DateTime? _lastFeed;

  /// The notes learned from so far (newest last, at most 200).
  final notes = <DriftNote>[];

  /// Seconds a note was sounding in the [activeWindow] up to [now].
  double playedSeconds(DateTime now) {
    _trim(now);
    return _played.values.fold(0.0, (a, b) => a + b);
  }

  void _trim(DateTime now) {
    final from = now.subtract(activeWindow).millisecondsSinceEpoch ~/ 1000;
    while (_played.isNotEmpty && _played.firstKey()! < from) {
      _played.remove(_played.firstKey());
    }
  }

  /// Feeds one reading: [mm] the ToF (null blind), [freq] the pitch heard
  /// (null none), [still] the slide isn't moving. Returns the note if one
  /// just ended and moved the drift.
  DriftNote? feed(DateTime t, double? mm, double? freq, {required bool still}) {
    final last = _lastFeed;
    _lastFeed = t;
    final sounding = freq != null && freq > 30;
    if (sounding && last != null) {
      final dt = t.difference(last).inMicroseconds / 1e6;
      // A gap in the readings isn't time spent playing.
      if (dt > 0 && dt < 0.5) {
        final k = t.millisecondsSinceEpoch ~/ 1000;
        _played[k] = (_played[k] ?? 0) + dt;
      }
    }
    if (_played.length > 400) _trim(t);

    if (!cal.calibrated || !sounding || mm == null || !still) return _end(t);
    final lip = cal.lipCents(mm, freq);
    // Partials 2–4 only: the glisses fitted those, so what's left is the
    // horn moving. The upper partials are still being learned from these
    // same notes ([UpperPartialListener]), and the two would chase each
    // other; the pedal isn't a resonance of the horn at all.
    if (lip == null ||
        lip.$1 < SlideCalibration.minPartial ||
        lip.$1 >= SlideCalibration.firstUpper) {
      return _end(t);
    }
    final midi = (69 + 12 * math.log(freq / 440) / math.ln2).round();
    DriftNote? learned;
    if (midi != _midi) {
      learned = _end(t);
      _midi = midi;
      _start = t;
      _partial = lip.$1;
      _sensed = cal.semitonesFromMm(mm);
    }
    _d.add(lip.$2);
    return learned;
  }

  DriftNote? _end(DateTime t) {
    final start = _start;
    _midi = null;
    _start = null;
    if (start == null) return null;
    final d = [..._d];
    _d.clear();
    if (t.difference(start) < minNote || d.length < 20) return null;
    final mid = d.sublist((d.length * 0.2).floor(), (d.length * 0.8).ceil())
      ..sort();
    final q1 = mid[mid.length ~/ 4], q3 = mid[(mid.length * 3) ~/ 4];
    if (q3 - q1 > maxSpread) return null;
    return _take(t, mid[mid.length ~/ 2]);
  }

  DriftNote? _take(DateTime t, double r) {
    var residual = r;
    if (residual.abs() > maxResidual) {
      _outliers.add(residual);
      if (_outliers.length > agreeing) _outliers.removeAt(0);
      final sorted = [..._outliers]..sort();
      if (_outliers.length < agreeing ||
          sorted.last - sorted.first > maxSpread) {
        return null;
      }
      residual = sorted[sorted.length ~/ 2];
      _outliers.clear();
    } else {
      _outliers.clear();
    }
    final w = _sensed.abs() < firstPosition ? 1.0 : outWeight;
    final step = (gain * w * residual).clamp(-maxStep, maxStep);
    cal.drift =
        ((cal.driftCents + step).clamp(-maxDrift, maxDrift)) / 100;
    final note = (
      t: t,
      partial: _partial,
      residualCents: r,
      driftCents: cal.driftCents,
    );
    notes.add(note);
    if (notes.length > 200) notes.removeAt(0);
    return note;
  }

  /// Forgets how much was played: the readings came from somewhere else
  /// (the mock's simulated notes aren't the horn warming up).
  void forgetPlayed() {
    _played.clear();
    _lastFeed = null;
  }

  /// Back to the calibration: no drift, nothing heard. How much was played
  /// is kept: the horn is as warm as it was.
  void reset() {
    cal.drift = 0;
    _midi = null;
    _start = null;
    _d.clear();
    _outliers.clear();
    notes.clear();
  }
}
