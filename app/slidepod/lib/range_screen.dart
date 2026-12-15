import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart';
import 'gliss_take.dart' show CalFrame;
import 'horn.dart';
import 'long_tones_screen.dart' show LongTonesInput;
import 'metronome.dart';
import 'range_expansion.dart';
import 'scrolling_staff.dart';
import 'seventh_api.dart';
import 'staff_note.dart' show StaffRange, Clef;
import 'take_style.dart' show noteName;
import 'tone_metrics.dart' show SlideSteady;
import 'ui/seventh.dart';

/// Why a round would or wouldn't be kept: signed in, with a pod (lipping
/// needs its slide reading).
String? rangeKeepNote(Account? account) {
  if (account == null || !account.signedIn) {
    return "Signed out: the result is shown, not kept.";
  }
  if (account.podInUse?.call() == null) {
    return 'Connect a pod to keep the result: lipping needs its slide '
        'reading.';
  }
  return null;
}

/// "B♭4 to C5", "G♭5 and up", "B♭2 down to E2".
String rangeSpan(RangeLevel l) => l == RangeLevel.outerSpace
    ? '${noteName(l.firstMidi)} and up'
    : l.climbing
    ? '${noteName(l.firstMidi)} to ${noteName(l.lastMidi)}'
    : '${noteName(l.firstMidi)} down to ${noteName(l.lastMidi)}';

/// What a level's Start button says.
String rangeGo(RangeLevel l) => switch (l) {
  RangeLevel.testFlight => 'Take the test flight',
  RangeLevel.outerSpace => 'Climb to outer space',
  RangeLevel.abyss => 'Dive into the abyss',
  _ =>
    l.climbing
        ? 'Climb the ${l.title.toLowerCase()}'
        : 'Dive into the ${l.title.toLowerCase()} zone',
};

/// What a level needs, if anything: "F trigger".
String? rangeNeeds(RangeLevel l) => switch (l.needs) {
  Tubing.f => 'F trigger',
  Tubing.both => 'Both triggers',
  _ => null,
};

/// Range Expansion's levels: climbing above sea level, diving below. Any
/// level can be played (training has nothing to unlock); the first not
/// yet cleared climbing is picked to start.
class RangeLevelsScreen extends StatefulWidget {
  final LongTonesInput input;
  final Account? account;
  final Horn horn;

  /// Each level's furthest round so far (new notes reached), by game.
  final Map<String, int> best;

  /// Called when a round is played to the end (kept or not).
  final VoidCallback? onRoundPlayed;

  final SharedPreferences? prefs;
  final void Function({required bool accent})? click;

  const RangeLevelsScreen({
    super.key,
    required this.input,
    this.account,
    this.horn = Horn.tenor,
    this.best = const {},
    this.onRoundPlayed,
    this.prefs,
    this.click,
  });

  @override
  State<RangeLevelsScreen> createState() => _RangeLevelsScreenState();
}

class _RangeLevelsScreenState extends State<RangeLevelsScreen> {
  late RangeLevel _picked = RangeLevel.climbs.firstWhere(
    (l) => (widget.best[l.game] ?? 0) < l.targets.length,
    orElse: () => RangeLevel.outerSpace,
  );
  late final Map<String, int> _best = {...widget.best};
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

  Future<void> _play(RangeLevel level) async {
    final m = _metronome;
    if (m == null || !level.playableOn(widget.horn)) return;
    var next = level;
    for (;;) {
      final log = await Navigator.of(context).push<List<Map<String, Object?>>>(
        MaterialPageRoute(
          builder: (_) => RangePlayScreen(
            input: widget.input,
            level: next,
            metronome: m,
            click: widget.click,
          ),
        ),
      );
      if (log == null || !mounted) return;
      widget.onRoundPlayed?.call();
      final round = scoreRangeLog(next, log);
      final before = _best[next.game];
      if (round.found > (before ?? -1)) _best[next.game] = round.found;
      setState(() {});
      final a = widget.account;
      final kept = rangeKeepNote(a) == null;
      final pod = a?.podInUse?.call();
      final onward = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => RangeEndScreen(
            round: round,
            before: before,
            horn: widget.horn,
            keepNote: rangeKeepNote(a),
            post: kept
                ? (score) => a!.postTraining(
                    next.game,
                    RangeRules.version,
                    log,
                    score,
                    pod: pod!,
                  )
                : null,
          ),
        ),
      );
      if (onward != true || !mounted) return;
      next = next.next!;
      setState(() => _picked = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final note = rangeKeepNote(widget.account);
    final m = _metronome;
    return Scaffold(
      backgroundColor: Seventh.ground,
      appBar: AppBar(
        backgroundColor: Seventh.ground,
        foregroundColor: Seventh.text,
        title: const Text('Range Expansion', style: Seventh.screenTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 14),
            child: Text(
              'Climb like an airplane, dive like a submarine. Each step: '
              'the octave, the new note, the octave again, slurred. The '
              "round ends at the first note you can't reach.",
              style: Seventh.bodyText,
            ),
          ),
          _levels(RangeLevel.climbs.reversed),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(child: Divider(color: Seventh.accentSoft)),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    'SEA LEVEL',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.1,
                      color: Seventh.accentSoft,
                    ),
                  ),
                ),
                Expanded(child: Divider(color: Seventh.accentSoft)),
              ],
            ),
          ),
          _levels(RangeLevel.dives),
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
                  key: const Key('range-click'),
                  activeThumbColor: Seventh.ground,
                  activeTrackColor: Seventh.accent,
                  title: const Text('Click', style: Seventh.heading),
                  subtitle: const Text(
                    '60 bpm. The beat is always shown.',
                    style: Seventh.small,
                  ),
                  value: m.clickOn,
                  onChanged: m.setClickOn,
                ),
              ),
            ),
          ],
          if (note != null) ...[
            const SizedBox(height: 14),
            Text(
              note,
              key: const Key('range-keep'),
              style: Seventh.small.copyWith(color: Seventh.close),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('range-start'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(Seventh.buttonHeight),
              backgroundColor: Seventh.accent,
              foregroundColor: Seventh.onAccent,
              disabledBackgroundColor: Seventh.raised,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Seventh.buttonRadius),
              ),
            ),
            onPressed: m != null && _picked.playableOn(widget.horn)
                ? () => _play(_picked)
                : null,
            child: Text(
              rangeGo(_picked),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _levels(Iterable<RangeLevel> levels) => Container(
    decoration: BoxDecoration(
      color: Seventh.card,
      borderRadius: BorderRadius.circular(Seventh.cardRadius),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [for (final (i, l) in levels.indexed) _row(l, first: i == 0)],
    ),
  );

  Widget _row(RangeLevel l, {required bool first}) {
    final picked = l == _picked;
    final can = l.playableOn(widget.horn);
    final found = _best[l.game];
    final (best, label) = found == null || found == 0
        ? ('–', 'not reached')
        : found >= l.targets.length
        ? (noteName(l.targets.last), 'cleared')
        : (noteName(l.targets[found - 1]), l.climbing ? 'highest' : 'lowest');
    final needs = rangeNeeds(l);
    return Semantics(
      selected: picked,
      button: true,
      enabled: can,
      child: InkWell(
        key: Key('range-${l.name}'),
        onTap: can ? () => setState(() => _picked = l) : null,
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
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: Seventh.raised,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  l.climbing ? Icons.arrow_upward : Icons.arrow_downward,
                  size: 18,
                  color: can ? Seventh.body : Seventh.faint,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.title,
                      style: Seventh.heading.copyWith(
                        fontSize: 15,
                        color: can ? Seventh.text : Seventh.muted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        rangeSpan(l),
                        if (l == RangeLevel.testFlight) 'from B♭2',
                        ?needs,
                      ].join(' · '),
                      style: Seventh.small,
                    ),
                  ],
                ),
              ),
              if (!can)
                SeventhTag(needs ?? '')
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      best,
                      style: Seventh.mono.copyWith(
                        fontWeight: FontWeight.w600,
                        color: Seventh.text,
                      ),
                    ),
                    Text(label, style: Seventh.small.copyWith(fontSize: 11)),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A round being played: a bar's count-in, then step after step, the
/// music scrolling past. Each note that ends is checked: one not reached
/// ends the round. Pops with the round's log (every note played, through
/// the one not reached); stopped early, with nothing.
class RangePlayScreen extends StatefulWidget {
  final LongTonesInput input;
  final RangeLevel level;
  final Metronome metronome;
  final void Function({required bool accent})? click;
  final int Function()? clock;

  const RangePlayScreen({
    super.key,
    required this.input,
    required this.level,
    required this.metronome,
    this.click,
    this.clock,
  });

  @override
  State<RangePlayScreen> createState() => _RangePlayScreenState();
}

class _RangePlayScreenState extends State<RangePlayScreen>
    with SingleTickerProviderStateMixin {
  static const _step = RangeRules.beatsStep, _note = RangeRules.beatsNote;
  late final Ticker _ticker;
  late final List<int> _notes = widget.level.notes;
  late final List<List<ToneReading>> _readings = [for (final _ in _notes) []];
  final _slide = SlideSteady();
  late final List<StaffEvent> _events = [
    for (final (k, t) in widget.level.targets.indexed) ...[
      for (final (j, m) in widget.level.step(t).indexed)
        StaffEvent.note(
          m,
          (k * _step + j * _note).toDouble(),
          _note.toDouble(),
          slurToNext: j < 2,
        ),
      StaffEvent.rest(k * _step + 3.0 * _note, RangeRules.beatsRest.toDouble()),
    ],
  ];
  // Room above for the slurs.
  late final StaffRange _range = () {
    final r = StaffRange.of(_notes, [Clef.bass]);
    return StaffRange(r.top + 3, r.bottom);
  }();
  StreamSubscription<CalFrame>? _sub;
  ClickPlayer? _player;
  final _epoch = DateTime.now();
  final _results = <RangeNote>[];
  bool _done = false;

  Metronome get _m => widget.metronome;
  int get _now =>
      widget.clock?.call() ?? DateTime.now().difference(_epoch).inMilliseconds;

  @override
  void initState() {
    super.initState();
    widget.input.ensureMic?.call();
    _m.setBpm(RangeRules.bpm);
    _m.click =
        widget.click ??
        ({required bool accent}) =>
            (_player ??= ClickPlayer()).click(accent: accent);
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

  /// The note sounding at [beat] (null: count-in or rest), and how far in.
  (int, double)? _at(double beat) {
    if (beat < 0) return null;
    final k = beat ~/ _step;
    final into = beat - k * _step;
    final j = into ~/ _note;
    if (k >= widget.level.targets.length || j > 2) return null;
    return (k * 3 + j, into - j * _note);
  }

  void _tick() {
    if (_done) return;
    _m.tick(_now);
    final beat = _m.beat;
    // Each note whose 2 beats are over, in order.
    while (_results.length < _notes.length) {
      final n = _results.length;
      final end = (n ~/ 3) * _step + (n % 3 + 1) * _note;
      if (beat < end) break;
      final rounded = readLongTonesLog(
        longTonesLog([(_notes[n], _readings[n])]),
      ).single.$2;
      final r = measureRangeNote(_notes[n], rounded);
      _results.add(r);
      if (!r.reached || _results.length == _notes.length) {
        _finish();
        return;
      }
    }
    setState(() {});
  }

  void _finish() {
    _done = true;
    Navigator.of(context).pop(
      longTonesLog([
        for (var i = 0; i < _results.length; i++) (_notes[i], _readings[i]),
      ]),
    );
  }

  void _frame(CalFrame f) {
    if (_done || !_m.running) return;
    final now = widget.clock == null
        ? f.t.difference(_epoch).inMilliseconds
        : _now;
    final beat = _m.beatAt(now);
    // Lipping only from a steady slide reading (see SlideSteady).
    final steady = _slide.add(
      now,
      f.mm == null ? null : widget.input.cal.semitonesFromMm(f.mm!),
    );
    final at = _at(beat);
    if (at == null) return;
    final (n, into) = at;
    if (n < _results.length) return; // already scored
    final midi = _notes[n];
    final freq = f.freq;
    final target = 440.0 * math.pow(2, (midi - 69) / 12);
    final cents = freq == null || freq <= 0
        ? null
        : 1200 * math.log(freq / target) / math.ln2;
    final lip = f.mm == null || freq == null || !steady
        ? null
        : widget.input.cal.lipCents(f.mm!, freq)?.$2;
    final ms = (into * _m.msPerBeat).round();
    final r = _readings[n];
    if (r.isNotEmpty && ms < r.last.ms) return;
    r.add((ms: ms, cents: cents, lip: lip, level: null));
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.level;
    final beat = _m.beat;
    final at = _at(beat);
    final k = beat < 0 ? 0 : math.min(beat ~/ _step, l.targets.length - 1);
    final into = beat < 0 ? beat : beat - k * _step;
    final n = at?.$1;
    final live = n == null ? null : measureRangeNote(_notes[n], _readings[n]);
    final doing = l.climbing ? 'CLIMBING' : 'DIVING';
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
                          '${l.title.toUpperCase()} · $doing',
                          style: Seventh.label,
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Range Expansion',
                          style: Seventh.screenTitle,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${RangeRules.bpm} bpm',
                    style: Seventh.mono.copyWith(color: Seventh.body),
                  ),
                  IconButton(
                    key: const Key('range-stop'),
                    tooltip: 'Stop',
                    color: Seventh.muted,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              RangeScene(
                level: l,
                step: k,
                progress: beat < 0 ? 0 : (into / _step).clamp(0.0, 1.0),
                reached: _results.length ~/ 3,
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
                    events: _events,
                    beat: beat,
                    range: _range,
                    background: Seventh.card,
                  ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: beat < 0
                          ? BeatCounts(counts: 4, beat: beat + 4)
                          : BeatCounts(counts: _step, beat: into),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (live != null) _noteMetrics(live),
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

Widget _noteMetrics(RangeNote n) {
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
            key: Key('range-metric-$key'),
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
          'tune',
          n.inTune == null ? '–' : '${_signed(n.inTune!)} ¢',
          'In tune',
        ),
        const SizedBox(width: 8),
        m(
          'steady',
          n.steadiness == null ? '–' : '±${n.steadiness!.round()} ¢',
          'Steadiness',
        ),
        const SizedBox(width: 8),
        m(
          'lip',
          n.mostLipped == null ? '–' : '${n.mostLipped!.abs().round()} ¢',
          'Lipping',
        ),
      ],
    ),
  );
}

/// The level as a journey: sky and a plane climbing, or water and a
/// submarine diving, along the level's new notes.
class RangeScene extends StatelessWidget {
  final RangeLevel level;

  /// The step now (0-based) and how far through it (0–1).
  final int step;
  final double progress;

  /// Steps whose new note was reached.
  final int reached;

  const RangeScene({
    super.key,
    required this.level,
    required this.step,
    this.progress = 0,
    this.reached = 0,
  });

  @override
  Widget build(BuildContext context) {
    final t = level.targets;
    return Semantics(
      label:
          '${level.title}: step ${step + 1} of ${t.length}, '
          '${noteName(t[step])}',
      child: Container(
        height: 168,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16)),
        child: CustomPaint(
          size: Size.infinite,
          painter: _ScenePainter(level, step, progress, reached),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    level.title.toUpperCase(),
                    style: Seventh.label.copyWith(color: Seventh.accentSoft),
                  ),
                ),
                Text(
                  '${step + 1} of ${t.length}',
                  key: const Key('range-step'),
                  style: Seventh.mono.copyWith(
                    fontSize: 12,
                    color: Seventh.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  final RangeLevel level;
  final int step, reached;
  final double progress;
  _ScenePainter(this.level, this.step, this.progress, this.reached);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final climb = level.climbing;
    // Bands: the sky darkening upward, the sea darkening downward.
    final bands = climb
        ? const [Color(0xFF0B1424), Color(0xFF0F1C33), Color(0xFF142744)]
        : const [Color(0xFF0E2A3A), Color(0xFF0A1E2C), Color(0xFF06121C)];
    for (var i = 0; i < 3; i++) {
      canvas.drawRect(
        Rect.fromLTWH(0, h * i / 3, w, h / 3),
        Paint()..color = bands[i],
      );
    }
    if (climb) {
      final cloud = Paint()..color = const Color(0xFF1E3557);
      for (final r in [
        Rect.fromLTWH(18, h - 40, 70, 18),
        Rect.fromLTWH(34, h - 50, 38, 20),
        Rect.fromLTWH(w - 122, h - 30, 84, 16),
        Rect.fromLTWH(w - 102, h - 40, 40, 18),
      ]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(r, Radius.circular(r.height / 2)),
          cloud,
        );
      }
    } else {
      final bubble = Paint()
        ..color = const Color(0x5590CAF9)
        ..style = PaintingStyle.stroke;
      for (final (x, y, r) in [
        (0.2, 0.3, 3.0),
        (0.7, 0.2, 2.0),
        (0.85, 0.6, 2.5),
      ]) {
        canvas.drawCircle(Offset(w * x, h * y), r, bubble);
      }
    }

    // The path through the level's new notes.
    final n = level.targets.length;
    Offset pt(double i) {
      final f = n == 1 ? 0.5 : i / (n - 1);
      final x = 50 + f * (w - 100);
      final y = climb ? h - 40 - f * (h - 90) : 50 + f * (h - 90);
      return Offset(x, y);
    }

    final done = Paint()
      ..color = Seventh.accentSoft
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final ahead = Paint()
      ..color = Seventh.accentSoft.withValues(alpha: .5)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final now = step + progress;
    final at = pt(math.min(now, n - 1.0));
    canvas.drawLine(pt(0), at, done);
    // Ahead: dashed.
    final end = pt(n - 1.0);
    final len = (end - at).distance;
    if (len > 1) {
      final dir = (end - at) / len;
      for (var d = 0.0; d < len; d += 10) {
        canvas.drawLine(at + dir * d, at + dir * math.min(d + 4, len), ahead);
      }
    }
    for (var i = 0; i < n; i++) {
      final p = pt(i.toDouble());
      if (i < reached) {
        canvas.drawCircle(p, 4, Paint()..color = Seventh.inTune);
      } else if (i == n - 1) {
        canvas.drawCircle(
          p,
          8,
          Paint()
            ..color = Seventh.muted
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }
    // Labels: the first, the one now, the last.
    void label(int i, Color c) {
      final tp = TextPainter(
        text: TextSpan(
          text: noteName(level.targets[i]),
          style: Seventh.mono.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: c,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final p = pt(i.toDouble());
      tp.paint(canvas, Offset(p.dx - tp.width / 2, p.dy + 10));
    }

    label(0, reached > 0 ? Seventh.inTune : Seventh.muted);
    if (n > 1) label(n - 1, reached >= n ? Seventh.inTune : Seventh.muted);
    if (step > 0 && step < n - 1) label(step, Seventh.text);

    // The plane or the submarine, pointing along the path.
    final dir = pt(math.min(now + 0.01, n - 1.0)) - at;
    final angle = n == 1 || dir.distance < 0.001
        ? (climb ? -0.5 : 0.5)
        : math.atan2(dir.dy, dir.dx);
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(angle);
    final body = Paint()..color = Seventh.accent;
    if (climb) {
      canvas.drawPath(
        Path()
          ..moveTo(-18, 0)
          ..lineTo(14, -3)
          ..quadraticBezierTo(20, 0, 14, 3)
          ..close(),
        body,
      );
      canvas.drawPath(
        Path()
          ..moveTo(-2, -1)
          ..lineTo(-10, -14)
          ..lineTo(-5, -14)
          ..lineTo(6, -1)
          ..close(),
        body,
      );
      canvas.drawPath(
        Path()
          ..moveTo(-2, 1)
          ..lineTo(-10, 14)
          ..lineTo(-5, 14)
          ..lineTo(6, 1)
          ..close(),
        body,
      );
      canvas.drawPath(
        Path()
          ..moveTo(-17, 0)
          ..lineTo(-22, -7)
          ..lineTo(-19, -7)
          ..lineTo(-12, -1)
          ..close(),
        body,
      );
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: 34, height: 12),
          const Radius.circular(6),
        ),
        body,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-6, -11, 10, 6),
          const Radius.circular(2),
        ),
        body,
      );
      canvas.drawLine(
        const Offset(-1, -11),
        const Offset(-1, -16),
        Paint()
          ..color = Seventh.accent
          ..strokeWidth = 2,
      );
      canvas.drawCircle(const Offset(8, 0), 2, Paint()..color = bands[0]);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.step != step ||
      old.progress != progress ||
      old.reached != reached ||
      old.level != level;
}

/// A round over: cleared or where it ran out, each new note's tuning,
/// steadiness and lipping, the score (posted, if kept), and onward to the
/// next level when cleared. Pops true for "Keep climbing/diving".
class RangeEndScreen extends StatefulWidget {
  final RangeRound round;

  /// The level's furthest before this round (new notes reached; null: never
  /// played).
  final int? before;
  final Horn horn;
  final String? keepNote;
  final Future<PostedRound?> Function(int score)? post;

  const RangeEndScreen({
    super.key,
    required this.round,
    this.before,
    this.horn = Horn.tenor,
    this.keepNote,
    this.post,
  });

  @override
  State<RangeEndScreen> createState() => _RangeEndScreenState();
}

class _RangeEndScreenState extends State<RangeEndScreen> {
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
    final l = r.level;
    final climb = l.climbing;
    final reach = r.reach;
    final best = reach != null && r.found > (widget.before ?? 0);
    final next = l.next;
    final onward = r.cleared && next != null && next.playableOn(widget.horn);
    final online = _online;
    Color tuneColor(double c) => c.abs() < 10
        ? Seventh.inTune
        : c.abs() < 25
        ? Seventh.close
        : Seventh.off;
    final heading = r.cleared
        ? 'CLEARED'
        : climb
        ? 'LANDED'
        : 'SURFACED';
    return Scaffold(
      backgroundColor: Seventh.ground,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text('${l.title.toUpperCase()} · $heading', style: Seventh.label),
            const SizedBox(height: 4),
            const Text('Range Expansion', style: Seventh.screenTitle),
            const SizedBox(height: 14),
            RangeScene(
              level: l,
              step: math.max(0, math.min(r.found, l.targets.length) - 1),
              progress: r.cleared ? 1 : 0,
              reached: r.found,
            ),
            const SizedBox(height: 14),
            Text(
              heading,
              key: const Key('range-result'),
              style: Seventh.label.copyWith(
                color: r.cleared ? Seventh.inTune : Seventh.close,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              reach == null
                  ? 'No new note this time'
                  : climb
                  ? 'Up to ${noteName(reach)}'
                  : 'Down to ${noteName(reach)}',
              style: Seventh.screenTitle,
            ),
            if (best)
              Text(
                climb ? 'Your highest yet' : 'Your lowest yet',
                key: const Key('range-best'),
                style: Seventh.small.copyWith(color: Seventh.inTune),
              ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${r.score}',
                  key: const Key('range-score'),
                  style: Seventh.mono.copyWith(
                    fontSize: 32,
                    fontWeight: FontWeight.w600,
                    color: Seventh.text,
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('points', style: Seventh.small),
                ),
              ],
            ),
            if (online != null && online.isNotEmpty)
              Text(
                online,
                key: const Key('range-online'),
                style: Seventh.small.copyWith(
                  color: widget.post == null ? Seventh.close : Seventh.body,
                ),
              ),
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(
                color: Seventh.card,
                borderRadius: BorderRadius.circular(Seventh.cardRadius),
              ),
              child: Column(
                children: [
                  _tableRow(const [
                    Text('NOTE', style: Seventh.label),
                    Text(
                      'IN TUNE',
                      style: Seventh.label,
                      textAlign: TextAlign.right,
                    ),
                    Text(
                      'STEADY',
                      style: Seventh.label,
                      textAlign: TextAlign.right,
                    ),
                    Text(
                      'LIPPED',
                      style: Seventh.label,
                      textAlign: TextAlign.right,
                    ),
                  ], first: true),
                  for (final t in r.targets)
                    _tableRow([
                      Text(
                        noteName(t.midi),
                        style: Seventh.mono.copyWith(color: Seventh.text),
                      ),
                      Text(
                        t.inTune == null ? '–' : '${_signed(t.inTune!)}¢',
                        textAlign: TextAlign.right,
                        style: Seventh.mono.copyWith(
                          fontWeight: FontWeight.w600,
                          color: t.inTune == null
                              ? Seventh.muted
                              : tuneColor(t.inTune!),
                        ),
                      ),
                      Text(
                        t.steadiness == null
                            ? '–'
                            : '±${t.steadiness!.round()}¢',
                        textAlign: TextAlign.right,
                        style: Seventh.mono.copyWith(color: Seventh.body),
                      ),
                      Text(
                        t.mostLipped == null
                            ? '–'
                            : '${t.mostLipped!.abs().round()}¢',
                        textAlign: TextAlign.right,
                        style: Seventh.mono.copyWith(color: Seventh.body),
                      ),
                    ]),
                ],
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Each step counts its octave notes too.',
              style: Seventh.small,
            ),
            const SizedBox(height: 18),
            if (onward)
              FilledButton(
                key: const Key('range-onward'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(64),
                  backgroundColor: Seventh.accent,
                  foregroundColor: Seventh.onAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Seventh.buttonRadius),
                  ),
                ),
                onPressed: () => Navigator.of(context).pop(true),
                child: Column(
                  children: [
                    Text(
                      climb ? 'Keep climbing' : 'Keep diving',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      [
                        '${next.title}, from ${noteName(next.firstMidi)}',
                        ?rangeNeeds(next),
                      ].join(' · '),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const Key('range-home'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(Seventh.buttonHeight),
                foregroundColor: Seventh.text,
                side: const BorderSide(color: Seventh.line),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Seventh.buttonRadius),
                ),
              ),
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(climb ? 'Land here' : 'Surface'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tableRow(List<Widget> cells, {bool first = false}) => Container(
    constraints: const BoxConstraints(minHeight: 40),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    decoration: BoxDecoration(
      border: first ? null : const Border(top: BorderSide(color: Seventh.line)),
    ),
    child: Row(
      children: [
        SizedBox(width: 56, child: cells[0]),
        for (final c in cells.skip(1)) Expanded(child: c),
      ],
    ),
  );
}
