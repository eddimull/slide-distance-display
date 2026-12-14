import 'dart:math' as math;

import 'clef.dart';
import 'horn.dart';

export 'clef.dart' show Clef;
export 'horn.dart' show Horn, Spot, Tubing;

/// The rules of the flash-card games: a card is shown (a position, or a
/// note), you move the slide to a position that answers it, and the faster you get there the more it scores. No
/// playing needed, just the slide.
///
/// Cards reached on par or faster build a combo; every [comboStep] in a
/// row raises the multiplier on each card's points, up to [maxMultiplier].
/// A card slower than par scores at the current multiplier and then resets
/// the combo; a miss scores nothing and resets it.
class FlashCardRules {
  /// How long a round lasts, from the first card: as many cards as you can.
  /// A card still up when it runs out doesn't count either way.
  final int roundMs;

  /// Within this many positions of the target counts as there.
  final double tolerance;

  /// The slide has to stay there this long, so swinging through a position
  /// on the way somewhere else doesn't count. The time scored is when it
  /// arrived, not when the hold finished.
  final int holdMs;

  /// No arrival by then: the card is missed and scores nothing.
  final int timeoutMs;

  /// "3, 2, 1" before the first card.
  final int countdownMs;

  /// How long a hit or miss is shown before the next card.
  final int feedbackMs;

  /// Par for a card: time to read it plus time to travel, per position of
  /// distance. Getting there on par scores [parPoints].
  final int parBaseMs, parPerPositionMs;
  final int parPoints, maxPoints;

  final int comboStep, maxMultiplier;

  /// Playing levels: the note has to be sounded within this many cents of
  /// the card's note, as well as the slide in a position for it, for the
  /// whole hold. Null = no playing needed.
  final double? pitchGateCents;

  /// Within this many cents (the median over the hold) earns
  /// [inTuneBonus] on top of the speed points.
  final double inTuneCents;
  final int inTuneBonus;

  const FlashCardRules({
    this.roundMs = 30000,
    this.tolerance = 0.3,
    this.holdMs = 300,
    this.timeoutMs = 6000,
    this.countdownMs = 3000,
    this.feedbackMs = 500,
    this.parBaseMs = 600,
    this.parPerPositionMs = 100,
    this.parPoints = 1000,
    this.maxPoints = 1500,
    this.comboStep = 3,
    this.maxMultiplier = 4,
    this.pitchGateCents,
    this.inTuneCents = 10,
    this.inTuneBonus = 300,
  });

  bool get needsPitch => pitchGateCents != null;

  int parMs(int distance) => parBaseMs + parPerPositionMs * distance;

  /// Points for getting [distance] positions in [ms]: [parPoints] on par,
  /// more for faster (up to [maxPoints]), less for slower.
  /// The multiplier with [combo] cards in a row on par so far.
  int multiplier(int combo) =>
      math.min(maxMultiplier, 1 + combo ~/ comboStep);

  int points(int ms, int distance) => ms <= 0
      ? maxPoints
      : math.min(maxPoints, (parPoints * parMs(distance) / ms).round());
}

enum FlashPhase {
  /// Waiting for [FlashCardRound.start].
  idle,
  countdown,

  /// A card is up.
  card,

  /// Showing how the last card went.
  feedback,
  done,
}

/// What a card asks for: [label] to show, and the positions that answer
/// it, as [Spot] codes: open 1–7, or a valve's (T2 = 12). A note can have
/// more than one ([NoteDeck]).
class FlashCard {
  final String id;
  final String label;
  final Set<int> positions;

  /// The note shown, for decks of notes, and the clef it's shown in. The
  /// clef is only how it's drawn: it doesn't change the answer or the id.
  final int? midi;
  final Clef clef;

  const FlashCard(
      {required this.id,
      required this.label,
      required this.positions,
      this.midi,
      this.clef = Clef.bass});

  FlashCard inClef(Clef c) => c == clef
      ? this
      : FlashCard(id: id, label: label, positions: positions, midi: midi, clef: c);

  double get freq => 440.0 * math.pow(2, (midi! - 69) / 12);

  /// How far [hz] is from this card's note, in cents.
  double centsOff(double hz) => 1200 * math.log(hz / freq) / math.ln2;

  /// Positions away from [from] (open, 1–7) to the nearest that answers
  /// it: for a valve's, how far the slide goes, rounded.
  int distanceFrom(int from) => positions
      .map((p) => p < 10
          ? (p - from).abs()
          : (Spot(p).semis - (from - 1)).abs().round())
      .reduce(math.min);

  /// Whether the slide in open position [at] already answers it: in the
  /// position, or in a valve position's window (±[dealTolerance], and its
  /// slack further out). Never dealt there.
  bool answeredFrom(int at) =>
      positions.any((p) => Spot(p).contains(at - 1.0, dealTolerance));

  /// The window [answeredFrom] uses: the games' ±0.6.
  static const double dealTolerance = 0.6;
}

/// Where a round's cards come from.
abstract class FlashDeck {
  List<FlashCard> get cards;

  /// Positions that play [card]'s note but don't count (Alternate
  /// Universe: its usual one). Playing it there earns a hint.
  Set<int> offLimits(FlashCard card) => const {};

  /// The next card: never one the slide already answers, nor the same card
  /// twice running. [answered]: the round's own test of where the slide is
  /// (its windows centred on the calibrated horn), on top of [from]'s.
  FlashCard deal(int from, FlashCard? last, math.Random rng,
      {bool Function(FlashCard)? answered}) {
    List<FlashCard> pick(bool Function(FlashCard)? answered) => [
          for (final c in cards)
            if (!c.answeredFrom(from) &&
                !(answered?.call(c) ?? false) &&
                c.id != last?.id)
              c,
        ];
    // A small deck the slide answers all of: as without [answered].
    var choices = pick(answered);
    if (choices.isEmpty) choices = pick(null);
    return choices[rng.nextInt(choices.length)];
  }
}

/// Position Flash: the positions 1–[maxPosition], by number.
class PositionDeck extends FlashDeck {
  final int maxPosition;

  PositionDeck({this.maxPosition = 7});

  @override
  late final List<FlashCard> cards = [
    for (var p = 1; p <= maxPosition; p++)
      FlashCard(id: 'p$p', label: '$p', positions: {p}),
  ];
}

/// The note games: the notes [lowMidi]–[highMidi], each answered by any
/// position on [tubings] that plays it on partials [minPartial]–
/// [maxPartial] of [horn] (a B♭ tenor unless said), shown in one of
/// [clefs] (picked at random per card). Notes nothing answers aren't
/// dealt.
///
/// Trigger Zone decks are [tubings] without the open horn: only the
/// valve's positions count, so the trigger has to be used. (It's told from
/// the pitch: the slide is where the ToF says, and only the valve plays
/// that note there.)
class NoteDeck extends FlashDeck {
  final int lowMidi, highMidi, minPartial, maxPartial;
  final List<Clef> clefs;
  final Horn horn;
  final List<Tubing> tubings;

  /// Valve positions up to this (open ones always to 7th).
  final int maxValvePosition;

  NoteDeck(
      {this.lowMidi = 41, // F2
      this.highMidi = 65, // F4
      this.minPartial = 2,
      this.maxPartial = 6,
      this.horn = Horn.tenor,
      this.tubings = const [Tubing.open],
      this.maxValvePosition = 7,
      this.clefs = const [Clef.bass],
      this.clefRanges = const {}});

  /// Spelled the usual way for trombone (flats).
  static const _names = [
    'C', 'D♭', 'D', 'E♭', 'E', 'F', 'G♭', 'G', 'A♭', 'A', 'B♭', 'B',
  ];

  static String noteName(int midi) => '${_names[midi % 12]}${midi ~/ 12 - 1}';

  /// Open positions (1–7) that play [midi] on partials 2–[maxPartial] of a
  /// B♭ tenor.
  static Set<int> positionsFor(int midi, {int maxPartial = 6}) =>
      NoteDeck(maxPartial: maxPartial).spotsFor(midi);

  /// The [Spot] codes on this deck's tubings that play [midi].
  Set<int> spotsFor(int midi) => {
        for (final t in tubings)
          for (var n = minPartial; n <= maxPartial; n++)
            if (horn.midiAt(n, 1, t) - midi case final d
                when d >= 0 &&
                    d <= (t == Tubing.open ? 6 : math.min(t.positions, maxValvePosition) - 1) &&
                    Horn.valveNote(t, midi) &&
                    Horn.valvePartial(t, n) &&
                    horn.tellable(Spot.of(t, d + 1), midi))
              Spot.of(t, d + 1).code,
      };

  @override
  late final List<FlashCard> cards = [
    for (var m = lowMidi; m <= highMidi; m++)
      if (spotsFor(m) case final ps when ps.isNotEmpty)
        FlashCard(
            id: 'n$m',
            label: noteName(m),
            positions: ps,
            midi: m,
            clef: clefs.first),
  ];

  /// The notes each clef deals, where a level limits them: parts in a clef
  /// stay near its staff (composers change clef to keep them there), so
  /// the alto clef runs from its bottom line up, not down to E2. Clefs not
  /// listed deal every card.
  final Map<Clef, (int, int)> clefRanges;

  /// The notes [clef] deals.
  List<int> midisIn(Clef clef) {
    final (low, high) = clefRanges[clef] ?? (lowMidi, highMidi);
    return [
      for (final c in cards)
        if (c.midi! >= low && c.midi! <= high) c.midi!,
    ];
  }

  @override
  FlashCard deal(int from, FlashCard? last, math.Random rng,
      {bool Function(FlashCard)? answered}) {
    if (clefRanges.isEmpty) {
      final c = super.deal(from, last, rng, answered: answered);
      return clefs.length == 1 ? c : c.inClef(clefs[rng.nextInt(clefs.length)]);
    }
    final clef = clefs.length == 1 ? clefs.first : clefs[rng.nextInt(clefs.length)];
    final notes = midisIn(clef);
    List<FlashCard> pick(bool Function(FlashCard)? answered) => [
          for (final c in cards)
            if (c.midi! >= notes.first &&
                c.midi! <= notes.last &&
                !c.positions.contains(from) &&
                !(answered?.call(c) ?? false) &&
                c.id != last?.id)
              c,
        ];
    var choices = pick(answered);
    if (choices.isEmpty) choices = pick(null);
    return choices[rng.nextInt(choices.length)].inClef(clef);
  }
}

/// Alternate Universe: Play the Note's full range (E2–B♭4, partials 2–8,
/// the open horn), but a note's usual position doesn't count: the lowest
/// numbered of those that play it (A♭4's is 1st, though it's flat there).
/// Only the notes with another position are dealt: E3 to A♭4.
class AlternateDeck extends NoteDeck {
  AlternateDeck() : super(lowMidi: 40, highMidi: 70, maxPartial: 8);

  /// Every open position that plays [midi] on the deck's partials.
  Set<int> allSpotsFor(int midi) => super.spotsFor(midi);

  /// The usual position: the lowest numbered.
  int? usualFor(int midi) {
    final all = allSpotsFor(midi);
    return all.isEmpty ? null : all.reduce(math.min);
  }

  @override
  Set<int> spotsFor(int midi) {
    final all = allSpotsFor(midi);
    if (all.length < 2) return const {};
    return {...all}..remove(all.reduce(math.min));
  }

  @override
  Set<int> offLimits(FlashCard card) {
    final u = card.midi == null ? null : usualFor(card.midi!);
    return u == null ? const {} : {u};
  }
}

class CardResult {
  final FlashCard card;

  /// Where the slide was when it was shown, and the position it went to
  /// (null = missed).
  final int from;
  final int? position;

  /// Shown to arrival; null = missed.
  final int? ms;

  /// Points for the speed, any in-tune bonus, the multiplier it scored at,
  /// and the lot multiplied.
  final int base, bonus, multiplier;
  final int parMs;

  /// Playing levels: how far off the note was (median over the hold).
  final double? cents;

  /// The combo after this card, and whether this card ended one.
  final int comboAfter;
  final bool brokeCombo;

  const CardResult({
    required this.card,
    required this.from,
    required this.position,
    required this.ms,
    required this.base,
    this.bonus = 0,
    required this.multiplier,
    required this.parMs,
    this.cents,
    required this.comboAfter,
    this.brokeCombo = false,
  });

  int get points => (base + bonus) * multiplier;
  bool get inTune => bonus > 0;

  /// This card as the server's round log has it (the server re-scores the
  /// round from these; see slidepod-server's RoundScorer).
  Map<String, Object?> toLog() => {
        'card': card.id,
        'from': from,
        'position': position,
        'ms': ms,
        'cents': cents,
      };
  bool get hit => ms != null;
  bool get onPar => ms != null && ms! <= parMs;
  int get distance => card.distanceFrom(from);
}

/// The right note, played the wrong way: in an open position when the card
/// wants the trigger (Trigger Zone), with the trigger when it wants an open
/// position, or in its usual position when that's off ([FlashDeck.offLimits],
/// Alternate Universe). Only a hint: it scores nothing either way.
enum TriggerHint { useTrigger, noTrigger, usualPosition }

/// One round. Feed it the time and where the slide is ([update]); it moves
/// through the countdown, the cards, and the result of each.
class FlashCardRound {
  final FlashCardRules rules;
  final FlashDeck deck;
  final math.Random _rng;

  /// Where the round says what it's deciding (cards, readings, holds
  /// starting and breaking, and why), for working out why a card won't
  /// take. Null: quiet. Never changes the scoring.
  final void Function(String)? log;

  /// The player's horn, for [hint] (which of its positions give the note).
  final Horn horn;

  /// Where the calibrated horn plays a card's note in tune at [spot]
  /// (open-horn semitones; [SlideCalibration.expectedSemis]): each card's
  /// window is centred there. A horn that plays sharp with the slide closed
  /// (tuning slide in, or a different length) plays every note further
  /// out, the upper partials most (one horn, 2026-12-09: +0.3 on partials
  /// 2–4, +0.6 on the 6th, so an in-tune E♭4 in 3rd read 2.65, outside the
  /// chart window). [midi] is null for a position card. Null: the chart.
  /// Rules version 4 of Position Flash and so on (see the specs).
  final double Function(Spot spot, int? midi)? centre;

  FlashCardRound(
      {this.rules = const FlashCardRules(),
      FlashDeck? deck,
      math.Random? rng,
      this.horn = Horn.tenor,
      this.centre,
      this.log})
      : deck = deck ?? PositionDeck(),
        _rng = rng ?? math.Random();

  /// Logging only: when the last reading line went out, and whether this
  /// gap in the readings has been reported.
  int _loggedAt = -1 << 31;
  bool _gapLogged = false;

  /// A reading line at most this often while a card is up.
  static const logEveryMs = 200;

  void _log(int now, String msg) =>
      log?.call('[flash] +${card == null ? 0 : now - _shownAt}ms $msg');

  static String _f(double? x) => x == null ? '—' : x.toStringAsFixed(2);

  /// How far from the chart's [p] this horn plays card [c] ([centre]).
  double _shift(FlashCard c, int p) {
    final f = centre;
    return f == null ? 0 : f(Spot(p), c.midi) - Spot(p).semis;
  }

  /// Whether the slide at [semis] is in [p]'s window for card [c], within
  /// [tolerance] (the window moves; its size and a valve's slack don't).
  bool _inWindow(FlashCard c, int p, double semis, double tolerance) =>
      Spot(p).contains(semis - _shift(c, p), tolerance);

  /// How far (semitones) the slide at [semis] is outside [p]'s window for
  /// card [c]; 0 inside it.
  double _outside(FlashCard c, int p, double semis) {
    final at = semis - _shift(c, p), spot = Spot(p);
    final lo = spot.semis - rules.tolerance;
    final hi = spot.semis + rules.tolerance + spot.slack;
    return math.max(0.0, math.max(lo - at, at - hi));
  }

  /// Where the slide has to be for each of the card's positions.
  String _windows() => [
        for (final p in card!.positions)
          '${Spot(p).label}: '
              '${_f(Spot(p).semis + _shift(card!, p) - rules.tolerance)}–'
              '${_f(Spot(p).semis + _shift(card!, p) + rules.tolerance + Spot(p).slack)}'
      ].join(', ');

  /// The slide's last reading (semitones), for dealing.
  double? _lastSemis;

  FlashPhase phase = FlashPhase.idle;
  final results = <CardResult>[];

  /// The card showing, and when it was shown.
  FlashCard? card;
  int _shownAt = 0, _from = 1;
  int _phaseEnds = 0;

  /// When the round's clock runs out (set as the first card is dealt).
  int? _roundEnds;

  /// When the slide entered an answering position, and which (null = not
  /// in one); playing levels: the pitch over the hold so far.
  int? _enteredAt, _enteredPos;

  /// When the sensor last had a reading, and what it was.
  int? _seenAt;

  /// Where the slide's been lately, for placing a note by its pitch.
  final _far = FarReading();
  int? _lastUpdate;

  /// A gap in the readings this short doesn't break a hold: far out (6th,
  /// 7th) the sensor misses about half its readings. Not a scoring rule.
  static const blindGapMs = 250;

  /// Playing levels: the pitch off the note (or not heard) this briefly
  /// doesn't break a hold either. On a steady note the pod's pitch blips:
  /// a reading a few cents past the gate, one with nothing, or an octave
  /// up for 20-100 ms (E♭3, G♭3: the tube rings at the 2nd harmonic).
  /// Blips aren't counted in the hold's pitch, and a hold only finishes on
  /// a reading in tune. Not a scoring rule.
  static const pitchGapMs = 150;

  /// Playing levels: the slide read just outside the hold's window
  /// (within [slideDipSemis]) this briefly, with the note in tune, doesn't
  /// break a hold. Far out the sensor jumps ~40 mm (0.6 semitones) with
  /// the slide still: a B2 held in tune in 7th, 2026-12-09, dipped to
  /// 5.63-5.80 against a window starting at 5.84 and restarted up to 8
  /// times. Dips don't finish a hold (as blips don't). Not a scoring rule.
  static const slideDipMs = 250;
  static const double slideDipSemis = 0.3;

  /// Playing levels: when the slide was last in the hold's window.
  int? _windowAt;

  /// Playing levels: when the pitch was last in tune in the hold.
  int? _pitchOkAt;

  /// Playing levels: the hold's last in-tune reading placed it by the
  /// pitch alone (the sensor elsewhere or blind: see `placeByPitch`).
  bool _heldByPitch = false;
  final _holdCents = <double>[];

  /// Playing levels: the pitch heard last, against the card's note
  /// (null = nothing heard), for the screen's meter.
  double? heardCents;

  /// Playing levels: the card's note is sounding, but played the wrong
  /// way (see [TriggerHint]); null until it is. Cleared when the slide gets
  /// to an answer, and with each card.
  TriggerHint? hint;

  /// Position (1–7) nearest the slide, last seen.
  int? _at;

  /// Cards in a row on par or faster, and the most this round.
  int combo = 0, bestCombo = 0;

  int get multiplier => rules.multiplier(combo);

  int get cardNumber => results.length + (phase == FlashPhase.card ? 1 : 0);

  /// Time left on the countdown / card, for the screen.
  int remainingMs(int now) => math.max(0, _phaseEnds - now);

  /// Time left in the round (all of it before the first card).
  int roundRemainingMs(int now) =>
      _roundEnds == null ? rules.roundMs : math.max(0, _roundEnds! - now);

  /// 0–1 of the way into the current hold (for a progress ring).
  double holdProgress(int now) => _enteredAt == null
      ? 0
      : ((now - _enteredAt!) / rules.holdMs).clamp(0.0, 1.0);

  int get score => results.fold(0, (s, r) => s + r.points);
  int get hits => results.where((r) => r.hit).length;

  /// Mean arrival time of the cards hit; null if none.
  double? get avgMs {
    final hit = results.where((r) => r.hit).toList();
    if (hit.isEmpty) return null;
    return hit.map((r) => r.ms!).reduce((a, b) => a + b) / hit.length;
  }

  static Map<K, double> _mean<K>(Iterable<(K, int)> xs) {
    final sums = <K, List<int>>{};
    for (final (k, v) in xs) {
      (sums[k] ??= []).add(v);
    }
    return {
      for (final e in sums.entries)
        e.key: e.value.reduce((a, b) => a + b) / e.value.length,
    };
  }

  /// Mean arrival time per position gone to, for "which ones are slow".
  Map<int, double> avgMsByPosition() => _mean([
        for (final r in results)
          if (r.hit) (r.position!, r.ms!),
      ]);

  /// Mean arrival time per card (by label), for "which notes are slow".
  Map<String, double> avgMsByCard() => _mean([
        for (final r in results)
          if (r.hit) (r.card.label, r.ms!),
      ]);

  void start(int now) {
    results.clear();
    combo = 0;
    bestCombo = 0;
    card = null;
    _roundEnds = null;
    phase = FlashPhase.countdown;
    _phaseEnds = now + rules.countdownMs;
  }

  /// [semis] is the slide's extension (0 = 1st, 6 = 7th), null when the
  /// sensor has no reading (a blind sensor can't confirm a hold). [freq]
  /// is the pitch heard (playing levels; null = silence).
  ///
  /// [mm] is the raw sensor reading behind [semis], for the log only.
  void update(int now, double? semis, {double? freq, double? mm}) {
    _far.update(semis, _lastUpdate == null ? 0 : (now - _lastUpdate!) / 1000);
    _lastUpdate = now;
    if (semis != null) {
      _at = (1 + semis.round()).clamp(1, 7);
      _lastSemis = semis;
      _seenAt = now;
    }
    switch (phase) {
      case FlashPhase.idle:
      case FlashPhase.done:
        return;
      case FlashPhase.countdown:
      case FlashPhase.feedback:
        if (_roundEnds != null && now >= _roundEnds!) {
          phase = FlashPhase.done;
        } else if (now >= _phaseEnds) {
          _roundEnds ??= now + rules.roundMs;
          _deal(now);
        }
      case FlashPhase.card:
        if (now >= _roundEnds!) {
          // Time's up mid-card: it doesn't count.
          phase = FlashPhase.done;
          return;
        }
        int? zone;
        if (semis != null) {
          for (final p in card!.positions) {
            if (_inWindow(card!, p, semis, rules.tolerance)) zone = p;
          }
          // Where a valve and the open horn give the note with the slide
          // close (E3: open 2nd, T2), the nearer is where it's played.
          // (Against the chart, so the slide is taken back by the window's
          // shift first.)
          if (zone != null && horn.hasValves && card!.midi != null) {
            final at = horn.spotFor(
                card!.midi!, semis - _shift(card!, zone), rules.tolerance);
            if (at != null && !card!.positions.contains(at.code)) zone = null;
          }
        } else if (_enteredPos != null &&
            _seenAt != null &&
            now - _seenAt! <= blindGapMs) {
          // No reading for a moment (common far out, in 6th and 7th):
          // still where it last was, so the hold goes on.
          zone = _enteredPos;
        }
        final inRange = zone;
        double? cents;
        if (rules.needsPitch) {
          cents = freq == null || freq <= 30 ? null : card!.centsOff(freq);
          heardCents = cents;
          // The right note, sounding, or it isn't there yet.
          if (cents == null || cents.abs() > rules.pitchGateCents!) zone = null;
        }
        // In tune on a note the horn only gives in one place (C2: T6 on a
        // tenor with F): the slide is there, whatever the sensor says far
        // out, where it jumps about or reads nothing.
        var pinned = false;
        if (zone == null &&
            rules.needsPitch &&
            cents != null &&
            cents.abs() <= rules.pitchGateCents!) {
          final s = horn.placeByPitch(card!.midi!, near: _far.semis, fresh: semis);
          if (s != null && card!.positions.contains(s.code)) {
            zone = s.code;
            pinned = true;
          }
        }
        // A slide dip in a hold that's going: in tune, the slide read just
        // outside the hold's window (not in another answer), for a moment.
        var dip = false;
        if (zone == null &&
            rules.needsPitch &&
            _enteredPos != null &&
            !_heldByPitch &&
            semis != null &&
            inRange == null &&
            cents != null &&
            cents.abs() <= rules.pitchGateCents! &&
            _windowAt != null &&
            now - _windowAt! <= slideDipMs &&
            _outside(card!, _enteredPos!, semis) > 0 &&
            _outside(card!, _enteredPos!, semis) <= slideDipSemis) {
          zone = _enteredPos;
          dip = true;
        }
        // A pitch blip in a hold that's going: still held, for a moment.
        // That's with the slide still in the hold's window, or, for a hold
        // the pitch placed (far out, the sensor reading elsewhere or
        // nothing), with the sensor still not in another answer.
        var blip = false;
        if (zone == null &&
            rules.needsPitch &&
            _enteredPos != null &&
            (inRange == _enteredPos || (inRange == null && _heldByPitch)) &&
            _pitchOkAt != null &&
            now - _pitchOkAt! <= pitchGapMs) {
          zone = _enteredPos;
          blip = true;
        }
        if (zone != null) {
          hint = null;
        } else if (semis != null &&
            cents != null &&
            cents.abs() <= rules.pitchGateCents!) {
          hint = _wrongWay(semis) ?? hint;
        }
        if (log != null) {
          _logFrame(now, semis, mm, inRange, zone, cents, blip, dip);
        }
        if (zone != null) {
          if (zone != _enteredPos) {
            _enteredAt = now;
            _enteredPos = zone;
            _holdCents.clear();
            _pitchOkAt = now;
            _windowAt = now;
            _log(now, 'hold starts in $zone at ${_f(semis)} '
                '(needs ${rules.holdMs}ms)');
          }
          // Only a reading in the hold's window: a blind gap or a dip
          // doesn't see the slide there.
          if (semis != null && inRange == zone) _windowAt = now;
          if (!blip) {
            if (cents != null) _holdCents.add(cents);
            _pitchOkAt = now;
            _heldByPitch = pinned;
          }
          // A gap can carry a hold, but it finishes on a real reading (or
          // the pitch alone placing it), in tune.
          if (now - _enteredAt! >= rules.holdMs &&
              !blip &&
              !dip &&
              (semis != null || pinned)) {
            if (pinned) _at = Spot(zone).nearest;
            _log(now, 'HIT $zone: held ${now - _enteredAt!}ms, '
                'arrived at ${_enteredAt! - _shownAt}ms');
            _finish(now, _enteredAt! - _shownAt, zone);
            return;
          }
        } else {
          _enteredAt = null;
          _enteredPos = null;
        }
        if (now - _shownAt >= rules.timeoutMs) {
          _log(now, 'MISS: timed out after ${rules.timeoutMs}ms, slide at '
              '${_f(semis)} (${_windows()})');
          _finish(now, null, null);
        }
    }
  }

  /// Logging only: why the hold is (or isn't) going, on a change, and a
  /// reading line every [logEveryMs].
  void _logFrame(int now, double? semis, double? mm, int? inRange, int? zone,
      double? cents, bool blip, bool dip) {
    if (semis == null) {
      if (!_gapLogged) {
        _gapLogged = true;
        _log(now, _enteredPos == null
            ? 'no reading from the sensor (mm ${_f(mm)})'
            : 'no reading: carrying the hold in $_enteredPos for up to '
                '${blindGapMs}ms');
      }
      if (_enteredPos != null && zone == null) {
        _log(now, 'hold in $_enteredPos broken: no reading for '
            '${now - (_seenAt ?? now)}ms (more than ${blindGapMs}ms)');
      }
      return;
    }
    if (dip && _enteredPos != null) {
      _log(now, 'slide dip to ${_f(semis)} in $_enteredPos (pitch ${_f(cents)}¢): '
          'carrying the hold for up to ${slideDipMs}ms');
    }
    if (blip && _enteredPos != null) {
      _log(now, 'pitch blip ${_f(cents)}¢ in $_enteredPos: carrying the hold '
          'for up to ${pitchGapMs}ms');
    }
    if (_gapLogged) {
      _gapLogged = false;
      _log(now, 'reading back: ${_f(semis)} (mm ${_f(mm)})');
    }
    if (_enteredPos != null && zone != _enteredPos) {
      _log(now, zone != null
          ? 'hold in $_enteredPos broken: slide moved to $zone (${_f(semis)})'
          : inRange == null
              ? 'hold in $_enteredPos broken: slide at ${_f(semis)}, outside '
                  '${_windows()}'
              : 'hold in $_enteredPos broken: pitch ${_f(cents)}¢, outside '
                  '±${rules.pitchGateCents}¢');
    }
    if (now - _loggedAt >= logEveryMs) {
      _loggedAt = now;
      final pitch = rules.needsPitch ? ' pitch ${_f(cents)}¢' : '';
      _log(now, 'slide ${_f(semis)} (mm ${_f(mm)}, nearest '
          '${(1 + semis.round()).clamp(1, 7)})$pitch → '
          '${zone != null ? 'holding $zone ${now - (_enteredAt ?? now)}ms' : inRange != null ? 'in $inRange, pitch not there' : 'not in ${_windows()}'}');
    }
  }

  /// The card's note sounds with the slide at [semis] but not in one of
  /// its answers: is it being played the other way on [horn]?
  TriggerHint? _wrongWay(double semis) {
    final c = card!, midi = c.midi;
    if (midi == null) return null;
    // In a position that doesn't count (Alternate Universe): found with
    // the same horn-centred windows the answers use, so a horn that plays
    // sharp (an in-tune E♭4 in 3rd at 2.65) still gets the hint.
    for (final p in deck.offLimits(c)) {
      if (_inWindow(c, p, semis, rules.tolerance)) return TriggerHint.usualPosition;
    }
    final at = horn.spotFor(midi, semis, rules.tolerance);
    if (at == null || c.positions.contains(at.code)) return null;
    final wantsTrigger = c.positions.every((p) => p >= 10);
    final valve = at.tubing != Tubing.open;
    if (valve == wantsTrigger) return null;
    return wantsTrigger ? TriggerHint.useTrigger : TriggerHint.noTrigger;
  }

  void _deal(int now) {
    hint = null;
    _from = _at ?? 1;
    // Never a card whose (horn-centred) window the slide is already in: it
    // would count without moving.
    final s = _lastSemis;
    card = deck.deal(_from, card, _rng,
        answered: s == null || centre == null
            ? null
            : (c) => c.positions.any(
                (p) => _inWindow(c, p, s, FlashCard.dealTolerance)));
    _shownAt = now;
    _loggedAt = -1 << 31;
    _gapLogged = false;
    _log(now, 'card ${card!.label} from $_from: slide (0 = 1st) must be in '
        '${_windows()} for ${rules.holdMs}ms');
    _enteredAt = null;
    _enteredPos = null;
    _holdCents.clear();
    heardCents = null;
    _phaseEnds = now + rules.timeoutMs;
    phase = FlashPhase.card;
  }

  void _finish(int now, int? ms, int? position) {
    final d = card!.distanceFrom(_from);
    final par = rules.parMs(d);
    final mult = multiplier;
    final onPar = ms != null && ms <= par;
    final before = combo;
    combo = onPar ? combo + 1 : 0;
    bestCombo = math.max(bestCombo, combo);
    double? cents;
    if (ms != null && _holdCents.isNotEmpty) {
      final sorted = List.of(_holdCents)..sort();
      // To 0.01¢, as logged for the server, so both decide the bonus on
      // the same number.
      cents = (sorted[sorted.length ~/ 2] * 100).roundToDouble() / 100;
    }
    results.add(CardResult(
      card: card!,
      from: _from,
      position: position,
      ms: ms,
      base: ms == null ? 0 : rules.points(ms, d),
      bonus: cents != null && cents.abs() <= rules.inTuneCents
          ? rules.inTuneBonus
          : 0,
      cents: cents,
      multiplier: mult,
      parMs: par,
      comboAfter: combo,
      brokeCombo: !onPar && before > 0,
    ));
    _enteredAt = null;
    _enteredPos = null;
    phase = FlashPhase.feedback;
    _phaseEnds = now + rules.feedbackMs;
  }
}
