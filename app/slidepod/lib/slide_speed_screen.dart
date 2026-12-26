import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart';
import 'cents_band.dart';
import 'click_engine.dart';
import 'gliss_take.dart' show CalFrame;
import 'horn.dart' show holdPosition;
import 'live_view.dart' show PositionRail;
import 'long_tones_screen.dart' show LongTonesInput;
import 'metronome.dart';
import 'pod_info.dart';
import 'scrolling_staff.dart';
import 'seventh_api.dart';
import 'slide_speed.dart';
import 'staff_note.dart' show StaffRange, Clef;
import 'take_style.dart' show noteName;
import 'target_practice.dart' show mmOff;
import 'ui/cents_meter.dart';
import 'ui/seventh.dart';

/// Why Slide Speed can't be played: a note lands where the slide is, so
/// it needs a pod.
String? speedCantPlay(PodInfo? pod) => pod == null
    ? 'Connect a pod: a note lands when the slide gets there.'
    : null;

String? speedKeepNote(Account? account) => account == null || !account.signedIn
    ? 'Signed out: the result is shown, not kept.'
    : null;

/// "F3 D3 F3".
String figureNotes(List<int> f) => f.map(noteName).join(' ');

/// "62 ms early", "on the beat", "40 ms late".
String arriveLabel(double ms) {
  final r = ms.round();
  if (r == 0) return 'on the beat';
  return r < 0 ? '${-r} ms early' : '$r ms late';
}

/// The levels: pick one and play. Each shows its fastest clean pass.
class SpeedLevelsScreen extends StatefulWidget {
  final LongTonesInput input;
  final Account? account;
  final PodInfo? Function() pod;

  /// Each level's fastest clean pass so far (bpm), by game.
  final Map<String, int> best;
  final VoidCallback? onRoundPlayed;
  final SharedPreferences? prefs;
  final void Function({required bool accent})? click;

  /// The figures' order (swappable for tests).
  final math.Random? rng;

  /// Starts the scheduled clicks (tests: a stand-in).
  final Future<NativeClicks?> Function()? openClicks;

  const SpeedLevelsScreen({
    super.key,
    required this.input,
    required this.pod,
    this.account,
    this.best = const {},
    this.onRoundPlayed,
    this.prefs,
    this.click,
    this.rng,
    this.openClicks,
  });

  @override
  State<SpeedLevelsScreen> createState() => _SpeedLevelsScreenState();
}

class _SpeedLevelsScreenState extends State<SpeedLevelsScreen> {
  SpeedLevel _picked = SpeedLevel.twoNotes;
  late final Map<String, int> _best = {...widget.best};
  late final math.Random _rng = widget.rng ?? math.Random();
  Metronome? _metronome;

  /// How late notes reach the app here (ms), from the practice bar; null:
  /// not practised yet. Only without a timed pod and scheduled clicks:
  /// with both, nothing reaches it late (see [_play]).
  int? _delay;

  @override
  void initState() {
    super.initState();
    () async {
      final p = widget.prefs ?? await SharedPreferences.getInstance();
      if (mounted) {
        setState(() {
          _metronome = Metronome(prefs: p);
          _delay = p.getInt(speedDelayKey);
        });
      }
    }();
  }

  @override
  void dispose() {
    _metronome?.dispose();
    super.dispose();
  }

  /// The practice bar: plays it and keeps the delay it measures. Null:
  /// stopped, or nothing heard to measure.
  Future<int?> _practice(Metronome m) async {
    final d = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => SpeedPracticeScreen(
          input: widget.input,
          metronome: m,
          click: widget.click,
        ),
      ),
    );
    if (d != null) {
      final p = widget.prefs ?? await SharedPreferences.getInstance();
      await p.setInt(speedDelayKey, d);
      if (mounted) setState(() => _delay = d);
    }
    return d;
  }

  /// The clicks a round or the trainer plays to: a pod that dates its
  /// readings (0.6.12+), and clicks that sound on their beat, line up as
  /// they are. Without both, the delay the practice bar measured is
  /// allowed for (the first time, a bar of practice measures it).
  /// Null: not to play (gone, or nothing measured).
  Future<({NativeClicks? native})?> _clicks(Metronome m) async {
    final clicks = widget.input.timed?.call() ?? false
        ? (widget.openClicks ?? NativeClicks.open)()
        : Future<NativeClicks?>.value();
    final native = await clicks;
    if (!mounted) {
      await native?.close();
      return null;
    }
    if (native == null && _delay == null) {
      await _practice(m);
      if (!mounted || _delay == null) return null;
    }
    return (native: native);
  }

  /// The trainer: a figure picked, played again and again at the bpm the
  /// player sets. Not scored, nothing kept.
  Future<void> _train() async {
    final m = _metronome;
    if (m == null) return;
    final picked = await Navigator.of(context).push<(SpeedLevel, int, int)>(
      MaterialPageRoute(builder: (_) => SpeedTrainerScreen(level: _picked)),
    );
    if (picked == null || !mounted) return;
    final (level, figure, bpm) = picked;
    final c = await _clicks(m);
    if (c == null || !mounted) return;
    final native = c.native;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => SpeedPlayScreen(
            input: widget.input,
            level: level,
            figures: [figure],
            metronome: m,
            click: widget.click,
            delayMs: _delayFor(m, native),
            scheduleClicks: native?.on,
            freeBpm: bpm,
          ),
        ),
      );
    } finally {
      await native?.close();
    }
  }

  /// How late the notes reach the app: with scheduled clicks, only the
  /// click's own way out of the phone (none to hear with Click off);
  /// otherwise as the practice bar measured.
  int _delayFor(Metronome m, NativeClicks? native) => native != null
      ? (m.clickOn ? NativeClicks.heardLateMs : 0)
      : _delay ?? 0;

  /// Play or Practice is starting (clicks opening, the practice bar): a
  /// second tap mustn't start another on the same metronome.
  bool _starting = false;

  Future<void> _start(Future<void> Function() go) async {
    if (_starting) return;
    setState(() => _starting = true);
    try {
      await go();
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _play() async {
    final m = _metronome;
    if (m == null) return;
    final c = await _clicks(m);
    if (c == null || !mounted) return;
    final native = c.native;
    final level = _picked;
    final pod = widget.pod();
    final started = DateTime.now();
    final SpeedRound? played;
    try {
      played = await Navigator.of(context).push<SpeedRound>(
        MaterialPageRoute(
          builder: (_) => SpeedPlayScreen(
            input: widget.input,
            level: level,
            figures: pickFigures(level, _rng),
            metronome: m,
            click: widget.click,
            delayMs: _delayFor(m, native),
            scheduleClicks: native?.on,
          ),
        ),
      );
    } finally {
      await native?.close();
    }
    if (played == null || !mounted) return;
    widget.onRoundPlayed?.call();
    // Scored as the server will: from the log, rounded as it's posted.
    final log = played.log;
    final round = SpeedRound.fromLog(level, log);
    final before = _best[level.game];
    final top = round.top;
    if (top != null && top > (before ?? 0)) {
      setState(() => _best[level.game] = top);
    }
    final a = widget.account;
    final kept = speedKeepNote(a) == null && pod != null;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SpeedEndScreen(
          round: round,
          before: before,
          keepNote: speedKeepNote(a),
          post: kept
              ? (score) => a!.postTraining(
                  level.game,
                  SpeedRules.version,
                  log,
                  score,
                  pod: pod,
                  durationMs: DateTime.now().difference(started).inMilliseconds,
                )
              : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cant = speedCantPlay(widget.pod());
    final keep = speedKeepNote(widget.account);
    final m = _metronome;
    return Scaffold(
      backgroundColor: Seventh.ground,
      appBar: AppBar(
        backgroundColor: Seventh.ground,
        foregroundColor: Seventh.text,
        title: const Text('Movement', style: Seventh.screenTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
            child: Text(
              'A figure to the click, a note a beat, then again faster: '
              '${SpeedRules.ladder.first} bpm up to ${SpeedRules.ladder.last}. '
              'Land each note by its beat, in tune: the faster the tempo, '
              'the more it counts. ${SpeedRules.patterns} figures a round.',
              style: Seventh.bodyText,
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: Seventh.card,
              borderRadius: BorderRadius.circular(Seventh.cardRadius),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, l) in SpeedLevel.values.indexed)
                  _row(l, first: i == 0),
              ],
            ),
          ),
          if (m != null) ...[
            const SizedBox(height: 16),
            ListenableBuilder(
              listenable: m,
              builder: (context, _) => Container(
                decoration: BoxDecoration(
                  color: Seventh.card,
                  borderRadius: BorderRadius.circular(Seventh.cardRadius),
                ),
                child: SwitchListTile(
                  key: const Key('speed-click'),
                  activeThumbColor: Seventh.ground,
                  activeTrackColor: Seventh.accent,
                  title: const Text('Click', style: Seventh.heading),
                  subtitle: const Text(
                    'The beat is always shown.',
                    style: Seventh.small,
                  ),
                  value: m.clickOn,
                  onChanged: m.setClickOn,
                ),
              ),
            ),
          ],
          for (final note in [?cant, ?keep]) ...[
            const SizedBox(height: 12),
            Text(note, style: Seventh.small.copyWith(color: Seventh.close)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('speed-start'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(Seventh.buttonHeight),
              backgroundColor: Seventh.accent,
              foregroundColor: Seventh.onAccent,
              disabledBackgroundColor: Seventh.raised,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Seventh.buttonRadius),
              ),
            ),
            onPressed: cant == null && m != null && !_starting
                ? () => _start(_play)
                : null,
            child: Text(
              'Play ${_picked.title.toLowerCase()}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
          if (m != null && cant == null) ...[
            const SizedBox(height: 8),
            TextButton(
              key: const Key('speed-practice'),
              style: TextButton.styleFrom(foregroundColor: Seventh.body),
              onPressed: _starting ? null : () => _start(_train),
              child: const Text('Practice a figure'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(SpeedLevel l, {required bool first}) {
    final picked = l == _picked;
    final best = _best[l.game];
    return Semantics(
      selected: picked,
      button: true,
      child: InkWell(
        key: Key('speed-${l.name}'),
        onTap: () => setState(() => _picked = l),
        child: Container(
          constraints: const BoxConstraints(minHeight: 62),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: picked ? Seventh.accentBg : null,
            border: first
                ? null
                : const Border(top: BorderSide(color: Seventh.line)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.title,
                      style: Seventh.heading.copyWith(fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${l.blurb} · e.g. ${figureNotes(l.figures.first)}',
                      style: Seventh.small,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    best == null ? '–' : '$best',
                    style: Seventh.mono.copyWith(
                      fontWeight: FontWeight.w600,
                      color: Seventh.text,
                    ),
                  ),
                  Text(
                    best == null ? 'not cleared' : 'bpm clean',
                    style: Seventh.small.copyWith(fontSize: 11),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Where the practice bar's delay is kept.
const speedDelayKey = 'speed_delay_ms';

/// The practice bar: F3 E3 F3 E3 to the click, not scored. Pops with how
/// late the notes reached the app ([practiceDelayMs]); stopped, or nothing
/// heard, with nothing.
class SpeedPracticeScreen extends StatefulWidget {
  final LongTonesInput input;
  final Metronome metronome;
  final void Function({required bool accent})? click;
  final int Function()? clock;

  const SpeedPracticeScreen({
    super.key,
    required this.input,
    required this.metronome,
    this.click,
    this.clock,
  });

  @override
  State<SpeedPracticeScreen> createState() => _SpeedPracticeScreenState();
}

class _SpeedPracticeScreenState extends State<SpeedPracticeScreen>
    with SingleTickerProviderStateMixin {
  static const _bar = SpeedRules.beatsPerBar;
  late final Ticker _ticker;
  StreamSubscription<CalFrame>? _sub;
  ClickPlayer? _player;

  /// The click this screen gave the metronome.
  void Function({required bool accent})? _click;
  final _epoch = DateTime.now();
  final _frames = <({int ms, double? freq})>[];
  bool _done = false;

  /// Heard nothing to measure: played again.
  bool _again = false;

  Metronome get _m => widget.metronome;
  int get _now =>
      widget.clock?.call() ?? DateTime.now().difference(_epoch).inMilliseconds;

  @override
  void initState() {
    super.initState();
    widget.input.ensureMic?.call();
    // Its own closure, even around a given click, so it can tell it's
    // still the one clicking (see dispose).
    _m.click = _click = ({required bool accent}) {
      // The bar's over, listening for its last note: no click, the next
      // count-in (the round's, or once more) is the next.
      if (_m.beat >= _bar) return;
      widget.click != null
          ? widget.click!(accent: accent)
          : (_player ??= ClickPlayer()).click(accent: accent);
    };
    _start();
    _sub = widget.input.frames.listen(_frame);
    _ticker = createTicker((_) => _tick())..start();
  }

  void _start() {
    _frames.clear();
    _m.bpm = practiceBpm;
    _m.start(_now, countIn: _bar);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _sub?.cancel();
    // The practice bar hands the metronome straight to the round: the
    // round has it by the time this one closes. Only the screen still
    // clicking it stops it.
    if (identical(_m.click, _click)) {
      _m.stop();
      _m.click = null;
    }
    _player?.dispose();
    super.dispose();
  }

  void _frame(CalFrame f) {
    if (_done || !_m.running) return;
    // When the pod says its pitch was, as the round has it.
    final now = widget.clock == null
        ? (f.freqT ?? f.t).difference(_epoch).inMilliseconds
        : _now;
    _frames.add((
      ms: (_m.beatAt(now) * _m.msPerBeat).round(),
      freq: f.freq,
    ));
  }

  void _tick() {
    if (_done) return;
    _m.tick(_now);
    // The bar, and the longest a note can take to reach the app, are over.
    if (_m.beat >= _bar + maxDelayMs / _m.msPerBeat) {
      final d = practiceDelayMs(_frames, practiceNotes, _m.msPerBeat);
      if (d != null) {
        _done = true;
        Navigator.of(context).pop(d);
        return;
      }
      _again = true;
      _start();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final beat = _m.beat;
    return Scaffold(
      backgroundColor: Seventh.ground,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('PRACTICE · NOT SCORED', style: Seventh.label),
                        SizedBox(height: 2),
                        Text('Movement', style: Seventh.screenTitle),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('speed-practice-stop'),
                    tooltip: 'Stop',
                    color: Seventh.muted,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                _again
                    ? "Didn't hear it. Once more, a note on each click."
                    : 'A note on each click.',
                key: const Key('speed-practice-cue'),
                style: Seventh.heading,
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(0, 10, 0, 12),
                decoration: BoxDecoration(
                  color: Seventh.card,
                  borderRadius: BorderRadius.circular(Seventh.cardRadius),
                ),
                child: Column(
                  children: [
                    ScrollingStaff(
                      // The count-in a bar's rest, the notes the bar after.
                      events: [
                        const StaffEvent.rest(0, _bar * 1.0),
                        for (final (j, m) in practiceNotes.indexed)
                          StaffEvent.note(m, _bar + j * 1.0, 1),
                      ],
                      beat: beat + _bar,
                      range: StaffRange.of(practiceNotes, [Clef.bass]),
                      background: Seventh.card,
                      beatWidth: 1.75,
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: BeatCounts(
                        counts: _bar,
                        beat: beat < 0 ? beat + _bar : beat,
                      ),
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

/// A round being played: each figure, a bar's count-in at the pass's
/// tempo, the figure, judged, then the next step up, until a pass isn't
/// clean or the ladder's top. Pops with the round; stopped early, with
/// nothing.
class SpeedPlayScreen extends StatefulWidget {
  final LongTonesInput input;
  final SpeedLevel level;

  /// The level's figures to play, in order.
  final List<int> figures;
  final Metronome metronome;
  final void Function({required bool accent})? click;
  final int Function()? clock;

  /// How late the player's notes reach the app after the click they hear
  /// (ms, from the practice bar): each reading is judged as of that much
  /// earlier.
  final int delayMs;

  /// Clicks that sound at the times they're given, on a clock whose 0 is
  /// the epoch passed (null: [click], played as each beat's reached).
  final ClickScheduler Function(DateTime epoch)? scheduleClicks;

  const SpeedPlayScreen({
    super.key,
    required this.input,
    required this.level,
    required this.figures,
    required this.metronome,
    this.click,
    this.clock,
    this.delayMs = 0,
    this.scheduleClicks,
    this.freeBpm,
  });

  /// The trainer: its one figure played again and again at this bpm (the
  /// player changes it as they go), not scored, until stopped. Null: a
  /// round, up the tempo ladder.
  final int? freeBpm;

  @override
  State<SpeedPlayScreen> createState() => _SpeedPlayScreenState();
}

class _SpeedPlayScreenState extends State<SpeedPlayScreen>
    with SingleTickerProviderStateMixin {
  static const _bar = SpeedRules.beatsPerBar, _early = SpeedRules.earlyBeats;
  late final Ticker _ticker;
  StreamSubscription<CalFrame>? _sub;
  ClickPlayer? _player;

  /// The click this screen gave the metronome.
  void Function({required bool accent})? _click;
  final _epoch = DateTime.now();

  /// The figures played so far (the last one being played).
  final _done = <SpeedFigure>[];
  int _figure = 0;
  List<List<SpeedReading>> _readings = [];

  /// The pass's notes played with a valve, in tune there but not open.
  Set<int> _trigger = {};

  /// The pass's slide readings, ms from its first beat, for the travel
  /// times.
  List<({int ms, double mm})> _track = [];

  /// Between figures: how long the pause is (ms), and when it ends
  /// (null: not paused); the figure that just ended.
  static const pauseMs = 5000;
  int? _pauseUntil;
  SpeedFigure? _ended;

  /// The last figure's done: its pause shows how it went, then the score.
  bool _roundOver = false;

  /// When the pass being played has its beat 0 (ms), and its beat's ms.
  int _passStart = 0;
  double _passMsPerBeat = 1000;

  /// The pass just played, while its last readings ([SpeedPlayScreen.delayMs]
  /// behind) come in: the next is counting in by then, on the bar after
  /// it, so the click keeps time.
  _Played? _judging;

  /// The last pass judged, for the feedback while the next counts in, and
  /// how long each move between its notes took.
  List<SpeedNote>? _last;

  /// The last pass's notes played with a valve (see [_trigger]).
  Set<int> _lastTrigger = const {};
  List<int?> _lastTravel = const [];
  int? _lastBpm;
  bool _finished = false;

  // Live: where the slide is, how fast it's moving and the pitch against
  // the note to play.
  int? _position;
  final _speed = SlideSpeedometer();
  double? _cents;
  final _band = CentsBand();

  Metronome get _m => widget.metronome;
  int get _now =>
      widget.clock?.call() ?? DateTime.now().difference(_epoch).inMilliseconds;
  SpeedLevel get _level => widget.level;
  List<int> get _notes => _level.pass(widget.figures[_figure]);
  List<List<SpeedNote>> get _passes => _done.last.passes;
  int get _bpm =>
      _freeBpm ??
      SpeedRules.ladder[math.min(_passes.length, SpeedRules.ladder.length - 1)];

  /// The trainer's tempo, as the player set it (null: a round), and its
  /// clean passes in a row.
  late int? _freeBpm = widget.freeBpm;
  int _streak = 0;
  bool get _free => _freeBpm != null;

  /// The trainer's tempo range and step (bpm).
  static const freeMin = 40, freeMax = 200, freeStep = 5;

  /// Plays from the next count-in at [bpm].
  void _setFree(int bpm) =>
      setState(() => _freeBpm = bpm.clamp(freeMin, freeMax));

  /// Whether another pass counts in after this one.
  bool get _another => _free || _passes.length + 1 < SpeedRules.ladder.length;

  @override
  void initState() {
    super.initState();
    widget.input.ensureMic?.call();
    // Its own closure, even around a given click, so it can tell it's
    // still the one clicking (see dispose).
    _m.click = _click = ({required bool accent}) => widget.click != null
        ? widget.click!(accent: accent)
        : (_player ??= ClickPlayer()).click(accent: accent);
    // Scheduled: on the bar's own beats; the next bar's count-in is this
    // screen's to click (see [_tick]).
    _scheduler = widget.scheduleClicks?.call(_epoch);
    _m.scheduler = _scheduler;
    _m.lastBeat = _bar - 1;
    _done.add(SpeedFigure(widget.figures[0], []));
    _startPass();
    _sub = widget.input.frames.listen(_frame);
    _ticker = createTicker((_) => _tick())..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _sub?.cancel();
    // The practice bar hands the metronome straight to the round: the
    // round has it by the time this one closes. Only the screen still
    // clicking it stops it.
    if (identical(_m.click, _click)) {
      _m.stop();
      _m.click = null;
      _m.scheduler = null;
      _m.lastBeat = null;
    }
    _player?.dispose();
    super.dispose();
  }

  /// The scheduled clicks (null: [Metronome.click] as beats are reached).
  ClickScheduler? _scheduler;

  /// The next count-in's first click, handed to [_scheduler] ahead of the
  /// bar's end so it's on time (ms; null: not yet).
  int? _preClicked;

  /// How long after a note's window closes its last readings may still
  /// come (ms). Dated by the pod, they come a radio's delay late: the link
  /// interval and a busy moment. Otherwise the practice bar's delay.
  int get _waitMs => _scheduler != null ? 150 : widget.delayMs;

  /// Counts in the next pass at [bpm] from [at] (ms; now if null).
  void _startPass({int? at, int? bpm}) {
    _readings = [for (final _ in _notes) <SpeedReading>[]];
    _trigger = {};
    _track = [];
    // Not setBpm: the ladder goes past the metronome's own range.
    _m.bpm = bpm ?? _bpm;
    // Scheduled clicks need handing over a lookahead before they sound:
    // a count-in from now had its first click late, the next one close
    // behind ("starts fast", 2026-12-20). So it starts a lookahead on.
    final from = at ?? _now + (_scheduler != null ? Metronome.lookaheadMs : 0);
    _m.start(from, countIn: _bar, firstClicked: from == _preClicked);
    _preClicked = null;
    _passStart = from + (_bar * _m.msPerBeat).round();
    _passMsPerBeat = _m.msPerBeat;
  }

  /// The pass being played now, to judge once its readings are in.
  _Played _played() => _Played(
    notes: _notes,
    readings: _readings,
    trigger: _trigger,
    track: _track,
    start: _passStart,
    msPerBeat: _passMsPerBeat,
    bpm: _m.bpm,
  );

  int get _len => _level.noteBeats;

  /// The note whose window [beat] is in; null: none.
  int? _noteAt(double beat, int count) {
    final j = ((beat + _early) / _len).floor();
    return j >= 0 && j < count ? j : null;
  }

  /// The pitch heard, when the pod says its sound was (see
  /// [SpeedPitchLog]).
  final _pitches = SpeedPitchLog();

  void _frame(CalFrame f) {
    if (_finished || (!_m.running && _judging == null)) return;
    final now =
        (widget.clock == null ? f.t.difference(_epoch).inMilliseconds : _now) -
        widget.delayMs;
    _pitches.addFrame(f, now);
    // Still the bar just played (its readings come in late), or this one.
    final old = _judging;
    final onOld = old != null && old.beatAt(now) < old.notes.length * _len;
    final notes = onOld ? old.notes : _notes;
    final readings = onOld ? old.readings : _readings;
    final trigger = onOld ? old.trigger : _trigger;
    final msPerBeat = onOld ? old.msPerBeat : _passMsPerBeat;
    final beat = onOld
        ? old.beatAt(now)
        : (now - _passStart) / _passMsPerBeat;
    final raw = f.mm;
    if (raw != null) {
      _position = holdPosition(
        _position,
        widget.input.cal.semitonesFromMm(raw),
      );
      _speed.add(now, raw);
      (onOld ? old.track : _track).add((
        ms: (beat * msPerBeat).round(),
        mm: raw,
      ));
    }
    final j = _noteAt(beat, notes.length);
    // Live, the pitch against the note being played (the first while
    // it counts in); another note isn't on the meter.
    final live = notes[j ?? (beat < 0 ? 0 : notes.length - 1)];
    final c = speedCentsOff(f.freq, live);
    _cents = c != null && c.abs() <= 50 ? c : null;
    _band.add(f.t, _cents == null ? null : live, _cents);
    if (j == null) return;
    final midi = notes[j];
    final cents = speedCentsOff(f.freq, midi);
    // Off where this note plays: by how much, or nowhere near it.
    // Past where the slide is judged: no reading (the pitch says).
    final mm = raw == null || raw > SpeedRules.slideJudgedToMm
        ? null
        // The figures are open-slide moves: a valve's spot (B2 near 3rd
        // with the F trigger) isn't where the note is.
        : mmOff(widget.input.cal, midi, raw, openOnly: true) ??
              double.infinity;
    // Off the open spot, but in tune there with a valve: it doesn't
    // count, and the player's told why.
    if (mm != null &&
        mm.abs() > SpeedRules.rings.last &&
        cents != null &&
        cents.abs() <= 50 &&
        (mmOff(widget.input.cal, midi, raw!)?.abs() ?? double.infinity) <=
            SpeedRules.rings.last) {
      trigger.add(j);
    }
    final ms = ((beat - j * _len) * msPerBeat).round();
    final r = readings[j];
    if (r.isNotEmpty && ms < r.last.ms) return;
    r.add((ms: ms, mm: mm, cents: cents));
  }

  void _tick() {
    if (_finished) return;
    final pause = _pauseUntil;
    if (pause != null) {
      // Between figures: the last one's result, counting down; then the
      // next counts in.
      if (_now >= pause) {
        _pauseUntil = null;
        if (_roundOver) {
          _finished = true;
          Navigator.of(context).pop(SpeedRound(_level, _done));
          return;
        }
        _startPass();
      }
      setState(() {});
      return;
    }
    // The bar's over (its next beat not clicked): the next tempo counts in
    // on the bar after it, in time, while this one's last readings come
    // in (if they're in, it's judged first: a figure that ends doesn't
    // count in).
    // Scheduled clicks go ahead of time: the next count-in's first is
    // handed over before the bar's end (if the figure ends there instead,
    // it's taken back, or sounds once).
    final s = _scheduler;
    if (s != null &&
        _m.clickOn &&
        _preClicked == null &&
        _judging == null &&
        _m.running &&
        _another &&
        _m.beatAt(_now + Metronome.lookaheadMs) >= _bar) {
      final at = _passStart + (_bar * _passMsPerBeat).round();
      s.at(at, accent: true);
      _preClicked = at;
    }
    if (_judging == null && _m.running && _m.beatAt(_now) >= _bar) {
      final played = _played();
      final at = _passStart + (_bar * _passMsPerBeat).round();
      _m.stop();
      if (_heard(played)) {
        _judge(played);
        if (!_finished && _pauseUntil == null) _startPass(at: at);
      } else {
        _judging = played;
        // Past the top of the ladder there's no next: the click stops.
        final next = _passes.length + 1;
        if (_free) {
          _startPass(at: at);
        } else if (next < SpeedRules.ladder.length) {
          _startPass(at: at, bpm: SpeedRules.ladder[next]);
        }
      }
    }
    if (_m.running) _m.tick(_now);
    final old = _judging;
    if (old != null && _heard(old)) {
      _judging = null;
      _judge(old);
    }
    if (!_finished) setState(() {});
  }

  /// [p]'s last note's window closed, and its readings, [delayMs] behind,
  /// are in.
  bool _heard(_Played p) =>
      p.beatAt(_now - _waitMs) >= p.notes.length * _len - _early;

  void _judge(_Played p) {
    final pass = judgeSpeedPass(
      p.notes,
      p.readings,
      start: p.start,
      msPerBeat: p.msPerBeat,
      noteBeats: _len,
      pitches: _pitches,
    );
    _passes.add(pass);
    _last = pass;
    _lastTrigger = p.trigger;
    _lastBpm = p.bpm;
    _lastTravel = travelTimes(p.track, p.msPerBeat, pass, noteBeats: _len);
    if (_free) {
      // Again, at the tempo set: only the streak.
      _streak = pass.every((n) => SpeedRules.clean(n, p.bpm)) ? _streak + 1 : 0;
      _passes.clear();
      return;
    }
    if (_done.last.goesOn) return;
    // Not clean, or the top of the ladder: the figure's done, and the
    // next tempo counting in stops.
    _m.stop();
    _ended = _done.last;
    if (_figure + 1 >= widget.figures.length) {
      // The last: its pause too, to see how it went, then the score.
      _roundOver = true;
      _pauseUntil = _now + pauseMs;
      return;
    }
    _figure++;
    _done.add(SpeedFigure(widget.figures[_figure], []));
    // A pause to see how it went, silent, then the next figure.
    _pauseUntil = _now + pauseMs;
  }

  @override
  Widget build(BuildContext context) {
    final pause = _pauseUntil;
    // Paused: the next figure waits at the start of its count-in.
    final beat = pause != null ? -_bar.toDouble() : _m.beat;
    final notes = _notes;
    final len = _len.toDouble(), used = notes.length * _len;
    // The count-in is a bar's rest on the staff, the figure the bar after.
    final events = [
      const StaffEvent.rest(0, _bar * 1.0),
      for (final (j, m) in notes.indexed)
        StaffEvent.note(m, _bar + j * len, len),
      if (used < _bar) StaffEvent.rest(_bar + used * 1.0, (_bar - used) * 1.0),
    ];
    final range = StaffRange.of(notes, [Clef.bass]);
    final step = math.min(_passes.length, SpeedRules.ladder.length - 1);
    final last = _last, lastBpm = _lastBpm;
    final lastClean =
        last != null && last.every((n) => SpeedRules.clean(n, lastBpm!));
    return Scaffold(
      backgroundColor: Seventh.ground,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _free
                              ? '${_level.title.toUpperCase()} · PRACTICE'
                              : '${_level.title.toUpperCase()} · FIGURE '
                                    '${_figure + 1} OF ${widget.figures.length}',
                          style: Seventh.label,
                        ),
                        const SizedBox(height: 2),
                        const Text('Movement', style: Seventh.screenTitle),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('speed-stop'),
                    tooltip: 'Stop',
                    color: Seventh.muted,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_freeBpm case final bpm?)
                _FreeTempo(
                  bpm: bpm,
                  streak: _streak,
                  onDown: bpm > freeMin ? () => _setFree(bpm - freeStep) : null,
                  onUp: bpm < freeMax ? () => _setFree(bpm + freeStep) : null,
                )
              else
                _Ladder(step: step),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(0, 10, 0, 12),
                decoration: BoxDecoration(
                  color: Seventh.card,
                  borderRadius: BorderRadius.circular(Seventh.cardRadius),
                ),
                child: Column(
                  children: [
                    ScrollingStaff(
                      events: events,
                      beat: beat + _bar,
                      range: range,
                      background: Seventh.card,
                      // Room for a flat between quarter notes.
                      beatWidth: 1.75,
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: BeatCounts(
                        counts: _bar,
                        // Paused: no count lit.
                        beat: pause != null
                            ? null
                            : beat < 0
                            ? beat + _bar
                            : beat,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SpeedLiveCard(
                position: _position,
                speed: _speed.now,
                peak: _speed.peak,
                lastMove: _lastTravel.lastWhere(
                  (t) => t != null,
                  orElse: () => null,
                ),
                cents: _cents,
                band: _cents == null ? null : _band.range,
              ),
              const SizedBox(height: 12),
              if (pause != null)
                _pauseCard(_ended!, pause)
              else if (last != null && _judging == null && beat < 0)
                Text(
                  _free
                      ? '${lastClean ? 'Clean' : 'Not clean'} at $lastBpm. '
                            'Again at $_bpm…'
                      : step == 0
                      ? '${lastClean ? 'Clean' : 'Not clean'} at $lastBpm. '
                            'Next: ${figureNotes(_level.figures[widget.figures[_figure]])}'
                      : 'Clean at $lastBpm. Now $_bpm…',
                  key: const Key('speed-verdict'),
                  style: Seventh.heading.copyWith(
                    color: lastClean ? Seventh.inTune : Seventh.close,
                  ),
                ),
              if (_holding(beat) case final h?) ...[
                const SizedBox(height: 8),
                h,
              ] else if (last != null) ...[
                const SizedBox(height: 8),
                SpeedPassBoxes(pass: last, bpm: lastBpm!, travel: _lastTravel),
              ],
              if (last != null && _lastTrigger.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  triggerMessage(_lastTrigger),
                  key: const Key('speed-trigger'),
                  style: Seventh.bodyText.copyWith(color: Seventh.off),
                ),
              ],
              if (pause != null && !_roundOver) ...[
                const SizedBox(height: 14),
                Text(
                  'Next: ${figureNotes(notes)}',
                  style: Seventh.heading,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Between figures: how the one that ended went, and the seconds to the
  /// next one's count-in.
  Widget _pauseCard(SpeedFigure f, int until) {
    final top = f.top;
    final left = ((until - _now) / 1000).ceil().clamp(1, pauseMs ~/ 1000);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'FIGURE ${_roundOver ? _figure + 1 : _figure} OF '
                '${widget.figures.length} DONE',
                style: Seventh.label,
              ),
              const SizedBox(height: 2),
              Text(
                top == null ? 'No clean pass' : 'Clean up to $top bpm',
                key: const Key('speed-figure-done'),
                style: Seventh.heading.copyWith(
                  color: top == null ? Seventh.close : Seventh.inTune,
                ),
              ),
              Text(
                'Last pass at ${f.bpmOf(f.passes.length - 1)} bpm:',
                style: Seventh.small,
              ),
            ],
          ),
        ),
        Semantics(
          label: _roundOver ? 'Score in $left' : 'Next figure in $left',
          excludeSemantics: true,
          child: Text(
            '$left',
            key: const Key('speed-countdown'),
            style: Seventh.mono.copyWith(
              fontSize: 40,
              fontWeight: FontWeight.w600,
              color: Seventh.accent,
            ),
          ),
        ),
      ],
    );
  }

  /// The last pass, note by note: in time and its ring, or what went
  /// wrong; between them, how long the slide took to get there.
  /// While a pass plays, and its last readings come in: a box a note,
  /// filling as the note's held, full when it can stop; red if it
  /// stopped early. Null: no pass playing.
  Widget? _holding(double beat) {
    if (_pauseUntil != null) return null;
    final old = _judging;
    if (old == null && (!_m.running || beat < -_early)) return null;
    final notes = old?.notes ?? _notes;
    final readings = old?.readings ?? _readings;
    final b = old?.beatAt(_now) ?? beat;
    return Row(
      children: [
        for (final (j, midi) in notes.indexed)
          Expanded(
            child: SpeedHoldBox(
              key: Key('speed-hold-$j'),
              midi: midi,
              fill: ((b - j * _len) / (_len - _early)).clamp(0.0, 1.0),
              note: measureSpeedNote(
                readings[j],
                next: speedNextCents(notes, j),
              ),
            ),
          ),
      ],
    );
  }
}

/// A pass played, note by note: in time and its ring, or what went
/// wrong; between them, how long the slide took to get there ([travel],
/// null where it can't be told).
class SpeedPassBoxes extends StatelessWidget {
  final List<SpeedNote> pass;
  final int bpm;
  final List<int?> travel;
  const SpeedPassBoxes({
    super.key,
    required this.pass,
    required this.bpm,
    this.travel = const [],
  });

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(children: [for (final n in pass) Expanded(child: _noteBox(n, bpm))]),
      // What the two rings in a box are.
      Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Text(
          'note · timing',
          style: Seventh.small.copyWith(fontSize: 10, color: Seventh.faint),
        ),
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          // Each centred under the gap between its two notes.
          const Spacer(),
          for (final (j, t) in travel.indexed)
            Expanded(
              flex: 2,
              child: Text(
                t == null ? '·' : '$t ms',
                key: Key('speed-travel-$j'),
                textAlign: TextAlign.center,
                maxLines: 1,
                style: Seventh.mono.copyWith(
                  fontSize: 11,
                  color: t == null ? Seventh.faint : Seventh.body,
                ),
              ),
            ),
          const Spacer(),
        ],
      ),
    ],
  );

  Widget _noteBox(SpeedNote n, int bpm) => Container(
            margin: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: SpeedRules.clean(n, bpm)
                  ? Seventh.inTuneBg
                  : Seventh.offBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                // Scored: the note's ring (pitch and slide), then its
                // timing ring.
                Text(
                  _noteVerdict(n, bpm),
                  key: const Key('speed-note-verdict'),
                  semanticsLabel: SpeedRules.clean(n, bpm)
                      ? 'On the note ${_noteVerdict(n, bpm).split(' · ')[0]}, '
                            'timing ${_noteVerdict(n, bpm).split(' · ')[1]}'
                      : null,
                  style: Seventh.mono.copyWith(
                    fontSize: 13,
                    color: Seventh.text,
                  ),
                ),
                // Too far off to score: what to do next time; otherwise
                // when it landed.
                if (_isWrong(n, bpm))
                  Text(
                    _wrongBy(n).$2,
                    key: const Key('speed-note-fix'),
                    style: Seventh.mono.copyWith(
                      fontSize: 13,
                      color: Seventh.text,
                    ),
                  )
                else if (n.arriveMs != null)
                  Text(
                    '${n.arriveMs! > 0 ? '+' : ''}${n.arriveMs} ms',
                    style: Seventh.small.copyWith(fontSize: 11),
                  ),
              ],
            ),
          );
}

/// What a played note's box says: its verdict, then what's under it.
@visibleForTesting
(String, String?) noteBoxText(SpeedNote n, int bpm) => (
  _noteVerdict(n, bpm),
  _isWrong(n, bpm) ? _wrongBy(n).$2 : null,
);

bool _isWrong(SpeedNote n, int bpm) =>
    n.arriveMs != null &&
    n.arriveMs! <= SpeedRules.lateMs(bpm) &&
    n.leftMs == null &&
    n.cents != null &&
    SpeedRules.ring(n.mm, n.cents!) == 0;

/// Landed in time but too far from the note to score: what was wrong, in
/// a player's words, and what to do next time. By the pitch (what the
/// player hears) unless it was near and the slide wasn't (a millimetre
/// counting as a cent, as in the ring).
(String, String) _wrongBy(SpeedNote n) {
  final c = n.cents!, mm = n.mm ?? 0;
  if (c.abs() >= mm.abs()) {
    return c > 0 ? ('too high', 'slide out') : ('too low', 'slide in');
  }
  return mm < 0 ? ('too far in', 'slide out') : ('too far out', 'slide in');
}

String _noteVerdict(SpeedNote n, int bpm) {
  if (n.arriveMs == null) return 'missed';
  if (n.arriveMs! > SpeedRules.lateMs(bpm)) return 'late';
  if (n.leftMs != null) return 'stopped early';
  if (n.cents == null) return 'no note';
  final r = SpeedRules.ring(n.mm, n.cents!);
  if (r == 0) return _wrongBy(n).$1;
  final note = SpeedRules.distance(n.mm, n.cents!) <= SpeedRules.rings[0]
      ? 'X'
      : '$r';
  // Then the timing ring: how near its beat it landed.
  final a = n.arriveMs!;
  final time =
      a.abs() <= SpeedRules.timingRings[0] ? 'X' : '${SpeedRules.timingRing(a)}';
  return '$note · $time';
}

/// The trainer's tempo: − and + (from the next count-in), and the clean
/// passes in a row.
class _FreeTempo extends StatelessWidget {
  final int bpm, streak;
  final VoidCallback? onDown, onUp;
  final bool showStreak;
  const _FreeTempo({
    required this.bpm,
    required this.streak,
    required this.onDown,
    required this.onUp,
    this.showStreak = true,
  });

  @override
  Widget build(BuildContext context) {
    Widget step(IconData icon, String tip, Key key, VoidCallback? on) =>
        IconButton.filled(
          key: key,
          tooltip: tip,
          onPressed: on,
          style: IconButton.styleFrom(
            backgroundColor: Seventh.raised,
            foregroundColor: Seventh.text,
            minimumSize: const Size(52, 52),
          ),
          icon: Icon(icon),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Seventh.card,
        borderRadius: BorderRadius.circular(Seventh.cardRadius),
      ),
      child: Row(
        children: [
          step(Icons.remove, 'Slower', const Key('speed-free-down'), onDown),
          Expanded(
            child: Column(
              children: [
                Text(
                  '$bpm',
                  key: const Key('speed-bpm'),
                  style: Seventh.mono.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w600,
                    color: Seventh.text,
                  ),
                ),
                const Text('bpm', style: Seventh.small),
              ],
            ),
          ),
          step(Icons.add, 'Faster', const Key('speed-free-up'), onUp),
          if (showStreak) ...[
            const SizedBox(width: 12),
            Column(
              children: [
                Text(
                  '$streak',
                  key: const Key('speed-streak'),
                  style: Seventh.mono.copyWith(
                    fontSize: 28,
                    fontWeight: FontWeight.w600,
                    color: streak > 0 ? Seventh.inTune : Seventh.body,
                  ),
                ),
                const Text('clean in a row', style: Seventh.small),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The trainer's picker: a level, one of its figures, and the tempo to
/// start at. Pops (level, figure, bpm).
class SpeedTrainerScreen extends StatefulWidget {
  final SpeedLevel level;
  const SpeedTrainerScreen({super.key, required this.level});

  @override
  State<SpeedTrainerScreen> createState() => _SpeedTrainerScreenState();
}

class _SpeedTrainerScreenState extends State<SpeedTrainerScreen> {
  late SpeedLevel _level = widget.level;
  int _figure = 0;
  int _bpm = SpeedRules.ladder.first;

  @override
  Widget build(BuildContext context) {
    final figures = _level.figures;
    return Scaffold(
      backgroundColor: Seventh.ground,
      appBar: AppBar(
        backgroundColor: Seventh.ground,
        foregroundColor: Seventh.text,
        title: const Text('Practice a figure', style: Seventh.screenTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final l in SpeedLevel.values)
                ChoiceChip(
                  key: Key('trainer-${l.name}'),
                  label: Text(l.title),
                  selected: l == _level,
                  onSelected: (_) => setState(() {
                    _level = l;
                    _figure = 0;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            decoration: BoxDecoration(
              color: Seventh.card,
              borderRadius: BorderRadius.circular(Seventh.cardRadius),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, f) in figures.indexed)
                  ListTile(
                    key: Key('trainer-figure-$i'),
                    selected: i == _figure,
                    selectedTileColor: Seventh.accentBg,
                    textColor: Seventh.body,
                    selectedColor: Seventh.text,
                    title: Text(figureNotes(f), style: Seventh.heading),
                    onTap: () => setState(() => _figure = i),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _FreeTempo(
            bpm: _bpm,
            streak: 0,
            onDown: _bpm > _SpeedPlayScreenState.freeMin
                ? () => setState(() => _bpm -= _SpeedPlayScreenState.freeStep)
                : null,
            onUp: _bpm < _SpeedPlayScreenState.freeMax
                ? () => setState(() => _bpm += _SpeedPlayScreenState.freeStep)
                : null,
            showStreak: false,
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('trainer-start'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(Seventh.buttonHeight),
              backgroundColor: Seventh.accent,
              foregroundColor: Seventh.onAccent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Seventh.buttonRadius),
              ),
            ),
            onPressed: () => Navigator.of(context).pop((_level, _figure, _bpm)),
            child: Text(
              'Play ${figureNotes(figures[_figure])}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// The tempo ladder, the step being played lit.
class _Ladder extends StatelessWidget {
  final int step;
  const _Ladder({required this.step});

  @override
  Widget build(BuildContext context) => Semantics(
    label: '${SpeedRules.ladder[step]} beats a minute',
    excludeSemantics: true,
    child: Row(
      children: [
        for (final (k, bpm) in SpeedRules.ladder.indexed)
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: k == step
                    ? Seventh.accent
                    : k < step
                    ? Seventh.inTuneBg
                    : Seventh.card,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$bpm',
                key: k == step ? const Key('speed-bpm') : null,
                textAlign: TextAlign.center,
                style: Seventh.mono.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: k == step ? Seventh.onAccent : Seventh.body,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// The round's end: the score, the fastest clean pass, and each figure.
class SpeedEndScreen extends StatefulWidget {
  final SpeedRound round;

  /// The level's fastest clean pass before this round (bpm; null: none).
  final int? before;
  final String? keepNote;
  final Future<PostedRound?> Function(int score)? post;

  const SpeedEndScreen({
    super.key,
    required this.round,
    this.before,
    this.keepNote,
    this.post,
  });

  @override
  State<SpeedEndScreen> createState() => _SpeedEndScreenState();
}

class _SpeedEndScreenState extends State<SpeedEndScreen> {
  PostedRound? _posted;
  String? _postError;
  bool _posting = false;

  @override
  void initState() {
    super.initState();
    if (widget.post != null) _post();
  }

  Future<void> _post() async {
    setState(() => _posting = true);
    try {
      final p = await widget.post!(widget.round.score);
      if (mounted) setState(() => _posted = p);
    } on ApiException catch (e) {
      if (mounted) setState(() => _postError = e.message);
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  static String _ordinal(int n) {
    final t = n % 100;
    final s = t >= 11 && t <= 13
        ? 'th'
        : switch (n % 10) {
            1 => 'st',
            2 => 'nd',
            3 => 'rd',
            _ => 'th',
          };
    return '$n$s';
  }

  String? get _online {
    if (widget.post == null) return widget.keepNote;
    if (_posting) return 'Posting to the leaderboard…';
    if (_postError != null) return 'Not posted: $_postError';
    final p = _posted;
    if (p == null) return null;
    return [
      if (p.week case final w?) '${_ordinal(w.rank)} this week',
      if (p.all case final a?) '${_ordinal(a.rank)} all time',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.round;
    final top = r.top;
    final best = top != null && top > (widget.before ?? 0);
    final arrive = r.meanArrive;
    final online = _online;
    return Scaffold(
      backgroundColor: Seventh.ground,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text(r.level.title.toUpperCase(), style: Seventh.label),
            const SizedBox(height: 4),
            const Text('Movement', style: Seventh.screenTitle),
            const SizedBox(height: 14),
            Text(
              top == null ? 'No clean pass this time' : 'Clean at $top bpm',
              key: const Key('speed-top'),
              style: Seventh.screenTitle,
            ),
            if (best)
              Text(
                'Your fastest yet',
                key: const Key('speed-best'),
                style: Seventh.small.copyWith(color: Seventh.inTune),
              ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${r.score}',
                  key: const Key('speed-score'),
                  style: Seventh.mono.copyWith(
                    fontSize: 32,
                    fontWeight: FontWeight.w600,
                    color: Seventh.text,
                  ),
                ),
                const SizedBox(width: 8),
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Text('points', style: Seventh.small),
                ),
              ],
            ),
            Text(
              [
                '${r.cleared} clean ${r.cleared == 1 ? 'pass' : 'passes'}',
                '${r.inTune} of ${r.notes} notes in the 10',
                if (arrive != null) 'the slide landed ${arriveLabel(arrive)}',
              ].join(' · '),
              style: Seventh.small,
            ),
            if (online != null && online.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                online,
                key: const Key('speed-online'),
                style: Seventh.small.copyWith(
                  color: widget.post == null ? Seventh.close : Seventh.body,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(
                color: Seventh.card,
                borderRadius: BorderRadius.circular(Seventh.cardRadius),
              ),
              child: Column(
                children: [
                  for (final (i, f) in r.figures.indexed)
                    Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        border: i == 0
                            ? null
                            : const Border(
                                top: BorderSide(color: Seventh.line),
                              ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              figureNotes(r.level.figures[f.figure]),
                              style: Seventh.mono.copyWith(color: Seventh.text),
                            ),
                          ),
                          SizedBox(
                            width: 72,
                            child: Text(
                              f.top == null ? '–' : '${f.top} bpm',
                              textAlign: TextAlign.right,
                              style: Seventh.mono.copyWith(
                                fontWeight: FontWeight.w600,
                                color: f.top == null
                                    ? Seventh.muted
                                    : Seventh.inTune,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 64,
                            child: Text(
                              '${f.score}',
                              textAlign: TextAlign.right,
                              style: Seventh.mono.copyWith(color: Seventh.body),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'A note counts if the slide lands by a quarter beat after its '
              'beat; its ring (slide and pitch) times the tempo.',
              style: Seventh.small,
            ),
            const SizedBox(height: 18),
            OutlinedButton(
              key: const Key('speed-home'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(Seventh.buttonHeight),
                foregroundColor: Seventh.text,
                side: const BorderSide(color: Seventh.line),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Seventh.buttonRadius),
                ),
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The slide's speed from the pod's readings: now (over the last
/// [window]) and the fastest lately, for the speedometer. m/s (mm a ms).
class SlideSpeedometer {
  static const window = 60;

  /// How long the fastest is held on the dial (ms).
  static const peakHold = 1500;

  final _t = <int>[];
  final _mm = <double>[];
  double _now = 0;
  double _peak = 0;
  int _peakAt = 0;

  double get now => _now;
  double get peak => _peak;

  void add(int ms, double mm) {
    _t.add(ms);
    _mm.add(mm);
    while (_t.length > 2 && ms - _t[1] >= window) {
      _t.removeAt(0);
      _mm.removeAt(0);
    }
    final dt = ms - _t.first;
    _now = dt <= 0 ? 0 : (mm - _mm.first).abs() / dt;
    if (_now >= _peak || ms - _peakAt > peakHold) {
      _peak = _now;
      _peakAt = ms;
    }
  }
}

/// Live: the position the slide's in, a speedometer, and the tuner's band
/// against the note to play.
class SpeedLiveCard extends StatelessWidget {
  final int? position;
  final double speed, peak;
  final int? lastMove;
  final double? cents;
  final ({double lo, double hi, double mid})? band;

  const SpeedLiveCard({
    super.key,
    required this.position,
    required this.speed,
    required this.peak,
    required this.lastMove,
    required this.cents,
    required this.band,
  });

  @override
  Widget build(BuildContext context) {
    final p = position;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Seventh.card,
        borderRadius: BorderRadius.circular(Seventh.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Semantics(
                label: p == null ? 'No slide reading' : '${_ord(p)} position',
                excludeSemantics: true,
                child: SizedBox(
                  width: 64,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('POSITION', style: Seventh.label),
                      Text(
                        p == null ? '–' : '$p',
                        key: const Key('speed-position'),
                        style: Seventh.mono.copyWith(
                          fontSize: 44,
                          height: 1.05,
                          fontWeight: FontWeight.w600,
                          color: p == null
                              ? Seventh.faint
                              : Seventh.position(p),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: SlideSpeedDial(speed: speed, peak: peak)),
              const SizedBox(width: 12),
              SizedBox(
                width: 64,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text('MOVE', style: Seventh.label),
                    Text(
                      lastMove == null ? '–' : '$lastMove',
                      key: const Key('speed-last-move'),
                      style: Seventh.mono.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        color: lastMove == null ? Seventh.faint : Seventh.text,
                      ),
                    ),
                    const Text('ms', style: Seventh.small),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          PositionRail(p ?? 0),
          const SizedBox(height: 12),
          CentsMeter(cents: cents, band: band),
        ],
      ),
    );
  }

  static String _ord(int n) =>
      '$n${switch (n) {
        1 => 'st',
        2 => 'nd',
        3 => 'rd',
        _ => 'th',
      }}';
}

/// A half dial, 0 to [max] m/s: the needle the slide's speed now, a tick
/// the fastest lately. Movement's, and the Tuner's.
class SlideSpeedDial extends StatelessWidget {
  static const max = 5.0;
  final double speed, peak;
  const SlideSpeedDial({super.key, required this.speed, required this.peak});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Slide speed ${speed.toStringAsFixed(1)} metres a second',
    excludeSemantics: true,
    child: Column(
      children: [
        SizedBox(
          height: 48,
          width: double.infinity,
          child: CustomPaint(painter: _DialPainter(speed / max, peak / max)),
        ),
        const SizedBox(height: 4),
        Text(
          '${speed.toStringAsFixed(1)} m/s',
          key: const Key('speed-now'),
          style: Seventh.mono.copyWith(fontSize: 12, color: Seventh.body),
        ),
      ],
    ),
  );
}

class _DialPainter extends CustomPainter {
  final double now, peak;
  _DialPainter(this.now, this.peak);

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width / 2, size.height) - 5;
    final c = Offset(size.width / 2, size.height - 2);
    final arc = Rect.fromCircle(center: c, radius: r);
    canvas.drawArc(
      arc,
      math.pi,
      math.pi,
      false,
      Paint()
        ..color = Seventh.raised
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round,
    );
    final n = now.clamp(0.0, 1.0);
    if (n > 0) {
      canvas.drawArc(
        arc,
        math.pi,
        math.pi * n,
        false,
        Paint()
          ..color = Seventh.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..strokeCap = StrokeCap.round,
      );
    }
    Offset at(double f, double rr) =>
        c + Offset(-math.cos(math.pi * f), -math.sin(math.pi * f)) * rr;
    final pk = peak.clamp(0.0, 1.0);
    if (pk > 0) {
      canvas.drawLine(
        at(pk, r - 7),
        at(pk, r + 7),
        Paint()
          ..color = Seventh.text
          ..strokeWidth = 2,
      );
    }
    canvas.drawLine(
      c,
      at(n, r - 10),
      Paint()
        ..color = Seventh.text
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(c, 3.5, Paint()..color = Seventh.text);
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.now != now || old.peak != peak;
}

/// How far [freq] is off [midi] (cents; null: no pitch).
double? speedCentsOff(double? freq, int midi) {
  if (freq == null || freq <= 0) return null;
  final target = 440.0 * math.pow(2, (midi - 69) / 12);
  return 1200 * math.log(freq / target) / math.ln2;
}

/// The note after [notes]' [j] (the pass repeats: after the last, the
/// first), in cents from it.
double speedNextCents(List<int> notes, int j) =>
    (notes[(j + 1) % notes.length] - notes[j]) * 100.0;

/// The note before [notes]' [j] (before the first, the last), in cents
/// from it.
double speedPrevCents(List<int> notes, int j) =>
    (notes[(j - 1) % notes.length] - notes[j]) * 100.0;

/// The pitch heard, on a screen's clock, when the pod says its sound was
/// ([CalFrame.freqT]): judged against the readings' times at the end of a
/// pass ([judgeSpeedPass]). Empty otherwise. With it, how loud
/// ([CalFrame.level]): a tongued note's attack.
class SpeedPitchLog {
  final _hops = <({int ms, double? freq, double? level})>[];

  bool get isEmpty => _hops.isEmpty;

  /// [f], which came at [now] on the screen's clock (ms).
  void addFrame(CalFrame f, int now) {
    final ft = f.freqT;
    if (ft == null) return;
    final pms = now - f.t.difference(ft).inMilliseconds;
    if (_hops.isEmpty || pms > _hops.last.ms) {
      _hops.add((ms: pms, freq: f.freq, level: f.level));
      if (pms - _hops.first.ms > 20000) _hops.removeAt(0);
    }
  }

  /// Which hop is the pitch at [ms] (-1: none, or over 100 ms old).
  int hopAt(int ms) {
    var lo = 0, hi = _hops.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_hops[mid].ms <= ms) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo == 0) return -1;
    return ms - _hops[lo - 1].ms <= 100 ? lo - 1 : -1;
  }

  double? freqOf(int hop) => _hops[hop].freq;

  /// The pod's sound around a note of [midi] whose beat was at [at] (ms),
  /// heard over its [readings], from its beat: for its attack
  /// ([attackOf]). Null without it.
  List<SpeedSound>? soundFor(int at, int midi, List<SpeedReading> readings) {
    if (_hops.isEmpty || readings.isEmpty) return null;
    final from = at + readings.first.ms - SpeedRules.attackLookbackMs;
    final to = at + readings.last.ms;
    return [
      for (final h in _hops)
        if (h.ms >= from && h.ms <= to)
          (ms: h.ms - at, level: h.level, cents: speedCentsOff(h.freq, midi)),
    ];
  }
}

/// A pass of [notes] judged from each note's [readings] (changed in
/// place), its beat 0 at [start] (ms), each note [noteBeats] long.
///
/// The pitch at each reading's own time, where the pod says when it heard
/// it ([pitches]): its pitch comes from a window of sound before the
/// reading's packet, so as it came every pitch was judged 50-70 ms late
/// (2026-12-20). A pitch is heard every 20 ms and the slide read every 10:
/// a pitch already given to a reading isn't heard again (one stray pitch
/// isn't two readings of a note). As the log has it: a note 40.04 cents
/// off is the 40.0 the server scores, here too.
List<SpeedNote> judgeSpeedPass(
  List<int> notes,
  List<List<SpeedReading>> readings, {
  required int start,
  required double msPerBeat,
  int noteBeats = 1,
  required SpeedPitchLog pitches,
}) {
  int beatOf(int j) => start + (j * noteBeats * msPerBeat).round();
  if (!pitches.isEmpty) {
    for (final (j, r) in readings.indexed) {
      final at = beatOf(j);
      var last = -1;
      for (var k = 0; k < r.length; k++) {
        final h = pitches.hopAt(at + r[k].ms);
        r[k] = (
          ms: r[k].ms,
          mm: r[k].mm,
          cents: h < 0 || h == last
              ? null
              : speedCentsOff(pitches.freqOf(h), notes[j]),
        );
        if (h >= 0) last = h;
      }
    }
  }
  return [
    for (final (j, r) in readings.indexed)
      SpeedRound.asLogged(
        measureSpeedNote(
          r,
          sound: pitches.soundFor(beatOf(j), notes[j], r),
          next: speedNextCents(notes, j),
          prev: speedPrevCents(notes, j),
        ),
      ),
  ];
}

/// A pass played: what's needed to judge it.
class _Played {
  final List<int> notes;
  final List<List<SpeedReading>> readings;
  final Set<int> trigger;
  final List<({int ms, double mm})> track;

  /// When its beat 0 was (ms), and its beat's ms.
  final int start;
  final double msPerBeat;
  final int bpm;

  _Played({
    required this.notes,
    required this.readings,
    required this.trigger,
    required this.track,
    required this.start,
    required this.msPerBeat,
    required this.bpm,
  });

  double beatAt(int ms) => (ms - start) / msPerBeat;
}

/// Why notes [played] with a valve (indexes) didn't count.
String triggerMessage(Set<int> played) {
  final n = (played.toList()..sort()).map((j) => '${j + 1}').join(', ');
  return '${played.length == 1 ? 'Note $n was' : 'Notes $n were'} on the '
      'trigger. Movement takes open positions only.';
}

/// A note of the pass being played: it fills from the note's beat to
/// when it can stop, in the colour of how it's going: on the note,
/// stopped early, or not there yet.
class SpeedHoldBox extends StatelessWidget {
  final int midi;
  final double fill;
  final SpeedNote note;
  const SpeedHoldBox({
    super.key,
    required this.midi,
    required this.fill,
    required this.note,
  });

  @override
  Widget build(BuildContext context) {
    final stopped = note.leftMs != null;
    final on = note.arriveMs != null;
    final colour = stopped
        ? Seventh.off
        : on
        ? Seventh.inTune
        : Seventh.faint;
    final full = fill >= 1;
    return Semantics(
      label: noteName(midi),
      value: stopped
          ? 'Stopped early'
          : full
          ? (on ? 'Held' : 'Missed')
          : '${(fill * 100).round()}%',
      child: Container(
        height: 72,
        margin: const EdgeInsets.symmetric(horizontal: 3),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: stopped ? Seventh.offBg : Seventh.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colour, width: 2),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!stopped)
              Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  heightFactor: fill,
                  widthFactor: 1,
                  child: ColoredBox(color: colour.withValues(alpha: 0.85)),
                ),
              ),
            Center(
              child: ExcludeSemantics(
                child: stopped
                    ? Text(
                        'STOPPED\nEARLY',
                        textAlign: TextAlign.center,
                        style: Seventh.mono.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Seventh.off,
                        ),
                      )
                    : full && on
                    ? const Icon(
                        Icons.check_rounded,
                        color: Seventh.ground,
                        size: 30,
                      )
                    : Text(
                        noteName(midi),
                        style: Seventh.heading.copyWith(
                          color: fill > 0.5 ? Seventh.ground : Seventh.text,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
