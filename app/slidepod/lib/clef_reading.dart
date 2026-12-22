import 'dart:math' as math;

import 'clef.dart';

/// Clef reading: a note appears on a staff in bass, tenor or alto clef;
/// play it on the horn before the time runs out. Eight notes a round; with
/// more than one clef picked, the clef changes every note.
///
/// The answer is the first note held [ClefReadingRules.holdMs], to the
/// nearest semitone, in any position. The octave must be right: reading
/// it an octave out is reading it wrong. Mirrored by the server's
/// App\Scoring\ClefReadingScorer.
class ClefReadingRules {
  ClefReadingRules._();

  static const version = 1;

  /// Notes in a round.
  static const notes = 8;

  /// How long a note must sound to be the answer.
  static const holdMs = 300;

  /// A gap in the readings shorter than this doesn't break a held note.
  static const gapMs = 100;

  /// The seconds a player can give each note.
  static const seconds = [3, 5, 8];

  /// The most readings a note's log keeps (and is judged on): 8 s at a
  /// pod's ~100 a second, with room.
  static const maxReadings = 1200;
}

/// The game a round is posted as.
const clefReadingGame = 'clef_reading';

/// The pitch classes dealt: the naturals, B♭ and E♭.
const _pitchClasses = {0, 2, 3, 4, 5, 7, 9, 10, 11};

/// Each clef's notes: its staff and a ledger line either side. Bass
/// E2–C4, tenor B2–G4, alto D3–B♭4.
const clefReadingSpan = {
  Clef.bass: (40, 60),
  Clef.tenor: (47, 67),
  Clef.alto: (50, 70),
};

/// The notes [clef] deals, low to high.
List<int> clefReadingNotes(Clef clef) {
  final (lo, hi) = clefReadingSpan[clef]!;
  return [
    for (var m = lo; m <= hi; m++)
      if (_pitchClasses.contains(m % 12)) m,
  ];
}

/// One note of a round: the clef it's written in, and the note.
typedef ClefCard = ({Clef clef, int midi});

/// A round's notes: [ClefReadingRules.notes] of them. The clefs take turns
/// in a shuffled order, so a mixed round changes clef every note; a note
/// never comes twice running.
List<ClefCard> clefReadingDeck(List<Clef> clefs, math.Random rng) {
  assert(clefs.isNotEmpty);
  final order = [...clefs]..shuffle(rng);
  final out = <ClefCard>[];
  int? last;
  for (var i = 0; i < ClefReadingRules.notes; i++) {
    final clef = order[i % order.length];
    final pool = [
      for (final m in clefReadingNotes(clef))
        if (m != last) m,
    ];
    final midi = pool[rng.nextInt(pool.length)];
    out.add((clef: clef, midi: midi));
    last = midi;
  }
  return out;
}

/// The nearest note (MIDI) to [hz].
int nearestMidi(double hz) =>
    (69 + 12 * math.log(hz / 440) / math.ln2).round();

/// Finds the answer in a note's readings: the first note held
/// [ClefReadingRules.holdMs] (a gap under [ClefReadingRules.gapMs] doesn't
/// break it). The readings pass through other notes while the slide
/// moves; those are too short to count.
class HeldNote {
  int? _midi, _since, _heard;

  /// The answer once found; it doesn't change after.
  int? answer;

  /// When it was found (ms from the note's start).
  int? at;

  /// The note sounding now, while it's being held (null: none).
  int? get sounding => answer ?? _midi;

  /// A reading [ms] after the note appeared: its pitch, null if none.
  void add(int ms, double? hz) {
    if (answer != null) return;
    if (hz == null || hz <= 30) {
      if (_heard != null && ms - _heard! > ClefReadingRules.gapMs) {
        _midi = _since = _heard = null;
      }
      return;
    }
    final m = nearestMidi(hz);
    if (m != _midi) {
      _midi = m;
      _since = ms;
    }
    _heard = ms;
    if (ms - _since! >= ClefReadingRules.holdMs) {
      answer = m;
      at = ms;
    }
  }
}

/// How a note went.
enum ClefMark { right, wrong, late }

/// One note played: the card, what was played (null: nothing in time),
/// and its readings ([ms, hz]) for the server.
class ClefNotePlayed {
  final ClefCard card;
  final int? played;
  final List<List<num?>> readings;
  const ClefNotePlayed(this.card, this.played, this.readings);

  ClefMark get mark => played == null
      ? ClefMark.late
      : played == card.midi
          ? ClefMark.right
          : ClefMark.wrong;
}

/// A finished round.
class ClefRound {
  final List<Clef> clefs;
  final int seconds;
  final List<ClefNotePlayed> notes;
  const ClefRound(this.clefs, this.seconds, this.notes);

  int get score => notes.where((n) => n.mark == ClefMark.right).length;

  /// "Mixed clefs" or "Tenor clef".
  String get label => clefs.length > 1 ? 'Mixed clefs' : clefs.first.label;

  /// Right of dealt, by clef.
  (int right, int of) byClef(Clef c) {
    final mine = notes.where((n) => n.card.clef == c);
    return (mine.where((n) => n.mark == ClefMark.right).length, mine.length);
  }

  /// The round as the server takes it: each note's clef, note, time limit
  /// and readings.
  List<Map<String, Object?>> get log => [
        for (final n in notes)
          {
            'clef': n.card.clef.name,
            'midi': n.card.midi,
            'limit_ms': seconds * 1000,
            'r': n.readings,
          },
      ];
}

/// The same judging from a logged note's readings (as the server does).
int? answerOf(List<List<num?>> readings, int limitMs) {
  final h = HeldNote();
  for (final r in readings) {
    final ms = r[0]!.toInt();
    if (ms > limitMs) break;
    h.add(ms, r[1]?.toDouble());
  }
  return h.answer;
}
