import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'account.dart';
import 'gliss_take.dart' show CalFrame;
import 'pod_info.dart';
import 'seventh_api.dart';
import 'slide_calibration.dart';
import 'staff_note.dart';
import 'take_style.dart' show noteName;
import 'target_practice.dart';
import 'tone_metrics.dart' show Settle;
import 'ui/seventh.dart';

/// Where Target Practice's slide, pitch and tilt come from.
class TargetInput {
  final Stream<CalFrame> frames;
  final SlideCalibration cal;

  /// Which way is down for the pod with the latest frame (mg).
  final ValueListenable<List<double>?>? gravity;

  /// Turns the mic on when the pod doesn't hear the notes.
  final Future<void> Function()? ensureMic;

  const TargetInput({
    required this.frames,
    required this.cal,
    this.gravity,
    this.ensureMic,
  });
}

/// Why Target Practice can't be shot, or why it won't be kept.
String? targetCantShoot(PodInfo? pod) {
  if (pod == null) {
    return 'Connect a pod: a shot is where the slide lands, and the reset '
        'between shots needs it.';
  }
  if (!pod.tilt) {
    return "Update the pod's firmware (0.6.9): the reset between shots needs "
        'it to feel the horn lowered and raised.';
  }
  return null;
}

String? targetKeepNote(Account? account) => account == null || !account.signedIn
    ? "Signed out: the result is shown, not kept."
    : null;

/// "F3–D3 · D♭3–B2", "B♭1".
String targetNotes(TargetRange r) => [
  for (final (top, bottom) in r.runs)
    top == bottom ? noteName(top) : '${noteName(top)}–${noteName(bottom)}',
].join(' · ');

String? targetNeeds(TargetRange r) => switch (r.needs) {
  Tubing.f => 'needs the F trigger',
  Tubing.both => 'needs both triggers',
  _ => null,
};

/// "+3 mm long · −6¢".
String shotLabel(Shot s) {
  final mm = s.mm.round(), c = s.cents.round();
  final slide = mm == 0
      ? 'on the mark'
      : '${mm > 0 ? '+' : '−'}${mm.abs()} mm ${mm > 0 ? 'long' : 'short'}';
  final pitch = c == 0 ? '0¢' : '${c > 0 ? '+' : '−'}${c.abs()}¢';
  return '$slide · $pitch';
}

/// The ranges: pick one and shoot. Any range can be shot; each shows its
/// tightest group so far.
class TargetLevelsScreen extends StatefulWidget {
  final TargetInput input;
  final Account? account;
  final PodInfo? Function() pod;
  final Horn horn;

  /// Each range's tightest group so far (mm), by game.
  final Map<String, double> best;
  final VoidCallback? onRoundPlayed;

  /// The notes' order (swappable for tests).
  final math.Random? rng;

  const TargetLevelsScreen({
    super.key,
    required this.input,
    required this.pod,
    this.account,
    this.horn = Horn.tenor,
    this.best = const {},
    this.onRoundPlayed,
    this.rng,
  });

  @override
  State<TargetLevelsScreen> createState() => _TargetLevelsScreenState();
}

class _TargetLevelsScreenState extends State<TargetLevelsScreen> {
  TargetRange _picked = TargetRange.m18;
  late final Map<String, double> _best = {...widget.best};
  late final math.Random _rng = widget.rng ?? math.Random();

  Future<void> _shoot() async {
    final range = _picked;
    final pod = widget.pod();
    final started = DateTime.now();
    final round = await Navigator.of(context).push<TargetRound>(
      MaterialPageRoute(
        builder: (_) => TargetShootScreen(
          input: widget.input,
          range: range,
          notes: pickNotes(range, _rng),
        ),
      ),
    );
    if (round == null || !mounted) return;
    widget.onRoundPlayed?.call();
    final g = round.group;
    if (g != null && g < (_best[range.game] ?? double.infinity)) {
      setState(() => _best[range.game] = g);
    }
    final a = widget.account;
    final kept = targetKeepNote(a) == null && pod != null;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TargetDoneScreen(
          round: round,
          keepNote: targetKeepNote(a),
          post: kept
              ? (score) => a!.postTraining(
                  range.game,
                  TargetRules.version,
                  round.log,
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
    final cant = targetCantShoot(widget.pod());
    final keep = targetKeepNote(widget.account);
    final can = cant == null && _picked.playableOn(widget.horn);
    return Scaffold(
      backgroundColor: Seventh.ground,
      appBar: AppBar(
        backgroundColor: Seventh.ground,
        foregroundColor: Seventh.text,
        title: const Text('Target Practice', style: Seventh.screenTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 14),
            child: Text(
              'Pick a range. The closer the target, the closer the notes sit '
              'to F3. No clock: only where you land counts.',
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
                for (final (i, r) in TargetRange.values.indexed)
                  _row(r, first: i == 0),
              ],
            ),
          ),
          for (final note in [?cant, ?keep]) ...[
            const SizedBox(height: 12),
            Text(note, style: Seventh.small.copyWith(color: Seventh.close)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('target-shoot'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(Seventh.buttonHeight),
              backgroundColor: Seventh.accent,
              foregroundColor: Seventh.onAccent,
              disabledBackgroundColor: Seventh.raised,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Seventh.buttonRadius),
              ),
            ),
            onPressed: can ? _shoot : null,
            child: Text(
              'Shoot ${_picked.distance}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(TargetRange r, {required bool first}) {
    final picked = r == _picked;
    final can = r.playableOn(widget.horn);
    final g = _best[r.game];
    final sub = [?r.side, ?targetNeeds(r)].join(' · ');
    return Semantics(
      selected: picked,
      button: true,
      enabled: can,
      child: InkWell(
        key: Key('target-${r.name}'),
        onTap: can ? () => setState(() => _picked = r) : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: picked ? const Color(0xFF1B2530) : null,
            border: first
                ? null
                : const Border(top: BorderSide(color: Seventh.line)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                child: Text(
                  r.distance,
                  style: Seventh.mono.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: picked ? Seventh.accentSoft : Seventh.text,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      targetNotes(r),
                      style: Seventh.heading.copyWith(
                        fontSize: 15,
                        color: can ? Seventh.text : Seventh.muted,
                      ),
                    ),
                    if (sub.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(sub, style: Seventh.small),
                    ],
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    g == null ? '–' : '${g.round()} mm',
                    style: Seventh.mono.copyWith(
                      fontWeight: FontWeight.w600,
                      color: Seventh.text,
                    ),
                  ),
                  Text(
                    g == null ? 'not shot' : 'best group',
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

/// Where the round is.
enum TargetPhase { aim, reset }

/// A round: for each note, play it, settle and hold still; the shot lands
/// where it settled. Between shots, the reset: shake out the slide (out
/// past 5th and back), lower the horn, raise it. Pops with the round once
/// the last shot lands; stopped early, with nothing.
class TargetShootScreen extends StatefulWidget {
  final TargetInput input;
  final TargetRange range;
  final List<int> notes;
  final int Function()? clock;

  const TargetShootScreen({
    super.key,
    required this.input,
    required this.range,
    required this.notes,
    this.clock,
  });

  @override
  State<TargetShootScreen> createState() => _TargetShootScreenState();
}

class _TargetShootScreenState extends State<TargetShootScreen> {
  late final List<List<Shot>> _shots = [for (final _ in widget.notes) []];
  final _settle = Settle(holdMs: 500, mmTolerance: 2, centsTolerance: 8);
  final _tilt = TiltTracker();
  ResetTracker? _reset;
  StreamSubscription<CalFrame>? _sub;
  final _epoch = DateTime.now();
  int _note = 0;
  bool _sounding = false;

  TargetPhase get _phase =>
      _reset == null ? TargetPhase.aim : TargetPhase.reset;

  @override
  void initState() {
    super.initState();
    widget.input.ensureMic?.call();
    _sub = widget.input.frames.listen(_frame);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  int get _midi => widget.notes[_note];

  void _frame(CalFrame f) {
    final ms = widget.clock?.call() ?? f.t.difference(_epoch).inMilliseconds;
    final freq = f.freq;
    final target = 440.0 * math.pow(2, (_midi - 69) / 12);
    final cents = freq == null || freq <= 0
        ? null
        : 1200 * math.log(freq / target) / math.ln2;
    final isNote = cents != null && cents.abs() <= TargetRules.notTheNoteCents;
    _tilt.feed(widget.input.gravity?.value, playing: isNote);
    final reset = _reset;
    if (reset != null) {
      reset.feed(
        semis: f.mm == null ? null : widget.input.cal.semitonesFromMm(f.mm!),
        tiltDeg: _tilt.tiltDeg,
      );
      if (reset.done) {
        _reset = null;
        _settle.reset();
        // A note's 5 done: on to the next.
        if (_shots[_note].length == TargetRules.shots) _note++;
      }
      setState(() {});
      return;
    }
    final mm = f.mm;
    final was = _sounding;
    _sounding = isNote && mm != null;
    if (mm == null) return;
    _settle.add(ms, mm, isNote ? cents : null);
    final at = _settle.settled;
    if (at == null) {
      if (was != _sounding) setState(() {});
      return;
    }
    final off = mmOff(widget.input.cal, _midi, at.$1);
    if (off == null) {
      // No position gives the note anywhere near: not a shot.
      _settle.reset();
      return;
    }
    _shots[_note].add((mm: off, cents: at.$2));
    if (_shots[_note].length == TargetRules.shots) {
      if (_note == widget.notes.length - 1) {
        Navigator.of(context).pop(
          TargetRound(widget.range, [
            for (final (i, m) in widget.notes.indexed) (m, _shots[i]),
          ]),
        );
        _sub?.cancel();
        return;
      }
    }
    _reset = ResetTracker();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final shots = _shots[_note];
    final last = _phase == TargetPhase.reset ? _shots[_note].last : null;
    final shotNo = _phase == TargetPhase.reset
        ? _shots[_note].length
        : shots.length + 1;
    final soFar = _shots
        .expand((s) => s)
        .fold<int>(0, (s, x) => s + TargetRules.points(x.mm, x.cents));
    final r = widget.range;
    return Scaffold(
      backgroundColor: Seventh.ground,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${r.distance.toUpperCase()} · NOTE ${_note + 1} OF '
                        '${widget.notes.length} · SHOT $shotNo OF ${TargetRules.shots}',
                        key: const Key('target-header'),
                        style: Seventh.label,
                      ),
                      const SizedBox(height: 2),
                      const Text('Target Practice', style: Seventh.screenTitle),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('target-stop'),
                  tooltip: 'Stop',
                  color: Seventh.muted,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_phase == TargetPhase.reset)
              _resetPanel(last!)
            else
              _aimPanel(shots),
            const SizedBox(height: 14),
            _ends(_shots[_note]),
            const SizedBox(height: 10),
            Text(
              'Round so far $soFar',
              key: const Key('target-so-far'),
              style: Seventh.small,
            ),
          ],
        ),
      ),
    );
  }

  Widget _aimPanel(List<Shot> shots) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Center(
        child: Semantics(
          label: 'Play ${noteName(_midi)}',
          child: StaffNote(_midi, space: 12),
        ),
      ),
      const SizedBox(height: 12),
      Center(child: TargetFace(shots: shots, size: 280)),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Seventh.card,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _sounding ? 'Settling' : 'Play it, settle, and hold still',
              key: const Key('target-prompt'),
              style: Seventh.heading.copyWith(fontSize: 15),
            ),
            const SizedBox(height: 2),
            Text(
              _sounding
                  ? 'Hold still. Slide and pitch show once the note '
                        'settles.'
                  : 'No clock.',
              style: Seventh.small,
            ),
          ],
        ),
      ),
    ],
  );

  Widget _resetPanel(Shot last) {
    final step = _reset!.step;
    Widget row(ResetStep s, String title, String sub) {
      final done = step.index > s.index;
      final now = step == s;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? Seventh.inTuneBg : null,
                border: done
                    ? null
                    : Border.all(
                        color: now ? Seventh.accent : Seventh.line,
                        width: now ? 2 : 1,
                      ),
              ),
              child: done
                  ? const Icon(Icons.check, size: 16, color: Seventh.inTune)
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    key: Key('reset-${s.name}${now ? '-now' : ''}'),
                    style: Seventh.heading.copyWith(
                      fontSize: 15,
                      color: s.index > step.index
                          ? Seventh.muted
                          : Seventh.text,
                    ),
                  ),
                  Text(sub, style: Seventh.small),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            TargetFace(shots: _shots[_note], size: 132, latest: true),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    TargetRules.ring(last.mm, last.cents),
                    key: const Key('target-ring'),
                    style: Seventh.mono.copyWith(
                      fontSize: 36,
                      fontWeight: FontWeight.w600,
                      color: Seventh.text,
                    ),
                  ),
                  Text(
                    'Shot ${_shots[_note].length} of ${TargetRules.shots} · '
                    '${noteName(_midi)}',
                    style: Seventh.small,
                  ),
                  Text(
                    shotLabel(last),
                    key: const Key('target-shot'),
                    style: Seventh.mono.copyWith(color: Seventh.body),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Text('BEFORE THE NEXT SHOT', style: Seventh.label),
        const SizedBox(height: 4),
        row(ResetStep.shake, 'Shake out the slide', 'Out past 5th and back'),
        row(ResetStep.lower, 'Lower the horn', 'The pod feels it tip down'),
        row(ResetStep.raise, 'Raise the horn', 'The next shot starts then'),
        const SizedBox(height: 6),
        const Text(
          'No clock. Take the time you need: the reset is part of the shot.',
          style: Seventh.small,
        ),
      ],
    );
  }

  /// This note's 5 shots as rings: X, 10 … 6, – for a miss.
  Widget _ends(List<Shot> shots) => Row(
    children: [
      for (var i = 0; i < TargetRules.shots; i++) ...[
        if (i > 0) const SizedBox(width: 6),
        _chip(i < shots.length ? shots[i] : null),
      ],
      const Spacer(),
      Text(
        '${shots.fold<int>(0, (s, x) => s + TargetRules.points(x.mm, x.cents))}',
        style: Seventh.mono.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: Seventh.text,
        ),
      ),
      const SizedBox(width: 6),
      const Text('this note', style: Seventh.small),
    ],
  );
}

Widget _chip(Shot? s) {
  final ring = s == null ? null : TargetRules.ring(s.mm, s.cents);
  final p = s == null ? 0 : TargetRules.points(s.mm, s.cents);
  final (bg, fg) = s == null
      ? (null, Seventh.muted)
      : p >= 10
      ? (Seventh.inTuneBg, Seventh.inTune)
      : p == 9
      ? (Seventh.closeBg, Seventh.close)
      : (Seventh.raised, Seventh.body);
  return Container(
    width: 30,
    height: 30,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: bg,
      border: s == null ? Border.all(color: Seventh.line) : null,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      ring ?? '',
      style: Seventh.mono.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: fg,
      ),
    ),
  );
}

/// The target: rings out to 40 (mm across, cents up and down), the
/// note's shots on it.
class TargetFace extends StatelessWidget {
  final List<Shot> shots;
  final double size;

  /// Mark the latest shot.
  final bool latest;

  const TargetFace({
    super.key,
    required this.shots,
    this.size = 280,
    this.latest = false,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    label: shots.isEmpty
        ? 'Target, no shots yet'
        : 'Target: ${[for (final s in shots) TargetRules.ring(s.mm, s.cents)].join(', ')}',
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _FacePainter(shots, latest)),
    ),
  );
}

class _FacePainter extends CustomPainter {
  final List<Shot> shots;
  final bool latest;
  _FacePainter(this.shots, this.latest);

  // Fills and edges, out to in: 6, 7, 8 grey; 9 amber (the Live screen's
  // close); 10 green (its in tune); X.
  static const _rings = [
    (Color(0xFF1B1E24), Color(0xFF2C313A)),
    (Color(0xFF20242B), Color(0xFF2C313A)),
    (Color(0xFF262B33), Color(0xFF3A404A)),
    (Color(0xFF3A2E1A), Color(0xFF5A4A2E)),
    (Color(0xFF1E3A24), Color(0xFF3F6B47)),
    (Color(0xFF2B5233), Color(0xFF8FD694)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final scale = size.width / 2 / TargetRules.rings.last;
    final radii = TargetRules.rings.reversed.toList();
    for (var i = 0; i < radii.length; i++) {
      final (fill, edge) = _rings[i];
      canvas.drawCircle(c, radii[i] * scale, Paint()..color = fill);
      canvas.drawCircle(
        c,
        radii[i] * scale,
        Paint()
          ..color = edge
          ..style = PaintingStyle.stroke,
      );
    }
    for (final (i, s) in shots.indexed) {
      final last = latest && i == shots.length - 1;
      final p =
          c +
          Offset(
            s.mm.clamp(-44.0, 44.0) * scale,
            -s.cents.clamp(-44.0, 44.0) * scale,
          );
      canvas.drawCircle(p, last ? 6 : 5, Paint()..color = Seventh.ground);
      canvas.drawCircle(
        p,
        last ? 5 : 4,
        Paint()..color = last ? Seventh.inTune : Seventh.text,
      );
    }
  }

  @override
  bool shouldRepaint(_FacePainter old) => true;
}

/// The round: its score, how tightly each note grouped, and every shot's
/// ring. Kept, it's posted for the range's leaderboard.
class TargetDoneScreen extends StatefulWidget {
  final TargetRound round;
  final String? keepNote;
  final Future<PostedRound?> Function(int score)? post;

  const TargetDoneScreen({
    super.key,
    required this.round,
    this.keepNote,
    this.post,
  });

  @override
  State<TargetDoneScreen> createState() => _TargetDoneScreenState();
}

class _TargetDoneScreenState extends State<TargetDoneScreen> {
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
    final g = r.group;
    final online = _online;
    return Scaffold(
      backgroundColor: Seventh.ground,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text(
              '${r.range.distance.toUpperCase()} · ${TargetRules.notes} NOTES · '
              '${TargetRules.shots} SHOTS EACH',
              style: Seventh.label,
            ),
            const SizedBox(height: 4),
            const Text('Target Practice', style: Seventh.screenTitle),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${r.score}',
                  key: const Key('target-score'),
                  style: Seventh.mono.copyWith(
                    fontSize: 40,
                    fontWeight: FontWeight.w600,
                    color: Seventh.text,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'of ${TargetRules.notes * TargetRules.shots * 10} · '
                      '${r.xs} X',
                      style: Seventh.small,
                    ),
                  ),
                ),
                if (g != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${g.round()} mm',
                        key: const Key('target-group'),
                        style: Seventh.mono.copyWith(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: Seventh.text,
                        ),
                      ),
                      const Text('group', style: Seventh.small),
                    ],
                  ),
              ],
            ),
            if (online != null && online.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                online,
                key: const Key('target-online'),
                style: Seventh.small.copyWith(
                  color: widget.post == null ? Seventh.close : Seventh.body,
                ),
              ),
            ],
            const SizedBox(height: 16),
            for (final (midi, shots) in r.notes) ...[
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: Seventh.card,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    TargetFace(shots: shots, size: 96),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            noteName(midi),
                            style: Seventh.heading.copyWith(fontSize: 16),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              for (final (i, s) in shots.indexed) ...[
                                if (i > 0) const SizedBox(width: 4),
                                _chip(s),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (TargetRound.groupOf(shots) case final ng?)
                            Text(
                              'Group ${ng.round()} mm',
                              style: Seventh.small,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('target-done'),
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
}
