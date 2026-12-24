import 'dart:typed_data';

import 'slide_speed.dart';
import 'take_style.dart' show noteName;

/// Multitrack: a four-part chorale, each part four quarter notes and a
/// half note ([MultitrackRules.beats]), recorded
/// one at a time to the click. A take is judged as Movement judges a pass
/// (lib/slide_speed.dart: a note lands by its beat, its timing ring times
/// its ring times the tempo's step) and a part is passed when every note
/// of a take scores. The player records the parts in any order, again if
/// they like (the better take is kept); with all four passed, the takes
/// play back together.
///
/// Scored here and again on the server (seventh-server:
/// App\Scoring\MultitrackScorer). A change to it is a new rules version.
class MultitrackRules {
  static const version = 1;

  /// One tempo for every part, so the takes line up.
  static const bpm = 60;

  /// A bar of clicks before each take.
  static const countIn = 4;

  /// Notes a part.
  static const notes = 5;

  /// How long each note is (beats): four quarters, then a half note.
  static const beats = [1, 1, 1, 1, 2];

  /// From the first note's beat to the end of the last (beats).
  static const length = 6;

  /// When note [j] starts (beats from the first note's).
  static int startOf(int j) {
    var b = 0;
    for (var k = 0; k < j; k++) {
      b += beats[k];
    }
    return b;
  }

  /// The note whose window [beat] (from the first note's) is in, as
  /// Movement's: from a sixteenth before its beat to a sixteenth before
  /// the next note's. Null: none.
  static int? noteAt(double beat) {
    final b = beat + SpeedRules.earlyBeats;
    if (b < 0) return null;
    for (var j = 0; j < notes; j++) {
      if (b < startOf(j) + beats[j]) return j;
    }
    return null;
  }

  /// Tries the server takes for a part.
  static const maxTries = 1000;
}

/// A chorale: five chords, a part each, top to bottom, every note on a
/// tenor trombone. Each is its own drill (TrainDrill) and its own game.
class Chorale {
  /// Which chorale, as a saved mix records it.
  final String id;

  /// The server's game it posts as: its own leaderboard
  /// (seventh-server config/games.php).
  final String game;

  final String title;
  final List<String> chords;

  /// Each part's notes (midi), part 1 (the top) first.
  final List<List<int>> parts;

  const Chorale(this.id, this.game, this.title, this.chords, this.parts);

  /// Its key, as the key picker names it: B♭.
  String get keyName => title.split(' ').first;

  /// I–IV–V7–vi–I in B♭, on an open tenor (E♭3–G4 above the bass's
  /// B♭2–G3). No parallel fifths or octaves; V7's seventh falls and its
  /// third rises.
  static const bFlat = Chorale(
    'bflat',
    'multitrack',
    'B♭ chorale',
    ['I', 'IV', 'V7', 'vi', 'I'],
    [
      [65, 67, 63, 62, 62], // F4 G4 E♭4 D4 D4
      [62, 63, 60, 58, 58], // D4 E♭4 C4 B♭3 B♭3
      [58, 58, 57, 58, 53], // B♭3 B♭3 A3 B♭3 F3
      [46, 51, 53, 55, 46], // B♭2 E♭3 F3 G3 B♭2
    ],
  );

  /// The end of Bach's "Christus, der ist mein Leben" (BWV 281), in F:
  /// ii7–I6–ii6/5–V–I, as he wrote it but for two passing notes dropped
  /// (the alto's E on beat 1, the tenor's B♭ on beat 4) and the last
  /// chord a half note. E2–B♭4 on a tenor.
  static const f = Chorale(
    'f',
    'multitrack_f',
    'F chorale (Bach)',
    ['ii7', 'I6', 'ii6/5', 'V', 'I'],
    [
      [70, 69, 67, 67, 65], // B♭4 A4 G4 G4 F4
      [65, 65, 65, 64, 60], // F4 F4 F4 E4 C4
      [58, 60, 62, 60, 57], // B♭3 C4 D4 C4 A3
      [43, 45, 46, 48, 41], // G2 A2 B♭2 C3 F2
    ],
  );

  /// Every chorale, the first the default.
  static const all = [bFlat, f];

  /// The chorale [id] names; null: none (a newer app's).
  static Chorale? byId(String? id) {
    for (final c in all) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// [game] is one of the chorales'.
  static bool isGame(String game) => all.any((c) => c.game == game);
}

/// "F4 G4 E♭4 D4 D4".
String partNotes(List<int> part) => part.map(noteName).join(' ');

/// A take's points: its notes' at [MultitrackRules.bpm].
int takePoints(List<SpeedNote> take) =>
    take.fold(0, (s, n) => s + SpeedRules.points(n, MultitrackRules.bpm));

/// Passed: every note scored.
bool takePassed(List<SpeedNote> take) =>
    take.length == MultitrackRules.notes &&
    take.every((n) => SpeedRules.clean(n, MultitrackRules.bpm));

/// The chorale as recorded so far: each part's best passing take (null:
/// not passed yet) and how many takes it's had.
class MultitrackSession {
  final Chorale chorale;
  final List<List<SpeedNote>?> best;
  final List<int> tries;

  MultitrackSession([this.chorale = Chorale.bFlat])
    : best = List.filled(chorale.parts.length, null),
      tries = List.filled(chorale.parts.length, 0);

  /// A take of [part]: counted, and kept if it passed and beats the part's
  /// best. True: kept.
  bool add(int part, List<SpeedNote> take) {
    tries[part]++;
    if (!takePassed(take)) return false;
    final b = best[part];
    if (b != null && takePoints(b) >= takePoints(take)) return false;
    best[part] = take;
    return true;
  }

  bool passed(int part) => best[part] != null;

  /// Every part passed: the mix can play.
  bool get done => best.every((b) => b != null);

  int pointsOf(int part) => best[part] == null ? 0 : takePoints(best[part]!);

  int get score => [
    for (var i = 0; i < best.length; i++) pointsOf(i),
  ].fold(0, (a, b) => a + b);

  int get totalTries => tries.fold(0, (a, b) => a + b);

  /// Notes of the kept takes in the 10 or the X.
  int get inTune => [
    for (final b in best)
      if (b != null)
        for (final n in b)
          if (SpeedRules.clean(n, MultitrackRules.bpm) &&
              SpeedRules.ring(n.mm, n.cents!) >= 10)
            n,
  ].length;

  /// The log posted: each part's tries and its kept take's notes [arrive
  /// ms, mm, cents, left ms], as Movement logs them.
  List<Map<String, Object?>> get log => [
    for (var i = 0; i < best.length; i++)
      {
        'part': i,
        'tries': tries[i],
        'notes': [
          for (final n in best[i] ?? const <SpeedNote>[])
            [n.arriveMs, n.mm, n.cents, n.leftMs],
        ],
      },
  ];

  static MultitrackSession fromLog(
    List<Object?> log, [
    Chorale chorale = Chorale.bFlat,
  ]) {
    final s = MultitrackSession(chorale);
    for (final p in log.cast<Map>()) {
      final i = (p['part'] as num).toInt();
      s.tries[i] = (p['tries'] as num).toInt();
      final notes = [
        for (final n in (p['notes'] as List).cast<List>())
          (
            arriveMs: (n[0] as num?)?.toInt(),
            mm: (n[1] as num?)?.toDouble(),
            cents: (n[2] as num?)?.toDouble(),
            leftMs: (n[3] as num?)?.toInt(),
          ),
      ];
      s.best[i] = notes.isEmpty ? null : notes;
    }
    return s;
  }
}

/// The takes played together: summed, then scaled so the loudest moment
/// sits just under full scale (four players at once would clip; one quiet
/// one would be lost). All the same length, lined up on beat 0.
Int16List mixTracks(List<Int16List> tracks) {
  if (tracks.isEmpty) return Int16List(0);
  final len = tracks.map((t) => t.length).reduce((a, b) => a > b ? a : b);
  final sum = Int32List(len);
  for (final t in tracks) {
    for (var i = 0; i < t.length; i++) {
      sum[i] += t[i];
    }
  }
  var peak = 0;
  for (final v in sum) {
    final a = v.abs();
    if (a > peak) peak = a;
  }
  final out = Int16List(len);
  if (peak == 0) return out;
  final k = 0.9 * 32767 / peak;
  for (var i = 0; i < len; i++) {
    out[i] = (sum[i] * k).round().clamp(-32768, 32767);
  }
  return out;
}

/// What of a take's audio is kept, around its notes (ms from beat 0): a
/// little before the first (an early attack) to after the last has rung.
const takeAudioFromMs = -300, takeAudioToMs = 6700;

/// [pcm] (16-bit mono at [rate], sample 0 at [startMs] on the take's
/// clock) cut to [takeAudioFromMs]–[takeAudioToMs] around beat 0 at
/// [beat0Ms]; silence where the mic hadn't started or had stopped.
Int16List takeAudio(Int16List pcm, int rate, int startMs, int beat0Ms) {
  final n = ((takeAudioToMs - takeAudioFromMs) * rate / 1000).round();
  final first = ((beat0Ms + takeAudioFromMs - startMs) * rate / 1000).round();
  final out = Int16List(n);
  for (var i = 0; i < n; i++) {
    final j = first + i;
    if (j >= 0 && j < pcm.length) out[i] = pcm[j];
  }
  return out;
}
