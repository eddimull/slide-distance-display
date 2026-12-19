import 'dart:math' as math;

import 'long_tones.dart' show median;

/// Slide Speed: a short figure played to the click, then again faster,
/// until it isn't clean. Each pass is one bar, a note a beat, then a bar's
/// rest that counts in the next tempo. A round is [SpeedRules.patterns]
/// figures from the level, each up the tempo ladder from 60 bpm.
///
/// A note lands when the slide reaches where this horn plays it in tune
/// (within [SpeedRules.arriveMm], two readings running) and it counts if it
/// landed by a quarter beat after its beat and sounded near the note. Its
/// points are its ring (Target Practice's: the slide's mm off and the
/// pitch's cents, a millimetre counting as a cent) times the tempo's step
/// on the ladder: accuracy and speed.
///
/// Scored here and again on the server (seventh-server:
/// App\Scoring\SlideSpeedScorer); test/fixtures/speed_vectors.json keeps
/// the two in step. A change to it is a new rules version.
enum SpeedLevel {
  twoNotes('Two notes', 'Back and forth: A B A B', [
    [53, 50], // F3–D3, 1st–4th
    [53, 48], // F3–C3, 1st–6th
    [46, 43], // B♭2–G2, 1st–4th
    [46, 41], // B♭2–F2, 1st–6th
    [58, 55], // B♭3–G3, 1st–4th
    [50, 48], // D3–C3, 4th–6th
    [51, 47], // E♭3–B2, 3rd–7th
    [57, 55], // A3–G3, 2nd–4th
  ]),
  boomerang('Boomerang', 'Out and back: A B A', [
    [53, 50, 53], // F3 D3 F3
    [46, 43, 46], // B♭2 G2 B♭2
    [53, 48, 53], // F3 C3 F3
    [58, 55, 58], // B♭3 G3 B♭3
    [50, 53, 50], // D3 F3 D3
    [48, 51, 48], // C3 E♭3 C3
    [43, 46, 43], // G2 B♭2 G2
    [41, 46, 41], // F2 B♭2 F2
  ]),
  arpeggios('Arpeggios', 'Up and down the chord', [
    [46, 50, 53, 58], // B♭ major: 1 4 1 1
    [41, 45, 48, 53], // F major: 6 2 6 1
    [51, 55, 58, 55], // E♭ major: 3 4 1 4
    [48, 51, 55, 60], // C minor: 6 3 4 3
    [43, 46, 50, 55], // G minor: 4 1 4 4
    [50, 53, 57, 53], // D minor: 4 1 2 1
    [58, 53, 50, 46], // B♭ major, down: 1 1 4 1
    [44, 48, 51, 56], // A♭ major: 3 6 3 3
  ]),
  fourNote('Four-note patterns', 'Turns and steps, every position', [
    [53, 50, 51, 48], // F3 D3 E♭3 C3: 1 4 3 6
    [46, 48, 50, 46], // B♭2 C3 D3 B♭2: 1 6 4 1
    [48, 50, 51, 53], // C3 D3 E♭3 F3: 6 4 3 1
    [55, 53, 51, 50], // G3 F3 E♭3 D3: 4 1 3 4
    [50, 46, 48, 45], // D3 B♭2 C3 A2: 4 1 6 2
    [51, 48, 50, 46], // E♭3 C3 D3 B♭2: 3 6 4 1
    [41, 43, 45, 46], // F2 G2 A2 B♭2: 6 4 2 1
    [58, 55, 57, 53], // B♭3 G3 A3 F3: 1 4 2 1
  ]);

  final String title, blurb;

  /// The figures, as written (two notes are played A B A B).
  final List<List<int>> figures;

  const SpeedLevel(this.title, this.blurb, this.figures);

  /// The notes of a pass of figure [i]: one a beat.
  List<int> pass(int i) {
    final f = figures[i];
    return f.length == 2 ? [...f, ...f] : f;
  }

  /// Its game on the server: speed_two_notes, speed_four_note.
  String get game =>
      'speed_${name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}')}';
}

/// Slide Speed's rules, version [SpeedRules.version].
class SpeedRules {
  static const version = 1;

  /// Figures in a round.
  static const patterns = 4;

  /// The tempo ladder: each pass one step up. All multiples of 15, so a
  /// tempo's step ([step]) is a whole number.
  static const ladder = [60, 75, 90, 105, 120, 135, 150];

  /// A pass is a bar; then a bar's rest, the next tempo counted in.
  static const beatsPerBar = 4;

  /// A note's window opens this far before its beat (beats) and closes
  /// a beat later; it must land by [lateBeats] after the beat.
  static const earlyBeats = 0.25, lateBeats = 0.25;

  /// Landed: the slide within this of where the note plays in tune (mm),
  /// [arriveReadings] readings running (a slide passing through doesn't).
  static const arriveMm = 25.0;
  static const arriveReadings = 2;

  /// Further than this it isn't the note (another note, another partial).
  static const notTheNoteCents = 100.0;

  /// The furthest a note's slide can be logged off (mm; the server's limit).
  static const maxMm = 300.0;

  /// The rings' outer edges (mm, or cents), as Target Practice's: X, 10, 9,
  /// 8, 7, 6.
  static const rings = [4.0, 10.0, 25.0, 30.0, 35.0, 40.0];

  /// A tempo's multiplier: 60 bpm 4, up to 150 bpm 10.
  static int step(int bpm) => bpm ~/ 15;

  static double msPerBeat(int bpm) => 60000 / bpm;

  /// The latest a note may land (ms after its beat) at [bpm].
  static double lateMs(int bpm) => lateBeats * msPerBeat(bpm);

  /// The earliest it can (ms; negative: before the beat).
  static double earlyMs(int bpm) => -earlyBeats * msPerBeat(bpm);

  static double distance(double mm, double cents) =>
      math.sqrt(mm * mm + cents * cents);

  /// A ring's points: 10 for X or 10, then 9 to 6, 0 outside.
  static int ring(double mm, double cents) {
    final d = distance(mm, cents);
    for (var i = 0; i < rings.length; i++) {
      if (d <= rings[i]) return i == 0 ? 10 : 11 - i;
    }
    return 0;
  }

  /// A note's points at [bpm]: 0 if it never landed, landed late or
  /// didn't sound; else its ring times the tempo's step.
  static int points(SpeedNote n, int bpm) {
    final a = n.arriveMs, mm = n.mm, c = n.cents;
    if (a == null || mm == null || c == null || a > lateMs(bpm)) return 0;
    return ring(mm, c) * step(bpm);
  }

  static bool clean(SpeedNote n, int bpm) => points(n, bpm) > 0;
}

/// A note as played: when the slide landed (ms from its beat, − early;
/// null: never), where it sat once there (mm off where the note plays in
/// tune, + long) and the pitch then (cents; null: not the note).
typedef SpeedNote = ({int? arriveMs, double? mm, double? cents});

/// One reading in a note's window: [ms] from its beat, the slide [mm] off
/// where this horn plays the note (null: no reading, or nowhere near) and
/// the pitch [cents] off it (null: none).
typedef SpeedReading = ({int ms, double? mm, double? cents});

/// A note measured from its window's readings, in order.
SpeedNote measureSpeedNote(List<SpeedReading> readings) {
  int? arrive;
  var run = 0;
  var from = readings.length;
  for (var i = 0; i < readings.length; i++) {
    final mm = readings[i].mm;
    if (mm != null && mm.abs() <= SpeedRules.arriveMm) {
      run++;
      if (run == SpeedRules.arriveReadings) {
        from = i - run + 1;
        arrive = readings[from].ms;
        break;
      }
    } else {
      run = 0;
    }
  }
  if (arrive == null) return (arriveMs: null, mm: null, cents: null);
  final after = readings.sublist(from);
  final mms = [for (final r in after) ?r.mm];
  // The pitch once the note's beat has come and the slide is there.
  final cents = [
    for (final r in after)
      if (r.ms >= 0 &&
          r.cents != null &&
          r.cents!.abs() <= SpeedRules.notTheNoteCents)
        r.cents!,
  ];
  return (
    arriveMs: arrive,
    mm: mms.isEmpty
        ? null
        : median(mms).clamp(-SpeedRules.maxMm, SpeedRules.maxMm),
    cents: cents.isEmpty ? null : median(cents),
  );
}

/// A figure played up the ladder: pass k at [SpeedRules.ladder] k.
class SpeedFigure {
  /// Which of the level's figures.
  final int figure;
  final List<List<SpeedNote>> passes;
  const SpeedFigure(this.figure, this.passes);

  int bpmOf(int pass) => SpeedRules.ladder[pass];

  bool passClean(int pass) =>
      passes[pass].every((n) => SpeedRules.clean(n, bpmOf(pass)));

  /// The fastest clean pass (bpm); null: none.
  int? get top {
    int? t;
    for (var k = 0; k < passes.length; k++) {
      if (passClean(k)) t = bpmOf(k);
    }
    return t;
  }

  int get score {
    var s = 0;
    for (var k = 0; k < passes.length; k++) {
      for (final n in passes[k]) {
        s += SpeedRules.points(n, bpmOf(k));
      }
    }
    return s;
  }

  /// Whether it goes on: every pass so far clean, and steps left.
  bool get goesOn =>
      passes.length < SpeedRules.ladder.length &&
      (passes.isEmpty || passClean(passes.length - 1));
}

/// A round: its figures, each up the ladder.
class SpeedRound {
  final SpeedLevel level;
  final List<SpeedFigure> figures;
  const SpeedRound(this.level, this.figures);

  int get score => figures.fold(0, (s, f) => s + f.score);

  /// The fastest clean pass of any figure (bpm); null: none.
  int? get top {
    int? t;
    for (final f in figures) {
      final x = f.top;
      if (x != null && (t == null || x > t)) t = x;
    }
    return t;
  }

  /// Clean passes.
  int get cleared {
    var c = 0;
    for (final f in figures) {
      for (var k = 0; k < f.passes.length; k++) {
        if (f.passClean(k)) c++;
      }
    }
    return c;
  }

  Iterable<(SpeedNote, int)> get _notes sync* {
    for (final f in figures) {
      for (var k = 0; k < f.passes.length; k++) {
        for (final n in f.passes[k]) {
          yield (n, f.bpmOf(k));
        }
      }
    }
  }

  int get notes => _notes.length;

  /// Notes in the 10 or the X, landed in time.
  int get inTune => _notes
      .where(
        (x) =>
            SpeedRules.clean(x.$1, x.$2) &&
            SpeedRules.ring(x.$1.mm!, x.$1.cents!) >= 10,
      )
      .length;

  /// When the slide landed, on average (ms from the beat, − early), over
  /// the notes that landed; null: none did.
  double? get meanArrive {
    final a = [for (final (n, _) in _notes) ?n.arriveMs];
    if (a.isEmpty) return null;
    return a.reduce((x, y) => x + y) / a.length;
  }

  /// The log posted: each figure's passes, each note [arrive ms, mm,
  /// cents] (mm and cents to a tenth; nulls as they are).
  List<Map<String, Object?>> get log => [
    for (final f in figures)
      {
        'figure': f.figure,
        'passes': [
          for (final p in f.passes)
            [
              for (final n in p) [n.arriveMs, _tenth(n.mm), _tenth(n.cents)],
            ],
        ],
      },
  ];

  static double? _tenth(double? x) => x == null ? null : (x * 10).round() / 10;

  static SpeedRound fromLog(SpeedLevel level, List<Object?> log) =>
      SpeedRound(level, [
        for (final f in log.cast<Map>())
          SpeedFigure((f['figure'] as num).toInt(), [
            for (final p in (f['passes'] as List).cast<List>())
              [
                for (final n in p.cast<List>())
                  (
                    arriveMs: (n[0] as num?)?.toInt(),
                    mm: (n[1] as num?)?.toDouble(),
                    cents: (n[2] as num?)?.toDouble(),
                  ),
              ],
          ]),
      ]);
}

/// [SpeedRules.patterns] different figures of [level], picked at random.
List<int> pickFigures(SpeedLevel level, math.Random rng) {
  final all = [for (var i = 0; i < level.figures.length; i++) i]..shuffle(rng);
  return all.take(SpeedRules.patterns).toList();
}
