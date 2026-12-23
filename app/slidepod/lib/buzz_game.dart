import 'dart:math' as math;

import 'horn.dart';

/// Buzz it, play it: hear a note, buzz it on the mouthpiece (the phone's
/// mic hears it; the pod can't, its pitch comes from the slide tube
/// shaking), then play it on the horn in its position. Its later levels
/// deal a move instead: two notes, buzzed one then the other, then played
/// with the slide moving between them. No clock: each takes as long as it
/// takes. Windows are wide, for beginners.
class BuzzRules {
  /// How close the buzz and the horn's note must be, either way.
  final double windowCents;

  /// How far from the position's centre the slide may be (semitones).
  final double slideWindow;

  /// How long the buzz, then the horn, must hold in the window.
  final int buzzHoldMs, hornHoldMs;

  /// Notes (or moves) in a round, and the pause on "Got it!" before the
  /// next.
  final int notes, gotMs;

  const BuzzRules({
    this.windowCents = 40,
    this.slideWindow = 0.75,
    this.buzzHoldMs = 1000,
    this.hornHoldMs = 500,
    this.notes = 5,
    this.gotMs = 1400,
  });
}

/// The position a buzz note is played in: the nearest to 1st, on partials
/// 2–4, at most 4th. Null: the note needs 5th or further.
int? buzzPosition(Horn horn, int midi) {
  for (var p = 1; p <= 4; p++) {
    for (var n = 2; n <= 4; n++) {
      if (horn.midiAt(n, p) == midi) return p;
    }
  }
  return null;
}

/// The notes a level deals: [octave] false, the open notes (partials 2–4
/// in 1st: B♭2, F3, B♭3 on a tenor); true, every note of that octave that
/// plays in 1st to 4th (B♭2, D3, E♭3, E3, F3, G3, A♭3, A3, B♭3).
List<int> buzzNotes(Horn horn, {required bool octave}) {
  final lo = horn.midiAt(2, 1), hi = horn.midiAt(4, 1);
  if (!octave) return [lo, horn.midiAt(3, 1), hi];
  return [
    for (var m = lo; m <= hi; m++)
      if (buzzPosition(horn, m) != null) m,
  ];
}

/// The partial [midi] is played on in its [buzzPosition].
int? buzzPartial(Horn horn, int midi) {
  final p = buzzPosition(horn, midi);
  if (p == null) return null;
  for (var n = 2; n <= 4; n++) {
    if (horn.midiAt(n, p) == midi) return n;
  }
  return null;
}

/// Single notes, as a level's items.
List<List<int>> buzzSingles(List<int> notes) => [for (final m in notes) [m]];

/// The two-note moves a level deals, from the octave's notes (both ways):
/// [big] false, neighbours on one partial, a position apart (F3 → E3);
/// true, the rest up to a fifth that move the slide (B♭3 → D3, F3 → A♭3).
List<List<int>> buzzMoves(Horn horn, {required bool big}) {
  final notes = buzzNotes(horn, octave: true);
  return [
    for (final a in notes)
      for (final b in notes)
        if (a != b && (a - b).abs() <= 7)
          if (buzzPosition(horn, a) case final pa?)
            if (buzzPosition(horn, b) case final pb? when pa != pb)
              if ((buzzPartial(horn, a) == buzzPartial(horn, b) &&
                      (pa - pb).abs() == 1) !=
                  big)
                [a, b],
  ];
}

/// Cents from [midi] (equal tempered) to [freq].
double centsOff(double freq, int midi) =>
    1200 * math.log(freq / (440.0 * math.pow(2, (midi - 69) / 12))) / math.ln2;

enum BuzzStep { idle, buzz, horn, got, done }

/// One round: [BuzzRules.notes] items, each a note or a two-note move,
/// buzzed then played.
class BuzzRound {
  /// What it deals: single notes ([buzzSingles]) or moves ([buzzMoves]).
  final List<List<int>> pool;
  final Horn horn;
  final BuzzRules rules;
  final math.Random _rng;

  /// The slide's centre for [position] playing [midi] (semitones), on the
  /// calibrated horn.
  final double Function(int position, int midi) centre;

  BuzzRound({
    required this.pool,
    required this.centre,
    this.horn = Horn.tenor,
    this.rules = const BuzzRules(),
    math.Random? rng,
  }) : _rng = rng ?? math.Random();

  BuzzStep step = BuzzStep.idle;
  int score = 0;

  /// Items finished (0 to [BuzzRules.notes]).
  int done = 0;

  /// The item being played: one note, or a move's two.
  List<int> notes = const [0];

  /// Which of [notes] is being buzzed or played now.
  int index = 0;

  /// The note being buzzed or played, and its position.
  int get midi => notes[index];
  int get position => positionOf(midi);
  int positionOf(int m) => buzzPosition(horn, m) ?? 1;

  /// Whether this round deals moves.
  bool get moves => pool.any((i) => i.length > 1);

  /// The note's points, once got.
  int points = 0;

  /// How close the held buzz and horn note were (mean cents while held).
  double? buzzCents, hornCents;

  /// The latest readings, for the screen: the mic's cents off the note, the
  /// horn's, and whether the slide is in the window.
  double? micNow, hornNow;
  bool slideIn = false;

  /// While buzzing, the pod heard the note: the horn's been played already.
  bool hornTooSoon = false;

  /// 0–1 of the hold done.
  double get hold => switch (step) {
        BuzzStep.buzz => _held / rules.buzzHoldMs,
        BuzzStep.horn => _held / rules.hornHoldMs,
        BuzzStep.got || BuzzStep.done => 1,
        BuzzStep.idle => 0,
      };

  // _sum: signed cents, for the readout; _off: how far off, for the
  // points (a sharp note and a flat one don't cancel out).
  double _held = 0, _sum = 0, _off = 0, _buzzOff = 0;
  int _n = 0;

  /// The horn step heard no pitch for this long (ms) since it began. When
  /// the horn's pitch comes from the phone's mic (the pod doesn't hear),
  /// the buzz sounds just like the horn there: the mouthpiece has to come
  /// out and go into the horn, a break in the sound, before the horn
  /// counts.
  double _quiet = 0;
  static const _breakMs = 250.0;
  int? _last, _gotAt;
  final _deck = <int>[];
  int? _lastItem;

  void start(int now) {
    score = 0;
    done = 0;
    _deck.clear();
    _deal(now);
  }

  void _deal(int now) {
    if (_deck.isEmpty) {
      _deck.addAll([for (var i = 0; i < pool.length; i++) i]);
      _deck.shuffle(_rng);
      // Not the same one twice running.
      if (_deck.length > 1 && _deck.last == _lastItem) {
        _deck.insert(0, _deck.removeLast());
      }
    }
    _lastItem = _deck.removeLast();
    notes = pool[_lastItem!];
    index = 0;
    step = BuzzStep.buzz;
    buzzCents = hornCents = micNow = hornNow = null;
    hornTooSoon = false;
    points = 0;
    _reset();
    _last = now;
  }

  void _reset() {
    _held = 0;
    _sum = 0;
    _off = 0;
    _n = 0;
    _quiet = 0;
  }

  /// A reading: the mic's pitch (null: none, or not listening), the horn's
  /// pitch, whether that is the pod's own, and the slide (semitones; null
  /// if not read).
  void update(int now,
      {double? mic, double? horn, bool hornIsPod = false, double? semis}) {
    final dt = (now - (_last ?? now)).clamp(0, 200).toDouble();
    _last = now;
    double? off(double? f) => f == null || f <= 30 ? null : centsOff(f, midi);
    micNow = off(mic);
    hornNow = off(horn);
    slideIn = semis != null &&
        (semis - centre(position, midi)).abs() <= rules.slideWindow;
    bool near(double? c) => c != null && c.abs() <= rules.windowCents;
    switch (step) {
      case BuzzStep.buzz:
        // The pod hears the slide tube, never the mouthpiece alone: while
        // it hears a note, the mic is hearing the horn, not a buzz.
        final podHears = hornIsPod && hornNow != null;
        if (podHears && near(hornNow)) hornTooSoon = true;
        if (near(micNow) && !podHears) {
          _held += dt;
          _sum += micNow!;
          _off += micNow!.abs();
          _n++;
        } else {
          _held = math.max(0, _held - dt); // a wobble doesn't start it over
        }
        if (_held >= rules.buzzHoldMs) {
          if (index < notes.length - 1) {
            index++; // the move's next note
            _held = 0;
          } else {
            buzzCents = _n == 0 ? 0 : _sum / _n;
            _buzzOff = _n == 0 ? 0 : _off / _n;
            step = BuzzStep.horn;
            index = 0;
            hornTooSoon = false;
            _reset();
          }
        }
      case BuzzStep.horn:
        if (!hornIsPod && _quiet < _breakMs) {
          _quiet = hornNow == null ? _quiet + dt : 0;
          break;
        }
        if (near(hornNow) && slideIn) {
          _held += dt;
          _sum += hornNow!;
          _off += hornNow!.abs();
          _n++;
        } else {
          _held = math.max(0, _held - dt);
        }
        if (_held >= rules.hornHoldMs && index < notes.length - 1) {
          index++; // now move the slide to the next
          _held = 0;
        } else if (_held >= rules.hornHoldMs) {
          hornCents = _n == 0 ? 0 : _sum / _n;
          points = pointsFor(_buzzOff, _n == 0 ? 0 : _off / _n);
          score += points;
          done++;
          step = BuzzStep.got;
          _gotAt = now;
        }
      case BuzzStep.got:
        if (now - _gotAt! >= rules.gotMs) {
          if (done >= rules.notes) {
            step = BuzzStep.done;
          } else {
            _deal(now);
          }
        }
      case BuzzStep.idle || BuzzStep.done:
        break;
    }
  }

  /// An item's points: 2,000 for getting it, and up to 1,000 more each for
  /// how close the buzz and the horn were (on average, for a move). Five
  /// items a round (the mouthpiece goes in and out each time), so a clean
  /// round is 20,000 and 15,000 passes.
  int pointsFor(double buzz, double horn) {
    int bonus(double c) =>
        (1000 * (1 - c.abs() / rules.windowCents)).clamp(0, 1000).round();
    return 2000 + bonus(buzz) + bonus(horn);
  }
}
