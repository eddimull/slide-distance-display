import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'account.dart';
import 'account_screen.dart';
import 'flash_card_screen.dart';
import 'gliss_take.dart';
import 'high_scores.dart';
import 'high_scores_screen.dart';
import 'rank.dart';
import 'seventh_api.dart';
import 'slide_calibration.dart';
import 'take_style.dart';
import 'ui/seventh.dart';

/// What a game gets from the app.
class LearnContext {
  final Stream<CalFrame> frames;
  final SlideCalibration cal;
  final HighScores scores;

  /// The horn played: which games show (the alto has its own), and which
  /// Trigger Zone levels it can play.
  final Horn horn;

  /// The online leaderboards account (null: not offered).
  final Account? account;

  /// Turns the mic on, for the levels that need playing.
  final Future<void> Function()? ensureMic;

  /// The compact pod pill, for a round's header.
  final WidgetBuilder? pod;

  /// Whether the pod is connected, as it changes (for screens pushed on
  /// top of the tab), and how to connect it (null: can't from here, or
  /// already connecting).
  final ValueListenable<bool>? connection;
  final VoidCallback? connect;

  /// True while [connect] is scanning for or connecting to the pod.
  final ValueListenable<bool>? searching;
  const LearnContext(
      {required this.frames,
      required this.cal,
      required this.scores,
      this.horn = Horn.tenor,
      this.account,
      this.ensureMic,
      this.pod,
      this.connection,
      this.connect,
      this.searching});
}

/// Not connected: a button that connects the pod (the same as the pod
/// pill), showing it's searching while it does; or just the note when it
/// can't connect from here.
class ConnectPrompt extends StatelessWidget {
  final VoidCallback? onConnect;
  final ValueListenable<bool>? searching;
  const ConnectPrompt({super.key, this.onConnect, this.searching});

  @override
  Widget build(BuildContext context) {
    final connect = onConnect;
    if (connect == null) {
      return const Text('Connect the slide pod to play.',
          style: TextStyle(fontSize: 13, color: TakeStyle.warn));
    }
    return ValueListenableBuilder<bool>(
      valueListenable: searching ?? ValueNotifier(false),
      builder: (context, busy, _) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            foregroundColor: TakeStyle.text,
            disabledForegroundColor: TakeStyle.body,
            side: const BorderSide(color: TakeStyle.accent)),
        onPressed: busy ? null : connect,
        icon: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: TakeStyle.accent))
            : const Icon(Icons.bluetooth, size: 20, color: TakeStyle.accent),
        label: Text(busy
            ? 'Searching for the slide pod…'
            : 'Connect the slide pod to play'),
      ),
    );
  }
}

/// The score in a level that opens the next one.
const levelUpScore = 15000;

/// A game in the Learn tab, with its own ladder of [levels]: Level 1 is
/// always open, and each after it opens at [levelUpScore] in the one
/// before.
class LearnGame {
  final String tag, title, blurb;

  /// Needs the horn played (pitch), not just the slide.
  final bool needsPlaying;
  final List<FlashGameSpec> levels;

  /// The horns it's listed for (null: every one).
  final Set<Horn>? horns;

  /// Why a horn that can't play some of it can't ("Needs a trigger").
  final String? needs;

  /// Whether its levels count toward the player's seat (not Trigger
  /// Zone: not every horn has a trigger).
  final bool countsForRank;

  const LearnGame({
    required this.tag,
    required this.title,
    required this.blurb,
    this.needsPlaying = false,
    required this.levels,
    this.horns,
    this.needs,
    this.countsForRank = true,
  });

  bool listedFor(Horn h) => horns?.contains(h) ?? true;

  /// Whether [horn] can play any of it (else it's shown greyed out).
  bool playableOn(Horn horn) => levels.first.playableOn(horn);

  /// Which levels are open: each after the first at [levelUpScore] in the
  /// one before, and only those [horn] can play.
  List<bool> open(HighScores s, [Horn horn = Horn.tenor]) {
    int best(String id) => s.best(id)?.score ?? 0;
    final out = <bool>[];
    for (var i = 0; i < levels.length; i++) {
      out.add(levels[i].playableOn(horn) &&
          (i == 0 || out[i - 1] && best(levels[i - 1].id) >= levelUpScore));
    }
    return out;
  }

  /// The highest open level (Level 1 if none is).
  FlashGameSpec current(HighScores s, [Horn horn = Horn.tenor]) =>
      levels[math.max(0, open(s, horn).lastIndexOf(true))];

  /// Every level [horn] can play is passed.
  bool complete(HighScores s, [Horn horn = Horn.tenor]) => levels
      .where((l) => l.playableOn(horn))
      .every((l) => (s.best(l.id)?.score ?? 0) >= levelUpScore);

  /// The level after [l] that [horn] plays; null for the last. (Trigger
  /// Zone's G♭ level follows its F ones, but needs a bass.)
  FlashGameSpec? after(FlashGameSpec l, [Horn horn = Horn.tenor]) {
    final i = levels.indexOf(l);
    if (i < 0) return null;
    for (final n in levels.skip(i + 1)) {
      if (n.playableOn(horn)) return n;
    }
    return null;
  }

  /// Open, not the first, and never played: just unlocked.
  bool isNew(HighScores s, FlashGameSpec l, [Horn horn = Horn.tenor]) {
    final i = levels.indexOf(l);
    return i > 0 && open(s, horn)[i] && s.best(l.id) == null;
  }

  /// What a level is called on the scores screen.
  ScoreGame scoreGame(FlashGameSpec l) => ScoreGame(
      l.id, '$title ${l.level}', '$title · Level ${l.level} · ${l.levelName}');
}

const _tenorAndBass = {Horn.tenor, Horn.tenorF, Horn.bass};

/// The Learn games, easiest first. Each has its own levels, and every
/// game's Level 1 is open from the start. The tenor's (and bass's) and the
/// alto's are separate games: only the horn's own are listed.
final learnGames = <LearnGame>[
  LearnGame(
    tag: 'POSITIONS',
    title: 'Position Flash',
    blurb: 'A position number comes up: put the slide there and hold it. '
        'Faster scores more.',
    levels: positionFlashLevels,
    horns: _tenorAndBass,
  ),
  LearnGame(
    tag: 'READING NOTES',
    title: 'Note Flash',
    blurb: 'A note comes up on the staff: put the slide in a position that '
        'plays it. No need to play.',
    levels: noteFlashLevels,
    horns: _tenorAndBass,
  ),
  LearnGame(
    tag: 'PLAYING',
    title: 'Play the Note',
    blurb: 'A note comes up: play it, with the slide in a position for it. '
        'In tune earns a bonus.',
    needsPlaying: true,
    levels: playTheNoteLevels,
    horns: _tenorAndBass,
  ),
  LearnGame(
    tag: 'POSITIONS · ALTO',
    title: 'Alto Position Flash',
    blurb: 'A position number comes up: put the alto\'s slide there and hold '
        'it. Faster scores more.',
    levels: altoPositionFlashLevels,
    horns: {Horn.alto},
  ),
  LearnGame(
    tag: 'READING NOTES · ALTO',
    title: 'Alto Note Flash',
    blurb: 'A note comes up on the staff: put the slide in a position that '
        'plays it on the alto. No need to play.',
    levels: altoNoteFlashLevels,
    horns: {Horn.alto},
  ),
  LearnGame(
    tag: 'PLAYING · ALTO',
    title: 'Alto Play the Note',
    blurb: 'A note comes up: play it on the alto, with the slide in a position '
        'for it. In tune earns a bonus.',
    needsPlaying: true,
    levels: altoPlayTheNoteLevels,
    horns: {Horn.alto},
  ),
  LearnGame(
    tag: 'TRIGGERS',
    title: 'Trigger Zone',
    blurb: 'A note comes up: play it with the trigger, in its T position. '
        'The open position doesn\'t count. In tune earns a bonus.',
    needsPlaying: true,
    levels: triggerZoneLevels,
    needs: 'Needs a tenor with an F attachment or a bass trombone. Set your '
        'horn when you calibrate.',
    countsForRank: false,
  ),
];

/// The games listed for [horn].
List<LearnGame> learnGamesFor(Horn horn) =>
    [for (final g in learnGames) if (g.listedFor(horn)) g];

/// Every open level, for the scores screen.
List<ScoreGame> openScoreGames(HighScores s, [Horn horn = Horn.tenor]) => [
      for (final g in learnGamesFor(horn))
        for (final (i, l) in g.levels.indexed)
          if (g.open(s, horn)[i]) g.scoreGame(l),
    ];

/// Plays [level] of [game]; back when the round screen closes. From its
/// results the player can go straight on to the level it unlocked.
Future<void> playLevel(BuildContext context, LearnContext learn, LearnGame game,
    FlashGameSpec level) async {
  FlashGameSpec? go = level;
  while (go != null && context.mounted) {
    final l = go!;
    go = null;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (round) => FlashCardScreen(
              frames: learn.frames,
              cal: learn.cal,
              scores: learn.scores,
              account: learn.account,
              pod: learn.pod,
              spec: l,
              ensureMic: game.needsPlaying ? learn.ensureMic : null,
              next: game.after(l, learn.horn),
              onPlay: (n) {
                go = n;
                Navigator.of(round).pop();
              },
              standing: game.countsForRank
                  ? () => standingFor(learn.scores, learn.horn)
                  : null,
            )));
  }
}

/// The Learn tab: the player's seat, what to play next, and a row per
/// game with its progress. Tap a row for the game's levels.
class LearnScreen extends StatefulWidget {
  final LearnContext learn;
  final bool connected;
  final List<LearnGame>? games;

  /// The tab's top bar (title, pod, profile). Null: a plain one with an
  /// account button.
  final PreferredSizeWidget? topBar;

  const LearnScreen({
    super.key,
    this.topBar,
    required this.learn,
    this.connected = true,
    this.games,
  });

  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  Horn get _horn => widget.learn.horn;
  HighScores get _scores => widget.learn.scores;
  List<LearnGame> get _games => widget.games ?? learnGamesFor(_horn);

  /// Signed in: the player's place on each game's board (all time), for
  /// the level shown on its row.
  final _places = <String, Board>{};

  /// Whose places [_places] holds (null: signed out).
  int? _placesFor;

  @override
  void initState() {
    super.initState();
    widget.learn.account?.addListener(_accountChanged);
    _placesFor = _who;
    _loadPlaces();
  }

  @override
  void dispose() {
    widget.learn.account?.removeListener(_accountChanged);
    super.dispose();
  }

  int? get _who {
    final a = widget.learn.account;
    return a != null && a.signedIn ? a.player!.id : null;
  }

  /// Signed in, out or as someone else: drop the old places, load theirs.
  void _accountChanged() {
    if (_who == _placesFor || !mounted) return;
    setState(() {
      _places.clear();
      _placesFor = _who;
    });
    _loadPlaces();
  }

  /// The level a game's row is about: the one being played, or the last
  /// once it's complete.
  FlashGameSpec _shown(LearnGame g) => g.current(_scores, _horn);

  Future<void> _loadPlaces() async {
    final a = widget.learn.account;
    if (a == null || !a.signedIn) return;
    final who = _who;
    for (final g in _games) {
      if (!g.playableOn(_horn)) continue;
      final id = _shown(g).id;
      try {
        final b = await a.leaderboard(id);
        // Signed out or switched while it loaded: not theirs.
        if (!mounted || _who != who || _placesFor != who) return;
        setState(() => _places[id] = b);
      } catch (_) {
        // Offline: no places.
      }
    }
  }

  Future<void> _play(LearnGame g, FlashGameSpec l) async {
    await playLevel(context, widget.learn, g, l);
    if (mounted) setState(() {}); // new scores, maybe a level opened
    _loadPlaces();
  }

  Future<void> _levels(LearnGame g) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => LearnLevelsScreen(
            game: g, learn: widget.learn, connected: widget.connected)));
    if (mounted) setState(() {});
    _loadPlaces();
  }

  @override
  Widget build(BuildContext context) {
    final standing = standingFor(_scores, _horn);
    final next = [
      for (final g in _games)
        if (g.playableOn(_horn) && !g.complete(_scores, _horn)) g,
    ];
    // Up next: a level just unlocked first, else the first game with a
    // level to pass, the ones that count for rank before the rest.
    LearnGame? upNext;
    for (final g in next) {
      if (g.isNew(_scores, _shown(g), _horn)) {
        upNext = g;
        break;
      }
    }
    upNext ??= next.where((g) => g.countsForRank).firstOrNull ?? next.firstOrNull;
    return Scaffold(
      backgroundColor: TakeStyle.ground,
      appBar: widget.topBar ?? AppBar(
        backgroundColor: TakeStyle.ground,
        foregroundColor: TakeStyle.text,
        automaticallyImplyLeading: false,
        title: const Text('Learn',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
        actions: [
          if (widget.learn.account case final a? when a.available)
            ListenableBuilder(
              listenable: a,
              builder: (context, _) => IconButton(
                key: const Key('account'),
                tooltip: a.signedIn ? 'Leaderboards account' : 'Sign in for leaderboards',
                icon: Icon(a.signedIn
                    ? Icons.account_circle
                    : Icons.account_circle_outlined),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => AccountScreen(account: a))),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          _rankCard(standing),
          const SizedBox(height: 16),
          if (!widget.connected)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: ConnectPrompt(
                  onConnect: widget.learn.connect,
                  searching: widget.learn.searching),
            ),
          if (upNext != null) ...[
            _upNext(upNext),
            const SizedBox(height: 20),
          ],
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text('GAMES', style: TakeStyle.sectionLabel),
          ),
          Container(
            decoration: BoxDecoration(
                color: TakeStyle.card, borderRadius: BorderRadius.circular(16)),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, g) in _games.indexed) _gameRow(g, first: i == 0),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
                'Thirty-second games. Score ${thousands(levelUpScore)} to pass a '
                'level and open the next.',
                style: const TextStyle(fontSize: 13, height: 1.45, color: TakeStyle.muted)),
          ),
        ],
      ),
    );
  }

  Widget _rankCard(SeatStanding st) {
    final next = st.next;
    return Container(
      key: const Key('rank'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
          color: TakeStyle.card, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('YOUR RANK', style: TakeStyle.sectionLabel),
          const SizedBox(height: 2),
          Text(st.seat.label,
              style: Seventh.screenTitle.copyWith(fontSize: 30, color: TakeStyle.text)),
          Text('${st.passed} of ${st.total} levels passed',
              style: const TextStyle(fontSize: 13, color: TakeStyle.muted)),
          const SizedBox(height: 18),
          SeatLadder(st),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: st.progress,
              minHeight: 6,
              backgroundColor: TakeStyle.chip,
              color: next == null ? TakeStyle.good : TakeStyle.accent,
            ),
          ),
          const SizedBox(height: 8),
          Text(
              next == null
                  ? 'Every level passed'
                  : '${st.toNext} more ${st.toNext == 1 ? 'level' : 'levels'} '
                      'to ${next.label}',
              style: const TextStyle(fontSize: 12, color: TakeStyle.muted)),
        ],
      ),
    );
  }

  Widget _upNext(LearnGame g) {
    final l = _shown(g);
    final best = _scores.best(l.id)?.score;
    final fresh = g.isNew(_scores, l, _horn);
    return Container(
      key: const Key('up-next'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1B2530),
        borderRadius: BorderRadius.circular(16),
        border: fresh ? Border.all(color: const Color(0xFF2E4A63)) : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(fresh ? 'NEW LEVEL UNLOCKED' : 'UP NEXT',
                    style: TakeStyle.sectionLabel.copyWith(color: Seventh.accentSoft)),
                const SizedBox(height: 2),
                Text('${g.title} · ${l.levelName}',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w600, color: TakeStyle.text)),
                Text(
                    best == null
                        ? 'Level ${l.level} of ${g.levels.length} · not played yet'
                        : 'Best ${thousands(best)} · '
                            '${thousands(levelUpScore - best)} to pass',
                    style: const TextStyle(fontSize: 12, color: TakeStyle.muted)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(88, 48)),
            onPressed: widget.connected ? () => _play(g, l) : null,
            child: const Text('Play'),
          ),
        ],
      ),
    );
  }

  Widget _gameRow(LearnGame g, {required bool first}) {
    final playable = g.playableOn(_horn);
    final complete = playable && g.complete(_scores, _horn);
    final l = _shown(g);
    final best = _scores.best(l.id)?.score;
    final place = _places[l.id];
    final open = g.open(_scores, _horn);
    final String status;
    if (!playable) {
      status = '';
    } else if (complete) {
      status = 'Complete';
    } else {
      status = 'Level ${l.level} of ${g.levels.length}';
    }
    final detail = [
      if (!playable) g.needs ?? 'Not for your horn',
      if (playable && place?.me != null)
        '#${place!.me!.rank} of ${place.players}',
      if (playable && best != null) 'best ${thousands(best)}',
      if (playable && best == null) 'Not played yet',
      if (!g.countsForRank) 'doesn\'t count toward rank',
    ].join(' · ');
    final row = InkWell(
      onTap: () => _levels(g),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
        decoration: BoxDecoration(
          border: first ? null : const Border(top: BorderSide(color: TakeStyle.line)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(g.title,
                                  style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: TakeStyle.text)),
                            ),
                            if (playable && g.isNew(_scores, l, _horn)) ...[
                              const SizedBox(width: 8),
                              const NewTag(),
                            ],
                          ],
                        ),
                      ),
                      if (complete) ...[
                        const Icon(Icons.check, size: 15, color: TakeStyle.good),
                        const SizedBox(width: 4),
                      ],
                      Text(status,
                          style: (complete
                                  ? const TextStyle(fontWeight: FontWeight.w600)
                                  : TakeStyle.mono)
                              .copyWith(
                                  fontSize: 12,
                                  color: complete ? TakeStyle.good : Seventh.accentSoft)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LevelDots(
                    open: open,
                    current: complete ? 0 : l.level,
                    passed: [for (final x in g.levels) passed(_scores, x)],
                  ),
                  const SizedBox(height: 8),
                  Text(detail,
                      style: const TextStyle(fontSize: 12, color: TakeStyle.muted)),
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right,
                color: TakeStyle.muted, semanticLabel: 'Levels'),
          ],
        ),
      ),
    );
    if (playable) return row;
    // Not for this horn: shown, greyed out.
    return Semantics(
      label: '${g.title}: ${g.needs ?? 'not for your horn'}',
      child: Opacity(opacity: 0.45, child: row),
    );
  }
}

/// "NEW": a level opened and not played yet.
class NewTag extends StatelessWidget {
  const NewTag({super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
            color: TakeStyle.accent, borderRadius: BorderRadius.circular(6)),
        child: const Text('NEW',
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: TakeStyle.onAccent)),
      );
}

/// A game's levels as a row of bars: passed green, the current one blue,
/// the rest grey.
class LevelDots extends StatelessWidget {
  final List<bool> open;

  /// The level being played (1-based); 0 when every one is passed.
  final int current;

  /// Which are passed (null: every open one before [current]).
  final List<bool>? passed;
  const LevelDots({super.key, required this.open, required this.current, this.passed});

  @override
  Widget build(BuildContext context) {
    final n = open.length;
    bool done(int i) => passed?[i] ?? (open[i] && i + 1 != current);
    return Semantics(
      label: current == 0 ? 'All $n levels passed' : 'Level $current of $n',
      child: ExcludeSemantics(
        child: Row(
          children: [
            for (var i = 0; i < n; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: i + 1 == current
                        ? TakeStyle.accent
                        : done(i)
                            ? TakeStyle.good
                            : TakeStyle.line,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One game's levels: each with its range and best score, the locked ones
/// with what opens them. Tap an open level to play it.
class LearnLevelsScreen extends StatefulWidget {
  final LearnGame game;
  final LearnContext learn;
  final bool connected;
  const LearnLevelsScreen(
      {super.key, required this.game, required this.learn, this.connected = true});

  @override
  State<LearnLevelsScreen> createState() => _LearnLevelsScreenState();
}

class _LearnLevelsScreenState extends State<LearnLevelsScreen> {
  LearnGame get g => widget.game;
  Horn get _horn => widget.learn.horn;

  /// Connected now: from the app as it changes, else as it was on opening.
  bool get _connected => widget.learn.connection?.value ?? widget.connected;

  @override
  void initState() {
    super.initState();
    widget.learn.connection?.addListener(_changed);
  }

  @override
  void dispose() {
    widget.learn.connection?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _play(FlashGameSpec l) async {
    await playLevel(context, widget.learn, g, l);
    if (mounted) setState(() {});
  }

  void _scores() {
    final s = widget.learn.scores;
    final games = [
      for (final (i, l) in g.levels.indexed)
        if (g.open(s, _horn)[i]) g.scoreGame(l),
    ];
    final first = games.isEmpty ? g.scoreGame(g.levels.first) : games.last;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => HighScoresScreen(
              scores: s,
              gameId: first.id,
              title: first.title,
              subtitle: first.subtitle,
              account: widget.learn.account,
              games: games,
            )));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.learn.scores;
    final open = g.open(s, _horn);
    final cur = g.current(s, _horn);
    final playable = g.playableOn(_horn);
    return Scaffold(
      backgroundColor: TakeStyle.ground,
      appBar: AppBar(
        backgroundColor: TakeStyle.ground,
        foregroundColor: TakeStyle.text,
        title: Text(g.title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        actions: [
          TextButton(onPressed: _scores, child: const Text('Scores')),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
        children: [
          Text(g.tag, style: TakeStyle.sectionLabel),
          const SizedBox(height: 6),
          Text('${g.blurb} Score ${thousands(levelUpScore)} to open the next level.',
              style: const TextStyle(fontSize: 14, height: 1.45, color: TakeStyle.body)),
          if (playable && g.complete(s, _horn)) ...[
            const SizedBox(height: 12),
            const Row(
              children: [
                Icon(Icons.check_circle, size: 18, color: TakeStyle.good),
                SizedBox(width: 6),
                Flexible(
                  child: Text('Complete: every level passed',
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600, color: TakeStyle.good)),
                ),
              ],
            ),
          ],
          if (!playable && g.needs != null) ...[
            const SizedBox(height: 12),
            Text(g.needs!,
                style: const TextStyle(fontSize: 13, color: TakeStyle.warn)),
          ],
          if (!_connected) ...[
            const SizedBox(height: 12),
            ConnectPrompt(
                onConnect: widget.learn.connect,
                searching: widget.learn.searching),
          ],
          const SizedBox(height: 16),
          for (final (i, l) in g.levels.indexed)
            _level(l, open[i], playable && l == cur && !passed(s, l),
                i == 0 ? null : g.levels[i - 1]),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: _connected && playable ? () => _play(cur) : null,
            child: Text(playable
                ? 'Play Level ${cur.level} · ${cur.levelName}'
                : 'Not for your horn'),
          ),
        ),
      ),
    );
  }

  Widget _level(FlashGameSpec l, bool open, bool current, FlashGameSpec? before) {
    final best = widget.learn.scores.best(l.id);
    final passed = open && (best?.score ?? 0) >= levelUpScore;
    final fresh = g.isNew(widget.learn.scores, l, _horn);
    final String detail;
    if (!l.playableOn(_horn)) {
      detail = '${l.summary} · not on your horn';
    } else if (open || before == null) {
      detail = l.summary;
    } else {
      detail = '${thousands(levelUpScore)} in Level ${before.level} opens it';
    }
    final badge = Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: current
            ? TakeStyle.accent
            : passed
                ? Seventh.inTuneBg
                : null,
        border: open ? null : Border.all(color: TakeStyle.line),
      ),
      child: passed
          ? const Icon(Icons.check, size: 16, color: TakeStyle.good, semanticLabel: 'Passed')
          : Text('${l.level}',
              style: TakeStyle.mono.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: current ? TakeStyle.onAccent : TakeStyle.muted)),
    );
    final row = Row(
      children: [
        badge,
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(current ? 'LEVEL ${l.level} · NOW' : 'LEVEL ${l.level}',
                  style: TakeStyle.sectionLabel.copyWith(
                      fontSize: 11,
                      color: current ? Seventh.accentSoft : TakeStyle.muted)),
              Row(
                children: [
                  Flexible(
                    child: Text(l.levelName,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: open ? TakeStyle.text : TakeStyle.muted)),
                  ),
                  if (fresh) ...[const SizedBox(width: 8), const NewTag()],
                ],
              ),
              Text(detail,
                  style: const TextStyle(fontSize: 12, color: TakeStyle.muted)),
            ],
          ),
        ),
        if (open)
          Text(best == null ? '–' : thousands(best.score),
              style: TakeStyle.mono.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: passed ? TakeStyle.good : TakeStyle.text))
        else
          const Icon(Icons.lock_outline, size: 18, color: TakeStyle.muted,
              semanticLabel: 'Locked'),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: current ? TakeStyle.chip : (open ? TakeStyle.card : Colors.transparent),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
              color: current
                  ? TakeStyle.accent
                  : (open ? Colors.transparent : TakeStyle.chip)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: open && _connected ? () => _play(l) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: row,
          ),
        ),
      ),
    );
  }
}
