import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart';
import 'gliss_take.dart' show CalFrame;
import 'long_tones.dart';
import 'metronome.dart';
import 'pod_info.dart';
import 'scrolling_staff.dart';
import 'seventh_api.dart';
import 'slide_calibration.dart';
import 'staff_note.dart' show StaffRange, Clef;
import 'take_style.dart' show noteName;
import 'tone_metrics.dart' show SlideSteady;
import 'ui/seventh.dart';

/// Where Long Tones' pitch, slide and level come from.
class LongTonesInput {
  final Stream<CalFrame> frames;
  final SlideCalibration cal;

  /// The pod's vibration level with the latest frame (mg).
  final ValueListenable<double?>? level;

  /// Turns the mic on when no pod hears the notes.
  final Future<void> Function()? ensureMic;

  /// Whether the frames are dated when the pod took them (a 0.6.12+ pod),
  /// not when they came.
  final bool Function()? timed;

  const LongTonesInput({
    required this.frames,
    required this.cal,
    this.level,
    this.ensureMic,
    this.timed,
  });
}

/// Why a set would or wouldn't be kept.
enum LongTonesKeep {
  kept,
  signedOut,
  noPod,
  oldFirmware;

  String? get note => switch (this) {
    kept => null,
    signedOut => "Signed out: the result is shown, not kept.",
    noPod =>
      'Connect a pod to keep the result: lipping and volume '
          'need its readings.',
    oldFirmware =>
      "Update the pod's firmware (0.6.8) to keep the "
          'result: volume needs it.',
  };
}

LongTonesKeep longTonesKeep(Account? account, PodInfo? pod) {
  if (account == null || !account.signedIn) return LongTonesKeep.signedOut;
  if (pod == null) return LongTonesKeep.noPod;
  if (!pod.level) return LongTonesKeep.oldFirmware;
  return LongTonesKeep.kept;
}

/// "13 tones · 2:36 at 60".
String _length(LongTonesRegister r, int bpm) {
  final secs =
      (r.notes.length *
              (LongTonesRules.beatsHeld + LongTonesRules.beatsRest) *
              60 /
              bpm)
          .round();
  return '${r.notes.length} tones · ${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')} at $bpm';
}

/// Long Tones' setup: the register, the tempo and the click.
class LongTonesSetupScreen extends StatefulWidget {
  final LongTonesInput input;
  final Account? account;

  /// Called when a set is played to the end (kept or not).
  final VoidCallback? onSetPlayed;

  /// Swappable for tests.
  final SharedPreferences? prefs;
  final void Function({required bool accent})? click;

  const LongTonesSetupScreen({
    super.key,
    required this.input,
    this.account,
    this.onSetPlayed,
    this.prefs,
    this.click,
  });

  @override
  State<LongTonesSetupScreen> createState() => _LongTonesSetupScreenState();
}

class _LongTonesSetupScreenState extends State<LongTonesSetupScreen> {
  static const _registerKey = 'training_long_tones_register';
  static const _bpmKey = 'training_long_tones_bpm';

  LongTonesRegister _register = LongTonesRegister.high;
  Metronome? _metronome;
  SharedPreferences? _prefs;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    final p = widget.prefs ?? await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _prefs = p;
      _register = LongTonesRegister.values.firstWhere(
        (r) => r.name == p.getString(_registerKey),
        orElse: () => LongTonesRegister.high,
      );
      _metronome = Metronome(prefs: p, bpm: p.getInt(_bpmKey) ?? 60)
        ..addListener(() => p.setInt(_bpmKey, _metronome!.bpm));
    });
  }

  @override
  void dispose() {
    _metronome?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final m = _metronome!;
    final account = widget.account;
    final pod = account?.podInUse?.call();
    final keep = longTonesKeep(account, pod);
    final log = await Navigator.of(context).push<List<Map<String, Object?>>>(
      MaterialPageRoute(
        builder: (_) => LongTonesPlayScreen(
          input: widget.input,
          register: _register,
          metronome: m,
          click: widget.click,
        ),
      ),
    );
    if (log == null || !mounted) return;
    widget.onSetPlayed?.call();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LongTonesDoneScreen(
          register: _register,
          bpm: m.bpm,
          log: log,
          keep: keep,
          post: keep == LongTonesKeep.kept
              ? (score) => account!.postLongTones(
                  _register.game,
                  LongTonesRules.version,
                  m.bpm,
                  log,
                  score,
                  pod: pod!,
                )
              : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = _metronome;
    final keep = longTonesKeep(
      widget.account,
      widget.account?.podInUse?.call(),
    );
    return Scaffold(
      backgroundColor: Seventh.ground,
      appBar: AppBar(
        backgroundColor: Seventh.ground,
        foregroundColor: Seventh.text,
        title: const Text('Long Tones', style: Seventh.screenTitle),
      ),
      body: m == null
          ? const SizedBox.shrink()
          : ListenableBuilder(
              listenable: m,
              builder: (context, _) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(4, 0, 4, 14),
                    child: Text(
                      'Down a register one semitone at a time. Hold each '
                      'note 8 counts, rest 4. Keep it steady and in tune.',
                      style: Seventh.bodyText,
                    ),
                  ),
                  _card([
                    for (final r in LongTonesRegister.values)
                      _registerRow(r, m.bpm),
                  ]),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Seventh.card,
                      borderRadius: BorderRadius.circular(Seventh.cardRadius),
                    ),
                    child: TempoControl(metronome: m),
                  ),
                  if (keep.note case final note?) ...[
                    const SizedBox(height: 14),
                    Text(
                      note,
                      key: const Key('long-tones-keep'),
                      style: Seventh.small.copyWith(color: Seventh.close),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const Key('long-tones-start'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(Seventh.buttonHeight),
                      backgroundColor: Seventh.accent,
                      foregroundColor: Seventh.onAccent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          Seventh.buttonRadius,
                        ),
                      ),
                    ),
                    onPressed: _start,
                    child: Text(
                      'Start ${_register.title.toLowerCase()}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _registerRow(LongTonesRegister r, int bpm) {
    final picked = r == _register;
    return Semantics(
      selected: picked,
      button: true,
      child: InkWell(
        key: Key('register-${r.name}'),
        onTap: () {
          setState(() => _register = r);
          _prefs?.setString(_registerKey, r.name);
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          color: picked ? const Color(0xFF1B2530) : null,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: picked ? Seventh.accent : Seventh.faint,
                    width: 2,
                  ),
                ),
                child: picked
                    ? Container(
                        width: 10,
                        height: 10,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Seventh.accent,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.title,
                      style: Seventh.heading.copyWith(fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${noteName(r.topMidi)} down to ${noteName(r.bottomMidi)}',
                      style: Seventh.small,
                    ),
                  ],
                ),
              ),
              Text(
                _length(r, bpm),
                style: Seventh.small.copyWith(fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _card(List<Widget> rows) => Container(
  decoration: BoxDecoration(
    color: Seventh.card,
    borderRadius: BorderRadius.circular(Seventh.cardRadius),
  ),
  clipBehavior: Clip.antiAlias,
  child: Column(
    children: [
      for (final (i, r) in rows.indexed)
        DecoratedBox(
          decoration: BoxDecoration(
            border: i == 0
                ? null
                : const Border(top: BorderSide(color: Seventh.line)),
          ),
          child: r,
        ),
    ],
  ),
);

/// A set being played: a bar's count-in, then each note 8 counts and 4
/// counts' rest, the music scrolling past. Pops with the set's log
/// ([longTonesLog]) once the last note's 8 counts are done; closed early,
/// with nothing.
class LongTonesPlayScreen extends StatefulWidget {
  final LongTonesInput input;
  final LongTonesRegister register;
  final Metronome metronome;
  final void Function({required bool accent})? click;

  /// The time in ms (swappable for tests).
  final int Function()? clock;

  const LongTonesPlayScreen({
    super.key,
    required this.input,
    required this.register,
    required this.metronome,
    this.click,
    this.clock,
  });

  @override
  State<LongTonesPlayScreen> createState() => _LongTonesPlayScreenState();
}

class _LongTonesPlayScreenState extends State<LongTonesPlayScreen>
    with SingleTickerProviderStateMixin {
  static const _cycle = LongTonesRules.beatsHeld + LongTonesRules.beatsRest;
  late final Ticker _ticker;
  late final List<int> _notes = widget.register.notes;
  late final List<List<ToneReading>> _readings = [for (final _ in _notes) []];
  final _slide = SlideSteady();
  late final List<StaffEvent> _events = [
    for (final (i, m) in _notes.indexed) ...[
      StaffEvent.note(
        m,
        i * _cycle.toDouble(),
        LongTonesRules.beatsHeld.toDouble(),
      ),
      StaffEvent.rest(
        i * _cycle + LongTonesRules.beatsHeld.toDouble(),
        LongTonesRules.beatsRest.toDouble(),
      ),
    ],
  ];
  late final StaffRange _range = StaffRange.of(_notes, [Clef.bass]);
  StreamSubscription<CalFrame>? _sub;
  ClickPlayer? _player;
  final _epoch = DateTime.now();
  bool _done = false;

  Metronome get _m => widget.metronome;
  int get _now =>
      widget.clock?.call() ?? DateTime.now().difference(_epoch).inMilliseconds;

  @override
  void initState() {
    super.initState();
    widget.input.ensureMic?.call();
    final click =
        widget.click ??
        ({required bool accent}) =>
            (_player ??= ClickPlayer()).click(accent: accent);
    _m.click = click;
    _m.start(_now, countIn: 4);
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

  void _tick() {
    if (_done) return;
    _m.tick(_now);
    // Done once the last note's 8 counts are.
    if (_m.beat >= (_notes.length - 1) * _cycle + LongTonesRules.beatsHeld) {
      _done = true;
      final tones = [for (final (i, m) in _notes.indexed) (m, _readings[i])];
      Navigator.of(context).pop(longTonesLog(tones));
      return;
    }
    setState(() {});
  }

  void _frame(CalFrame f) {
    if (_done || !_m.running) return;
    final ms = f.t.difference(_epoch).inMilliseconds;
    final now = widget.clock == null ? ms : _now;
    final beat = _m.beatAt(now);
    // Lipping only from a steady slide reading (see SlideSteady).
    final steady = _slide.add(
      now,
      f.mm == null ? null : widget.input.cal.semitonesFromMm(f.mm!),
    );
    if (beat < 0) return;
    final i = beat ~/ _cycle;
    final into = beat - i * _cycle;
    if (i >= _notes.length || into >= LongTonesRules.beatsHeld) return;
    final midi = _notes[i];
    final freq = f.freq;
    final target = 440.0 * math.pow(2, (midi - 69) / 12);
    final cents = freq == null || freq <= 0
        ? null
        : 1200 * math.log(freq / target) / math.ln2;
    final lip = f.mm == null || freq == null || !steady
        ? null
        : widget.input.cal.lipCents(f.mm!, freq)?.$2;
    final r = _readings[i];
    final at = (into * _m.msPerBeat).round();
    // In order (a frame can't land before the last).
    if (r.isNotEmpty && at < r.last.ms) return;
    r.add((ms: at, cents: cents, lip: lip, level: widget.input.level?.value));
  }

  @override
  Widget build(BuildContext context) {
    final beat = _m.beat;
    final i = beat < 0 ? 0 : math.min(beat ~/ _cycle, _notes.length - 1);
    final into = beat - i * _cycle;
    final resting = beat >= 0 && into >= LongTonesRules.beatsHeld;
    final measured = measureTone(_notes[i], _readings[i], toneMs(_m.bpm));
    final header = beat < 0
        ? '${widget.register.title.toUpperCase()} · COUNT-IN'
        : resting
        ? '${widget.register.title.toUpperCase()} · REST AFTER TONE ${i + 1}'
        : '${widget.register.title.toUpperCase()} · TONE ${i + 1} OF ${_notes.length}';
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
                          header,
                          key: const Key('long-tones-header'),
                          style: Seventh.label,
                        ),
                        const SizedBox(height: 2),
                        const Text('Long Tones', style: Seventh.screenTitle),
                      ],
                    ),
                  ),
                  Text(
                    '${_m.bpm} bpm',
                    style: Seventh.mono.copyWith(color: Seventh.body),
                  ),
                  IconButton(
                    key: const Key('long-tones-stop'),
                    tooltip: 'Stop',
                    color: Seventh.muted,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ScrollingStaff(events: _events, beat: beat, range: _range),
              const SizedBox(height: 16),
              if (beat < 0) ...[
                const Text('GET READY', style: Seventh.label),
                const SizedBox(height: 8),
                BeatCounts(counts: 4, beat: beat + 4),
              ] else if (resting) ...[
                const Text('REST', style: Seventh.label),
                const SizedBox(height: 8),
                BeatCounts(
                  counts: LongTonesRules.beatsRest,
                  beat: into - LongTonesRules.beatsHeld,
                ),
                const SizedBox(height: 16),
                Text(
                  '${noteName(_notes[i]).toUpperCase()} · JUST PLAYED',
                  style: Seventh.label,
                ),
              ] else ...[
                const Text('PITCH', style: Seventh.label),
                const SizedBox(height: 8),
                SizedBox(
                  height: 160,
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _Trace(_readings[i], toneMs(_m.bpm)),
                  ),
                ),
                const SizedBox(height: 12),
                BeatCounts(beat: into),
              ],
              const SizedBox(height: 16),
              if (beat >= 0) _metrics(measured),
            ],
          ),
        ),
      ),
    );
  }
}

String _signed(double c) {
  final r = c.round();
  return r > 0
      ? '+$r'
      : r < 0
      ? '−${-r}'
      : '0';
}

/// Steadiness, in tune and lipping for a tone (or a set).
Widget _metrics(ToneResult t) {
  Widget m(String key, String v, String label) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Seventh.card,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            v,
            key: Key('metric-$key'),
            style: Seventh.mono.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: Seventh.text,
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: Seventh.small.copyWith(fontSize: 11)),
        ],
      ),
    ),
  );
  return IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        m(
          'steady',
          t.steadiness == null ? '–' : '±${t.steadiness!.round()} ¢',
          'Steadiness',
        ),
        const SizedBox(width: 8),
        m(
          'tune',
          t.inTune == null ? '–' : '${_signed(t.inTune!)} ¢',
          'In tune',
        ),
        const SizedBox(width: 8),
        m(
          'lip',
          t.mostLipped == null ? '–' : '${t.mostLipped!.abs().round()} ¢',
          'Lipping',
        ),
      ],
    ),
  );
}

/// A tone's pitch over its 8 counts: ±25 cents, a line a count.
class _Trace extends CustomPainter {
  final List<ToneReading> readings;
  final int toneMs;
  _Trace(this.readings, this.toneMs);

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(14),
    );
    canvas.drawRRect(box, Paint()..color = Seventh.card);
    final grid = Paint()
      ..color = Seventh.line
      ..strokeWidth = 1;
    for (var i = 1; i < LongTonesRules.beatsHeld; i++) {
      final x = size.width * i / LongTonesRules.beatsHeld;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    double yOf(double c) =>
        size.height / 2 - c.clamp(-25.0, 25.0) / 25 * (size.height / 2 - 8);
    canvas.drawLine(
      Offset(0, yOf(0)),
      Offset(size.width, yOf(0)),
      Paint()
        ..color = Seventh.inTune.withValues(alpha: .5)
        ..strokeWidth = 1.5,
    );
    final line = Paint()
      ..color = Seventh.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round;
    Path? path;
    Offset? last;
    for (final r in readings) {
      final c = r.cents;
      if (c == null || c.abs() > LongTonesRules.notTheNoteCents) {
        if (path != null) canvas.drawPath(path, line);
        path = null;
        continue;
      }
      final p = Offset(size.width * r.ms / toneMs, yOf(c));
      path == null
          ? path = (Path()..moveTo(p.dx, p.dy))
          : path.lineTo(p.dx, p.dy);
      last = p;
    }
    if (path != null) canvas.drawPath(path, line);
    if (last != null) {
      canvas.drawCircle(last, 5, Paint()..color = Seventh.accent);
    }
  }

  @override
  bool shouldRepaint(_Trace old) => true;
}

/// The set, scored: the total, each note's tuning and wander, and the
/// standouts. Kept, it's posted for the leaderboard.
class LongTonesDoneScreen extends StatefulWidget {
  final LongTonesRegister register;
  final int bpm;
  final List<Map<String, Object?>> log;
  final LongTonesKeep keep;

  /// Posts the set with its score (null: not kept).
  final Future<PostedRound?> Function(int score)? post;

  const LongTonesDoneScreen({
    super.key,
    required this.register,
    required this.bpm,
    required this.log,
    required this.keep,
    this.post,
  });

  @override
  State<LongTonesDoneScreen> createState() => _LongTonesDoneScreenState();
}

class _LongTonesDoneScreenState extends State<LongTonesDoneScreen> {
  late final _scored = scoreLongTonesLog(widget.log, widget.bpm);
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
      final p = await widget.post!(_scored.score);
      if (mounted) setState(() => _posted = p);
    } on ApiException catch (e) {
      if (mounted) setState(() => _postError = e.message);
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  String? get _online {
    if (widget.post == null) return widget.keep.note;
    if (_posting) return 'Posting to the leaderboard…';
    if (_postError != null) return "Not posted: $_postError";
    final p = _posted;
    if (p == null) return null;
    final w = p.week, a = p.all;
    return [
      if (w != null) '${_ordinal(w.rank)} this week',
      if (a != null) '${_ordinal(a.rank)} all time',
    ].join(' · ');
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

  @override
  Widget build(BuildContext context) {
    final tones = _scored.tones;
    double? mean(Iterable<double?> xs) {
      final v = xs.whereType<double>().toList();
      return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
    }

    final set = ToneResult(
      midi: 0,
      held: 0,
      steadiness: mean(tones.map((t) => t.steadiness)),
      inTune: mean(tones.map((t) => t.inTune)),
      mostLipped: mean(tones.map((t) => t.mostLipped?.abs())),
    );
    ToneResult? pick(double? Function(ToneResult) f, {bool most = true}) {
      ToneResult? best;
      for (final t in tones) {
        final v = f(t);
        if (v == null) continue;
        final b = best == null ? null : f(best);
        if (b == null || (most ? v > b : v < b)) best = t;
      }
      return best;
    }

    final steadiest = pick((t) => t.steadiness, most: false);
    final furthest = pick((t) => t.inTune?.abs());
    final lipped = pick((t) => t.mostLipped?.abs());
    final online = _online;
    final r = widget.register;
    return Scaffold(
      backgroundColor: Seventh.ground,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text(
              '${r.title.toUpperCase()} · ${noteName(r.topMidi).toUpperCase()} DOWN TO '
              '${noteName(r.bottomMidi).toUpperCase()} · ${widget.bpm} BPM',
              style: Seventh.label,
            ),
            const SizedBox(height: 4),
            const Text('Long Tones', style: Seventh.screenTitle),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${_scored.score}',
                  key: const Key('long-tones-score'),
                  style: Seventh.mono.copyWith(
                    fontSize: 40,
                    fontWeight: FontWeight.w600,
                    color: Seventh.text,
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('of ${tones.length * 100}', style: Seventh.small),
                ),
              ],
            ),
            if (online != null && online.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                online,
                key: const Key('long-tones-online'),
                style: Seventh.small.copyWith(
                  color: widget.post == null ? Seventh.close : Seventh.body,
                ),
              ),
            ],
            const SizedBox(height: 14),
            _metrics(set),
            const SizedBox(height: 18),
            Row(
              children: [
                const Expanded(child: Text('EACH NOTE', style: Seventh.label)),
                Text(
                  'dot = average · bar = wander',
                  style: Seventh.small.copyWith(fontSize: 11),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Semantics(
              label: [
                for (final t in tones)
                  '${noteName(t.midi)} ${t.inTune == null ? 'not heard' : '${_signed(t.inTune!)} cents'}, ${t.points} points',
              ].join('; '),
              child: SizedBox(
                height: 230,
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _EachNote(tones),
                ),
              ),
            ),
            const SizedBox(height: 14),
            _card([
              if (steadiest != null)
                _standout(
                  'Steadiest',
                  steadiest,
                  '±${steadiest.steadiness!.round()}¢',
                ),
              if (furthest != null)
                _standout(
                  'Furthest off',
                  furthest,
                  '${_signed(furthest.inTune!)}¢',
                ),
              if (lipped != null)
                _standout(
                  'Most lipped',
                  lipped,
                  '${lipped.mostLipped!.abs().round()}¢',
                ),
            ]),
            const SizedBox(height: 18),
            FilledButton(
              key: const Key('long-tones-done'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(Seventh.buttonHeight),
                backgroundColor: Seventh.accent,
                foregroundColor: Seventh.onAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Seventh.buttonRadius),
                ),
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text(
                'Done',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _standout(String what, ToneResult t, String v) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    child: Row(
      children: [
        Expanded(child: Text(what, style: Seventh.bodyText)),
        Text(
          '${noteName(t.midi)} · $v',
          style: Seventh.mono.copyWith(color: Seventh.text),
        ),
      ],
    ),
  );
}

/// Each note of the set: a dot at its average tuning (green within 10¢,
/// amber within 25¢), a bar as tall as it wandered.
class _EachNote extends CustomPainter {
  final List<ToneResult> tones;
  _EachNote(this.tones);

  @override
  void paint(Canvas canvas, Size size) {
    const labelH = 22.0;
    final h = size.height - labelH;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width, h),
        const Radius.circular(14),
      ),
      Paint()..color = Seventh.card,
    );
    double yOf(double c) => h / 2 - c.clamp(-25.0, 25.0) / 25 * (h / 2 - 8);
    canvas.drawLine(
      Offset(0, yOf(0)),
      Offset(size.width, yOf(0)),
      Paint()
        ..color = Seventh.line
        ..strokeWidth = 1,
    );
    final col = size.width / tones.length;
    for (final (i, t) in tones.indexed) {
      final cx = col * i + col / 2;
      final tp = TextPainter(
        text: TextSpan(
          text: noteName(t.midi),
          style: Seventh.small.copyWith(fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(cx - tp.width / 2, h + 6));
      final c = t.inTune;
      if (c == null) continue;
      final w = t.steadiness ?? 0;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(cx - 3, yOf(c + w), cx + 3, yOf(c - w)),
          const Radius.circular(3),
        ),
        Paint()..color = Seventh.faint,
      );
      canvas.drawCircle(
        Offset(cx, yOf(c)),
        5,
        Paint()
          ..color = c.abs() < 10
              ? Seventh.inTune
              : c.abs() < 25
              ? Seventh.close
              : Seventh.off,
      );
    }
  }

  @override
  bool shouldRepaint(_EachNote old) => old.tones != tones;
}
