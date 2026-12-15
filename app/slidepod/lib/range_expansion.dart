import 'horn.dart';
import 'long_tones.dart' show ToneReading, median, readLongTonesLog, spread;

export 'long_tones.dart' show ToneReading, longTonesLog, readLongTonesLog;

/// Range Expansion: climb like an airplane or dive like a submarine. Each
/// step is three notes slurred, 2 beats each, then 2 beats' rest: the
/// octave, the new note, the octave again (climbing, the octave below;
/// diving, above). The steps go in order, and the round ends at the first
/// note the player can't reach.
///
/// Scored here and again on the server (seventh-server:
/// App\Scoring\RangeScorer); test/fixtures/range_vectors.json keeps the
/// two in step. A change to it is a new rules version.
enum RangeDirection { climb, dive }

enum RangeLevel {
  // Climbing, from just above sea level.
  testFlight('Test flight', RangeDirection.climb, 58, 64), // B♭3–E4, from B♭2
  troposphere('Troposphere', RangeDirection.climb, 65, 69), // F4–A4
  stratosphere('Stratosphere', RangeDirection.climb, 70, 72), // B♭4–C5
  mesosphere('Mesosphere', RangeDirection.climb, 73, 77), // D♭5–F5
  outerSpace('Outer space', RangeDirection.climb, 78, 89), // G♭5 and up
  // Diving, from just below it.
  sunlit('Sunlit', RangeDirection.dive, 46, 40), // B♭2–E2
  twilight('Twilight', RangeDirection.dive, 34, 28), // B♭1–E1, pedals
  midnight('Midnight', RangeDirection.dive, 27, 24, needs: Tubing.f), // E♭1–C1
  abyss('Abyss', RangeDirection.dive, 23, 22, needs: Tubing.both); // B0–B♭0

  final String title;
  final RangeDirection direction;

  /// The first and last new notes, in the order they're played.
  final int firstMidi, lastMidi;

  /// The valve it needs (null: none).
  final Tubing? needs;

  const RangeLevel(
    this.title,
    this.direction,
    this.firstMidi,
    this.lastMidi, {
    this.needs,
  });

  bool get climbing => direction == RangeDirection.climb;

  /// The new notes, in order.
  List<int> get targets => climbing
      ? [for (var m = firstMidi; m <= lastMidi; m++) m]
      : [for (var m = firstMidi; m >= lastMidi; m--) m];

  /// A step's three notes: the octave, [target], the octave.
  List<int> step(int target) {
    final o = climbing ? target - 12 : target + 12;
    return [o, target, o];
  }

  /// Every note of the level, step after step.
  List<int> get notes => [for (final t in targets) ...step(t)];

  /// Whether [horn] can play it: the valve it needs.
  bool playableOn(Horn horn) => needs == null || horn.tubings.contains(needs);

  /// The next level the same way, if any.
  RangeLevel? get next {
    final i = index + 1;
    if (i >= values.length) return null;
    final n = values[i];
    return n.direction == direction ? n : null;
  }

  /// Its game on the server: range_test_flight, range_outer_space.
  String get game =>
      'range_${name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}')}';

  static List<RangeLevel> get climbs => [
    for (final l in values)
      if (l.climbing) l,
  ];
  static List<RangeLevel> get dives => [
    for (final l in values)
      if (!l.climbing) l,
  ];
}

/// Range Expansion's rules, version [RangeRules.version].
class RangeRules {
  /// 2: a note with no lipping reading (the slide's reading never steady,
  /// as out at 7th) is scored without it, on the other 85 scaled to 100.
  static const version = 2;
  static const bpm = 60;
  static const beatsNote = 2, beatsRest = 2;
  static const beatsStep = 3 * beatsNote + beatsRest;
  static const noteMs = beatsNote * 60000 ~/ bpm;
  static const attackMs = 300;
  static const notTheNoteCents = 100.0;
  static const lipWindow = 5;

  /// Sounded for less than this share of its 2 beats: not reached.
  static const reachedHeld = 0.5;

  // Each note out of 100: in tune 35, steady 25, held 25, not lipped 15,
  // each in full at or better than its first number, nothing at or past
  // its second, a straight line between.
  static const tunePoints = 35.0, tuneFull = 5.0, tuneZero = 30.0;
  static const steadyPoints = 25.0, steadyFull = 5.0, steadyZero = 20.0;
  static const heldPoints = 25.0;
  static const lipPoints = 15.0, lipFull = 5.0, lipZero = 35.0;

  static double part(double? x, double full, double zero) {
    if (x == null) return 0;
    if (x <= full) return 1;
    if (x >= zero) return 0;
    return (zero - x) / (zero - full);
  }
}

/// What a note measured, and its points.
class RangeNote {
  final int midi;
  final double held;
  final double? inTune, steadiness, mostLipped;
  final int points;

  const RangeNote({
    required this.midi,
    required this.held,
    this.inTune,
    this.steadiness,
    this.mostLipped,
    required this.points,
  });

  bool get reached => held >= RangeRules.reachedHeld;
}

/// A note's readings over its 2 beats, measured and scored.
RangeNote measureRangeNote(int midi, List<ToneReading> readings) {
  const noteMs = RangeRules.noteMs;
  bool sounds(ToneReading r) =>
      r.cents != null && r.cents!.abs() <= RangeRules.notTheNoteCents;
  var sounded = 0;
  for (var i = 0; i < readings.length; i++) {
    final r = readings[i];
    if (!sounds(r)) continue;
    final next = i + 1 < readings.length ? readings[i + 1].ms : noteMs;
    final end = next < noteMs ? next : noteMs;
    if (end > r.ms) sounded += end - r.ms;
  }
  final held = sounded / noteMs > 1 ? 1.0 : sounded / noteMs;

  int? firstSound;
  final cents = <double>[];
  final window = <double>[];
  double? mostLipped;
  for (final r in readings) {
    if (!sounds(r)) {
      window.clear();
      continue;
    }
    firstSound ??= r.ms;
    if (r.ms - firstSound < RangeRules.attackMs) continue;
    cents.add(r.cents!);
    if (r.lip == null) {
      window.clear();
    } else {
      window.add(r.lip!);
      if (window.length > RangeRules.lipWindow) window.removeAt(0);
      if (window.length == RangeRules.lipWindow) {
        final m = median(window);
        if (mostLipped == null || m.abs() > mostLipped.abs()) mostLipped = m;
      }
    }
  }
  final inTune = cents.isEmpty ? null : median(cents);
  final steadiness = spread(cents);
  double part(double? x, double full, double zero) =>
      RangeRules.part(x, full, zero);
  final p =
      RangeRules.tunePoints *
          part(inTune?.abs(), RangeRules.tuneFull, RangeRules.tuneZero) +
      RangeRules.steadyPoints *
          part(steadiness, RangeRules.steadyFull, RangeRules.steadyZero) +
      RangeRules.heldPoints * held +
      (mostLipped == null
          ? 0
          : RangeRules.lipPoints *
                part(mostLipped.abs(), RangeRules.lipFull, RangeRules.lipZero));
  // No lipping reading: scored on the rest, out of 100 all the same.
  final points = mostLipped == null ? p * 100 / (100 - RangeRules.lipPoints) : p;
  return RangeNote(
    midi: midi,
    held: held,
    inTune: inTune,
    steadiness: steadiness,
    mostLipped: mostLipped,
    points: points.round(),
  );
}

/// A round scored: its notes, the total, and how far it got.
class RangeRound {
  final RangeLevel level;
  final List<RangeNote> notes;
  const RangeRound(this.level, this.notes);

  int get score => notes.fold(0, (s, n) => s + n.points);

  /// New notes reached (the middle note of a step, reached).
  int get found {
    var n = 0;
    for (var i = 1; i < notes.length; i += 3) {
      if (notes[i].reached) n++;
    }
    return n;
  }

  /// The furthest new note reached; null: none.
  int? get reach => found == 0 ? null : level.targets[found - 1];

  /// Every step played, every note reached.
  bool get cleared =>
      notes.length == level.notes.length && notes.every((n) => n.reached);

  int get inTune =>
      notes.where((n) => n.inTune != null && n.inTune!.abs() <= 10).length;

  /// The new notes' results, by step.
  List<RangeNote> get targets => [
    for (var i = 1; i < notes.length; i += 3) notes[i],
  ];
}

/// A round from its log ([longTonesLog]'s format: each note's readings).
RangeRound scoreRangeLog(RangeLevel level, List<Object?> log) => RangeRound(
  level,
  [for (final (midi, rs) in readLongTonesLog(log)) measureRangeNote(midi, rs)],
);
