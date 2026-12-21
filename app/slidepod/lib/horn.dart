import 'dart:math' as math;

/// Which tubing the air goes through: the open horn, or a valve's
/// (trigger's) extra loop added to it.
///
/// A valve adds a fixed length of tubing, so with the slide out `s`
/// semitones (open-horn semitones, what the calibration measures) the horn
/// is `2^(s/12) + extra` times its 1st-position length, and partial `n`
/// sounds at `n·f0 / (2^(s/12) + extra)`. That's why trigger positions are
/// further apart than open ones: the slide adds the same length to a
/// longer horn.
///
/// Ideal lengths: a horn whose valve tuning slide is pulled (an F
/// attachment tuned to E) sits a little off these, well inside the games'
/// ±0.6 position.
enum Tubing {
  open('', 0, ''),
  f('F', 5, 'T'),
  gb('G♭', 4, 'G♭'),

  /// Both valves of an independent bass: F + G♭ tubing, about a D.
  both('D', 8, 'TT');

  /// The key it puts the horn in, how many semitones it lowers it, and the
  /// prefix for its positions ("T2").
  final String key;
  final int semitones;
  final String prefix;
  const Tubing(this.key, this.semitones, this.prefix);

  /// Extra tubing, as a fraction of the open horn's length in 1st.
  double get extra => switch (this) {
        open => 0,
        f => _extra(5),
        gb => _extra(4),
        both => _extra(5) + _extra(4),
      };

  static double _extra(int semis) => math.pow(2, semis / 12).toDouble() - 1;

  /// "F trigger", "G♭ valve", "both valves".
  String get name => switch (this) {
        open => 'open',
        f => 'F trigger',
        gb => 'G♭ valve',
        both => 'both valves',
      };

  /// Where the slide is (open-horn semitones) for this tubing's position
  /// [k] (1 = 1st).
  double slideSemis(int k) {
    final e = extra;
    return 12 *
        math.log(math.pow(2, (k - 1) / 12) * (1 + e) - e) /
        math.ln2;
  }

  /// This tubing's semitones (0 = its 1st) with the slide at [s]
  /// open-horn semitones.
  double tubingSemis(double s) {
    final e = extra;
    return 12 * math.log((math.pow(2, s / 12) + e) / (1 + e)) / math.ln2;
  }

  /// The slide (open-horn semitones) at which partial [n] of this tubing
  /// sounds [freq] on a horn whose open fundamental is [f0]; null if no
  /// slide does.
  double? slideForPitch(double freq, int n, double f0) {
    final r = n * f0 / freq - extra;
    return r > 0 ? 12 * math.log(r) / math.ln2 : null;
  }

  /// [Spot.slack] per position past 1st.
  static const double slackPerPosition = 0.25;

  /// Positions this tubing reaches before the slide runs out (a little past
  /// 7th): F T1–T6, G♭ 1–6, both 1–5.
  int get positions {
    var k = 1;
    while (k < 7 && slideSemis(k + 1) <= Horn.slideEnd) {
      k++;
    }
    return k;
  }
}

/// How far (semitones) the slide can stray from a shown position before
/// the display moves on to another. Rounding flips at the halfway point and
/// flickers there with sensor noise; with this, a position shown stays
/// until the slide is clearly at another. (Live also uses it to judge which
/// position a note is played in: [LivePosition].)
const double positionHold = 0.6;

/// The open position (1–7) to show for the slide at [semis] (0 = 1st):
/// [held], the one shown before, while the slide is within [tolerance] of
/// it; otherwise the nearest.
int holdPosition(int? held, double semis, {double tolerance = positionHold}) =>
    held != null && (semis - (held - 1)).abs() <= tolerance
        ? held
        : (1 + semis.round()).clamp(1, 7);

/// A place to play a note: a position on a tubing, as one number (the
/// form the round logs use): open 1–7, F 11–16, G♭ 21–26, both 31–35.
extension type const Spot(int code) {
  Spot.of(Tubing t, int position) : this(t.index * 10 + position);

  Tubing get tubing => Tubing.values[code ~/ 10];
  int get position => code % 10;

  /// Where the slide is for it, in open-horn semitones (0 = 1st).
  double get semis =>
      tubing == Tubing.open ? position - 1.0 : tubing.slideSemis(position);

  /// Extra room (semitones) further out than [semis] for a valve's
  /// position, growing the further out it is: T6 to about 7.6 beyond the
  /// usual window. Low notes on a valve sit further out than the ideal
  /// tubing says (C2 with an F trigger is played nearly off the end of the
  /// slide, not at 6.4), and the pitch, not the slide, says the trigger is
  /// down.
  double get slack => tubing == Tubing.open ? 0 : Tubing.slackPerPosition * (position - 1);

  /// Whether the slide at [s] counts as here: within [tolerance] of it, and
  /// for a valve's, [slack] more further out.
  bool contains(double s, double tolerance) =>
      s >= semis - tolerance && s <= semis + tolerance + slack;

  /// How far the slide at [s] is from here, in semitones: none within
  /// [slack] further out.
  double distanceTo(double s) =>
      s < semis ? semis - s : math.max(0.0, s - semis - slack);

  /// The open position nearest the slide there (1–7).
  int get nearest => (1 + semis.round()).clamp(1, 7);

  /// "3", "T2", "G♭4", "TT1".
  String get label => '${tubing.prefix}$position';
}

/// A pitch matched to the horn: which tubing and partial, and where the
/// slide (open-horn semitones) would be for it.
typedef PitchHit = ({Tubing tubing, int partial, double semis});

/// The kinds of trombone the app knows, as the account's instrument kinds.
enum Horn {
  tenor('tenor', 'Tenor', 'B♭ tenor, no trigger', 34, [Tubing.open]),
  tenorF('tenor_f', 'Tenor with F attachment', 'B♭ tenor with an F trigger', 34,
      [Tubing.open, Tubing.f]),
  bass('bass', 'Bass', 'Two independent valves: F and G♭', 34,
      [Tubing.open, Tubing.f, Tubing.gb, Tubing.both]),
  alto('alto', 'Alto', 'E♭ alto', 39, [Tubing.open]);

  /// The instrument kind on the account (Instrument.kind).
  final String kind;
  final String label, detail;

  /// MIDI note of the pedal (fundamental) in 1st: B♭1, or E♭2 for alto.
  final int fundamentalMidi;

  /// The tubings it can play on, open first.
  final List<Tubing> tubings;

  const Horn(this.kind, this.label, this.detail, this.fundamentalMidi,
      this.tubings);

  /// For an instrument kind; null for one the app has no model of
  /// ("other").
  static Horn? ofKind(String? kind) {
    for (final h in values) {
      if (h.kind == kind) return h;
    }
    return null;
  }

  /// Furthest the slide goes, in open semitones: 7th is 6, and most slides
  /// go a little past it.
  static const double slideEnd = 6.5;

  /// The pedal's frequency in 1st (Hz).
  double get f0 => 440.0 * math.pow(2, (fundamentalMidi - 69) / 12);

  bool get hasValves => tubings.length > 1;
  bool get isAlto => this == alto;

  /// Valve tubings only.
  List<Tubing> get valves => tubings.skip(1).toList();

  /// Semitones above the pedal of partial [n] (equal-tempered, as charts
  /// show it): 12, 19, 24, 28, 31, 34, 36, 38, 40 for the 2nd–10th.
  static int partialSemis(int n) => (12 * math.log(n) / math.ln2).round();

  /// MIDI note of partial [n] in [position] on [tubing].
  int midiAt(int n, int position, [Tubing tubing = Tubing.open]) =>
      fundamentalMidi + partialSemis(n) - tubing.semitones - (position - 1);

  int midiAtSpot(int n, Spot s) => midiAt(n, s.position, s.tubing);

  /// Every spot on this horn: the open positions, then each valve's.
  List<Spot> get spots => [
        for (final t in tubings)
          for (var k = 1; k <= (t == Tubing.open ? 7 : t.positions); k++)
            Spot.of(t, k),
      ];

  /// Whether [s] plays [midi] (partials 1–10, the pedal too: B♭1 in 1st
  /// to E1 in 7th, and with a valve down to C1 in T6 on F; a valve's up to
  /// [valveTopPartial]).
  bool plays(Spot s, int midi) {
    for (var n = 1; n <= 10; n++) {
      if (!valvePartial(s.tubing, n)) continue;
      if (midiAtSpot(n, s) == midi) return true;
    }
    return false;
  }

  /// The highest note (MIDI) looked for on a valve: C3. Above it the
  /// trigger is hardly ever used, so a note there is always the open
  /// horn's: no valve positions, no trigger warnings.
  static const int triggerTop = 48;

  /// Whether [midi] is looked for on [t] at all: the notes players use
  /// the valve for. Nothing above C3; and on the F side, of the partial
  /// at the bottom of the bass clef staff only B♭2, B2 and C3 (T3–T1):
  /// G♭2–A2 are played open (G2 in 4th, not T6).
  static bool valveNote(Tubing t, int midi) =>
      t == Tubing.open ||
      (midi <= triggerTop && !(t == Tubing.f && midi >= 42 && midi <= 45));

  /// The highest partial a valve is looked for on: the 3rd. Above it the
  /// valve's notes in range are ones nobody plays that way (C3 in T6,
  /// played in open 6th or T1; C3 in TT3 on a bass).
  static const int valveTopPartial = 3;

  /// Whether partial [n] on [t] is one players use: any open, only
  /// 2–[valveTopPartial] on a valve.
  static bool valvePartial(Tubing t, int n) =>
      t == Tubing.open || n <= valveTopPartial;

  /// Slides closer than this (semitones) are one place to the sensor.
  static const double sameSlide = 0.25;

  /// Whether playing [midi] at [s] can be told from the open horn: not on
  /// a valve when an open position gives the note with the slide in the
  /// same place (F3 in T1 is F3 in open 1st). Pitch and slide are the
  /// same; only the thumb differs, and the app can't see that.
  bool tellable(Spot s, int midi) =>
      s.tubing == Tubing.open ||
      !spots.any((o) =>
          o.tubing == Tubing.open &&
          (o.semis - s.semis).abs() < sameSlide &&
          plays(o, midi));

  /// Where [midi] is being played with the slide at [semis]: of the spots
  /// that give it and count the slide as there ([Spot.contains] with
  /// [tolerance]), the nearest, the open horn's winning unless a valve's
  /// is [openBias] nearer. Null if none. E3 is open 2nd and T2, only a
  /// third of a semitone apart: this is how they're told.
  ///
  /// [shift]: how far from the chart the calibrated horn plays [midi] at
  /// each spot; the slide is taken back by each spot's own before it's
  /// judged there. Null: the chart.
  Spot? spotFor(int midi, double semis, double tolerance,
      {double Function(Spot s)? shift, bool openOnly = false}) {
    Spot? best;
    var bestD = double.infinity;
    for (final s in spots) {
      if (openOnly && s.tubing != Tubing.open) continue;
      if (!valveNote(s.tubing, midi)) continue;
      final at = semis - (shift?.call(s) ?? 0);
      if (!s.contains(at, tolerance) || !plays(s, midi)) continue;
      final d = s.distanceTo(at) + (s.tubing == Tubing.open ? 0 : openBias);
      if (d < bestD) {
        bestD = d;
        best = s;
      }
    }
    return best;
  }

  /// Where [midi] has to be played with a valve, from the pitch alone: the
  /// only spot that gives it on the 1st–4th partials (a pedal too: B♭1 is
  /// open 1st or, on a bass, TT5; C1 is T6), or the one nearest
  /// [near] (the slide's last reading) when every other is at least
  /// [apart] semitones further; null when the pitch can't say, or it's an
  /// open position (the open horn goes by the sensor, which reads well
  /// there). A [fresh] reading (this moment's, not [near]'s history)
  /// within [freshTolerance] of an open spot for it says it's there: back
  /// in from T6 to open 4th for G2, the history still says far out.
  /// Low partials only: a note
  /// can't be lipped a semitone there, so in tune means the slide is there
  /// (C2 with an F trigger is T6, whatever a jumpy reading far out says).
  Spot? placeByPitch(int midi,
      {double? near, double apart = 1, double? fresh, double freshTolerance = 0.6}) {
    final c = [
      for (final s in spots)
        if (valveNote(s.tubing, midi))
          for (var n = 1; n <= 4; n++)
            if (valvePartial(s.tubing, n) && midiAtSpot(n, s) == midi) s,
    ];
    if (fresh != null &&
        c.any((s) =>
            s.tubing == Tubing.open && (fresh - s.semis).abs() <= freshTolerance)) {
      return null;
    }
    Spot? pick() {
      if (c.isEmpty) return null;
      if (c.length == 1) return c.single;
      if (near == null) return null;
      c.sort((a, b) => (a.semis - near).abs().compareTo((b.semis - near).abs()));
      final gap = (c[1].semis - near).abs() - (c[0].semis - near).abs();
      return gap >= apart ? c[0] : null;
    }

    final s = pick();
    return s == null || s.tubing == Tubing.open ? null : s;
  }

  /// How much nearer (semitones) a valve's match must be than the open
  /// horn's to be taken: where both give the note at the same slide (F3
  /// in 1st, open or with the F trigger) the player is most likely open.
  static const double openBias = 0.15;

  /// Matches [freq] to the tubing and partial ([minPartial]–[maxPartial])
  /// that put the slide nearest [sensedSemis], within [maxDistance]; null
  /// if nothing plausible. This is how the trigger is told: the slide is
  /// where the ToF says, so only one tubing plays that note there.
  PitchHit? resolve(double freq, double sensedSemis,
      {double maxDistance = 1.0,
      int minPartial = 2,
      int maxPartial = 8,
      bool openOnly = false}) {
    PitchHit? best;
    var bestDist = double.infinity;
    final midi = (69 + 12 * math.log(freq / 440) / math.ln2).round();
    for (final t in openOnly ? const [Tubing.open] : tubings) {
      if (!valveNote(t, midi)) continue;
      final open = t == Tubing.open;
      final end = open ? 6.0 : t.slideSemis(t.positions);
      for (var n = minPartial; n <= maxPartial; n++) {
        if (!valvePartial(t, n)) continue;
        final s = t.slideForPitch(freq, n, f0);
        if (s == null || s < -0.5 || s > end + 0.5) continue;
        // A valve's note played further out than the ideal tubing has it
        // is still that note: the slack of its position counts as there.
        final slack = open
            ? 0.0
            : Tubing.slackPerPosition * math.max(0, t.tubingSemis(s));
        final raw = sensedSemis > s
            ? math.max(0.0, sensedSemis - s - slack)
            : s - sensedSemis;
        // Out of reach first, so the bias can't rank one above a match
        // that's in reach.
        if (raw > maxDistance) continue;
        final d = raw + (t == Tubing.open ? 0 : openBias);
        if (d < bestDist) {
          bestDist = d;
          best = (tubing: t, partial: n, semis: s);
        }
      }
    }
    return best;
  }
}

/// Where the slide has been lately, for placing a note by its pitch
/// ([Horn.placeByPitch]): the furthest out it's read in the last moment.
/// Far out the sensor reads short or nothing, never long, so the furthest
/// recent reading is the best guess, and no reading at all means it's far
/// out (it only goes blind past about 6th). Coming back in, it follows at
/// [decayPerSec].
class FarReading {
  static const double decayPerSec = 3.0;

  /// Taken as the slide's place while the sensor reads nothing.
  static const double blindSemis = 6.0;

  double? _semis;

  double? get semis => _semis;

  /// Feeds a reading ([semis] null: none) [dtSec] after the last.
  double update(double? semis, double dtSec) {
    final prev = _semis == null ? null : _semis! - decayPerSec * dtSec;
    final now = semis ?? blindSemis;
    return _semis = prev == null || now > prev ? now : prev;
  }

  void reset() => _semis = null;
}
