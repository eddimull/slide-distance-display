import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'account.dart';
import 'flash_card_game.dart';
import 'gliss_take.dart';
import 'high_scores.dart';
import 'high_scores_screen.dart';
import 'learn_screen.dart' show levelUpScore;
import 'pod_info.dart';
import 'rank.dart';
import 'seventh_api.dart';
import 'slide_calibration.dart';
import 'staff_note.dart';
import 'button_actions.dart';
import 'take_style.dart';
import 'ui/seventh.dart';

/// One flash-card game at one level: what its cards are and how it's
/// explained. Each level is a game of its own on the leaderboards.
class FlashGameSpec {
  final String id, title;

  /// This level's number within its game's ladder, and its name.
  final int level;
  final String levelName, headline;

  /// One line on what this level asks (for the levels list).
  final String summary;

  /// The first how-to-play step: (bold, rest).
  final (String, String) firstStep;

  /// The third step's second half (after "The faster you arrive, the
  /// more it scores.").
  final String thirdStep;

  /// Cards are notes on a staff (else position numbers).
  final bool notes;

  /// The note's name shows with the staff; false: only once the card is
  /// answered (or missed).
  final bool showNames;
  final FlashDeck Function() deck;
  final FlashCardRules rules;

  /// The server's rules version for this game (seventh-server's
  /// config/games.php). Bump it with any change to [rules], the deck, or
  /// scoring.
  final int rulesVersion;

  /// The valves its answers need (Trigger Zone): a horn without them
  /// can't play it.
  final List<Tubing> valves;

  /// A Training drill, not a Learn level: no level to pass.
  final bool training;

  const FlashGameSpec({
    required this.id,
    required this.title,
    required this.level,
    required this.levelName,
    required this.headline,
    this.summary = '',
    required this.firstStep,
    this.thirdStep = 'No need to play a note.',
    required this.notes,
    this.showNames = true,
    required this.deck,
    this.rules = const FlashCardRules(),
    this.rulesVersion = 1,
    this.valves = const [],
    this.training = false,
  });

  bool get needsPitch => rules.needsPitch;

  /// Whether [horn] can play it.
  bool playableOn(Horn horn) => valves.every(horn.tubings.contains);

  String get levelLabel => training
      ? 'TRAINING · ${levelName.toUpperCase()}'
      : 'LEVEL $level · ${levelName.toUpperCase()}';

  /// The name on the scores screen.
  String get scoresSubtitle => training ? title : '$title · Level $level';
}

// All levels count the slide within ±0.6 of a position (rules version 2 of
// the first three games). Even calibrated, a position can read a few mm
// off where it is, and far out (7th) a still slide read 5.52–5.80, so
// ±0.3 kept breaking holds. Positions are 1 apart, and those that play the
// same note 2 or more, so ±0.6 can't take a wrong one.
const _silent = FlashCardRules(tolerance: 0.6);

// Play the Note allows time to start the note; it must hold within ±25¢.
const _played = FlashCardRules(parBaseMs: 1000, pitchGateCents: 25, tolerance: 0.6);

PositionDeck _firstFour() => PositionDeck(maxPosition: 4);
PositionDeck _allSeven() => PositionDeck();

/// Position Flash Level 1: positions 1–4. Rules version 3: its deck went
/// from seven positions to four (version 2 was all seven at ±0.6).
/// Version 4, as every game's next version: windows centred where the
/// calibrated horn plays each position ([FlashCardRound.partialOffset]).
const positionFlash = FlashGameSpec(
  id: 'position_flash',
  title: 'Position Flash',
  level: 1,
  levelName: 'First four',
  summary: 'Positions 1–4',
  headline: 'Get to the position, fast',
  firstStep: ('A number from 1 to 4 comes up.', 'It\'s the position to go to.'),
  notes: false,
  deck: _firstFour,
  rules: _silent,
  rulesVersion: 4,
);

/// Position Flash Level 2: all seven.
const positionFlashAll = FlashGameSpec(
  id: 'position_flash_all',
  title: 'Position Flash',
  level: 2,
  levelName: 'All seven',
  summary: 'Positions 1–7',
  headline: 'All seven positions',
  firstStep: ('A number from 1 to 7 comes up.', 'It\'s the position to go to.'),
  notes: false,
  deck: _allSeven,
  rules: _silent,
  rulesVersion: 2,
);

const positionFlashLevels = [positionFlash, positionFlashAll];

// The note ladders' decks. The first octave fits partials 2–4; the full
// range, E2 (7th) to B♭4 (1st), needs 2–8.
NoteDeck _octave() => NoteDeck(lowMidi: 46, highMidi: 58, maxPartial: 4);
NoteDeck _wide() => NoteDeck(lowMidi: 40, highMidi: 70, maxPartial: 8);
// The clef levels keep to each clef's staff, as parts written in it do:
// from the bottom line up to the second ledger line above. Bass, mixed in
// with them, keeps its full range.
const _bassRange = (40, 70); // E2–B♭4
const _tenorRange = (50, 70); // D3–B♭4
const _altoRange = (53, 73); // F3–D♭5: C5 and D♭5 need partials 9 and 10
NoteDeck _tenor() => NoteDeck(
    lowMidi: 50, highMidi: 70, maxPartial: 8, clefs: const [Clef.tenor]);
NoteDeck _alto() => NoteDeck(
    lowMidi: 53, highMidi: 73, maxPartial: 10, clefs: const [Clef.alto]);
NoteDeck _allClefs() => NoteDeck(
    lowMidi: 40,
    highMidi: 73,
    maxPartial: 10,
    clefs: const [Clef.bass, Clef.tenor, Clef.alto],
    clefRanges: const {
      Clef.bass: _bassRange,
      Clef.tenor: _tenorRange,
      Clef.alto: _altoRange,
    });

/// One step of the note ladders, shared by Note Flash and Play the Note.
typedef _Step = ({
  String id,
  String name,
  String summary,
  String range,
  bool names,
  FlashDeck Function() deck,

  /// Rules version (the server's config/games.php): the clef levels went to
  /// 2 when their ranges moved to each clef's staff; every level went up
  /// one when windows were centred on the calibrated horn.
  int version,
});

const List<_Step> _steps = [
  (id: '', name: 'One octave', summary: 'B♭2–B♭3 · bass clef · named',
      range: 'B♭2 to B♭3', names: true, deck: _octave, version: 4),
  (id: '_unnamed', name: 'No names', summary: 'The name shows once you\'re there',
      range: 'B♭2 to B♭3, unnamed', names: false, deck: _octave, version: 2),
  (id: '_wide', name: 'Full range', summary: 'E2–B♭4 · bass clef',
      range: 'E2 to B♭4', names: false, deck: _wide, version: 2),
  (id: '_tenor', name: 'Tenor clef', summary: 'D3–B♭4 on the tenor clef',
      range: 'D3 to B♭4 on the tenor clef', names: false, deck: _tenor, version: 3),
  (id: '_alto', name: 'Alto clef', summary: 'F3–D♭5 on the alto clef',
      range: 'F3 to D♭5 on the alto clef', names: false, deck: _alto, version: 3),
  (id: '_mixed', name: 'All clefs', summary: 'Bass, tenor and alto, mixed',
      range: 'E2 to D♭5, each on its own clef\'s staff', names: false, deck: _allClefs, version: 3),
];

/// Note Flash Levels 1–6: find the note on the slide. Level 1 keeps the
/// game's id at rules version 3 (its deck went from F2–F4 to one octave).
final noteFlashLevels = [
  for (final (i, st) in _steps.indexed)
    FlashGameSpec(
      id: 'note_flash${st.id}',
      title: 'Note Flash',
      level: i + 1,
      levelName: st.name,
      summary: st.summary,
      headline: i == 0 ? 'Find the note on the slide' : st.name,
      firstStep: ('A note comes up, ${st.range}.',
          'Go to a position that plays it: any one counts.'),
      notes: true,
      showNames: st.names,
      deck: st.deck,
      rules: _silent,
      rulesVersion: st.version,
    ),
];

/// Play the Note Levels 1–6: play it, slide and all. Its own ladder, the
/// same steps as Note Flash.
final playTheNoteLevels = [
  for (final (i, st) in _steps.indexed)
    FlashGameSpec(
      id: 'play_the_note${st.id}',
      title: 'Play the Note',
      level: i + 1,
      levelName: st.name,
      summary: st.summary,
      headline: i == 0 ? 'Play it, slide and all' : st.name,
      firstStep: ('A note comes up, ${st.range}.',
          'Play it, with the slide in a position for it.'),
      thirdStep: 'Within ±10¢ earns a bonus on top.',
      notes: true,
      showNames: st.names,
      deck: st.deck,
      rules: _played,
      rulesVersion: st.version,
    ),
];

/// Level 1 of each note game.
final noteFlash = noteFlashLevels.first;
final playTheNote = playTheNoteLevels.first;

// ── Alto ──
// The same three games for an E♭ alto: its positions sit closer together
// (a shorter slide) and give other notes (E♭3 on the 2nd partial in 1st),
// so they're games, and leaderboards, of their own.

PositionDeck _altoFirstFour() => PositionDeck(maxPosition: 4);
PositionDeck _altoAllSeven() => PositionDeck();

const altoPositionFlashLevels = [
  FlashGameSpec(
    id: 'alto_position_flash',
    title: 'Alto Position Flash',
    level: 1,
    levelName: 'First four',
    summary: 'Positions 1–4 on the alto',
    headline: 'Get to the position, fast',
    firstStep: ('A number from 1 to 4 comes up.', 'It\'s the position to go to.'),
    notes: false,
    deck: _altoFirstFour,
    rules: _silent,
    rulesVersion: 2,
  ),
  FlashGameSpec(
    id: 'alto_position_flash_all',
    title: 'Alto Position Flash',
    level: 2,
    levelName: 'All seven',
    summary: 'Positions 1–7 on the alto',
    headline: 'All seven positions',
    firstStep: ('A number from 1 to 7 comes up.', 'It\'s the position to go to.'),
    notes: false,
    deck: _altoAllSeven,
    rules: _silent,
    rulesVersion: 2,
  ),
];

// Alto ranges: one octave E♭3–E♭4 (partials 2–4); all of it, A2 (7th) to
// E♭5 (1st, 8th partial). Alto parts are in the alto clef, sometimes tenor.
NoteDeck _altoOctave() => NoteDeck(
    horn: Horn.alto, lowMidi: 51, highMidi: 63, maxPartial: 4,
    clefs: const [Clef.alto]);
NoteDeck _altoWide() => NoteDeck(
    horn: Horn.alto, lowMidi: 45, highMidi: 75, maxPartial: 8,
    clefs: const [Clef.alto]);
NoteDeck _altoTenor() => NoteDeck(
    horn: Horn.alto, lowMidi: 50, highMidi: 70, maxPartial: 8,
    clefs: const [Clef.tenor]);
NoteDeck _altoMixed() => NoteDeck(
    horn: Horn.alto,
    lowMidi: 45,
    highMidi: 75,
    maxPartial: 8,
    clefs: const [Clef.alto, Clef.tenor],
    clefRanges: const {Clef.alto: (53, 75), Clef.tenor: _tenorRange});

const List<_Step> _altoSteps = [
  (id: '', name: 'One octave', summary: 'E♭3–E♭4 · alto clef · named',
      range: 'E♭3 to E♭4', names: true, deck: _altoOctave, version: 2),
  (id: '_unnamed', name: 'No names', summary: 'The name shows once you\'re there',
      range: 'E♭3 to E♭4, unnamed', names: false, deck: _altoOctave, version: 2),
  (id: '_wide', name: 'Full range', summary: 'A2–E♭5 · alto clef',
      range: 'A2 to E♭5', names: false, deck: _altoWide, version: 2),
  (id: '_tenor', name: 'Tenor clef', summary: 'D3–B♭4 on the tenor clef',
      range: 'D3 to B♭4 on the tenor clef', names: false, deck: _altoTenor, version: 2),
  (id: '_mixed', name: 'Both clefs', summary: 'Alto and tenor, mixed',
      range: 'A2 to E♭5, alto and tenor clefs', names: false, deck: _altoMixed, version: 2),
];

final altoNoteFlashLevels = [
  for (final (i, st) in _altoSteps.indexed)
    FlashGameSpec(
      id: 'alto_note_flash${st.id}',
      title: 'Alto Note Flash',
      level: i + 1,
      levelName: st.name,
      summary: st.summary,
      headline: i == 0 ? 'Find the note on the slide' : st.name,
      firstStep: ('A note comes up, ${st.range}.',
          'Go to a position that plays it on the alto: any one counts.'),
      notes: true,
      showNames: st.names,
      deck: st.deck,
      rules: _silent,
      rulesVersion: st.version,
    ),
];

final altoPlayTheNoteLevels = [
  for (final (i, st) in _altoSteps.indexed)
    FlashGameSpec(
      id: 'alto_play_the_note${st.id}',
      title: 'Alto Play the Note',
      level: i + 1,
      levelName: st.name,
      summary: st.summary,
      headline: i == 0 ? 'Play it, slide and all' : st.name,
      firstStep: ('A note comes up, ${st.range}.',
          'Play it, with the slide in a position for it.'),
      thirdStep: 'Within ±10¢ earns a bonus on top.',
      notes: true,
      showNames: st.names,
      deck: st.deck,
      rules: _played,
      rulesVersion: st.version,
    ),
];

// ── Trigger Zone ──
// Play the note with a valve: only its positions count (T1–T6 for the F
// trigger). It's told from the pitch, so it's always played. The decks are
// the bass's (pedal B♭1): a tenor with F plays the F ones the same.

NoteDeck _triggerFirstTwo() => NoteDeck(
    horn: Horn.bass, tubings: const [Tubing.f], lowMidi: 40, highMidi: 48,
    maxPartial: 3, maxValvePosition: 2);
NoteDeck _triggerLow() => NoteDeck(
    horn: Horn.bass, tubings: const [Tubing.f], lowMidi: 36, highMidi: 41,
    maxPartial: 2);
// The notes the F trigger is used for (Horn.valveNote): C2–F2, and
// B♭2–C3 (not G♭2–A2, played open). C3 is T1 only, not T6 (4th partial).
NoteDeck _triggerAllF() => NoteDeck(
    horn: Horn.bass, tubings: const [Tubing.f], lowMidi: 36, highMidi: 48,
    maxPartial: 3);
NoteDeck _triggerGb() => NoteDeck(
    horn: Horn.bass, tubings: const [Tubing.gb], lowMidi: 37, highMidi: 48,
    maxPartial: 3);
NoteDeck _triggerBoth() => NoteDeck(
    horn: Horn.bass, tubings: const [Tubing.both], lowMidi: 34, highMidi: 45,
    maxPartial: 3);

final triggerZoneLevels = [
  for (final (i, (id, name, summary, range, how, deck, valves)) in const [
    ('', 'T1 and T2', 'F2, E2, C3 and B2 with the F trigger',
        'F2, E2, C3 or B2', 'Play it with the F trigger, in T1 or T2.',
        _triggerFirstTwo, [Tubing.f]),
    ('_low', 'Low register', 'C2–F2: the notes only the trigger has',
        'C2 to F2', 'Play it with the F trigger: T1 to T6.',
        _triggerLow, [Tubing.f]),
    ('_f', 'Whole F side', 'C2–C3 with the F trigger',
        'C2 to C3', 'Play it with the F trigger, in its T position.',
        _triggerAllF, [Tubing.f]),
    ('_gb', 'G♭ valve', 'D♭2–C3 on the G♭ valve alone · bass',
        'D♭2 to C3', 'Play it with the G♭ valve alone.',
        _triggerGb, [Tubing.gb]),
    ('_both', 'Both valves', 'B♭1–A2 with both valves down · bass',
        'B♭1 to A2', 'Play it with both valves down.',
        _triggerBoth, [Tubing.f, Tubing.gb]),
  ].indexed)
    FlashGameSpec(
      id: 'trigger_zone$id',
      title: 'Trigger Zone',
      level: i + 1,
      levelName: name,
      summary: summary,
      headline: i == 0 ? 'Play it with the trigger' : name,
      firstStep: ('A note comes up, $range.', how),
      thirdStep: 'The open-horn position doesn\'t count. Within ±10¢ earns '
          'a bonus on top.',
      notes: true,
      showNames: true,
      deck: deck,
      rules: _played,
      // 3 for the whole F side: C3 counts in T1 only, no longer T6.
      rulesVersion: id == '_f' ? 3 : 2,
      valves: valves,
    ),
];

/// Alternate Universe (Training): Play the Note at full range, but not in a
/// note's usual position ([AlternateDeck]). Played and scored as Play the
/// Note: 30 s, faster scores more, within ±10¢ earns a bonus.
final alternateUniverse = FlashGameSpec(
  id: 'alternate_universe',
  title: 'Alternate Universe',
  level: 1,
  levelName: 'Full range',
  summary: 'E3–A♭4 · bass clef',
  headline: 'Alternate Universe',
  firstStep: ('A note comes up, E3 to A♭4.',
      'Play it in a position that isn\'t its usual one.'),
  thirdStep: 'Within ±10¢ earns a bonus on top.',
  notes: true,
  showNames: false,
  deck: AlternateDeck.new,
  rules: _played,
  rulesVersion: 1,
  training: true,
);

/// Every level of every game.
final allGameSpecs = [
  ...positionFlashLevels,
  ...noteFlashLevels,
  ...playTheNoteLevels,
  ...altoPositionFlashLevels,
  ...altoNoteFlashLevels,
  ...altoPlayTheNoteLevels,
  ...triggerZoneLevels,
  alternateUniverse,
];

/// A flash-card game ([positionFlash], [noteFlash], [playTheNote]): a card comes up, put
/// the slide where it says, as fast as you can, and keep a combo going.
/// Rounds last 30 seconds; the score goes on the game's high-score table.
class FlashCardScreen extends StatefulWidget {
  static const gameId = 'position_flash';
  static const title = 'Position Flash';

  /// ToF readings with the pitch heard (used by the playing levels).
  final Stream<CalFrame> frames;
  final SlideCalibration cal;
  final HighScores scores;

  /// Signed in: rounds also go to the online leaderboards.
  final Account? account;

  /// Overrides the game's own rules (tests).
  final FlashCardRules? rules;

  /// Turns the mic on (playing levels), before a round starts.
  final Future<void> Function()? ensureMic;
  final FlashGameSpec spec;

  /// The compact pod pill, shown during a round (null: none).
  final WidgetBuilder? pod;

  /// For tests: the round's random cards, and the clock (ms).
  final math.Random? rng;
  final int Function()? clock;

  /// The game's next level (null: the last, or not in a game), and how to
  /// play another level from the results (this screen gives way to it).
  final FlashGameSpec? next;
  final ValueChanged<FlashGameSpec>? onPlay;

  /// The player's seat as the scores stand now (null: no ranks here).
  final SeatStanding Function()? standing;

  /// Whether the round is kept (saved here and posted). Training signed
  /// out: shown, then thrown away.
  final bool keep;

  /// A round was played to the end (kept or not).
  final VoidCallback? onRoundOver;

  const FlashCardScreen({
    super.key,
    required this.frames,
    required this.cal,
    required this.scores,
    this.account,
    this.rules,
    this.ensureMic,
    this.spec = positionFlash,
    this.pod,
    this.rng,
    this.clock,
    this.next,
    this.onPlay,
    this.standing,
    this.keep = true,
    this.onRoundOver,
  });

  @override
  State<FlashCardScreen> createState() => _FlashCardScreenState();
}

String seconds(num ms) => '${(ms / 1000).toStringAsFixed(2)} s';

/// The round clock: "0:23".
String clockSeconds(int ms) {
  final s = (ms / 1000).ceil();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// 1st, 2nd, 3rd, 4th … 11th, 12th, 13th … 21st.
String ordinal(int n) {
  final teen = n % 100 >= 11 && n % 100 <= 13;
  final suffix = teen
      ? 'th'
      : switch (n % 10) { 1 => 'st', 2 => 'nd', 3 => 'rd', _ => 'th' };
  return '$n$suffix';
}

/// "1st", "3rd", or a valve's position as a [Spot] code: "T2".
String ordinalPos(int p) => switch (p) {
      >= 10 => Spot(p).label,
      1 => '1st',
      2 => '2nd',
      3 => '3rd',
      _ => '${p}th',
    };

/// The positions that answer [card]: "4th", "3rd or 6th", "1st, 4th or 6th".
String _positions(FlashCard card) {
  final ps = [for (final p in card.positions.toList()..sort()) ordinalPos(p)];
  return ps.length == 1
      ? ps.single
      : '${ps.sublist(0, ps.length - 1).join(', ')} or ${ps.last}';
}

/// Multiplier colours, ×1 to ×4: (background, text).
const _multColors = [
  (TakeStyle.chip, TakeStyle.body),
  (Color(0xFF1E2A3A), Color(0xFF90CAF9)),
  (Color(0xFF3A2E1A), Color(0xFFFFCC80)),
  (Color(0xFF1E3A24), Color(0xFF8FD694)),
];

(Color, Color) multColor(int m) => _multColors[(m - 1).clamp(0, 3)];

class MultBadge extends StatelessWidget {
  final int mult;
  final double height;
  const MultBadge(this.mult, {super.key, this.height = 28});

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = multColor(mult);
    // No `alignment`: that makes a Container fill a Wrap's whole width.
    return Container(
      height: height,
      constraints: BoxConstraints(minWidth: height * 1.4),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
          color: bg, borderRadius: BorderRadius.circular(height / 2)),
      child: Center(
        widthFactor: 1,
        child: Text('×$mult',
          style: TakeStyle.mono.copyWith(
              fontSize: height * 0.5, fontWeight: FontWeight.w600, color: fg)),
      ),
    );
  }
}

class _FlashCardScreenState extends State<FlashCardScreen>
    with SingleTickerProviderStateMixin {
  late final FlashCardRound _round =
      FlashCardRound(
          rules: _r,
          deck: widget.spec.deck(),
          rng: widget.rng,
          horn: widget.cal.horn,
          // Windows centred where this horn plays each note in tune.
          centre: (spot, midi) => widget.cal.expectedSemis(spot, midi: midi),
          log: debugPrint);

  /// Note levels: every card's staff is drawn to the level's whole range
  /// (each clef's notes in that clef), at a space that fits the ring, so
  /// the card doesn't jump in size from note to note.
  late final StaffRange? _staff = switch (_round.deck) {
    NoteDeck d => StaffRange.union([
        for (final c in d.clefs) StaffRange.of(d.midisIn(c), [c]),
      ]),
    _ => null,
  };
  late final double _space =
      _staff == null ? 13 : math.min(13, 150 / (_staff.height(1)));
  double? _freq;
  late final Ticker _ticker;
  final _clock = Stopwatch()..start();
  StreamSubscription<CalFrame>? _sub;
  double? _semis, _mm;
  int? _shownAt; // the position outlined, held at a boundary (holdPosition)
  bool _seen = false; // any reading yet
  int? _rank; // place on the table after a round
  // The pod this round was started with (null: the phone alone), posted
  // with it even if the pod drops out before the round ends.
  PodInfo? _pod;
  int? _bestBefore;
  SeatStanding? _standingBefore, _standingAfter;
  bool _submitted = false;

  /// The online leaderboards, after a round: where it placed, or why it
  /// didn't post.
  PostedRound? _posted;
  String? _postError;
  bool _posting = false;

  int get _now => widget.clock?.call() ?? _clock.elapsedMilliseconds;
  FlashCardRules get _r => widget.rules ?? widget.spec.rules;

  // The pod's button: the learn action starts the round (Start, or Play
  // again). Mid-round it does nothing: rounds are scored as played.
  late final VoidCallback _unclaim =
      ButtonRouter.instance.claim(ButtonAction.learn, () {
    final p = _round.phase;
    if (_seen && (p == FlashPhase.idle || p == FlashPhase.done)) _start();
  });

  @override
  void initState() {
    super.initState();
    _unclaim;
    _ticker = createTicker((_) => _tick());
    _sub = widget.frames.listen((f) {
      _mm = f.mm;
      _semis = f.mm == null ? null : widget.cal.semitonesFromMm(f.mm!);
      if (_semis != null) _shownAt = holdPosition(_shownAt, _semis!);
      _freq = f.freq;
      _seen = _seen || f.mm != null;
      _tick();
    });
  }

  void _tick() {
    final was = _round.phase;
    _round.update(_now, _semis, freq: _freq, mm: _mm);
    if (_round.phase == FlashPhase.done && was != FlashPhase.done) {
      _ticker.stop();
      _submit();
    }
    if (mounted) setState(() {});
  }

  Future<void> _start() async {
    if (widget.spec.needsPitch) await widget.ensureMic?.call();
    if (!mounted) return;
    _rank = null;
    _submitted = false;
    _posted = null;
    _postError = null;
    _bestBefore = widget.scores.best(widget.spec.id)?.score;
    _standingBefore = widget.standing?.call();
    _standingAfter = null;
    _pod = widget.account?.podInUse?.call();
    _round.start(_now);
    if (!_ticker.isActive) _ticker.start();
    setState(() {});
  }

  Future<void> _submit() async {
    if (_submitted) return;
    _submitted = true;
    widget.onRoundOver?.call();
    if (!widget.keep) return;
    final avg = _round.avgMs;
    final rank = await widget.scores.submit(
      widget.spec.id,
      ScoreEntry(
        score: _round.score,
        at: DateTime.now(),
        detail: '${_round.hits} found · combo ${_round.bestCombo}'
            '${avg == null ? '' : ' · avg ${seconds(avg)}'}',
      ),
    );
    if (mounted) {
      setState(() {
        _rank = rank;
        _standingAfter = widget.standing?.call();
      });
    }
    await _post();
  }

  Future<void> _post() async {
    final a = widget.account;
    // Rules overridden (tests) can't be scored by the server.
    if (a == null || !a.signedIn || widget.rules != null) return;
    setState(() => _posting = true);
    try {
      final p =
          await a.postRound(widget.spec.id, widget.spec.rulesVersion, _round,
              pod: _pod);
      if (mounted) setState(() => _posted = p);
    } on ApiException catch (e) {
      if (mounted) setState(() => _postError = e.message);
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  /// "3rd this week · 41st all time", or why the round isn't on the boards.
  String? get _onlineLine {
    if (_posting) return 'Posting to the leaderboards…';
    if (_postError != null) return _postError;
    final p = _posted;
    if (p == null) return null;
    return [
      if (p.week != null) '${ordinal(p.week!.rank)} this week',
      if (p.all != null) '${ordinal(p.all!.rank)} all time',
    ].join(' · ');
  }

  void _openScores() => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => HighScoresScreen(
          scores: widget.scores,
          gameId: widget.spec.id,
          title: widget.spec.title,
          subtitle: widget.spec.scoresSubtitle,
          account: widget.account,
        ),
      ));

  @override
  void dispose() {
    _unclaim();
    _ticker.dispose();
    _sub?.cancel();
    super.dispose();
  }

  bool get _playing =>
      _round.phase == FlashPhase.card || _round.phase == FlashPhase.feedback;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TakeStyle.ground,
      appBar: AppBar(
        backgroundColor: TakeStyle.ground,
        foregroundColor: TakeStyle.text,
        titleSpacing: 0,
        leading: _playing || _round.phase == FlashPhase.countdown
            ? IconButton(
                tooltip: 'Quit round',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).maybePop(),
              )
            : null,
        title: _playing
            ? Text(clockSeconds(_round.roundRemainingMs(_now)),
                semanticsLabel:
                    '${(_round.roundRemainingMs(_now) / 1000).ceil()} seconds left',
                style: TakeStyle.mono.copyWith(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: _round.roundRemainingMs(_now) <= 5000
                        ? TakeStyle.warn
                        : TakeStyle.text))
            : Text(widget.spec.title,
                style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: TakeStyle.text)),
        actions: [
          if (_playing) ...[
            // The pod, so a dying battery shows mid-round.
            if (widget.pod != null) ...[
              widget.pod!(context),
              const SizedBox(width: 10),
            ],
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 64),
              child: Text(thousands(_round.score),
                  textAlign: TextAlign.right,
                  style: TakeStyle.mono.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: TakeStyle.text)),
            ),
            const SizedBox(width: 16),
          ],
        ],
      ),
      body: SafeArea(
        child: switch (_round.phase) {
          FlashPhase.idle => _intro(),
          FlashPhase.countdown => _countdown(),
          FlashPhase.card || FlashPhase.feedback => _card(),
          FlashPhase.done => _results(),
        },
      ),
    );
  }

  // ── Intro ──

  Widget _step(Widget icon, String bold, String rest) => Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
            color: TakeStyle.card, borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            SizedBox(width: 48, height: 48, child: Center(child: icon)),
            const SizedBox(width: 14),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: bold,
                      style: const TextStyle(
                          color: TakeStyle.text, fontWeight: FontWeight.w600)),
                  TextSpan(text: ' $rest'),
                ]),
                style: const TextStyle(
                    fontSize: 14, height: 1.4, color: TakeStyle.body),
              ),
            ),
          ],
        ),
      );

  Widget _intro() {
    final best = widget.scores.best(widget.spec.id);
    const label = TakeStyle.sectionLabel;
    Widget figure(String v, String l, Color c) => Expanded(
          child: Column(children: [
            Text(v,
                style: TakeStyle.mono.copyWith(
                    fontSize: 18, fontWeight: FontWeight.w600, color: c)),
            const SizedBox(height: 2),
            Text(l,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: TakeStyle.muted)),
          ]),
        );
    // The explanation scrolls; the high score and Start stay in reach.
    return Column(
      children: [
        Expanded(
          child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.spec.levelLabel, style: label),
              const SizedBox(height: 4),
              Text(widget.spec.headline,
                  style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                      color: TakeStyle.text)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _step(
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: TakeStyle.chip, borderRadius: BorderRadius.circular(12)),
              child: widget.spec.notes
                  ? const FittedBox(
                      child: Padding(
                        padding: EdgeInsets.all(3),
                        child: StaffNote(63, space: 6),
                      ),
                    )
                  : const Text('5',
                      style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w300,
                          color: TakeStyle.text)),
            ),
            widget.spec.firstStep.$1,
            widget.spec.firstStep.$2),
        const SizedBox(height: 8),
        _step(
            const SizedBox(
              width: 40,
              height: 40,
              child: CircularProgressIndicator(
                  value: 0.7,
                  strokeWidth: 4,
                  color: TakeStyle.accent,
                  backgroundColor: TakeStyle.line),
            ),
            'Move the slide there and hold it',
            'until the ring fills. Swinging past doesn\'t count.'),
        const SizedBox(height: 8),
        _step(
            Container(
              width: 48,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: const Color(0xFF1E3A24),
                  borderRadius: BorderRadius.circular(12)),
              child: Text('+1240',
                  style: TakeStyle.mono.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF8FD694))),
            ),
            'The faster you arrive, the more it scores.',
            widget.spec.thirdStep),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: TakeStyle.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('SCORING', style: label),
              const SizedBox(height: 8),
              Row(children: [
                figure('${_r.maxPoints}', 'Most per card', const Color(0xFF8FD694)),
                figure('${_r.parPoints}', 'On par', TakeStyle.text),
                figure('0', 'Not there in ${_r.timeoutMs ~/ 1000} s',
                    const Color(0xFFEF9A9A)),
              ]),
              const SizedBox(height: 10),
              if (widget.spec.needsPitch) ...[
                Text(
                    'The note has to hold within ±${_r.pitchGateCents!.round()}¢ '
                    'to count. Within ±${_r.inTuneCents.round()}¢: '
                    '+${_r.inTuneBonus} on top, before the multiplier.',
                    style: const TextStyle(
                        fontSize: 12, height: 1.45, color: TakeStyle.muted)),
                const SizedBox(height: 6),
              ],
              Text(
                  'Par is longer for bigger moves, so a 1st → 7th card is as '
                  'fair as 3rd → 4th. ${_r.roundMs ~/ 1000} seconds a round: '
                  'as many cards as you can.',
                  style: const TextStyle(
                      fontSize: 12, height: 1.45, color: TakeStyle.muted)),
              const Divider(height: 24, color: TakeStyle.line),
              const Text('COMBO', style: label),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (var m = 1; m <= _r.maxMultiplier; m++) ...[
                    MultBadge(m),
                    if (m < _r.maxMultiplier)
                      const Icon(Icons.arrow_forward,
                          size: 14, color: TakeStyle.muted),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(
                  'Every ${_r.comboStep} cards in a row on par or faster raises '
                  'the multiplier. Slower than par, or a miss, and it starts '
                  'again at ×1.',
                  style: const TextStyle(
                      fontSize: 12, height: 1.45, color: TakeStyle.muted)),
            ],
          ),
        ),
      ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: TakeStyle.chip))),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
        Row(
          children: [
            const Text('High score',
                style: TextStyle(fontSize: 13, color: TakeStyle.muted)),
            const Spacer(),
            Text(best == null ? '–' : thousands(best.score),
                style: TakeStyle.mono.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: TakeStyle.text)),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            backgroundColor: TakeStyle.accent,
            foregroundColor: TakeStyle.onAccent,
            textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          onPressed: _seen ? _start : null,
          child: Text(_seen ? 'Start' : 'Waiting for the slide pod…'),
        ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Countdown and cards ──

  Widget _countdown() {
    final left = (_round.remainingMs(_now) / 1000).ceil();
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Get ready',
              style: TextStyle(fontSize: 18, color: TakeStyle.muted)),
          Text('${math.max(1, left)}',
              style: const TextStyle(
                  fontSize: 120, fontWeight: FontWeight.w300, color: TakeStyle.text)),
        ],
      ),
    );
  }

  /// The combo [r] broke: how many in a row before it.
  int _comboBefore(CardResult r) {
    final i = _round.results.indexOf(r);
    return i > 0 ? _round.results[i - 1].comboAfter : 0;
  }

  /// [r] raised the multiplier.
  bool _multUp(CardResult r) =>
      r.comboAfter > 0 &&
      _r.multiplier(r.comboAfter) > _r.multiplier(r.comboAfter - 1);

  Widget _card() {
    final card = _round.card!;
    final feedback = _round.phase == FlashPhase.feedback;
    final ring = widget.spec.notes ? 270.0 : 240.0;
    final last = feedback ? _round.results.last : null;
    final at = _semis == null ? null : _shownAt;
    // Position Flash: the card is one position, shown in its colour.
    final int? target =
        widget.spec.notes || card.positions.length != 1 ? null : card.positions.first;
    final targetColor = target == null ? TakeStyle.accent : Seventh.position(target);
    String detail = '';
    if (last != null) {
      final parts = [
        if (last.cents != null) centsLabel(last.cents!),
        if (last.inTune) 'in tune +${last.bonus}',
        if (last.hit && last.multiplier > 1) '× ${last.multiplier}',
        if (last.brokeCombo) 'combo lost',
      ];
      detail = parts.join(' · ');
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              // The round's clock.
              value: _round.roundRemainingMs(_now) / _r.roundMs,
              minHeight: 4,
              backgroundColor: TakeStyle.line,
              color: TakeStyle.muted,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Pulse(
            trigger: _round.multiplier,
            child: ComboStrip(
              combo: _round.combo,
              step: _r.comboStep,
              max: _r.maxMultiplier,
              multiplier: _round.multiplier,
              // Just lost: how many in a row it was.
              lost: last != null && last.brokeCombo ? _comboBefore(last) : null,
            ),
          ),
        ),
        Expanded(
          child: Stack(
            alignment: Alignment.center,
            children: [
          Center(
            child: Pulse(
              trigger: _round.multiplier,
              scale: 1.05,
              child: Container(
              width: ring,
              height: ring,
              // On a multiplier, the ring glows in its colour.
              decoration: _round.multiplier > 1
                  ? BoxDecoration(shape: BoxShape.circle, boxShadow: [
                      BoxShadow(
                          color: multColor(_round.multiplier).$2.withValues(alpha: 0.18),
                          blurRadius: 40,
                          spreadRadius: 4),
                    ])
                  : null,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: CircularProgressIndicator(
                      value: feedback ? 1 : _round.holdProgress(_now),
                      strokeWidth: 8,
                      strokeCap: StrokeCap.round,
                      backgroundColor: TakeStyle.card,
                      color: feedback
                          ? (last!.hit ? TakeStyle.good : TakeStyle.bad)
                          : targetColor,
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.spec.notes) ...[
                        StaffNote(card.midi!,
                            clef: card.clef, space: _space, range: _staff),
                        // The name: always on the named levels; on the
                        // others once the card is answered or missed.
                        SizedBox(
                          height: 40,
                          child: widget.spec.showNames || last != null
                              ? Text(prettyNote(card.label),
                                  semanticsLabel: 'Note ${card.label}',
                                  style: TextStyle(
                                      fontSize: 30,
                                      fontWeight: FontWeight.w500,
                                      color: last?.hit == true
                                          ? const Color(0xFF8FD694)
                                          : TakeStyle.text))
                              : null,
                        ),
                      ] else
                        Text(card.label,
                            semanticsLabel: 'Position ${card.label}',
                            style: Seventh.mono.copyWith(
                                fontSize: 140,
                                fontWeight: FontWeight.w600,
                                height: 1,
                                letterSpacing: -4,
                                color: target == null ? TakeStyle.text : targetColor)),
                      SizedBox(
                        height: 24,
                        child: last == null
                            ? switch (_round.hint) {
                                null => null,
                                final h => Text(
                                    switch (h) {
                                      TriggerHint.useTrigger =>
                                        'Use the trigger · ${_positions(card)}',
                                      TriggerHint.noTrigger =>
                                        'No trigger · ${_positions(card)}',
                                      TriggerHint.usualPosition =>
                                        "That's the usual position. Find another.",
                                    },
                                    style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                        color: TakeStyle.warn)),
                              }
                            : Text(
                                last.hit
                                    ? '${widget.spec.notes ? '${ordinalPos(last.position!)} · ' : ''}'
                                        '${seconds(last.ms!)} · +${last.points}'
                                    : widget.spec.notes
                                        ? 'Missed · it\'s in ${_positions(last.card)}'
                                        : 'Missed',
                                style: TakeStyle.mono.copyWith(
                                    fontSize: 18,
                                    color: last.hit
                                        ? const Color(0xFF8FD694)
                                        : const Color(0xFFEF9A9A))),
                      ),
                      SizedBox(
                        height: 16,
                        child: Text(detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12, color: TakeStyle.muted)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            ),
          ),
          // This card raised the multiplier.
          if (last != null && last.hit && _multUp(last))
            Positioned(
              top: 12,
              child: TweenAnimationBuilder<double>(
                // Replays for each card that raises it.
                key: ValueKey(_round.results.length),
                tween: Tween(begin: 0.4, end: 1),
                duration: const Duration(milliseconds: 500),
                curve: Curves.elasticOut,
                builder: (context, v, child) =>
                    Transform.scale(scale: v, child: child),
                child: Transform.rotate(
                angle: -0.1,
                child: Container(
                  key: const Key('combo-up'),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(
                    color: multColor(_r.multiplier(last.comboAfter)).$2,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text('×${_r.multiplier(last.comboAfter)} combo!',
                      style: TakeStyle.mono.copyWith(
                          fontSize: 26,
                          fontWeight: FontWeight.w600,
                          color: TakeStyle.onAccent)),
                ),
              ),
              ),
            ),
            ],
          ),
        ),
        if (widget.spec.needsPitch)
          Padding(
            padding: const EdgeInsets.fromLTRB(40, 0, 40, 16),
            child: PitchMeter(
                cents: feedback ? last!.cents : _round.heardCents,
                gate: _r.pitchGateCents!,
                inTune: _r.inTuneCents),
          )
        else if (widget.spec.notes)
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text('Any position that plays it counts.',
                style: TextStyle(fontSize: 13, color: TakeStyle.muted)),
          ),
        // Where the slide is: the seven positions, the one it's at
        // outlined (held at a boundary; a change fades across).
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
          child: Row(
            children: [
              for (var p = 1; p <= 7; p++)
                Expanded(
                  child: AnimatedContainer(
                    duration: Seventh.positionFade,
                    height: 40,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    alignment: Alignment.center,
                    // The target filled in its colour; each other position
                    // underlined in its own; where the slide is, outlined.
                    decoration: BoxDecoration(
                      color: target == p ? Seventh.position(p) : TakeStyle.card,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: at == p ? TakeStyle.text : Colors.transparent,
                          width: 1.5),
                    ),
                    foregroundDecoration: target == p
                        ? null
                        : BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border(
                                bottom: BorderSide(
                                    color: Seventh.position(p).withValues(alpha: 0.4),
                                    width: 3))),
                    child: AnimatedDefaultTextStyle(
                        duration: Seventh.positionFade,
                        style: TakeStyle.mono.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: target == p
                                ? Seventh.ground
                                : at == p
                                    ? TakeStyle.text
                                    : TakeStyle.muted),
                        child: Text('$p')),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Results ──

  /// The notes that took longest, where they were found, and where else
  /// they could have been.
  List<Widget> _slowNotes() {
    final by = _round.avgMsByCard();
    if (by.isEmpty) return const [];
    final slow = by.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final top = slow.take(3).toList();
    /// Positions [label] was found in this round.
    Set<int> used(String label) => {
          for (final r in _round.results)
            if (r.hit && r.card.label == label) r.position!,
        };
    String where(String label) =>
        'found in ${used(label).map(ordinalPos).join(', ')}';

    // "E3 is also in 7th": the other positions of the slow notes.
    final elsewhere = <String>[];
    for (final e in top) {
      final card = _round.results.firstWhere((r) => r.card.label == e.key).card;
      final others = (card.positions.difference(used(e.key)).toList()..sort());
      if (others.isEmpty) continue;
      elsewhere.add(
          '${prettyNote(e.key)} is also in ${others.map(ordinalPos).join(' and ')}');
    }
    return [
      const SizedBox(height: 18),
      const Text('NOTES THAT TOOK LONGEST', style: TakeStyle.sectionLabel),
      const SizedBox(height: 8),
      Container(
        decoration: BoxDecoration(
            color: TakeStyle.card, borderRadius: BorderRadius.circular(14)),
        child: Column(
          children: [
            for (final (i, e) in top.indexed)
              Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  border: i == 0
                      ? null
                      : const Border(top: BorderSide(color: TakeStyle.chip)),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 56,
                      child: Text(prettyNote(e.key),
                          style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              color: TakeStyle.text)),
                    ),
                    Expanded(
                      child: Text(where(e.key),
                          style:
                              const TextStyle(fontSize: 13, color: TakeStyle.body)),
                    ),
                    Text(seconds(e.value),
                        style: TakeStyle.mono.copyWith(
                            fontSize: 13, color: const Color(0xFFFFCC80))),
                  ],
                ),
              ),
          ],
        ),
      ),
      if (elsewhere.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
            '${elsewhere.join('; ')}: any position counts, and the nearer one '
            'scores better.',
            style: const TextStyle(fontSize: 13, height: 1.45, color: TakeStyle.muted)),
      ],
    ];
  }

  /// This round passed its level for the first time.
  bool get _passedNow =>
      !widget.spec.training &&
      _round.score >= levelUpScore &&
      (_bestBefore ?? 0) < levelUpScore;

  /// The level this round opened; null if none.
  FlashGameSpec? get _unlocked => _passedNow ? widget.next : null;

  /// The seat this round moved the player up to; null if it didn't.
  Seat? get _seatUp {
    final b = _standingBefore, a = _standingAfter;
    return b != null && a != null && a.seat.index > b.seat.index ? a.seat : null;
  }

  Widget _results() {
    final newBest = _rank == 1;
    final beat = _bestBefore == null ? null : _round.score - _bestBefore!;
    final unlocked = _unlocked;
    final seatUp = _seatUp;
    final wasPassed = (_bestBefore ?? 0) >= levelUpScore;
    final Widget pill;
    if (_passedNow) {
      pill = _pill(Icons.check, 'Level ${widget.spec.level} passed',
          Seventh.inTuneBg, Seventh.inTune);
    } else if (newBest) {
      pill = _pill(Icons.emoji_events_outlined, 'New high score',
          Seventh.inTuneBg, Seventh.inTune);
    } else {
      pill = Text(_rank != null ? 'Number $_rank on your table' : 'Round over',
          style: const TextStyle(fontSize: 14, color: TakeStyle.muted));
    }
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            children: [
              Center(child: pill),
              const SizedBox(height: 6),
              Text(thousands(_round.score),
                  semanticsLabel: '${_round.score}',
                  textAlign: TextAlign.center,
                  style: TakeStyle.mono.copyWith(
                      fontSize: 72,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -2,
                      color: TakeStyle.text)),
              if (newBest && beat != null && beat > 0)
                Text('$beat more than your last best',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13, color: TakeStyle.muted)),
              if (_onlineLine case final line?)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(line,
                      key: const Key('online'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 13,
                          color: _postError != null ? TakeStyle.warn : TakeStyle.accent)),
                ),
              if (!widget.keep)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text("Not kept: you're signed out.",
                      key: Key('not-kept'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: TakeStyle.muted)),
                ),
              if (!widget.spec.training && !wasPassed && !_passedNow) ...[
                const SizedBox(height: 18),
                _toPass(),
              ],
              if (seatUp != null) ...[
                const SizedBox(height: 18),
                _seatPanel(seatUp),
              ],
              if (unlocked != null) ...[
                SizedBox(height: seatUp == null ? 18 : 12),
                _unlockPanel(unlocked),
              ],
              const SizedBox(height: 18),
              _analysisMenu(),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (unlocked == null)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(60),
                      backgroundColor: TakeStyle.accent,
                      foregroundColor: TakeStyle.onAccent,
                      textStyle:
                          const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                    onPressed: _start,
                    icon: const Icon(Icons.replay),
                    label: const Text('Play again'),
                  )
                else
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      foregroundColor: TakeStyle.text,
                      side: const BorderSide(color: TakeStyle.line),
                    ),
                    onPressed: _start,
                    child: Text('Play Level ${widget.spec.level} again'),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: TakeStyle.body),
                      onPressed: _openScores,
                      child: const Text('Scores'),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: TakeStyle.body),
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Text('Other levels'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _pill(IconData icon, String text, Color bg, Color fg) => Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(15)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 6),
            Text(text,
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: fg)),
          ],
        ),
      );

  /// How far the best is from passing: a bar to [levelUpScore].
  Widget _toPass() {
    final best = math.max(_round.score, _bestBefore ?? 0);
    final left = levelUpScore - best;
    final next = widget.next;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: LinearProgressIndicator(
            value: (best / levelUpScore).clamp(0.0, 1.0),
            minHeight: 10,
            backgroundColor: TakeStyle.chip,
            color: TakeStyle.accent,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                  next == null
                      ? '${thousands(left)} to pass Level ${widget.spec.level}'
                      : '${thousands(left)} to unlock Level ${next.level}',
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Seventh.accentSoft)),
            ),
            Text(thousands(levelUpScore),
                style: TakeStyle.mono.copyWith(fontSize: 12, color: TakeStyle.muted)),
          ],
        ),
      ],
    );
  }

  Widget _seatPanel(Seat seat) {
    final st = _standingAfter!;
    return Container(
      key: const Key('seat-up'),
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      decoration: BoxDecoration(
        color: Seventh.closeBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF5A4A26)),
      ),
      child: Column(
        children: [
          const Icon(Icons.star_rounded, size: 36, color: Seventh.close),
          const SizedBox(height: 4),
          Text('YOU MOVED UP',
              style: TakeStyle.sectionLabel.copyWith(color: Seventh.close)),
          Text(seat.label,
              style: Seventh.screenTitle.copyWith(fontSize: 28, color: TakeStyle.text)),
          Text('${st.passed} of ${st.total} levels passed',
              style: const TextStyle(fontSize: 13, color: TakeStyle.body)),
          const SizedBox(height: 14),
          SeatLadder(st, color: Seventh.close),
        ],
      ),
    );
  }

  Widget _unlockPanel(FlashGameSpec next) => Container(
        key: const Key('unlocked'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1B2530),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF2E4A63)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                      color: TakeStyle.accent,
                      borderRadius: BorderRadius.circular(14)),
                  child: const Icon(Icons.lock_open, color: TakeStyle.onAccent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('UNLOCKED',
                          style: TakeStyle.sectionLabel
                              .copyWith(color: Seventh.accentSoft)),
                      Text('Level ${next.level} · ${next.levelName}',
                          style: Seventh.screenTitle
                              .copyWith(fontSize: 20, color: TakeStyle.text)),
                      Text(next.summary,
                          style: const TextStyle(fontSize: 12, color: TakeStyle.body)),
                    ],
                  ),
                ),
              ],
            ),
            if (widget.onPlay != null) ...[
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  backgroundColor: TakeStyle.accent,
                  foregroundColor: TakeStyle.onAccent,
                  textStyle:
                      const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                onPressed: () => widget.onPlay!(next),
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.arrow_forward),
                label: Text('Play Level ${next.level}'),
              ),
            ],
          ],
        ),
      );

  /// The round's analysis, a row per page.
  Widget _analysisMenu() {
    final avg = _round.avgMs;
    final byPos = _round.avgMsByPosition();
    final byCard = _round.avgMsByCard();
    String? slowest;
    if (widget.spec.notes && byCard.isNotEmpty) {
      final e = byCard.entries.reduce((a, b) => a.value >= b.value ? a : b);
      slowest = '${prettyNote(e.key)} · ${seconds(e.value)}';
    } else if (!widget.spec.notes && byPos.isNotEmpty) {
      final e = byPos.entries.reduce((a, b) => a.value >= b.value ? a : b);
      slowest = '${ordinalPos(e.key)} · ${seconds(e.value)}';
    }
    final inTune = _round.results.where((c) => c.inTune).length;
    final rows = <(IconData, String, String, List<Widget> Function())>[
      (
        Icons.grid_view_rounded,
        'Each card',
        '${_round.hits}/${_round.results.length} found',
        () => [_cardGrid()],
      ),
      if (slowest != null)
        widget.spec.notes
            ? (Icons.schedule, 'Slowest notes', slowest, _slowNotes)
            : (Icons.schedule, 'Time per position', slowest, _positionTimes),
      (
        Icons.bolt,
        widget.spec.needsPitch ? 'In tune and combo' : 'Speed and combo',
        widget.spec.needsPitch
            ? '$inTune/${_round.hits} in tune · ×${_r.multiplier(_round.bestCombo)}'
            : '${avg == null ? '–' : seconds(avg)} · ×${_r.multiplier(_round.bestCombo)}',
        () => [_statTiles()],
      ),
    ];
    return Container(
      decoration: BoxDecoration(
          color: TakeStyle.card, borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, (icon, title, value, page)) in rows.indexed)
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => _openAnalysis(title, page),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 52),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    border: i == 0
                        ? null
                        : const Border(top: BorderSide(color: TakeStyle.line)),
                  ),
                  child: Row(
                    children: [
                      Icon(icon, size: 18, color: TakeStyle.muted),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(title,
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                color: TakeStyle.text)),
                      ),
                      Text(value,
                          style: TakeStyle.mono
                              .copyWith(fontSize: 13, color: TakeStyle.muted)),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right,
                          size: 18, color: TakeStyle.muted),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _openAnalysis(String title, List<Widget> Function() page) =>
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: TakeStyle.ground,
          appBar: AppBar(
            backgroundColor: TakeStyle.ground,
            foregroundColor: TakeStyle.text,
            title: Text(title,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: page(),
          ),
        ),
      ));

  Widget _statTiles() {
    final avg = _round.avgMs;
    return Row(
          children: [
            Expanded(
                child: StatTile(
                    value: '${_round.hits}',
                    unit: _round.results.length > _round.hits
                        ? '/${_round.results.length}'
                        : null,
                    label: 'Found')),
            const SizedBox(width: 8),
            Expanded(
                child: widget.spec.needsPitch
                    ? StatTile(
                        value:
                            '${_round.results.where((c) => c.inTune).length}',
                        unit: '/${_round.hits}',
                        label: 'In tune (±${_r.inTuneCents.round()}¢)',
                        color: TakeStyle.good)
                    : StatTile(
                        value: avg == null ? '–' : (avg / 1000).toStringAsFixed(2),
                        unit: avg == null ? null : 's',
                        label: 'Average')),
            const SizedBox(width: 8),
            Expanded(
                child: StatTile(
                    value: '${_round.bestCombo}',
                    unit: ' ×${_r.multiplier(_round.bestCombo)}',
                    label: 'Best combo',
                    color: multColor(_r.multiplier(_round.bestCombo)).$2)),
          ],
        );
  }

  Widget _cardGrid() {
    const label = TakeStyle.sectionLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('EACH CARD', style: label),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 5,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childAspectRatio: widget.spec.needsPitch
              ? 0.72
              : widget.spec.notes
                  ? 0.85
                  : 1.05,
          children: [
            for (final c in _round.results)
              Container(
                decoration: BoxDecoration(
                  color: c.hit ? TakeStyle.card : Seventh.offBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (!widget.spec.notes && c.card.positions.length == 1)
                      _CardChip(c.card.positions.first, hit: c.hit)
                    else
                      Text(prettyNote(c.card.label),
                          style: TextStyle(
                              fontSize: widget.spec.notes ? 15 : 20,
                              fontWeight:
                                  widget.spec.notes ? FontWeight.w500 : FontWeight.w400,
                              color: c.hit ? TakeStyle.body : Seventh.off)),
                    const SizedBox(height: 3),
                    if (widget.spec.notes && c.hit)
                      Text(ordinalPos(c.position!),
                          style: TakeStyle.mono.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: TakeStyle.position(c.position!))),
                    Text(c.hit ? seconds(c.ms!) : 'missed',
                        style: TakeStyle.mono.copyWith(
                            fontSize: 10,
                            color: c.hit ? TakeStyle.body : const Color(0xFFEF9A9A))),
                    if (c.cents != null)
                      Text(centsLabel(c.cents!),
                          style: TakeStyle.mono.copyWith(
                              fontSize: 10, color: TakeStyle.centsColor(c.cents!))),
                    if (c.hit)
                      Text('×${c.multiplier}',
                          style: TakeStyle.mono.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: c.multiplier == 1
                                  ? TakeStyle.muted
                                  : multColor(c.multiplier).$2)),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  List<Widget> _positionTimes() {
    final byPos = _round.avgMsByPosition();
    final slowest = byPos.isEmpty
        ? null
        : byPos.entries.reduce((a, b) => a.value >= b.value ? a : b);
    const label = TakeStyle.sectionLabel;
    return [
          const Text('TIME TO FIND EACH POSITION', style: label),
          const SizedBox(height: 8),
          for (var p = 1; p <= 7; p++)
            if (byPos[p] case final ms?)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    PositionBadge(p),
                    const SizedBox(width: 10),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) => Container(
                          height: 10,
                          decoration: BoxDecoration(
                              color: TakeStyle.card,
                              borderRadius: BorderRadius.circular(5)),
                          alignment: Alignment.centerLeft,
                          child: Container(
                            height: 10,
                            width: box.maxWidth * (ms / 1500).clamp(0.03, 1.0),
                            decoration: BoxDecoration(
                              color: p == slowest?.key && byPos.length > 1
                                  ? TakeStyle.warn
                                  : TakeStyle.body,
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 56,
                      child: Text(seconds(ms),
                          textAlign: TextAlign.right,
                          style: TakeStyle.mono
                              .copyWith(fontSize: 13, color: TakeStyle.body)),
                    ),
                  ],
                ),
              ),
          if (slowest != null && byPos.length > 1) ...[
            const SizedBox(height: 8),
            Text(
                '${ordinalPos(slowest.key)} took you longest: worth some extra practice.',
                style: const TextStyle(fontSize: 13, color: TakeStyle.muted)),
          ],
    ];
  }
}

/// Dots filling toward the next multiplier; all lit at the top.
/// A card's position as a numbered chip in its colour; an outline if missed.
class _CardChip extends StatelessWidget {
  final int position;
  final bool hit;
  const _CardChip(this.position, {required this.hit});

  @override
  Widget build(BuildContext context) => Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: hit ? Seventh.position(position) : null,
          border: hit ? null : Border.all(color: Seventh.off, width: 2),
        ),
        child: Text('$position',
            style: Seventh.mono.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: hit ? Seventh.ground : Seventh.off)),
      );
}

/// 18240 → "18,240".
String thousands(int n) {
  final s = n.abs().toString();
  final b = StringBuffer(n < 0 ? '−' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// Scales [child] up and back when [trigger] goes up (a new multiplier).
class Pulse extends StatefulWidget {
  final int trigger;
  final double scale;
  final Widget child;
  const Pulse({super.key, required this.trigger, this.scale = 1.08, required this.child});

  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 450));
  late final _scale = TweenSequence([
    TweenSequenceItem(
        tween: Tween(begin: 1.0, end: widget.scale)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 35),
    TweenSequenceItem(
        tween: Tween(begin: widget.scale, end: 1.0)
            .chain(CurveTween(curve: Curves.elasticOut)),
        weight: 65),
  ]).animate(_c);

  @override
  void didUpdateWidget(Pulse old) {
    super.didUpdateWidget(old);
    if (widget.trigger > old.trigger) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: widget.child);
}

/// The combo during a round: the multiplier, cards in a row, and a bar to
/// the next multiplier, in the multiplier's colour. [lost]: the combo just
/// broken (cards in a row), shown in red until the next card.
class ComboStrip extends StatelessWidget {
  final int combo, step, max, multiplier;
  final int? lost;
  const ComboStrip(
      {super.key,
      required this.combo,
      required this.step,
      required this.max,
      required this.multiplier,
      this.lost});

  @override
  Widget build(BuildContext context) {
    final lostFrom = lost;
    final atMax = multiplier >= max;
    final Color bg, fg, border, bar, barOff;
    final String title, aside;
    if (lostFrom != null) {
      bg = Seventh.offBg;
      fg = Seventh.off;
      border = const Color(0xFF7A3A3A);
      bar = barOff = const Color(0xFF5A2A2A);
      title = 'Combo lost';
      aside = 'was ×${math.min(max, 1 + lostFrom ~/ step)} · $lostFrom in a row';
    } else {
      (bg, fg) = multColor(multiplier);
      border = multiplier > 1 ? fg.withValues(alpha: 0.5) : Colors.transparent;
      bar = fg;
      barOff = multiplier > 1 ? fg.withValues(alpha: 0.2) : TakeStyle.line;
      title = combo == 0 ? 'No combo yet' : '$combo in a row';
      aside = atMax
          ? 'Top multiplier'
          : '${step - combo % step} more for ×${multiplier + 1}';
    }
    final filled = lostFrom != null ? 0 : (atMax ? step : combo % step);
    return Semantics(
      label: lostFrom != null
          ? 'Combo lost'
          : 'Multiplier ×$multiplier, $combo in a row',
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 60,
                child: Text('×${lostFrom != null ? 1 : multiplier}',
                    style: TakeStyle.mono.copyWith(
                        fontSize: 30, fontWeight: FontWeight.w600, color: fg)),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(title,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: multiplier > 1 || lostFrom != null
                                      ? fg
                                      : TakeStyle.text)),
                        ),
                        Text(aside,
                            style: TextStyle(
                                fontSize: 12, color: fg.withValues(alpha: 0.8))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (var i = 0; i < step; i++) ...[
                          if (i > 0) const SizedBox(width: 5),
                          Expanded(
                            child: Container(
                              height: 8,
                              decoration: BoxDecoration(
                                color: i < filled ? bar : barOff,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// How far the note heard is from the card's: a bar from −50 to +50¢ with
/// the counting zone (±[gate]) and the in-tune zone (±[inTune]) marked.
class PitchMeter extends StatelessWidget {
  final double? cents;
  final double gate, inTune;
  const PitchMeter(
      {super.key, required this.cents, required this.gate, required this.inTune});

  @override
  Widget build(BuildContext context) {
    final c = cents;
    final heard = c == null
        ? 'Listening…'
        : c.abs() > gate
            ? 'not this note yet'
            : centsLabel(c);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text("YOU'RE PLAYING",
                  style: TakeStyle.sectionLabel,
                  overflow: TextOverflow.ellipsis),
            ),
            Text(heard,
                style: TakeStyle.mono.copyWith(
                    fontSize: 14,
                    color: c == null || c.abs() > gate
                        ? TakeStyle.muted
                        : TakeStyle.centsColor(c))),
          ],
        ),
        const SizedBox(height: 6),
        Semantics(
          label: c == null ? 'No note heard' : '${c.round()} cents',
          child: CustomPaint(
            size: const Size(double.infinity, 22),
            painter: _MeterPainter(c, gate, inTune),
          ),
        ),
      ],
    );
  }
}

class _MeterPainter extends CustomPainter {
  final double? cents;
  final double gate, inTune;
  _MeterPainter(this.cents, this.gate, this.inTune);

  @override
  void paint(Canvas canvas, Size size) {
    const range = 50.0;
    final w = size.width, mid = size.height / 2;
    double x(double c) => w / 2 + c.clamp(-range, range) / range * w / 2;
    RRect bar(double from, double to) => RRect.fromLTRBR(
        x(from), mid - 4, x(to), mid + 4, const Radius.circular(4));
    canvas.drawRRect(bar(-range, range), Paint()..color = TakeStyle.chip);
    canvas.drawRRect(
        bar(-gate, gate), Paint()..color = TakeStyle.warn.withValues(alpha: 0.25));
    canvas.drawRRect(bar(-inTune, inTune),
        Paint()..color = TakeStyle.good.withValues(alpha: 0.45));
    canvas.drawLine(Offset(w / 2, 0), Offset(w / 2, size.height),
        Paint()..color = const Color(0xFF5F6670));
    final c = cents;
    if (c == null || c.abs() > range) return;
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(x(c), mid), width: 4, height: size.height),
            const Radius.circular(2)),
        Paint()..color = TakeStyle.centsColor(c));
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.cents != cents || old.gate != gate || old.inTune != inTune;
}
