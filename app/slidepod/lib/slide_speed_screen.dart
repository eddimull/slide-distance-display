import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart';
import 'gliss_take.dart' show CalFrame;
import 'long_tones_screen.dart' show LongTonesInput;
import 'metronome.dart';
import 'pod_info.dart';
import 'scrolling_staff.dart';
import 'seventh_api.dart';
import 'slide_speed.dart';
import 'staff_note.dart' show StaffRange, Clef;
import 'take_style.dart' show noteName;
import 'target_practice.dart' show mmOff;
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
  });

  @override
  State<SpeedLevelsScreen> createState() => _SpeedLevelsScreenState();
}

class _SpeedLevelsScreenState extends State<SpeedLevelsScreen> {
  SpeedLevel _picked = SpeedLevel.twoNotes;
  late final Map<String, int> _best = {...widget.best};
  late final math.Random _rng = widget.rng ?? math.Random();
  Metronome? _metronome;

  @override
  void initState() {
    super.initState();
    () async {
      final p = widget.prefs ?? await SharedPreferences.getInstance();
      if (mounted) setState(() => _metronome = Metronome(prefs: p));
    }();
  }

  @override
  void dispose() {
    _metronome?.dispose();
    super.dispose();
  }

  Future<void> _play() async {
    final m = _metronome;
    if (m == null) return;
    final level = _picked;
    final pod = widget.pod();
    final started = DateTime.now();
    final played = await Navigator.of(context).push<SpeedRound>(
      MaterialPageRoute(
        builder: (_) => SpeedPlayScreen(
          input: widget.input,
          level: level,
          figures: pickFigures(level, _rng),
          metronome: m,
          click: widget.click,
        ),
      ),
    );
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
        title: const Text('Slide Speed', style: Seventh.screenTitle),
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
            onPressed: cant == null && m != null ? _play : null,
            child: Text(
              'Play ${_picked.title.toLowerCase()}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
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
            color: picked ? const Color(0xFF1B2530) : null,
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

  const SpeedPlayScreen({
    super.key,
    required this.input,
    required this.level,
    required this.figures,
    required this.metronome,
    this.click,
    this.clock,
  });

  @override
  State<SpeedPlayScreen> createState() => _SpeedPlayScreenState();
}

class _SpeedPlayScreenState extends State<SpeedPlayScreen>
    with SingleTickerProviderStateMixin {
  static const _bar = SpeedRules.beatsPerBar, _early = SpeedRules.earlyBeats;
  late final Ticker _ticker;
  StreamSubscription<CalFrame>? _sub;
  ClickPlayer? _player;
  final _epoch = DateTime.now();

  /// The figures played so far (the last one being played).
  final _done = <SpeedFigure>[];
  int _figure = 0;
  List<List<SpeedReading>> _readings = [];

  /// The last pass judged, for the feedback while the next counts in.
  List<SpeedNote>? _last;
  int? _lastBpm;
  bool _finished = false;

  Metronome get _m => widget.metronome;
  int get _now =>
      widget.clock?.call() ?? DateTime.now().difference(_epoch).inMilliseconds;
  SpeedLevel get _level => widget.level;
  List<int> get _notes => _level.pass(widget.figures[_figure]);
  List<List<SpeedNote>> get _passes => _done.last.passes;
  int get _bpm =>
      SpeedRules.ladder[math.min(_passes.length, SpeedRules.ladder.length - 1)];

  @override
  void initState() {
    super.initState();
    widget.input.ensureMic?.call();
    _m.click =
        widget.click ??
        ({required bool accent}) =>
            (_player ??= ClickPlayer()).click(accent: accent);
    _done.add(SpeedFigure(widget.figures[0], []));
    _startPass();
    _sub = widget.input.frames.listen(_frame);
    _ticker = createTicker((_) => _tick())..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _sub?.cancel();
    _m.stop();
    _m.click = null;
    _player?.dispose();
    super.dispose();
  }

  void _startPass() {
    _readings = [for (final _ in _notes) <SpeedReading>[]];
    // Not setBpm: the ladder goes past the metronome's own range.
    _m.bpm = _bpm;
    _m.start(_now, countIn: _bar);
  }

  /// The note whose window [beat] is in, and its beat; null: none.
  int? _noteAt(double beat) {
    final j = (beat + _early).floor();
    return j >= 0 && j < _notes.length ? j : null;
  }

  void _frame(CalFrame f) {
    if (_finished || !_m.running) return;
    final now = widget.clock == null
        ? f.t.difference(_epoch).inMilliseconds
        : _now;
    final beat = _m.beatAt(now);
    final j = _noteAt(beat);
    if (j == null) return;
    final midi = _notes[j];
    final freq = f.freq;
    final target = 440.0 * math.pow(2, (midi - 69) / 12);
    final cents = freq == null || freq <= 0
        ? null
        : 1200 * math.log(freq / target) / math.ln2;
    final mm = f.mm == null ? null : mmOff(widget.input.cal, midi, f.mm!);
    final ms = ((beat - j) * _m.msPerBeat).round();
    final r = _readings[j];
    if (r.isNotEmpty && ms < r.last.ms) return;
    r.add((ms: ms, mm: mm, cents: cents));
  }

  void _tick() {
    if (_finished) return;
    _m.tick(_now);
    // The last note's window closed: judge the pass.
    if (_m.beat >= _notes.length - _early) {
      final bpm = _bpm;
      final pass = [for (final r in _readings) measureSpeedNote(r)];
      _passes.add(pass);
      _last = pass;
      _lastBpm = bpm;
      if (!_done.last.goesOn) {
        if (_figure + 1 >= widget.figures.length) {
          _finished = true;
          Navigator.of(context).pop(SpeedRound(_level, _done));
          return;
        }
        _figure++;
        _done.add(SpeedFigure(widget.figures[_figure], []));
      }
      _startPass();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final beat = _m.beat;
    final notes = _notes;
    final events = [
      for (final (j, m) in notes.indexed) StaffEvent.note(m, j.toDouble(), 1),
      if (notes.length < _bar)
        StaffEvent.rest(notes.length.toDouble(), (_bar - notes.length) * 1.0),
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
                          '${_level.title.toUpperCase()} · FIGURE '
                          '${_figure + 1} OF ${widget.figures.length}',
                          style: Seventh.label,
                        ),
                        const SizedBox(height: 2),
                        const Text('Slide Speed', style: Seventh.screenTitle),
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
                      beat: beat,
                      range: range,
                      background: Seventh.card,
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: beat < 0
                          ? BeatCounts(counts: _bar, beat: beat + _bar)
                          : BeatCounts(counts: _bar, beat: beat),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (last != null && beat < 0)
                Text(
                  step == 0
                      ? '${lastClean ? 'Clean' : 'Not clean'} at $lastBpm. '
                            'Next: ${figureNotes(_level.figures[widget.figures[_figure]])}'
                      : 'Clean at $lastBpm. Now $_bpm…',
                  key: const Key('speed-verdict'),
                  style: Seventh.heading.copyWith(
                    color: lastClean ? Seventh.inTune : Seventh.close,
                  ),
                ),
              if (last != null) ...[
                const SizedBox(height: 8),
                _passRow(last, lastBpm!),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// The last pass, note by note: in time and its ring, or what went wrong.
  Widget _passRow(List<SpeedNote> pass, int bpm) => Row(
    children: [
      for (final n in pass)
        Expanded(
          child: Container(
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
                Text(
                  _noteVerdict(n, bpm),
                  style: Seventh.mono.copyWith(
                    fontSize: 13,
                    color: Seventh.text,
                  ),
                ),
                if (n.arriveMs != null)
                  Text(
                    '${n.arriveMs! > 0 ? '+' : ''}${n.arriveMs} ms',
                    style: Seventh.small.copyWith(fontSize: 11),
                  ),
              ],
            ),
          ),
        ),
    ],
  );
}

String _noteVerdict(SpeedNote n, int bpm) {
  if (n.arriveMs == null) return 'missed';
  if (n.arriveMs! > SpeedRules.lateMs(bpm)) return 'late';
  if (n.cents == null) return 'no note';
  final r = SpeedRules.ring(n.mm!, n.cents!);
  if (r == 0) return 'off';
  return SpeedRules.distance(n.mm!, n.cents!) <= SpeedRules.rings[0]
      ? 'X'
      : '$r';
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
            const Text('Slide Speed', style: Seventh.screenTitle),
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
