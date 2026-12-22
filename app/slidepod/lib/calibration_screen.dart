import 'dart:async';

import 'package:flutter/material.dart';

import 'gliss_take.dart';
import 'position_colors.dart';
import 'slide_calibration.dart';
import 'staff_note.dart';
import 'trombone_chart.dart';
import 'ui/seventh.dart';

/// Guided slide calibration: which horn, a line of instructions, then a
/// note on each of the 2nd, 3rd and 4th partials (open), glissed in and
/// out until 1st–5th fill (6th and 7th if reached), then Next partial,
/// then a summary. The horn
/// chosen comes back with the calibration. Made for a player who won't
/// read: few words, and what they'd do anyway is what works.
///
/// Pops with the new [SlideCalibration] when finished, or null if
/// abandoned, so the old calibration stays until a new one is complete.
class CalibrationScreen extends StatefulWidget {
  /// ToF readings with the pitch heard at the time.
  final Stream<CalFrame> frames;

  /// Told which partial is being asked for (null when none): mock mode
  /// plays it.
  final ValueChanged<int?>? onListeningFor;

  /// Told the horn chosen, with each partial asked for: mock mode plays
  /// it.
  final ValueChanged<Horn>? onHorn;

  /// The compact pod pill, rebuilt as the screen updates (null: none).
  final WidgetBuilder? pod;

  /// The horn picked to start with (the current one).
  final Horn horn;

  const CalibrationScreen({
    super.key,
    this.horn = Horn.tenor,
    required this.frames,
    this.onListeningFor,
    this.onHorn,
    this.pod,
  });

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

// The design system's colours, under this screen's old names.
const _ground = Seventh.ground;
const _card = Seventh.card;
const _chip = Seventh.raised;
const _text = Seventh.text;
const _muted = Seventh.muted;
const _accent = Seventh.accent;
const _good = Seventh.inTune;
const _warn = Seventh.close;

/// The note to play on [partial], in 1st.
String _note(int partial, Horn horn) =>
    TromboneChart.noteName(horn.midiAt(partial, 1)).replaceFirst('b', '♭');

class _CalibrationScreenState extends State<CalibrationScreen> {
  static const _partials = SlideCalibration.glissPartials;

  /// 0 = which horn, 1 = instructions, 2–4 = a note each, 5 = done.
  int _step = 0;
  late Horn _horn = widget.horn;
  GlissTake? _take;
  late SlideCalibration _staged = SlideCalibration(horn: _horn);

  static const _firstGliss = 2;
  static final _done = _firstGliss + _partials.length;
  StreamSubscription<CalFrame>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.frames.listen(_onFrame);
  }

  @override
  void dispose() {
    _sub?.cancel();
    widget.onListeningFor?.call(null);
    super.dispose();
  }

  void _onFrame(CalFrame f) {
    final take = _take;
    // Done: held as it is until Next partial (or Start over).
    if (take == null || !mounted || take.done) return;
    take.feed(f);
    setState(() {});
  }

  /// This note's done: keep it, on to the next (or the summary).
  void _next() {
    final take = _take;
    if (take == null || !take.requiredFull) return;
    _staged.addGliss(take.partial, take.fitSamples, take.closedMm!);
    _goTo(_step + 1);
  }

  void _goTo(int step) {
    setState(() {
      if (step < _firstGliss) _staged = SlideCalibration(horn: _horn);
      _step = step;
      _take = step >= _firstGliss && step < _done
          ? GlissTake(
              _partials[step - _firstGliss],
              horn: _horn,
              // The notes already done place the slide: a wrong note in
              // 1st can then be told from this one further out.
              slideAt: _staged.calibrated ? _staged.semitonesFromMm : null,
            )
          : null;
    });
    widget.onHorn?.call(_horn);
    widget.onListeningFor?.call(_take?.partial);
  }

  @override
  Widget build(BuildContext context) {
    final Widget page = switch (_step) {
      0 => _HornPage(
        horn: _horn,
        onChanged: (h) => setState(() => _horn = h),
        onNext: () => _goTo(1),
        onClose: () => Navigator.pop(context),
      ),
      1 => _Intro(
        horn: _horn,
        onStart: () => _goTo(_firstGliss),
        onClose: () => _goTo(0),
      ),
      final s when s == _done => _Done(
        onFinish: () => Navigator.pop(context, _staged),
        onRedo: () => _goTo(1),
      ),
      _ => _GlissPage(
        pod: widget.pod?.call(context),
        index: _step - _firstGliss + 1,
        horn: _horn,
        take: _take!,
        onBack: () => _goTo(1),
        onRestart: () => setState(() => _take!.restart()),
        onSkip: _staged.calibrated ? () => _goTo(_step + 1) : null,
        onNext: _next,
      ),
    };
    return Scaffold(
      backgroundColor: _ground,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: page,
        ),
      ),
    );
  }
}

// ── Shared pieces ───────────────────────────────────────────────────────

/// A page laid out to fill the screen, with [Spacer]s between its parts;
/// shorter than [tall] (landscape, or large text) it scrolls instead, with
/// fixed gaps.
class _Fit extends StatelessWidget {
  final double tall;
  final Widget Function(Widget Function() space) builder;
  const _Fit({required this.tall, required this.builder});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final text = MediaQuery.textScalerOf(context).scale(16) / 16;
      if (c.maxHeight >= tall * text) return builder(Spacer.new);
      return SingleChildScrollView(
        child: builder(() => const SizedBox(height: 24)),
      );
    },
  );
}

String _ordinal(int p) => switch (p) {
  1 => '1st',
  2 => '2nd',
  3 => '3rd',
  _ => '${p}th',
};

class _PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  const _PrimaryButton(this.label, this.onPressed);

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton(onPressed: onPressed, child: Text(label)),
  );
}

// ── 0 · Which horn ──────────────────────────────────────────────────────

class _HornPage extends StatelessWidget {
  final Horn horn;
  final ValueChanged<Horn> onChanged;
  final VoidCallback onNext, onClose;
  const _HornPage({
    required this.horn,
    required this.onChanged,
    required this.onNext,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconButton(
          onPressed: onClose,
          icon: const Icon(Icons.close, color: _text),
          tooltip: 'Close',
          padding: EdgeInsets.zero,
          alignment: Alignment.centerLeft,
        ),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 12),
                const Text(
                  'Which trombone?',
                  style: TextStyle(
                    fontFamily: Seventh.titleFont,
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    color: _text,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 20),
                RadioGroup<Horn>(
                  groupValue: horn,
                  onChanged: (h) {
                    if (h != null) onChanged(h);
                  },
                  child: Column(
                    children: [
                      for (final h in Horn.values)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Material(
                            color: h == horn ? _chip : _card,
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(Seventh.cardRadius),
                              side: BorderSide(
                                color: h == horn ? _accent : Colors.transparent,
                              ),
                            ),
                            child: RadioListTile<Horn>(
                              value: h,
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(Seventh.cardRadius),
                              ),
                              title: Text(
                                h.label,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: _text,
                                ),
                              ),
                              subtitle: Text(
                                h.detail,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: _muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        _PrimaryButton('Next', onNext),
      ],
    );
  }
}

// ── 1 · Instructions ────────────────────────────────────────────────────

class _Intro extends StatelessWidget {
  final Horn horn;
  final VoidCallback onStart, onClose;
  const _Intro({required this.horn, required this.onStart, required this.onClose});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconButton(
          onPressed: onClose,
          icon: const Icon(Icons.arrow_back, color: _text),
          tooltip: 'Back',
          padding: EdgeInsets.zero,
          alignment: Alignment.centerLeft,
        ),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 12),
                const Text(
                  'Calibrate your slide',
                  style: TextStyle(
                    fontFamily: Seventh.titleFont,
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    color: _text,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Play the note. Move the slide to fill every box.'
                  '${horn.hasValves ? ' Trigger up.' : ''}',
                  style: const TextStyle(fontSize: 18, height: 1.4, color: _text),
                ),
                const SizedBox(height: 40),
                const _BoxesDemo(),
              ],
            ),
          ),
        ),
        _PrimaryButton('Start', onStart),
        const SizedBox(height: 10),
        const Center(
          child: Text(
            'Turns the microphone on',
            style: TextStyle(fontSize: 13, color: _muted),
          ),
        ),
      ],
    );
  }
}

/// What the next screen will do, on a loop: the marker slides in and out
/// four times, and each box fills a quarter every time it's crossed.
class _BoxesDemo extends StatefulWidget {
  const _BoxesDemo();

  @override
  State<_BoxesDemo> createState() => _BoxesDemoState();
}

class _BoxesDemoState extends State<_BoxesDemo>
    with SingleTickerProviderStateMixin {
  static const _legs = 4;

  // Three seconds a leg (2 semitones/s, under GlissTake.fastPace: copying
  // it fills the boxes), then three seconds to see them full.
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000 * (_legs + 1)),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) {
      final legs = _c.value * (_legs + 1);
      if (legs >= _legs) {
        return const _Boxes(fill: [1, 1, 1, 1, 1, 1, 1], done: true);
      }
      final done = legs.floor(), along = legs - done;
      final out = done.isEven; // 1st → 7th, else back in
      final semis = 6 * (out ? along : 1 - along);
      return _Boxes(
        marker: semis,
        fill: [
          for (var p = 1; p <= 7; p++)
            (done + ((out ? semis >= p - 1 : semis <= p - 1) ? 1 : 0)) /
                _legs,
        ],
      );
    },
  );
}

// ── 2 · A note ──────────────────────────────────────────────────────────

class _GlissPage extends StatelessWidget {
  final Widget? pod;
  final int index; // 1–3
  final Horn horn;
  final GlissTake take;
  final VoidCallback onBack, onRestart, onNext;
  final VoidCallback? onSkip;

  const _GlissPage({
    this.pod,
    required this.index,
    required this.horn,
    required this.take,
    required this.onBack,
    required this.onRestart,
    required this.onSkip,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final total = SlideCalibration.glissPartials.length;
    final note = _note(take.partial, horn);
    final (String cue, Color cueColor) = take.requiredFull
        ? ('Got it!', _good)
        : take.sensorStuck
        ? ("Pod can't see the slide", _warn)
        : take.wrongNote
        ? ('Wrong note: play $note', _warn)
        : !take.started || take.lost
        ? ('Start in 1st', _accent)
        : take.tooFast
        ? ('Slower', _warn)
        : ('Fill the boxes', _text);
    // The note where the slide is: it falls as the slide goes out.
    final semis = take.semis;
    final at = take.started && !take.lost && semis != null
        ? GlissTake.boxOf(semis)
        : 1;
    final midi = horn.midiAt(take.partial, at);
    final required = [
      for (var p = 1; p <= GlissTake.requiredBoxes; p++)
        if (take.boxFill(p) >= 1) p,
    ].length;

    return _Fit(
      tall: 640,
      builder: (space) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Close, which step, and the pod.
        Row(
          children: [
            IconButton(
              onPressed: onBack,
              icon: const Icon(Icons.close, color: _text, size: 22),
              tooltip: 'Back to instructions',
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text('CALIBRATION · STEP $index OF $total',
                  style: Seventh.label),
            ),
            ?pod,
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (var i = 1; i <= total; i++) ...[
              if (i > 1) const SizedBox(width: 6),
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: i < index || (i == index && take.requiredFull)
                        ? _good
                        : i == index
                        ? _accent
                        : Seventh.line,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ],
          ],
        ),
        space(),
        Text(
          '${_ordinal(take.partial)} partial',
          style: const TextStyle(
            fontFamily: Seventh.titleFont,
            fontSize: 30,
            fontWeight: FontWeight.w700,
            letterSpacing: -1,
            color: _text,
          ),
        ),
        const SizedBox(height: 4),
        // The staff first (players know the note by sight, not "F3"),
        // its name beside it.
        SizedBox(
          height: 130,
          child: Row(
            children: [
              Expanded(
                flex: 7,
                child: FittedBox(
                  fit: BoxFit.contain,
                  alignment: Alignment.centerLeft,
                  child: StaffNote(midi, space: 12, color: _text),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    TromboneChart.noteName(midi).replaceFirst('b', '♭'),
                    style: const TextStyle(
                      fontFamily: Seventh.titleFont,
                      fontFamilyFallback: Seventh.fallback,
                      fontSize: 44,
                      fontWeight: FontWeight.w700,
                      color: _text,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Glide to 5th and back. Breathe when you need to.'
          '${horn.hasValves ? ' Trigger up.' : ''}',
          style: Seventh.bodyText,
        ),
        const SizedBox(height: 10),
        Text(
          cue,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w600,
            color: cueColor,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
          decoration: BoxDecoration(
            gradient: Seventh.heroGradient,
            border: Border.all(color: Seventh.heroLine),
            borderRadius: BorderRadius.circular(Seventh.cardRadius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$required of ${GlissTake.requiredBoxes} required',
                style: Seventh.heading.copyWith(color: Seventh.mint),
              ),
              _Boxes(
                fill: [for (var p = 1; p <= 7; p++) take.boxFill(p)],
                marker: take.semis,
                done: take.done,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const Text('Stop at 5th if you like: 6th and 7th are optional.',
            style: Seventh.small),
        space(),
        _PrimaryButton(
          index == total ? 'Finish calibration' : 'Next partial',
          take.requiredFull ? onNext : null,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: onRestart,
                child: const Text('Start over'),
              ),
            ),
            if (onSkip != null) ...[
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 52,
                  child: TextButton(
                    onPressed: onSkip,
                    style: TextButton.styleFrom(foregroundColor: _muted),
                    child: const Text('Skip', style: TextStyle(fontSize: 16)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
      ),
    );
  }
}

/// The seven position boxes, 1st–7th, each filling from the bottom in its
/// position's colour, with a marker over where the slide is. 6th and 7th
/// are fainter: they count if reached, and aren't needed.
class _Boxes extends StatelessWidget {
  final List<double> fill; // 0–1 each, 1st–7th
  final double? marker; // semitones out
  final bool done;
  const _Boxes({required this.fill, this.marker, this.done = false});

  static const _gap = 6.0, _marker = 44.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final w = (c.maxWidth - _gap * 6) / 7;
      final m = marker;
      return Column(
        children: [
          // The marker: where the slide is now.
          SizedBox(
            height: _marker,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (m != null)
                  Positioned(
                    top: -_marker / 4,
                    left: ((m.clamp(-0.5, 6.5) + 0.5) * (w + _gap) -
                            _gap / 2 -
                            _marker / 2)
                        .clamp(0.0, c.maxWidth - _marker),
                    // Read out as the box it's over; the label only changes
                    // at a box boundary, so that's when it's announced.
                    child: Semantics(
                      liveRegion: true,
                      label: 'Slide at ${_ordinal(GlissTake.boxOf(m))}',
                      child: const ExcludeSemantics(
                        child: Icon(
                          Icons.arrow_drop_down,
                          size: _marker,
                          color: _text,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Row(
            children: [
              for (var p = 1; p <= 7; p++) ...[
                if (p > 1) const SizedBox(width: _gap),
                _Box(
                  p: p,
                  width: w,
                  fill: fill[p - 1],
                  optional: p > GlissTake.requiredBoxes,
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (var p = 1; p <= 7; p++) ...[
                if (p > 1) const SizedBox(width: _gap),
                SizedBox(
                  width: w,
                  child: ExcludeSemantics(
                    child: Text(
                      '$p',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: p > GlissTake.requiredBoxes ? _muted : _text,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 40,
            child: done
                ? const Icon(Icons.check_circle, color: _good, size: 40)
                : null,
          ),
        ],
      );
    },
  );
}

class _Box extends StatelessWidget {
  final int p;
  final double width, fill;
  final bool optional;
  const _Box({
    required this.p,
    required this.width,
    required this.fill,
    required this.optional,
  });

  @override
  Widget build(BuildContext context) {
    final colour = PositionColors.screen[p - 1];
    return Semantics(
      label: '${_ordinal(p)} position${optional ? ', if you can reach' : ''}',
      value: fill >= 1 ? 'Full' : '${(fill * 100).round()}%',
      child: Container(
        width: width,
        height: 72,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(8),
          // 6th and 7th: a dashed edge, drawn below.
          border: optional
              ? null
              : Border.all(color: colour.withValues(alpha: 0.9), width: 2),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (optional)
              CustomPaint(painter: _Dashed(colour.withValues(alpha: 0.7))),
            Align(
              alignment: Alignment.bottomCenter,
              child: FractionallySizedBox(
                heightFactor: fill.clamp(0.0, 1.0),
                widthFactor: 1,
                child: ColoredBox(
                  color: colour.withValues(alpha: optional ? 0.6 : 1),
                ),
              ),
            ),
            // Full: a check, so it reads as done whatever the colour.
            if (fill >= 1)
              const Center(
                child: Icon(Icons.check_rounded, color: _ground, size: 30),
              ),
          ],
        ),
      ),
    );
  }
}

// ── 3 · Done ────────────────────────────────────────────────────────────

class _Done extends StatelessWidget {
  final VoidCallback onFinish, onRedo;
  const _Done({required this.onFinish, required this.onRedo});

  @override
  Widget build(BuildContext context) {
    return _Fit(
      tall: 380,
      builder: (space) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        space(),
        Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(
            color: Seventh.inTuneBg,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.check, color: _good, size: 32),
        ),
        const SizedBox(height: 20),
        const Text(
          'Slide calibrated',
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w700,
            color: _text,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Saved. Redo it if you change horns or move the pod.',
          style: TextStyle(fontSize: 16, height: 1.5, color: _muted),
        ),
        space(),
        _PrimaryButton('Start playing', onFinish),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: TextButton(
            onPressed: onRedo,
            style: TextButton.styleFrom(foregroundColor: _text),
            child: const Text(
              'Redo calibration',
              style: TextStyle(fontSize: 15),
            ),
          ),
        ),
      ],
      ),
    );
  }
}

/// A dashed rounded edge: the boxes you needn't reach.
class _Dashed extends CustomPainter {
  final Color color;
  _Dashed(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(1), const Radius.circular(8)));
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashed old) => old.color != color;
}
