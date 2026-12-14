import 'dart:math' as math;

import 'slide_calibration.dart';

/// Target Practice: archery for the slide. Each round is 3 notes picked
/// from the range, 5 shots at each; between shots the player shakes out
/// the slide (out past 5th and back), lowers the horn and raises it again.
/// No clock: only where a shot lands counts, once the note has settled.
///
/// A shot lands on a target: across, how far the slide was from where this
/// horn plays the note in tune (mm, + long); up and down, how far the pitch
/// was (cents, + sharp). A millimetre counts as a cent. The rings match the
/// Live screen's bands: 10 is in tune there (±10), 9 is close (±25), and
/// the grey rings go out to 40.
///
/// Scored here and again on the server (seventh-server:
/// App\Scoring\TargetScorer); test/fixtures/target_vectors.json keeps the
/// two in step. A change to it is a new rules version.
enum TargetRange {
  m18('18 m', null, [(53, 50)]), // F3–D3
  m25('25 m', null, [(58, 54), (49, 47)]), // B♭3–F♯3 · D♭3–B2
  m50('50 m', null, [(62, 59), (46, 43)]), // D4–B3 · B♭2–G2
  m70('70 m', null, [(67, 63), (43, 40), (34, 34)]), // G4–E♭4 · G2–E2 · B♭1
  m90('90 m', 'High', [(74, 68)]), // D5–A♭4
  low90('−90 m', 'Low', [(33, 28)]), // A1–E1
  low91('−91 m', 'Low', [(41, 36), (29, 26)], needs: Tubing.f), // F2–C2 · F1–D1
  low92('−92 m', 'Low', [(41, 23)], needs: Tubing.both); // F2–B0

  final String distance;
  final String? side;

  /// The notes, as runs from the top down (inclusive).
  final List<(int, int)> runs;
  final Tubing? needs;

  const TargetRange(this.distance, this.side, this.runs, {this.needs});

  List<int> get notes => [
    for (final (top, bottom) in runs)
      for (var m = top; m >= bottom; m--) m,
  ];

  bool playableOn(Horn horn) => needs == null || horn.tubings.contains(needs);

  /// Its game on the server: target_18, target_low_91.
  String get game => switch (this) {
    low90 => 'target_low_90',
    low91 => 'target_low_91',
    low92 => 'target_low_92',
    _ => 'target_${name.substring(1)}',
  };
}

/// Target Practice's rules, version [TargetRules.version].
class TargetRules {
  static const version = 1;
  static const notes = 3, shots = 5;

  /// The rings' outer edges (mm, or cents): X, 10, 9, 8, 7, 6.
  static const rings = [4.0, 10.0, 25.0, 30.0, 35.0, 40.0];

  /// Further than this it isn't the note (another partial): no shot.
  static const notTheNoteCents = 100.0;

  /// A shot's distance from the middle: a millimetre counts as a cent.
  static double distance(double mm, double cents) =>
      math.sqrt(mm * mm + cents * cents);

  /// Points for a shot: 10 for X or 10, then 9 to 6, 0 outside.
  static int points(double mm, double cents) {
    final d = distance(mm, cents);
    for (var i = 0; i < rings.length; i++) {
      if (d <= rings[i]) return i == 0 ? 10 : 11 - i;
    }
    return 0;
  }

  static bool isX(double mm, double cents) => distance(mm, cents) <= rings[0];

  /// The ring's name for a shot: "X", "10" … "6", "–" (a miss).
  static String ring(double mm, double cents) {
    if (isX(mm, cents)) return 'X';
    final p = points(mm, cents);
    return p == 0 ? '–' : '$p';
  }
}

/// One shot: where the slide landed (mm off, + long) and the pitch (cents).
typedef Shot = ({double mm, double cents});

/// A round's shots, note by note.
class TargetRound {
  final TargetRange range;
  final List<(int midi, List<Shot> shots)> notes;
  const TargetRound(this.range, this.notes);

  Iterable<Shot> get shots => notes.expand((n) => n.$2);

  int get score =>
      shots.fold(0, (s, x) => s + TargetRules.points(x.mm, x.cents));

  int get xs => shots.where((x) => TargetRules.isX(x.mm, x.cents)).length;

  /// How tightly a note's shots grouped: their mean distance from their own
  /// middle (mm). Null under 2 shots.
  static double? groupOf(List<Shot> shots) {
    if (shots.length < 2) return null;
    final mx = shots.map((s) => s.mm).reduce((a, b) => a + b) / shots.length;
    final my = shots.map((s) => s.cents).reduce((a, b) => a + b) / shots.length;
    var d = 0.0;
    for (final s in shots) {
      d += TargetRules.distance(s.mm - mx, s.cents - my);
    }
    return d / shots.length;
  }

  /// The round's group: its notes' groups, averaged (mm, a tenth).
  double? get group {
    final gs = [for (final (_, s) in notes) ?groupOf(s)];
    if (gs.isEmpty) return null;
    return (gs.reduce((a, b) => a + b) / gs.length * 10).round() / 10;
  }

  /// The log posted: each note's shots as [mm, cents], to a tenth.
  List<Map<String, Object?>> get log => [
    for (final (midi, shots) in notes)
      {
        'midi': midi,
        'shots': [
          for (final s in shots)
            [(s.mm * 10).round() / 10, (s.cents * 10).round() / 10],
        ],
      },
  ];

  static TargetRound fromLog(TargetRange range, List<Object?> log) =>
      TargetRound(range, [
        for (final n in log.cast<Map>())
          (
            (n['midi'] as num).toInt(),
            [
              for (final s in (n['shots'] as List).cast<List>())
                (mm: (s[0] as num).toDouble(), cents: (s[1] as num).toDouble()),
            ],
          ),
      ]);
}

/// [count] different notes of [range], picked at random.
List<int> pickNotes(
  TargetRange range,
  math.Random rng, {
  int count = TargetRules.notes,
}) {
  final all = [...range.notes]..shuffle(rng);
  return all.take(math.min(count, all.length)).toList();
}

/// Where a shot landed: the slide at [mm] against where this horn plays
/// [midi] in tune at the nearest spot that gives it (mm off, + long).
/// Null when no spot near gives it.
double? mmOff(SlideCalibration cal, int midi, double mm) {
  final semis = cal.semitonesFromMm(mm);
  final horn = cal.horn;
  final spot = horn.spotFor(
    midi,
    semis,
    1.5,
    shift: (s) => cal.expectedSemis(s, midi: midi) - s.semis,
  );
  if (spot == null) return null;
  final expected = cal.expectedSemis(spot, midi: midi);
  // Semitones to mm where the slide is (the slide's travel isn't linear).
  final slope = (cal.semitonesFromMm(mm + 2) - cal.semitonesFromMm(mm - 2)) / 4;
  if (slope <= 0) return null;
  return (semis - expected) / slope;
}

/// Which step of the reset between shots is next.
enum ResetStep { shake, lower, raise, done }

/// The reset between shots, in order: shake out the slide (out past 5th
/// and back in), lower the horn, raise it. The horn's tilt is how far the
/// pod has turned from where it points while notes are played
/// ([TiltTracker]).
class ResetTracker {
  /// Past 5th (semitones out), and back in to about 2nd.
  static const outSemis = 4.0, inSemis = 1.0;

  /// Lowered: tilted this far (degrees) from playing; raised: back within.
  static const loweredDeg = 40.0, raisedDeg = 15.0;

  ResetStep _step = ResetStep.shake;
  bool _wentOut = false;

  ResetStep get step => _step;
  bool get done => _step == ResetStep.done;

  /// A reading: the slide ([semis] out; null: none) and the tilt from
  /// playing ([tiltDeg]; null: unknown).
  void feed({double? semis, double? tiltDeg}) {
    switch (_step) {
      case ResetStep.shake:
        if (semis == null) return;
        if (semis >= outSemis) _wentOut = true;
        if (_wentOut && semis <= inSemis) _step = ResetStep.lower;
      case ResetStep.lower:
        if (tiltDeg != null && tiltDeg >= loweredDeg) _step = ResetStep.raise;
      case ResetStep.raise:
        if (tiltDeg != null && tiltDeg <= raisedDeg) _step = ResetStep.done;
      case ResetStep.done:
    }
  }
}

/// Which way the pod points while notes are played, learned as they are,
/// and how far it has turned from that now (the horn lowered).
class TiltTracker {
  List<double>? _ref;
  List<double>? _now;

  bool get ready => _ref != null;

  static List<double>? _unit(List<double>? g) {
    if (g == null) return null;
    final n = math.sqrt(g[0] * g[0] + g[1] * g[1] + g[2] * g[2]);
    if (n < 100) return null; // under 0.1 g: no reading
    return [g[0] / n, g[1] / n, g[2] / n];
  }

  /// A reading of [gravity] (mg); [playing]: a note's sounding, so this is
  /// how the horn's held to play.
  void feed(List<double>? gravity, {required bool playing}) {
    final u = _unit(gravity);
    _now = u;
    if (u == null || !playing) return;
    final r = _ref;
    if (r == null) {
      _ref = u;
      return;
    }
    // Slowly: a few seconds of playing.
    const a = 0.02;
    final m = [for (var i = 0; i < 3; i++) r[i] + a * (u[i] - r[i])];
    _ref = _unit([for (final x in m) x * 1000]);
  }

  /// Degrees from playing; null before it's known.
  double? get tiltDeg {
    final r = _ref, n = _now;
    if (r == null || n == null) return null;
    final dot = (r[0] * n[0] + r[1] * n[1] + r[2] * n[2]).clamp(-1.0, 1.0);
    return math.acos(dot) * 180 / math.pi;
  }
}
