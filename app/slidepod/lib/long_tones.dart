import 'dart:math' as math;

/// Long Tones: down a register one semitone at a time, each note held 8
/// counts then 4 counts' rest. The biggest thing is consistency.
///
/// The score is worked out from the readings taken over each tone, here
/// and again on the server (seventh-server: App\Scoring\LongTonesScorer);
/// test/fixtures/score_vectors.json keeps the two in step. A change to it
/// is a new rules version.
enum LongTonesRegister {
  high('High', 65, 53), // F4 down to F3
  medium('Medium', 53, 47), // F3 down to B2
  low('Low', 46, 40), // B♭2 down to E2
  extraLow('Extra low', 34, 28); // B♭1 down to E1

  final String title;
  final int topMidi, bottomMidi;
  const LongTonesRegister(this.title, this.topMidi, this.bottomMidi);

  /// The notes, top down.
  List<int> get notes => [for (var m = topMidi; m >= bottomMidi; m--) m];

  /// Its game on the server: long_tones_high, long_tones_extra_low.
  String get game =>
      'long_tones_${name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}')}';
}

/// One reading over a tone: [ms] from the tone's first count, how far the
/// pitch was from the note ([cents]; null: no pitch), how far it was bent
/// from where the slide is ([lip]; null: no slide reading) and how hard the
/// tube vibrated ([level], mg; null: none).
typedef ToneReading = ({int ms, double? cents, double? lip, double? level});

/// Long Tones' rules, version [LongTonesRules.version].
class LongTonesRules {
  /// 2: a tone with no lipping reading (the slide's reading never steady,
  /// as out at 7th) is scored without it, on the other 85 scaled to 100.
  static const version = 2;

  static const beatsHeld = 8, beatsRest = 4;

  /// Left out of tuning, steadiness, volume and lipping: every note starts
  /// a little off and settles.
  static const attackMs = 300;

  /// Further off than this, it isn't the note (another partial, a crack).
  static const notTheNoteCents = 100.0;

  /// Readings in a row for a lipping reading (their median).
  static const lipWindow = 5;

  // Each tone out of 100: consistency 60 (steady 25, held 15, volume 10,
  // same across tones 10), in tune 25, lipping 15. Each part in full at or
  // better than its first number, nothing at or past its second, a straight
  // line between.
  static const steadyPoints = 25.0, steadyFull = 3.0, steadyZero = 15.0;
  static const heldPoints = 15.0;
  static const volumePoints = 10.0, volumeFull = 1.0, volumeZero = 6.0;
  static const samePoints = 10.0, sameFull = 3.0, sameZero = 15.0;
  static const tunePoints = 25.0, tuneFull = 3.0, tuneZero = 25.0;
  static const lipPoints = 15.0, lipFull = 5.0, lipZero = 30.0;

  static double part(double? x, double full, double zero) {
    if (x == null) return 0;
    if (x <= full) return 1;
    if (x >= zero) return 0;
    return (zero - x) / (zero - full);
  }
}

/// What a tone measured.
class ToneResult {
  final int midi;

  /// Share of the 8 counts it sounded (0–1).
  final double held;

  /// How far off it sat (median, cents); null: never measured.
  final double? inTune;

  /// How far the pitch wandered (± cents, standard deviation).
  final double? steadiness;

  /// How far the volume wandered (± dB).
  final double? volume;

  /// The most it was lipped (signed cents, + sharp).
  final double? mostLipped;

  /// Points, out of 100, once [score] has compared it with the set.
  final int points;

  const ToneResult({
    required this.midi,
    required this.held,
    this.inTune,
    this.steadiness,
    this.volume,
    this.mostLipped,
    this.points = 0,
  });

  ToneResult withPoints(int p) => ToneResult(
    midi: midi,
    held: held,
    inTune: inTune,
    steadiness: steadiness,
    volume: volume,
    mostLipped: mostLipped,
    points: p,
  );
}

/// A tone's readings measured: [toneMs] is its 8 counts.
ToneResult measureTone(int midi, List<ToneReading> readings, int toneMs) {
  bool sounds(ToneReading r) =>
      r.cents != null && r.cents!.abs() <= LongTonesRules.notTheNoteCents;

  // Each stretch of time goes to the reading it follows.
  var sounded = 0;
  for (var i = 0; i < readings.length; i++) {
    final r = readings[i];
    if (!sounds(r)) continue;
    final next = i + 1 < readings.length ? readings[i + 1].ms : toneMs;
    sounded += math.max(0, math.min(next, toneMs) - r.ms);
  }
  final held = toneMs <= 0 ? 0.0 : math.min(1.0, sounded / toneMs);

  int? firstSound;
  final cents = <double>[], db = <double>[];
  final window = <double>[];
  double? mostLipped;
  for (final r in readings) {
    if (!sounds(r)) {
      window.clear();
      continue;
    }
    firstSound ??= r.ms;
    if (r.ms - firstSound < LongTonesRules.attackMs) continue;
    cents.add(r.cents!);
    final l = r.level;
    if (l != null && l > 0) db.add(20 * math.log(l) / math.ln10);
    if (r.lip == null) {
      window.clear();
    } else {
      window.add(r.lip!);
      if (window.length > LongTonesRules.lipWindow) window.removeAt(0);
      if (window.length == LongTonesRules.lipWindow) {
        final m = median(window);
        if (mostLipped == null || m.abs() > mostLipped.abs()) mostLipped = m;
      }
    }
  }
  return ToneResult(
    midi: midi,
    held: held,
    inTune: cents.isEmpty ? null : median(cents),
    steadiness: spread(cents),
    volume: spread(db),
    mostLipped: mostLipped,
  );
}

/// The set scored: each tone's points, compared with the set's typical
/// tone for "same across tones".
({int score, List<ToneResult> tones}) scoreLongTones(List<ToneResult> tones) {
  final tunings = [
    for (final t in tones)
      if (t.inTune != null) t.inTune!,
  ];
  final typical = tunings.isEmpty ? null : median(tunings);
  final out = <ToneResult>[];
  var total = 0;
  for (final t in tones) {
    double part(double? x, double full, double zero) =>
        LongTonesRules.part(x, full, zero);
    final p =
        LongTonesRules.steadyPoints *
            part(
              t.steadiness,
              LongTonesRules.steadyFull,
              LongTonesRules.steadyZero,
            ) +
        LongTonesRules.heldPoints * t.held +
        LongTonesRules.volumePoints *
            part(
              t.volume,
              LongTonesRules.volumeFull,
              LongTonesRules.volumeZero,
            ) +
        LongTonesRules.samePoints *
            part(
              t.inTune == null ? null : (t.inTune! - typical!).abs(),
              LongTonesRules.sameFull,
              LongTonesRules.sameZero,
            ) +
        LongTonesRules.tunePoints *
            part(
              t.inTune?.abs(),
              LongTonesRules.tuneFull,
              LongTonesRules.tuneZero,
            ) +
        (t.mostLipped == null
            ? 0
            : LongTonesRules.lipPoints *
                  part(
                    t.mostLipped!.abs(),
                    LongTonesRules.lipFull,
                    LongTonesRules.lipZero,
                  ));
    // No lipping reading: scored on the rest, out of 100 all the same.
    final points =
        (t.mostLipped == null ? p * 100 / (100 - LongTonesRules.lipPoints) : p)
            .round();
    total += points;
    out.add(t.withPoints(points));
  }
  return (score: total, tones: out);
}

/// The log posted for a set: each tone's note and readings, as
/// [ms, cents, lip, level] with nulls, numbers rounded to keep it small.
List<Map<String, Object?>> longTonesLog(
  List<(int midi, List<ToneReading> readings)> tones,
) => [
  for (final (midi, rs) in tones)
    {
      'midi': midi,
      'r': [
        for (final r in rs)
          [r.ms, _round(r.cents, 10), _round(r.lip, 10), _round(r.level, 10)],
      ],
    },
];

/// [longTonesLog] read back.
List<(int, List<ToneReading>)> readLongTonesLog(List<Object?> log) => [
  for (final t in log.cast<Map>())
    (
      (t['midi'] as num).toInt(),
      [
        for (final r in (t['r'] as List).cast<List>())
          (
            ms: (r[0] as num).toInt(),
            cents: (r[1] as num?)?.toDouble(),
            lip: (r[2] as num?)?.toDouble(),
            level: (r[3] as num?)?.toDouble(),
          ),
      ],
    ),
];

/// [x] to [per] steps a unit (10: tenths), as the log keeps it.
double? _round(double? x, int per) =>
    x == null ? null : (x * per).round() / per;

/// The ms in a tone's 8 counts at [bpm].
int toneMs(int bpm) => (LongTonesRules.beatsHeld * 60000 / bpm).round();

/// The whole set from its log, as both scorers do it.
({int score, List<ToneResult> tones}) scoreLongTonesLog(
  List<Object?> log,
  int bpm,
) => scoreLongTones([
  for (final (midi, rs) in readLongTonesLog(log))
    measureTone(midi, rs, toneMs(bpm)),
]);

double median(List<double> xs) {
  final s = [...xs]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// Population standard deviation; null under 2 values.
double? spread(List<double> xs) {
  if (xs.length < 2) return null;
  final mean = xs.reduce((a, b) => a + b) / xs.length;
  var v = 0.0;
  for (final x in xs) {
    v += (x - mean) * (x - mean);
  }
  return math.sqrt(v / xs.length);
}
