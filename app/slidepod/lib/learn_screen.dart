import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'account.dart';
import 'account_screen.dart';
import 'buzz_screen.dart';
import 'flash_card_screen.dart';
import 'gliss_take.dart';
import 'high_scores.dart';
import 'high_scores_screen.dart';
import 'lessons_screen.dart';
import 'seventh_api.dart';
import 'slide_calibration.dart';
import 'take_style.dart';
import 'ui/entry.dart';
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

  /// Opens the Tuner (for the Intonation lesson; null: not from here).
  final VoidCallback? openTuner;

  /// The phone mic's pitch, and a hold that keeps the mic on even when the
  /// pod hears (Buzz it, play it: the buzz is the mic's alone).
  final Stream<double?>? micPitch;
  final Future<VoidCallback> Function()? holdMic;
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
      this.searching,
      this.openTuner,
      this.micPitch,
      this.holdMic});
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

/// Whether [level] is passed: scored [levelUpScore] in it.
bool passed(HighScores s, FlashGameSpec level) =>
    (s.best(level.id)?.score ?? 0) >= levelUpScore;

/// A game in a learning path, with its own ladder of [levels]: Level 1 is
/// always open, and each after it opens at [levelUpScore] in the one
/// before.
class LearnGame {
  final String tag, title, blurb;

  /// Needs the horn played (pitch), not just the slide.
  final bool needsPlaying;
  final List<FlashGameSpec> levels;

  /// Why a horn that can't play some of it can't ("Needs a trigger").
  final String? needs;

  /// Its round's screen, when it isn't a flash-card game.
  final Widget Function(LearnContext learn, FlashGameSpec level,
      FlashGameSpec? next, ValueChanged<FlashGameSpec> onPlay)? round;

  const LearnGame({
    required this.tag,
    required this.title,
    required this.blurb,
    this.needsPlaying = false,
    required this.levels,
    this.needs,
    this.round,
  });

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
      .every((l) => passed(s, l));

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

/// A learning path: the games for one stage of a player, each a run of
/// levels. Every game's first level is open from the start, so a player
/// who knows their positions starts at Advanced.
class LearnPath {
  final String id, title, blurb;
  final IconData icon;
  final List<LearnGame> games;

  /// The horns it's listed for (null: every one).
  final Set<Horn>? horns;

  /// Why a horn can't play it (shown greyed out with this).
  final String? needs;

  const LearnPath({
    required this.id,
    required this.title,
    required this.blurb,
    required this.icon,
    required this.games,
    this.horns,
    this.needs,
  });

  bool listedFor(Horn h) => horns?.contains(h) ?? true;
  bool playableOn(Horn h) => games.any((g) => g.playableOn(h));

  /// Its levels [horn] can play, in order.
  List<FlashGameSpec> levels(Horn horn) => [
        for (final g in games)
          for (final l in g.levels)
            if (l.playableOn(horn)) l,
      ];

  int passedIn(HighScores s, Horn horn) =>
      levels(horn).where((l) => passed(s, l)).length;

  /// The game to play next here: one with a level just opened first, else
  /// the first with a level to pass; null when every one is passed.
  LearnGame? next(HighScores s, Horn horn) {
    final going = [
      for (final g in games)
        if (g.playableOn(horn) && !g.complete(s, horn)) g,
    ];
    return going.where((g) => g.isNew(s, g.current(s, horn), horn)).firstOrNull ??
        going.firstOrNull;
  }

  /// When a level here was last played (null: never).
  DateTime? lastPlayed(HighScores s, Horn horn) {
    DateTime? at;
    for (final l in levels(horn)) {
      for (final e in s.top(l.id)) {
        if (at == null || e.at.isAfter(at)) at = e.at;
      }
    }
    return at;
  }
}

/// A run of a game's levels, numbered from 1 in the path that shows them.
List<FlashGameSpec> _run(List<FlashGameSpec> levels) =>
    [for (final (i, l) in levels.indexed) l.renumbered(i + 1)];

const _tenorAndBass = {Horn.tenor, Horn.tenorF, Horn.bass};

const _fundamentalsBlurb = 'Slide positions and your first notes.';

LearnGame _buzz(List<FlashGameSpec> levels) => LearnGame(
      tag: 'BUZZING',
      title: 'Buzz it, play it',
      blurb: 'Hear a note, buzz it on the mouthpiece, then play it on the horn '
          'in the position shown; later, two notes with a slide move between. '
          'Wide windows: close counts.',
      needsPlaying: true,
      levels: levels,
      round: (learn, level, next, onPlay) => BuzzScreen(
        frames: learn.frames,
        cal: learn.cal,
        scores: learn.scores,
        spec: level,
        micPitch: learn.micPitch,
        holdMic: learn.holdMic,
        next: next,
        onPlay: onPlay,
        pod: learn.pod,
      ),
    );

final _triggerZone = LearnGame(
  tag: 'TRIGGERS',
  title: 'Trigger Zone',
  blurb: 'A note comes up: play it with the trigger, in its T position. '
      'The open position doesn\'t count. In tune earns a bonus.',
  needsPlaying: true,
  levels: triggerZoneLevels,
  needs: 'Needs a tenor with an F attachment or a bass trombone. Set your '
      'horn when you calibrate.',
);

/// The learning paths, in order: Fundamentals, Advanced, Valves. The
/// tenor's (and bass's) and the alto's are separate: only the horn's own
/// are listed.
final learnPaths = <LearnPath>[
  LearnPath(
    id: 'fundamentals',
    title: 'Fundamentals',
    blurb: _fundamentalsBlurb,
    icon: Icons.linear_scale,
    horns: _tenorAndBass,
    games: [
      LearnGame(
        tag: 'POSITIONS',
        title: 'Position Flash',
        blurb: 'A position number comes up: put the slide there and hold it. '
            'Faster scores more.',
        levels: positionFlashLevels,
      ),
      LearnGame(
        tag: 'READING NOTES',
        title: 'Note Flash',
        blurb: 'A note comes up on the staff: put the slide in a position that '
            'plays it. No need to play.',
        levels: _run(noteFlashLevels.sublist(0, 2)),
      ),
      LearnGame(
        tag: 'PLAYING',
        title: 'Play the Note',
        blurb: 'A note comes up: play it, with the slide in a position for it. '
            'In tune earns a bonus.',
        needsPlaying: true,
        levels: _run(playTheNoteLevels.sublist(0, 2)),
      ),
      _buzz(buzzLevels),
    ],
  ),
  LearnPath(
    id: 'advanced',
    title: 'Advanced',
    blurb: 'Full range, tenor and alto clefs.',
    icon: Icons.music_note,
    horns: _tenorAndBass,
    games: [
      LearnGame(
        tag: 'READING NOTES',
        title: 'Note Flash',
        blurb: 'The whole range, then the tenor and alto clefs. Put the slide '
            'where the note plays.',
        levels: _run(noteFlashLevels.sublist(2)),
      ),
      LearnGame(
        tag: 'PLAYING',
        title: 'Play the Note',
        blurb: 'The same notes, played. In tune earns a bonus.',
        needsPlaying: true,
        levels: _run(playTheNoteLevels.sublist(2)),
      ),
    ],
  ),
  LearnPath(
    id: 'fundamentals',
    title: 'Fundamentals',
    blurb: _fundamentalsBlurb,
    icon: Icons.linear_scale,
    horns: {Horn.alto},
    games: [
      LearnGame(
        tag: 'POSITIONS',
        title: 'Alto Position Flash',
        blurb: 'A position number comes up: put the alto\'s slide there and '
            'hold it. Faster scores more.',
        levels: altoPositionFlashLevels,
      ),
      LearnGame(
        tag: 'READING NOTES',
        title: 'Alto Note Flash',
        blurb: 'A note comes up on the staff: put the slide in a position that '
            'plays it on the alto. No need to play.',
        levels: _run(altoNoteFlashLevels.sublist(0, 2)),
      ),
      LearnGame(
        tag: 'PLAYING',
        title: 'Alto Play the Note',
        blurb: 'A note comes up: play it on the alto, with the slide in a '
            'position for it. In tune earns a bonus.',
        needsPlaying: true,
        levels: _run(altoPlayTheNoteLevels.sublist(0, 2)),
      ),
      _buzz(altoBuzzLevels),
    ],
  ),
  LearnPath(
    id: 'advanced',
    title: 'Advanced',
    blurb: 'Full range and the tenor clef.',
    icon: Icons.music_note,
    horns: {Horn.alto},
    games: [
      LearnGame(
        tag: 'READING NOTES',
        title: 'Alto Note Flash',
        blurb: 'The whole range, then the tenor clef. Put the slide where the '
            'note plays on the alto.',
        levels: _run(altoNoteFlashLevels.sublist(2)),
      ),
      LearnGame(
        tag: 'PLAYING',
        title: 'Alto Play the Note',
        blurb: 'The same notes, played. In tune earns a bonus.',
        needsPlaying: true,
        levels: _run(altoPlayTheNoteLevels.sublist(2)),
      ),
    ],
  ),
  LearnPath(
    id: 'valves',
    title: 'Valves',
    blurb: 'Trigger Zone: notes with the F and G♭ valves.',
    icon: Icons.radio_button_checked,
    games: [_triggerZone],
    needs: 'Needs an F attachment or a bass',
  ),
];

/// The paths listed for [horn].
List<LearnPath> learnPathsFor(Horn horn) =>
    [for (final p in learnPaths) if (p.listedFor(horn)) p];

/// Every game in every path.
final learnGames = [for (final p in learnPaths) ...p.games];

/// The games in the paths listed for [horn].
List<LearnGame> learnGamesFor(Horn horn) =>
    [for (final p in learnPathsFor(horn)) ...p.games];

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
    void onPlay(FlashGameSpec n, BuildContext round) {
      go = n;
      Navigator.of(round).pop();
    }

    final custom = game.round;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (round) => custom != null
            ? custom(learn, l, game.after(l, learn.horn), (n) => onPlay(n, round))
            : FlashCardScreen(
              frames: learn.frames,
              cal: learn.cal,
              scores: learn.scores,
              account: learn.account,
              pod: learn.pod,
              spec: l,
              ensureMic: game.needsPlaying ? learn.ensureMic : null,
              next: game.after(l, learn.horn),
              onPlay: (n) => onPlay(n, round),
            )));
  }
}

/// The Learn tab: what to play next, the learning paths with their
/// progress, and the lessons. Tap a path for its games and levels.
class LearnScreen extends StatefulWidget {
  final LearnContext learn;
  final bool connected;
  final List<LearnPath>? paths;

  /// The tab's top bar (title, pod, profile). Null: a plain one with an
  /// account button.
  final PreferredSizeWidget? topBar;

  const LearnScreen({
    super.key,
    this.topBar,
    required this.learn,
    this.connected = true,
    this.paths,
  });

  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  Horn get _horn => widget.learn.horn;
  HighScores get _scores => widget.learn.scores;
  List<LearnPath> get _paths => widget.paths ?? learnPathsFor(_horn);

  /// What the top card offers: a level just opened, else the path last
  /// played, else the first with something to play. Null: all passed.
  (LearnPath, LearnGame)? _upNext() {
    final going = [
      for (final p in _paths)
        if (p.playableOn(_horn) && p.next(_scores, _horn) != null) p,
    ];
    for (final p in going) {
      final g = p.next(_scores, _horn)!;
      if (g.isNew(_scores, g.current(_scores, _horn), _horn)) return (p, g);
    }
    LearnPath? last;
    DateTime? at;
    for (final p in going) {
      final t = p.lastPlayed(_scores, _horn);
      if (t != null && (at == null || t.isAfter(at))) (last, at) = (p, t);
    }
    final p = last ?? going.firstOrNull;
    return p == null ? null : (p, p.next(_scores, _horn)!);
  }

  bool get _neverPlayed =>
      _paths.every((p) => p.lastPlayed(_scores, _horn) == null);

  Future<void> _play(LearnGame g, FlashGameSpec l) async {
    await playLevel(context, widget.learn, g, l);
    if (mounted) setState(() {}); // new scores, maybe a level opened
  }

  Future<void> _open(LearnPath p) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => LearnPathScreen(
            path: p, learn: widget.learn, connected: widget.connected)));
    if (mounted) setState(() {});
  }

  void _lesson(Widget Function(BuildContext) page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: page));

  @override
  Widget build(BuildContext context) {
    final up = _upNext();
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
        padding: const EdgeInsets.fromLTRB(Seventh.gutter, 4, Seventh.gutter, 24),
        children: [
          if (!widget.connected)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ConnectPrompt(
                  onConnect: widget.learn.connect,
                  searching: widget.learn.searching),
            ),
          if (up != null) _upNextCard(up.$1, up.$2),
          const SizedBox(height: 12),
          const SectionLabel('Learning paths'),
          const SizedBox(height: 6),
          for (final p in _paths) ...[
            _pathRow(p),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 4),
          const SectionLabel('Lessons'),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _lessonTile(
                  key: const Key('lesson-harmonics'),
                  icon: Icons.equalizer,
                  title: 'Harmonic series',
                  sub: 'One position, many notes',
                  onTap: () => _lesson(
                      (_) => HarmonicSeriesScreen(horn: _horn)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _lessonTile(
                  key: const Key('lesson-intonation'),
                  icon: Icons.graphic_eq,
                  title: 'Intonation',
                  sub: 'Hear the centre, fix it with the slide',
                  onTap: () => _lesson((_) => IntonationScreen(
                      horn: _horn, openTuner: widget.learn.openTuner)),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
                'Score ${thousands(levelUpScore)} to pass a level and open the '
                'next.',
                style: const TextStyle(fontSize: 13, height: 1.45, color: TakeStyle.muted)),
          ),
        ],
      ),
    );
  }

  Widget _upNextCard(LearnPath p, LearnGame g) {
    final l = g.current(_scores, _horn);
    final best = _scores.best(l.id)?.score;
    final fresh = g.isNew(_scores, l, _horn);
    final first = _neverPlayed;
    return HeroCard(
      key: const Key('up-next'),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    first
                        ? 'FIRST TIME ON THE SLIDE?'
                        : fresh
                            ? 'NEW LEVEL · ${p.title.toUpperCase()}'
                            : 'CONTINUE · ${p.title.toUpperCase()}',
                    style: Seventh.label),
                const SizedBox(height: 3),
                Text('${g.title} · ${l.levelName}',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w600, color: TakeStyle.text)),
                Text(
                    first
                        ? 'Start with ${p.title}'
                        : best == null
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

  Widget _pathRow(LearnPath p) {
    final playable = p.playableOn(_horn);
    final levels = p.levels(_horn);
    final done = p.passedIn(_scores, _horn);
    final next = p.next(_scores, _horn);
    final now = next?.current(_scores, _horn);
    final row = Material(
      key: Key('path-${p.id}'),
      color: TakeStyle.card,
      borderRadius: BorderRadius.circular(Seventh.buttonRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(Seventh.buttonRadius),
        onTap: () => _open(p),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
          child: Row(
            children: [
              Icon(p.icon, size: 26, color: playable ? TakeStyle.accent : TakeStyle.muted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(p.title,
                              style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: TakeStyle.text)),
                        ),
                        if (playable)
                          Text(done == levels.length ? 'Complete' : '$done of ${levels.length}',
                              style: TakeStyle.mono.copyWith(
                                  fontSize: 12,
                                  color: done == levels.length
                                      ? TakeStyle.good
                                      : Seventh.accentSoft)),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(playable ? p.blurb : (p.needs ?? 'Not for your horn'),
                        style: const TextStyle(fontSize: 13, color: TakeStyle.muted)),
                    if (playable && levels.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      LevelDots(
                        open: [for (final _ in levels) true],
                        current: now == null ? 0 : levels.indexOf(now) + 1,
                        passed: [for (final l in levels) passed(_scores, l)],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right, color: TakeStyle.muted, semanticLabel: 'Open'),
            ],
          ),
        ),
      ),
    );
    if (playable) return row;
    return Semantics(
      label: '${p.title}: ${p.needs ?? 'not for your horn'}',
      child: Opacity(opacity: 0.5, child: row),
    );
  }

  Widget _lessonTile({
    required Key key,
    required IconData icon,
    required String title,
    required String sub,
    required VoidCallback onTap,
  }) =>
      Material(
        key: key,
        color: TakeStyle.card,
        borderRadius: BorderRadius.circular(Seventh.buttonRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(Seventh.buttonRadius),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 28, color: TakeStyle.accent),
                const SizedBox(height: 10),
                Text(title,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600, color: TakeStyle.text)),
                const SizedBox(height: 4),
                Text(sub,
                    style: const TextStyle(fontSize: 12, height: 1.35, color: TakeStyle.muted)),
              ],
            ),
          ),
        ),
      );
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

/// Levels as a row of bars: passed green, the current one gold, the rest
/// grey.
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
                  height: 5,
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

/// One path: each game with its levels, their best scores, the locked ones
/// with what opens them. Tap an open level to play it.
class LearnPathScreen extends StatefulWidget {
  final LearnPath path;
  final LearnContext learn;
  final bool connected;
  const LearnPathScreen(
      {super.key, required this.path, required this.learn, this.connected = true});

  @override
  State<LearnPathScreen> createState() => _LearnPathScreenState();
}

class _LearnPathScreenState extends State<LearnPathScreen> {
  LearnPath get p => widget.path;
  Horn get _horn => widget.learn.horn;
  HighScores get _s => widget.learn.scores;

  /// Connected now: from the app as it changes, else as it was on opening.
  bool get _connected => widget.learn.connection?.value ?? widget.connected;

  /// Signed in: the player's place on each game's current level's board.
  final _places = <String, Board>{};

  @override
  void initState() {
    super.initState();
    widget.learn.connection?.addListener(_changed);
    widget.learn.account?.addListener(_accountChanged);
    _loadPlaces();
  }

  @override
  void dispose() {
    widget.learn.connection?.removeListener(_changed);
    widget.learn.account?.removeListener(_accountChanged);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// The player the places were loaded for.
  int? _placesFor;

  void _accountChanged() {
    // Account changes for pods and calibrations too: only a different
    // player (or signing in or out) needs the places again.
    if (!mounted || _who == _placesFor) return;
    setState(_places.clear);
    _loadPlaces();
  }

  int? get _who {
    final a = widget.learn.account;
    return a != null && a.signedIn ? a.player!.id : null;
  }

  Future<void> _loadPlaces() async {
    final a = widget.learn.account;
    final who = _placesFor = _who;
    if (a == null || !a.signedIn) return;
    for (final g in p.games) {
      if (!g.playableOn(_horn)) continue;
      final id = g.current(_s, _horn).id;
      try {
        final b = await a.leaderboard(id);
        if (!mounted || _who != who) return; // signed out or switched
        setState(() => _places[id] = b);
      } catch (_) {
        // Offline: no places.
      }
    }
  }

  Future<void> _play(LearnGame g, FlashGameSpec l) async {
    await playLevel(context, widget.learn, g, l);
    if (mounted) setState(() {});
    _loadPlaces();
  }

  void _scores() {
    final games = [
      for (final g in p.games)
        for (final (i, l) in g.levels.indexed)
          if (g.open(_s, _horn)[i]) g.scoreGame(l),
    ];
    final first = games.isEmpty
        ? p.games.first.scoreGame(p.games.first.levels.first)
        : games.first;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => HighScoresScreen(
              scores: _s,
              gameId: first.id,
              title: first.title,
              subtitle: first.subtitle,
              account: widget.learn.account,
              games: games,
            )));
  }

  @override
  Widget build(BuildContext context) {
    final playable = p.playableOn(_horn);
    final next = p.next(_s, _horn);
    final now = next?.current(_s, _horn);
    return Scaffold(
      backgroundColor: TakeStyle.ground,
      appBar: AppBar(
        backgroundColor: TakeStyle.ground,
        foregroundColor: TakeStyle.text,
        actions: [
          TextButton(onPressed: _scores, child: const Text('Scores')),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Seventh.gutter, 0, Seventh.gutter, 16),
        children: [
          Text(p.title, style: Seventh.tabTitle),
          const SizedBox(height: 6),
          Text(p.blurb,
              style: const TextStyle(fontSize: 15, height: 1.5, color: TakeStyle.body)),
          if (playable && next == null) ...[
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
          if (!playable)
            for (final g in p.games.where((g) => g.needs != null).take(1)) ...[
              const SizedBox(height: 12),
              Text(g.needs!, style: const TextStyle(fontSize: 13, color: TakeStyle.warn)),
            ],
          if (!_connected) ...[
            const SizedBox(height: 12),
            ConnectPrompt(
                onConnect: widget.learn.connect,
                searching: widget.learn.searching),
          ],
          for (final g in p.games) ..._game(g, now),
        ],
      ),
      bottomNavigationBar: next == null || now == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: _connected ? () => _play(next, now) : null,
                  child: Text('Play ${next.title} · ${now.levelName}'),
                ),
              ),
            ),
    );
  }

  List<Widget> _game(LearnGame g, FlashGameSpec? now) {
    final open = g.open(_s, _horn);
    return [
      const SizedBox(height: 20),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(g.tag, style: Seventh.label),
            const SizedBox(height: 3),
            Text(g.title,
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w600, color: TakeStyle.text)),
            const SizedBox(height: 3),
            Text(g.blurb,
                style: const TextStyle(fontSize: 13, height: 1.4, color: TakeStyle.muted)),
          ],
        ),
      ),
      const SizedBox(height: 8),
      for (final (i, l) in g.levels.indexed)
        _level(g, l, open[i], l == now, i == 0 ? null : g.levels[i - 1]),
    ];
  }

  Widget _level(LearnGame g, FlashGameSpec l, bool open, bool current,
      FlashGameSpec? before) {
    final best = _s.best(l.id);
    final passed = open && (best?.score ?? 0) >= levelUpScore;
    final fresh = g.isNew(_s, l, _horn);
    final place = _places[l.id]?.me;
    final String detail;
    if (!l.playableOn(_horn)) {
      detail = '${l.summary} · not on your horn';
    } else if (open || before == null) {
      detail = [
        l.summary,
        if (place != null) '#${place.rank} of ${_places[l.id]!.players}',
      ].join(' · ');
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
                            fontSize: 15,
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
          onTap: open && _connected ? () => _play(g, l) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: row,
          ),
        ),
      ),
    );
  }
}
