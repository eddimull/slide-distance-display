import 'dart:math' as math;

import 'long_tones.dart' show median;

/// Slide Speed: a short figure played to the click, then again faster,
/// until it isn't clean. Each pass is one bar, a note a beat (Two notes:
/// two half notes), then a bar's rest that counts in the next tempo. A round is [SpeedRules.patterns]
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
  twoNotes('Two notes', 'Two half notes: A then B', [
    [
      [53, 52], // F3–E3, 1st–2nd
      [46, 45], // B♭2–A2, 1st–2nd
      [58, 57], // B♭3–A3, 1st–2nd
      [51, 50], // E♭3–D3, 3rd–4th
    ],
    [
      [53, 51], // F3–E♭3, 1st–3rd
      [46, 44], // B♭2–A♭2, 1st–3rd
      [57, 55], // A3–G3, 2nd–4th
      [50, 48], // D3–C3, 4th–6th
    ],
    [
      [53, 50], // F3–D3, 1st–4th
      [46, 43], // B♭2–G2, 1st–4th
      [58, 55], // B♭3–G3, 1st–4th
      [51, 48], // E♭3–C3, 3rd–6th
    ],
    [
      [51, 47], // E♭3–B2, 3rd–7th
      [52, 48], // E3–C3, 2nd–6th
      [53, 48], // F3–C3, 1st–6th
      [46, 41], // B♭2–F2, 1st–6th
    ],
  ]),
  // Two notes' pairs turned round: the slide coming in.
  twoNotesIn('Two notes in', 'Two half notes, the slide coming in', [
    [
      [52, 53], // E3–F3, 2nd–1st
      [45, 46], // A2–B♭2, 2nd–1st
      [57, 58], // A3–B♭3, 2nd–1st
      [50, 51], // D3–E♭3, 4th–3rd
    ],
    [
      [51, 53], // E♭3–F3, 3rd–1st
      [44, 46], // A♭2–B♭2, 3rd–1st
      [55, 57], // G3–A3, 4th–2nd
      [48, 50], // C3–D3, 6th–4th
    ],
    [
      [50, 53], // D3–F3, 4th–1st
      [43, 46], // G2–B♭2, 4th–1st
      [55, 58], // G3–B♭3, 4th–1st
      [48, 51], // C3–E♭3, 6th–3rd
    ],
    [
      [47, 51], // B2–E♭3, 7th–3rd
      [48, 52], // C3–E3, 6th–2nd
      [48, 53], // C3–F3, 6th–1st
      [41, 46], // F2–B♭2, 6th–1st
    ],
  ]),
  boomerang('Boomerang', 'Out and back: A B A', [
    [
      [53, 52, 53], // F3 E3 F3: 1 2 1
      [46, 45, 46], // B♭2 A2 B♭2: 1 2 1
      [50, 51, 50], // D3 E♭3 D3: 4 3 4
    ],
    [
      [53, 51, 53], // F3 E♭3 F3: 1 3 1
      [55, 57, 55], // G3 A3 G3: 4 2 4
      [48, 50, 48], // C3 D3 C3: 6 4 6
    ],
    [
      [53, 50, 53], // F3 D3 F3: 1 4 1
      [46, 43, 46], // B♭2 G2 B♭2: 1 4 1
      [58, 55, 58], // B♭3 G3 B♭3: 1 4 1
      [48, 51, 48], // C3 E♭3 C3: 6 3 6
    ],
    [
      [47, 51, 47], // B2 E♭3 B2: 7 3 7
      [53, 48, 53], // F3 C3 F3: 1 6 1
      [41, 46, 41], // F2 B♭2 F2: 6 1 6
    ],
  ]),
  arpeggios('Arpeggios', 'Up or down the chord', [
    [
      [53, 57, 62, 65], // D minor, up: 1 2 1 1
      [65, 60, 57, 53], // F major, down: 1 3 2 1
      [51, 55, 60, 63], // C minor, up: 3 4 3 3
      [65, 60, 56, 53], // F minor, down: 1 3 3 1
    ],
    [
      [46, 50, 53, 58], // B♭ major, up: 1 4 1 1
      [63, 58, 55, 51], // E♭ major, down: 3 1 4 3
      [50, 55, 58, 62], // G minor, up: 4 4 1 1
      [62, 57, 53, 50], // D minor, down: 1 2 1 4
      [44, 48, 51, 56], // A♭ major, up: 3 6 3 3
    ],
    [
      [48, 52, 55, 60], // C major, up: 6 2 4 3
      [57, 52, 48, 45], // A minor, down: 2 2 6 2
      [48, 52, 57, 60], // A minor, up: 6 2 2 3
    ],
    [
      [41, 45, 48, 53], // F major, up: 6 2 6 1
      [60, 57, 53, 48], // F major, down: 3 2 1 6
      [44, 48, 53, 56], // F minor, up: 3 6 1 3
      [57, 53, 48, 45], // F major, down: 2 1 6 2
    ],
  ]),
  fourNote('Four-note patterns', 'Turns and steps, every position', [
    [
      [48, 50, 51, 53], // C3 D3 E♭3 F3: 6 4 3 1
      [41, 43, 45, 46], // F2 G2 A2 B♭2: 6 4 2 1
      [53, 51, 50, 51], // F3 E♭3 D3 E♭3: 1 3 4 3
      [58, 57, 55, 57], // B♭3 A3 G3 A3: 1 2 4 2
    ],
    [
      [53, 50, 51, 48], // F3 D3 E♭3 C3: 1 4 3 6
      [55, 53, 51, 50], // G3 F3 E♭3 D3: 4 1 3 4
      [51, 48, 50, 46], // E♭3 C3 D3 B♭2: 3 6 4 1
      [58, 55, 57, 53], // B♭3 G3 A3 F3: 1 4 2 1
    ],
    [
      [52, 48, 50, 53], // E3 C3 D3 F3: 2 6 4 1
      [45, 41, 43, 46], // A2 F2 G2 B♭2: 2 6 4 1
      [51, 47, 48, 50], // E♭3 B2 C3 D3: 3 7 6 4
      [57, 53, 52, 48], // A3 F3 E3 C3: 2 1 2 6
    ],
    [
      [46, 48, 50, 46], // B♭2 C3 D3 B♭2: 1 6 4 1
      [50, 46, 48, 45], // D3 B♭2 C3 A2: 4 1 6 2
      [53, 48, 50, 46], // F3 C3 D3 B♭2: 1 6 4 1
      [41, 46, 43, 45], // F2 B♭2 G2 A2: 6 1 4 2
    ],
  ]);

  final String title, blurb;

  /// The figures by how far the slide moves: the first tier's biggest
  /// move is a position or two, the last's four to six. A round plays one
  /// of each, in order ([pickFigures]).
  final List<List<List<int>>> tiers;

  const SpeedLevel(this.title, this.blurb, this.tiers);

  /// The figures, as written, the tiers one after another: a figure's
  /// index in a round's log.
  List<List<int>> get figures => [for (final t in tiers) ...t];

  /// The tier figure [i] is in.
  int tierOf(int i) {
    var at = 0;
    for (final (k, t) in tiers.indexed) {
      at += t.length;
      if (i < at) return k;
    }
    throw RangeError.index(i, figures);
  }

  /// The notes of a pass of figure [i], each [noteBeats] long.
  List<int> pass(int i) => figures[i];

  /// How long each note is (beats): Two notes' (out and in) are half
  /// notes, a bar between them; the others' quarters.
  int get noteBeats => this == twoNotes || this == twoNotesIn ? 2 : 1;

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

  /// A note's window opens this far before its beat (beats) and closes as
  /// far before the next note's; it must land by [lateBeats] after the
  /// beat.
  static const earlyBeats = 0.25, lateBeats = 0.25;

  /// When a note [noteBeats] long stops being looked at (ms after its
  /// beat): a sixteenth before the next note.
  static double windowEndMs(int bpm, int noteBeats) =>
      (noteBeats - earlyBeats) * msPerBeat(bpm);

  /// Landed: the note sounding, within this of in tune (cents: nearer it
  /// than any other note), [arriveReadings] readings running (a slide
  /// passing through doesn't). The pitch says when the player got there:
  /// the slide's reading is off by tens of mm where the calibration has
  /// drifted, and wanders 3-5 mm with nothing moving. An F2 in tune 71 ms
  /// after its beat read 29 mm short and "landed" at 500 (2026-12-20).
  static const arriveCents = 50.0;
  static const arriveReadings = 2;

  /// With no pitch heard in a note's window at all (a pod that hears
  /// nothing, the mic off), landed: the slide within this of where the
  /// note plays (mm), [arriveReadings] readings running.
  static const arriveMm = 25.0;

  /// Let go: the slide off, or another note, this many readings running.
  static const leaveReadings = 2;

  /// A tongued note arrives at its attack, not when its pitch is first
  /// found: the pod needs a window of sound to name a pitch, so it comes
  /// 60-80 ms after the tongue (a 2026-12-20 capture, 47 tongued notes),
  /// and a slurred note, its pitch gliding in, pays none of it. The attack
  /// is the level rising from a dip at least [attackRise] times (and to
  /// [attackMinMg], what the pod hears as sound), at most
  /// [attackLookbackMs] before the pitch was found (the pod's knock filter
  /// once held a pitch back 220 ms after the dip, the attack 3x louder
  /// than the note), with no pitch between, or only the note's on its way
  /// in.
  static const attackLookbackMs = 250;
  /// On that capture, 1.5 found the attack of 36 of 59 tongued notes
  /// (2: 32; 1.3: 39, but it moved 14 of 15 slurred starts). Most of the
  /// rest were found 20-40 ms after the note before stopped.
  static const attackRise = 1.5;
  static const attackMinMg = 15.0;

  /// The pod stamps its sound at the middle of its window, so the first
  /// window an attack rises in is stamped before the sound began: against
  /// the phone's mic, 39 ms (median of 9 tongued notes, 27-42; 2026-12-20,
  /// pod 63FC). The attack is put that much later (no later than the pitch
  /// found). The pitch found was 3 ms after the mic heard the note: none.
  static const attackStampedEarlyMs = 39;

  /// The slide's let go when it's this far off the note (mm): about half
  /// way to the next position. Less, it's settling: landing, the slide
  /// overshoots 25–30 mm and comes back (2026-12-19, bass, rev 0.3 pod).
  static const leaveMm = 50.0;

  /// Further than this it isn't the note (another note, another partial).
  static const notTheNoteCents = 100.0;

  /// A pitch this near one of the note's harmonics or subharmonics (2x,
  /// 3x, 4x: an octave, an octave and a fifth, two octaves; up or down),
  /// after it sounded, is the pod slipping, not another note: it doesn't
  /// let go. (No fifth: figures move by fifths.)
  static const slipCents = [1200.0, 1902.0, 2400.0];
  static const slipToleranceCents = 60.0;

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

  /// How far off the note, the slide's [mm] and the pitch's [cents]
  /// together; by the pitch alone where the slide isn't judged ([mm]
  /// null: past [slideJudgedToMm]).
  static double distance(double? mm, double cents) =>
      math.sqrt((mm ?? 0) * (mm ?? 0) + cents * cents);

  /// Past this far from the pod (raw mm), the slide isn't judged: the
  /// pod's sensor sees only the crossbar out there and, at its slower
  /// timing, scatters 25-65 mm held still (6th-7th; tof_vl53l4cd.h), the
  /// width of the rings. On 2026-12-20 (pod 63FC, just calibrated) every
  /// note out there read 15-60 mm off what its pitch said: an F2 in tune
  /// to 2 cents read 33 mm short. Its readings neither land, leave nor
  /// count where the note sat; the pitch says. The pod switches to that
  /// timing at the same 500 (TOF_FAR_ABOVE_MM).
  static const slideJudgedToMm = 500.0;

  /// A ring's points: 10 for X or 10, then 9 to 6, 0 outside.
  static int ring(double? mm, double cents) {
    final d = distance(mm, cents);
    for (var i = 0; i < rings.length; i++) {
      if (d <= rings[i]) return i == 0 ? 10 : 11 - i;
    }
    return 0;
  }

  /// The timing rings' outer edges (ms from the beat, early or late): X,
  /// 10, 9, 8, 7; 6 out to the window's edge ([lateMs]). The same at every
  /// tempo: at 150 only the inner ones are left. No narrower than 25: the
  /// pod places a note's start to about ±30 ms (2026-12-20).
  static const timingRings = [25.0, 50.0, 75.0, 100.0, 125.0];

  /// A landing's timing ring: 10 for X or 10, then 9 to 6.
  static int timingRing(int arriveMs) {
    final d = arriveMs.abs();
    for (var i = 0; i < timingRings.length; i++) {
      if (d <= timingRings[i]) return i == 0 ? 10 : 11 - i;
    }
    return 6;
  }

  /// A note's points at [bpm]: 0 if it never landed, landed late, didn't
  /// sound or was let go before its window closed; else its timing ring
  /// times its ring (pitch and slide, or the pitch alone where the slide
  /// isn't judged) times the tempo's step: on time and on the note both
  /// count.
  static int points(SpeedNote n, int bpm) {
    final a = n.arriveMs, mm = n.mm, c = n.cents;
    if (a == null ||
        c == null ||
        n.leftMs != null ||
        a > lateMs(bpm)) {
      return 0;
    }
    return timingRing(a) * ring(mm, c) * step(bpm);
  }

  static bool clean(SpeedNote n, int bpm) => points(n, bpm) > 0;
}

/// A note as played: when the slide landed (ms from its beat, − early;
/// null: never), where it sat once there (mm off where the note plays in
/// tune, + long), the pitch then (cents; null: not the note), and when it
/// was let go before its window closed (ms from its beat; null: held).
typedef SpeedNote = ({int? arriveMs, double? mm, double? cents, int? leftMs});

/// A note that never landed.
const SpeedNote missedNote = (
  arriveMs: null,
  mm: null,
  cents: null,
  leftMs: null,
);

/// One reading in a note's window: [ms] from its beat, the slide [mm] off
/// where this horn plays the note (null: no reading; infinite: nowhere
/// near) and the pitch [cents] off it (null: none).
typedef SpeedReading = ({int ms, double? mm, double? cents});

/// The pod's sound at [ms] (from the note's beat, as [SpeedReading]): its
/// [level] (mg; null: not known) and its pitch [cents] off the note (null:
/// none).
typedef SpeedSound = ({int ms, double? level, double? cents});

/// When the note found in tune at [arriveMs] was attacked: the first of
/// [sound] (in order) rising [SpeedRules.attackRise] times or more from a
/// dip before [arriveMs], within [SpeedRules.attackLookbackMs], put
/// [SpeedRules.attackStampedEarlyMs] later (no later than [arriveMs]);
/// [arriveMs] where there's none (a slur: the sound never dipped).
///
/// Back from the pitch, the walk stops at a pitch that isn't this note
/// (more than [SpeedRules.notTheNoteCents] off), or nearer the note
/// before ([prev]: cents from this one) than this one: the note before, or
/// the old note tongued and slid from. F3 before E3 is only 100 cents off
/// (98, a little flat): F3's attack isn't E3's. A dip at the lookback's edge, still
/// falling before it, isn't one: the sound swelled.
int attackOf(List<SpeedSound> sound, int arriveMs, {double? prev}) {
  var end = sound.length;
  while (end > 0 && sound[end - 1].ms > arriveMs) {
    end--;
  }
  if (end == 0) return arriveMs;
  var first = end - 1;
  var edge = false;
  while (first > 0) {
    final s = sound[first - 1];
    if (arriveMs - s.ms > SpeedRules.attackLookbackMs) {
      edge = true;
      break;
    }
    final c = s.cents;
    if (c != null &&
        (c.abs() > SpeedRules.notTheNoteCents ||
            (prev != null && (c - prev).abs() < c.abs()))) {
      break;
    }
    first--;
  }
  // The dip: the quietest, the latest of equals.
  int? dip;
  for (var i = first; i < end; i++) {
    final l = sound[i].level;
    if (l == null) continue;
    if (dip == null || l <= sound[dip].level!) dip = i;
  }
  if (dip == null || (edge && dip == first)) return arriveMs;
  final floor = math.max(
    sound[dip].level! * SpeedRules.attackRise,
    SpeedRules.attackMinMg,
  );
  for (var i = dip + 1; i < end; i++) {
    final l = sound[i].level;
    if (l != null && l >= floor) {
      return math.min(sound[i].ms + SpeedRules.attackStampedEarlyMs, arriveMs);
    }
  }
  return arriveMs;
}

/// A note measured from its window's readings, in order.
///
/// It's let go ([SpeedNote.leftMs]) when, after the note has sounded,
/// the next note ([next]: cents from this one; null: any other note)
/// does, for [SpeedRules.leaveReadings] readings running (a reading with
/// no pitch, as a silence, neither counts nor starts the count again). Only the next
/// note: with the slide on its way the pod can hear nonsense (a G2 left
/// for B♭2 read -972 and -870 cents, "stopped early", 2026-12-20).
/// Its window closes a sixteenth before the next beat, so a note played
/// ahead of the beat lets the one before it go early. A silence isn't
/// letting go (a tongued note has a gap), and neither is the slide
/// moving off: a big move starts before the beat to land on it (an E♭3
/// left 40 ms before its window closed for a C3 in 6th that landed 17 ms
/// early, 2026-12-20), and landing too early costs its timing ring. Once
/// the slide's off ([SpeedRules.leaveMm]), where it sat is measured only
/// up to there.
///
/// It arrives at the first of [SpeedRules.arriveReadings] readings near
/// enough; a reading with nothing (the pod lost the pitch for a moment, a
/// C3 within 38 cents in time and then late, 2026-12-20) neither counts
/// nor starts the count again.
///
/// Found in tune, with the pod's [sound] around it, a tongued note
/// arrives at its attack ([attackOf]; [prev]: the note before, in cents
/// from this one), but not before its window opens.
SpeedNote measureSpeedNote(
  List<SpeedReading> readings, {
  List<SpeedSound>? sound,
  double? next,
  double? prev,
}) {
  int? arrive;
  var run = 0, start = 0;
  var from = readings.length;
  // By the pitch (see [SpeedRules.arriveCents]); by the slide only when
  // nothing was heard.
  final heard = readings.any((r) => r.cents != null);
  for (var i = 0; i < readings.length; i++) {
    final mm = readings[i].mm, c = readings[i].cents;
    final v = heard ? c : mm;
    if (v == null) continue;
    if (v.abs() <= (heard ? SpeedRules.arriveCents : SpeedRules.arriveMm)) {
      if (run++ == 0) start = i;
      if (run == SpeedRules.arriveReadings) {
        from = start;
        arrive = readings[from].ms;
        break;
      }
    } else {
      run = 0;
    }
  }
  if (arrive == null) return missedNote;
  if (heard && sound != null) {
    arrive = math.max(
      attackOf(sound, arrive, prev: prev),
      readings.first.ms,
    );
  }
  // Nearer the next note than this one is the next note: a half step
  // apart, E3 a little sharp is under 100 cents from F3 too.
  bool isNote(double? c) =>
      c != null &&
      c.abs() <= SpeedRules.notTheNoteCents &&
      (next == null || c.abs() <= (c - next).abs());
  // The note's harmonics (2x, 3x, 4x up or down) are the pod, not another
  // note: its pitch can slip to one and stay there. On 2026-12-20 an A3
  // held still and in tune read as A2 for 350 ms, and a G2 as its 3rd
  // harmonic (+1942 cents) for 60 ms: both "stopped early".
  bool slipped(double c) => SpeedRules.slipCents.any(
    (h) => (c.abs() - h).abs() <= SpeedRules.slipToleranceCents,
  );
  // Let go: (once it has sounded) another note. The slide off it ends
  // where it sat, but isn't letting go.
  var until = readings.length;
  int? left;
  var sounded = false, near = false, off = 0, other = 0, otherFrom = 0;
  for (var i = from; i < readings.length; i++) {
    final r = readings[i];
    // No reading (the sensor dropped one) neither leaves nor stays. Landed
    // by the pitch, the slide can still read on its way in: it leaves only
    // once it's been near.
    final mm = r.mm;
    if (mm != null) {
      if (mm.abs() <= SpeedRules.leaveMm) near = true;
      off = near && mm.abs() > SpeedRules.leaveMm ? off + 1 : 0;
    }
    if (isNote(r.cents)) {
      sounded = true;
      other = 0;
    } else if (sounded &&
        r.cents != null &&
        // A slip is the pod, even where it reads as the next note (the
        // last note's next is the figure's first again: an octave below,
        // in an arpeggio).
        !slipped(r.cents!) &&
        (next == null ||
            (r.cents! - next).abs() <= SpeedRules.notTheNoteCents)) {
      if (other++ == 0) otherFrom = i;
    } else if (r.cents != null) {
      other = 0;
    }
    if (other == SpeedRules.leaveReadings) {
      left = readings[otherFrom].ms;
      until = math.min(until, otherFrom);
      break;
    }
    if (off == SpeedRules.leaveReadings) {
      until = math.min(until, i - SpeedRules.leaveReadings + 1);
    }
  }
  final held = readings.sublist(from, until);
  final mms = [for (final r in held) ?r.mm];
  // The pitch once the note's beat has come and the slide is there.
  final cents = [
    for (final r in held)
      if (r.ms >= 0 && isNote(r.cents)) r.cents!,
  ];
  return (
    arriveMs: arrive,
    mm: mms.isEmpty
        ? null
        : median(mms).clamp(-SpeedRules.maxMm, SpeedRules.maxMm),
    cents: cents.isEmpty ? null : median(cents),
    leftMs: left,
  );
}

/// How long the slide took between notes: from letting one go to landing
/// on the next (ms), each pair in turn; null where it can't be told (a
/// note missed, or both played in the same place).
///
/// [track] is the pass's slide readings ([ms] from its first beat, [mm]
/// as the pod reads), [beatMs] a beat, and [pass] its notes as measured,
/// each [noteBeats] long.
List<int?> travelTimes(
  List<({int ms, double mm})> track,
  double beatMs,
  List<SpeedNote> pass, {
  int noteBeats = 1,
}) {
  int? at(int j) => pass[j].arriveMs == null
      ? null
      : (j * noteBeats * beatMs).round() + pass[j].arriveMs!;
  // When note j's time is over: the next note's landing, or its beat if
  // it was missed; the last note's, never.
  int? endOf(int j) => j + 1 >= pass.length
      ? null
      : at(j + 1) ?? ((j + 1) * noteBeats * beatMs).round();
  // Where the slide sat on note j: its readings from landing to the next
  // note's landing.
  double? sat(int j, int? to) {
    final from = at(j);
    if (from == null) return null;
    final mms = [
      for (final r in track)
        if (r.ms >= from && (to == null || r.ms < to)) r.mm,
    ];
    return mms.isEmpty ? null : median(mms);
  }

  return [
    for (var j = 0; j + 1 < pass.length; j++)
      () {
        final a = at(j), b = at(j + 1);
        if (a == null || b == null) return null;
        final here = sat(j, b), there = sat(j + 1, endOf(j + 1));
        if (here == null ||
            there == null ||
            (here - there).abs() <= SpeedRules.arriveMm) {
          return null;
        }
        // Let go: the last reading still on note j before landing on j+1.
        int? leave;
        for (final r in track) {
          if (r.ms >= b) break;
          if (r.ms >= a && (r.mm - here).abs() <= SpeedRules.arriveMm) {
            leave = r.ms;
          }
        }
        return leave == null ? null : b - leave;
      }(),
  ];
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
            SpeedRules.ring(x.$1.mm, x.$1.cents!) >= 10,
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
  /// cents, left ms] (mm and cents to a tenth; nulls as they are).
  List<Map<String, Object?>> get log => [
    for (final f in figures)
      {
        'figure': f.figure,
        'passes': [
          for (final p in f.passes)
            [
              for (final n in p)
                [n.arriveMs, _tenth(n.mm), _tenth(n.cents), n.leftMs],
            ],
        ],
      },
  ];

  static double? _tenth(double? x) => x == null ? null : (x * 10).round() / 10;

  /// [n] as the log has it (mm and cents to a tenth): what the server
  /// scores, so the round goes on as it does.
  static SpeedNote asLogged(SpeedNote n) => (
    arriveMs: n.arriveMs,
    mm: _tenth(n.mm),
    cents: _tenth(n.cents),
    leftMs: n.leftMs,
  );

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
                    leftMs: (n[3] as num?)?.toInt(),
                  ),
              ],
          ]),
      ]);
}

/// A round's figures: one from each of [level]'s tiers, picked at random,
/// small moves first.
List<int> pickFigures(SpeedLevel level, math.Random rng) {
  final out = <int>[];
  var at = 0;
  for (final t in level.tiers) {
    out.add(at + rng.nextInt(t.length));
    at += t.length;
  }
  return out;
}

/// The practice bar played before a first round: F3 E3 F3 E3 at 60 bpm,
/// not scored. It measures how late the notes reach the app after the
/// click the player hears ([practiceDelayMs]).
const practiceNotes = [53, 52, 53, 52];
const practiceBpm = 60;

/// The delay the practice bar measures is kept between these (ms).
const maxDelayMs = 600;

/// How late the player's notes reach the app (ms): the click's sound out
/// of the phone, then the pod hearing the pitch and sending it. Each note
/// starts when its pitch is within 50 cents for two readings, looked for
/// from half a beat before its beat; the median of those found. Null: under
/// two found (nothing to go on).
///
/// [frames]: ms from the practice bar's first beat and the pitch heard.
int? practiceDelayMs(
  List<({int ms, double? freq})> frames,
  List<int> notes,
  double beatMs,
) {
  final found = <int>[];
  for (final (j, midi) in notes.indexed) {
    final target = 440.0 * math.pow(2, (midi - 69) / 12);
    final from = (j - 0.5) * beatMs, to = (j + 0.5) * beatMs + maxDelayMs;
    var run = 0;
    int? start;
    // Only an onset counts: the note after something else (or nothing),
    // not one already there as the window opens (held over).
    var before = false;
    for (final f in frames) {
      if (f.ms < from || f.ms > to) continue;
      final c = f.freq == null || f.freq! <= 0
          ? null
          : 1200 * math.log(f.freq! / target) / math.ln2;
      if (c != null && c.abs() <= 50) {
        if (run++ == 0) start = f.ms;
      } else {
        run = 0;
        before = true;
      }
      // Held over, it's not yet: an onset can still come after it.
      if (run == 2 && before) {
        found.add(start! - (j * beatMs).round());
        break;
      }
    }
  }
  if (found.length < 2) return null;
  return median([for (final d in found) d.toDouble()])
      .round()
      .clamp(0, maxDelayMs);
}
