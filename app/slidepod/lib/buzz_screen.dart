import 'dart:async';

import 'package:flutter/material.dart';

import 'buzz_game.dart';
import 'flash_card_screen.dart' show FlashGameSpec, ordinal, thousands;
import 'gliss_take.dart';
import 'high_scores.dart';
import 'lessons_screen.dart' show clefFor;
import 'live_view.dart' show PositionRail;
import 'reference_tone.dart';
import 'slide_calibration.dart';
import 'staff_note.dart';
import 'take_style.dart';
import 'ui/entry.dart';
import 'ui/seventh.dart';

/// The levels of Buzz it, play it: the open notes, the octave in 1st to
/// 4th, then two-note moves: neighbours, then bigger. Local scores only (no
/// leaderboard yet).
FlashGameSpec _buzzLevel(String id, int level, String name, String summary,
        {bool moves = false}) =>
    FlashGameSpec(
      id: id,
      title: 'Buzz it, play it',
      level: level,
      levelName: name,
      headline: name,
      summary: summary,
      firstStep: moves
          ? ('Two notes play.', 'Buzz them, then play them moving the slide.')
          : ('A note plays.', 'Buzz it on the mouthpiece, then play it.'),
      notes: true,
      deck: _noDeck,
    );

Never _noDeck() => throw UnsupportedError('Buzz it, play it has no deck');

final buzzLevels = [
  _buzzLevel('buzz_it', 1, 'Open notes', 'Three notes, all in 1st'),
  _buzzLevel('buzz_it_octave', 2, 'One octave', 'The octave in 1st to 4th'),
  _buzzLevel('buzz_it_moves', 3, 'Next door', 'Two notes, one position apart',
      moves: true),
  _buzzLevel('buzz_it_jumps', 4, 'Bigger moves', 'Two notes, across the slide',
      moves: true),
];
final altoBuzzLevels = [
  _buzzLevel('alto_buzz_it', 1, 'Open notes', 'Three notes, all in 1st'),
  _buzzLevel('alto_buzz_it_octave', 2, 'One octave', 'The octave in 1st to 4th'),
  _buzzLevel('alto_buzz_it_moves', 3, 'Next door', 'Two notes, one position apart',
      moves: true),
  _buzzLevel('alto_buzz_it_jumps', 4, 'Bigger moves', 'Two notes, across the slide',
      moves: true),
];

/// What a level deals: the open notes, the octave, or moves.
List<List<int>> buzzPool(Horn horn, FlashGameSpec l) {
  if (l.id.endsWith('_moves')) return buzzMoves(horn, big: false);
  if (l.id.endsWith('_jumps')) return buzzMoves(horn, big: true);
  return buzzSingles(buzzNotes(horn, octave: l.id.endsWith('_octave')));
}

/// A round of Buzz it, play it, then its score.
class BuzzScreen extends StatefulWidget {
  final Stream<CalFrame> frames;
  final SlideCalibration cal;
  final HighScores scores;
  final FlashGameSpec spec;

  /// The phone mic's pitch, always: the buzz is heard there.
  final Stream<double?>? micPitch;

  /// Turns the mic on and keeps it on (the pod hearing doesn't turn it
  /// off); call what it returns to let it go. Also wakes a mic paused by a
  /// tone playing.
  final Future<VoidCallback> Function()? holdMic;

  /// The level this one opens, and how to play it from the results.
  final FlashGameSpec? next;
  final ValueChanged<FlashGameSpec>? onPlay;
  final WidgetBuilder? pod;
  final BuzzRules rules;

  /// For tests: the clock (ms).
  final int Function()? clock;

  const BuzzScreen({
    super.key,
    required this.frames,
    required this.cal,
    required this.scores,
    required this.spec,
    this.micPitch,
    this.holdMic,
    this.next,
    this.onPlay,
    this.pod,
    this.rules = const BuzzRules(),
    this.clock,
  });

  @override
  State<BuzzScreen> createState() => _BuzzScreenState();
}

class _BuzzScreenState extends State<BuzzScreen> {
  late final BuzzRound _round = BuzzRound(
    horn: widget.cal.horn,
    pool: buzzPool(widget.cal.horn, widget.spec),
    rules: widget.rules,
    centre: (p, m) => widget.cal.expectedSemis(Spot(p), midi: m),
  );
  final _clock = Stopwatch()..start();
  final _tone = ReferenceTonePlayer();
  StreamSubscription<CalFrame>? _frameSub;
  StreamSubscription<double?>? _micSub;
  Timer? _tick;
  VoidCallback? _mic;

  double? _micFreq, _hornFreq, _semis;
  bool _hornIsPod = false;

  /// The mic isn't listened to until then (ms): a tone is playing.
  int _listenFrom = 0;
  int? _dealt;
  int? _bestBefore;
  bool _saved = false;

  int get _now => widget.clock?.call() ?? _clock.elapsedMilliseconds;
  Horn get _horn => widget.cal.horn;

  @override
  void initState() {
    super.initState();
    _frameSub = widget.frames.listen((f) {
      _semis = f.mm == null ? null : widget.cal.semitonesFromMm(f.mm!);
      _hornFreq = f.freq;
      _hornIsPod = f.freqT != null; // timed by the pod: its own pitch
      _update();
    });
    _micSub = widget.micPitch?.listen((f) => _micFreq = f);
    _tick = Timer.periodic(const Duration(milliseconds: 100), (_) => _update());
  }

  @override
  void dispose() {
    _frameSub?.cancel();
    _micSub?.cancel();
    _tick?.cancel();
    _tone.dispose();
    _mic?.call();
    super.dispose();
  }

  void _update() {
    if (_round.step == BuzzStep.idle) {
      if (mounted) setState(() {});
      return;
    }
    final was = _round.step;
    _round.update(_now,
        mic: _now >= _listenFrom ? _micFreq : null,
        horn: _hornFreq,
        hornIsPod: _hornIsPod,
        semis: _semis);
    if (_round.step == BuzzStep.buzz && _dealt != _round.done) _hear();
    if (_round.step == BuzzStep.done && was != BuzzStep.done) _save();
    if (mounted) setState(() {});
  }

  /// Plays the note (a move's two, one after the other), then wakes the
  /// mic (the tone took it away).
  Future<void> _hear() async {
    _dealt = _round.done;
    const toneMs = 1700, gapMs = 900;
    final notes = _round.notes;
    _listenFrom = _now + gapMs * (notes.length - 1) + toneMs;
    for (final (i, m) in notes.indexed) {
      if (i > 0) {
        await Future<void>.delayed(const Duration(milliseconds: gapMs));
        if (!mounted) return;
      }
      unawaited(_tone.play(m));
    }
    await Future<void>.delayed(const Duration(milliseconds: toneMs));
    if (!mounted) return;
    await _takeMic();
  }

  /// Takes a fresh hold on the mic (waking it after a tone) and lets the
  /// last go. Each hold is let go once: the swap happens after the await,
  /// so calls that overlap each release the one before; a hold that comes
  /// back after the screen closed is let go at once.
  Future<void> _takeMic() async {
    final h = await widget.holdMic?.call();
    if (!mounted) {
      h?.call();
      return;
    }
    final old = _mic;
    _mic = h;
    old?.call();
  }

  Future<void> _start() async {
    if (_mic == null) await _takeMic();
    if (!mounted) return;
    _bestBefore = widget.scores.best(widget.spec.id)?.score;
    _saved = false;
    _dealt = null;
    _round.start(_now);
    _update();
  }

  Future<void> _save() async {
    if (_saved) return;
    _saved = true;
    await widget.scores.submit(
        widget.spec.id,
        ScoreEntry(
            score: _round.score,
            at: DateTime.now(),
            detail: '${_round.done} ${_unit(_round.done)}'));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final step = _round.step;
    return Scaffold(
      backgroundColor: Seventh.ground,
      appBar: AppBar(
        backgroundColor: Seventh.ground,
        foregroundColor: Seventh.text,
        actions: [
          if (step != BuzzStep.idle)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Text(thousands(_round.score),
                    key: const Key('buzz-score'),
                    style: TakeStyle.mono.copyWith(
                        fontSize: 16, fontWeight: FontWeight.w600, color: Seventh.text)),
              ),
            ),
          if (widget.pod != null) widget.pod!(context),
          const SizedBox(width: 8),
        ],
      ),
      body: switch (step) {
        BuzzStep.idle => _intro(),
        BuzzStep.done => _results(),
        _ => _playing(),
      },
    );
  }

  bool get _moves => _round.moves;
  String _unit(int n) => _moves ? (n == 1 ? 'move' : 'moves') : (n == 1 ? 'note' : 'notes');

  Widget _intro() => ListView(
        padding: const EdgeInsets.fromLTRB(Seventh.gutter, 0, Seventh.gutter, 24),
        children: [
          Text('BUZZ IT, PLAY IT · LEVEL ${widget.spec.level}', style: Seventh.label),
          const SizedBox(height: 4),
          Text(widget.spec.levelName, style: Seventh.tabTitle),
          const SizedBox(height: 16),
          for (final (i, (head, text)) in (_moves
              ? const [
                  ('Hear them.', 'Two notes play, and show on the staff.'),
                  ('Buzz them.', 'On the mouthpiece alone: the first, then the '
                      'second. The phone listens.'),
                  ('Play them.', 'Mouthpiece in: play the first, move the slide, '
                      'play the second. Close counts.'),
                ]
              : const [
                  ('Hear it.', 'A note plays, and shows on the staff.'),
                  ('Buzz it.', 'Buzz it on the mouthpiece alone. The phone listens.'),
                  ('Play it.', 'Put the mouthpiece in and play it, in the position '
                      'shown. Close counts.'),
                ]).indexed) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _badge('${i + 1}', Seventh.accent, Seventh.onAccent),
                const SizedBox(width: 12),
                Expanded(
                  child: Text.rich(TextSpan(children: [
                    TextSpan(
                        text: '$head ',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: text),
                  ]),
                      style: const TextStyle(
                          fontSize: 15, height: 1.45, color: Seventh.body)),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Text('${widget.rules.notes} ${_unit(widget.rules.notes)}. No clock: take your time.',
              style: const TextStyle(fontSize: 13, color: Seventh.muted)),
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('buzz-start'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: _start,
            child: const Text('Start'),
          ),
        ],
      );

  Widget _badge(String text, Color bg, Color fg) => Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: bg),
        child: Text(text,
            style: TextStyle(
                fontFamily: Seventh.titleFont,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: fg)),
      );

  Widget _playing() {
    final r = _round;
    final buzzing = r.step == BuzzStep.buzz;
    return ListView(
      padding: const EdgeInsets.fromLTRB(Seventh.gutter, 0, Seventh.gutter, 24),
      children: [
        Text(
            'LEVEL ${widget.spec.level} · ${_moves ? 'MOVE' : 'NOTE'} ${(r.done + (r.step == BuzzStep.got ? 0 : 1)).clamp(1, widget.rules.notes)} '
            'OF ${widget.rules.notes}',
            style: Seventh.label),
        const SizedBox(height: 4),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(r.notes.map(noteName).join(' → '),
                key: const Key('buzz-note'), style: Seventh.tabTitle),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                  color: Seventh.card, borderRadius: BorderRadius.circular(20)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, m) in r.notes.indexed) ...[
                    if (i > 0)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: Text('→', style: TextStyle(fontSize: 14, color: Seventh.muted)),
                      ),
                    Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Seventh.position(r.positionOf(m)))),
                    const SizedBox(width: 7),
                    Text(
                        r.notes.length == 1
                            ? '${ordinal(r.positionOf(m))} position'
                            : ordinal(r.positionOf(m)),
                        key: i == 0 ? const Key('buzz-position') : null,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600, color: Seventh.text)),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        HeroCard(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _staff(),
              const SizedBox(height: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    backgroundColor: Seventh.raised,
                    foregroundColor: Seventh.text),
                onPressed: _hear,
                child: Text(_moves ? '♪ Hear them again' : '♪ Hear it again'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _stepTile('1', 'Buzz', 'Phone mic', now: buzzing, done: !buzzing)),
            const SizedBox(width: 8),
            Expanded(
                child: _stepTile('2', 'Horn', 'SlidePod',
                    now: !buzzing, done: r.step == BuzzStep.got)),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
              color: Seventh.card, borderRadius: BorderRadius.circular(Seventh.cardRadius)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: buzzing ? _buzzCard() : _hornCard(),
          ),
        ),
      ],
    );
  }

  /// The note on its staff; a move's two side by side, the one to buzz or
  /// play now in gold.
  Widget _staff() {
    final r = _round, clef = clefFor(_horn);
    if (r.notes.length == 1) {
      return Center(child: StaffNote(r.midi, clef: clef, color: Seventh.accent));
    }
    Color colour(int i) =>
        r.step == BuzzStep.got || i == r.index ? Seventh.accent : Seventh.muted;
    return Center(
      child: StaffNote(r.notes[0],
          clef: clef,
          noteColor: colour(0),
          then: (r.notes[1], colour(1))),
    );
  }

  Widget _stepTile(String n, String title, String sub,
      {required bool now, required bool done}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: now && !done ? Seventh.raised : Seventh.card,
        borderRadius: BorderRadius.circular(Seventh.buttonRadius),
        border: Border.all(color: now && !done ? Seventh.accent : Colors.transparent),
      ),
      child: Row(
        children: [
          done
              ? Container(
                  width: 26,
                  height: 26,
                  decoration: const BoxDecoration(
                      shape: BoxShape.circle, color: Seventh.inTuneBg),
                  child: const Icon(Icons.check, size: 15, color: Seventh.inTune))
              : _badge(n, now ? Seventh.accent : Seventh.line,
                  now ? Seventh.onAccent : Seventh.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600, color: Seventh.text)),
                Text(sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Seventh.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _head(IconData icon, String text) => Row(
        children: [
          Icon(icon, size: 24, color: Seventh.mint),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w600, color: Seventh.text)),
          ),
        ],
      );

  Widget _holdBar() => ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: _round.hold.clamp(0.0, 1.0),
          minHeight: 8,
          backgroundColor: Seventh.line,
          color: Seventh.mint,
        ),
      );

  List<Widget> _buzzCard() {
    final r = _round;
    final c = r.micNow;
    return [
      _head(
          Icons.mic_none,
          r.notes.length == 1
              ? 'Buzz it on the mouthpiece'
              : r.index == 0
                  ? 'Buzz ${noteName(r.midi)} on the mouthpiece'
                  : 'Now buzz ${noteName(r.midi)}'),
      const SizedBox(height: 12),
      _CentsMeter(c, window: widget.rules.windowCents),
      const SizedBox(height: 6),
      Text(
          c == null
              ? 'Listening…'
              : c.abs() <= widget.rules.windowCents
                  ? '${_signed(c)} · close enough'
                  : c < 0
                      ? '${_signed(c)} · buzz higher'
                      : '${_signed(c)} · buzz lower',
          textAlign: TextAlign.center,
          style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: c != null && c.abs() <= widget.rules.windowCents
                  ? Seventh.inTune
                  : Seventh.muted)),
      const SizedBox(height: 12),
      _holdBar(),
      const SizedBox(height: 6),
      Text(
          r.hornTooSoon
              ? 'That\'s the horn: buzz it on the mouthpiece first.'
              : r.index < r.notes.length - 1
                  ? 'Hold it… then buzz the next note.'
                  : 'Hold it… then put the mouthpiece in the horn.',
          style: TextStyle(
              fontSize: 13, color: r.hornTooSoon ? Seventh.close : Seventh.body)),
      const SizedBox(height: 14),
      _slide(),
    ];
  }

  List<Widget> _hornCard() {
    final r = _round;
    final got = r.step == BuzzStep.got;
    return [
      _head(
          Icons.music_note,
          got
              ? 'Got it!'
              : r.notes.length == 1
                  ? 'Now play it on the horn'
                  : r.index == 0
                      ? 'Play ${noteName(r.midi)} in ${ordinal(r.position)}'
                      : 'Move to ${ordinal(r.position)}: ${noteName(r.midi)}'),
      const SizedBox(height: 12),
      _slide(),
      const SizedBox(height: 12),
      _holdBar(),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(child: _readout('BUZZ', r.buzzCents, done: true)),
          const SizedBox(width: 8),
          Expanded(child: _readout('HORN', got ? r.hornCents : r.hornNow, done: got)),
        ],
      ),
      if (got) ...[
        const SizedBox(height: 12),
        Text('Got it! +${thousands(r.points)}',
            key: const Key('buzz-got'),
            style: const TextStyle(
                fontSize: 15, fontWeight: FontWeight.w600, color: Seventh.inTune)),
      ],
    ];
  }

  Widget _readout(String label, double? cents, {required bool done}) {
    final near = cents != null && cents.abs() <= widget.rules.windowCents;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
          color: Seventh.ground, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Seventh.label.copyWith(color: Seventh.muted, fontSize: 11)),
          const SizedBox(height: 2),
          Text(cents == null ? '–' : _signed(cents),
              style: TextStyle(
                  fontFamily: Seventh.titleFont,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: done && near ? Seventh.inTune : Seventh.text)),
        ],
      ),
    );
  }

  /// The slide: where it is on the rail, and whether that's the position.
  Widget _slide() {
    final r = _round;
    final s = _semis;
    final at = s == null ? null : (s + 1).round().clamp(1, 7);
    final String msg;
    final Color color;
    if (s == null) {
      msg = 'Can\'t see the slide';
      color = Seventh.muted;
    } else if (r.slideIn) {
      msg = 'You\'re in ${ordinal(r.position)} ✓';
      color = Seventh.inTune;
    } else {
      msg = at == r.position
          ? 'Nearly ${ordinal(r.position)}: ${s + 1 < r.position ? 'out' : 'in'} a little'
          : 'You\'re in ${ordinal(at!)} · move to ${ordinal(r.position)}';
      color = Seventh.close;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('YOUR SLIDE', style: Seventh.label.copyWith(color: Seventh.muted, fontSize: 11)),
            const Spacer(),
            Flexible(
              flex: 4,
              child: Text(msg,
                  key: const Key('buzz-slide'),
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        PositionRail(at ?? 0),
      ],
    );
  }

  Widget _results() {
    final r = _round;
    final passedNow = r.score >= 15000 && (_bestBefore ?? 0) < 15000;
    final best = _bestBefore == null || r.score > _bestBefore!;
    final next = widget.next;
    return ListView(
      padding: const EdgeInsets.fromLTRB(Seventh.gutter, 8, Seventh.gutter, 24),
      children: [
        Center(
          child: Text(
              passedNow
                  ? 'Level ${widget.spec.level} passed'
                  : best
                      ? 'New high score'
                      : 'Round over',
              key: const Key('buzz-result'),
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: passedNow || best ? Seventh.inTune : Seventh.muted)),
        ),
        const SizedBox(height: 6),
        Text(thousands(r.score),
            textAlign: TextAlign.center,
            style: TakeStyle.mono.copyWith(
                fontSize: 72, fontWeight: FontWeight.w600, letterSpacing: -2, color: Seventh.text)),
        Text('${r.done} ${_unit(r.done)} buzzed and played',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: Seventh.muted)),
        if (r.score < 15000) ...[
          const SizedBox(height: 8),
          Text('${thousands(15000 - r.score)} to pass: closer buzzes and notes score more',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Seventh.accentSoft)),
        ],
        const SizedBox(height: 24),
        if (passedNow && next != null && widget.onPlay != null) ...[
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () => widget.onPlay!(next),
            child: Text('Play Level ${next.level}'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _start,
            child: Text('Play Level ${widget.spec.level} again'),
          ),
        ] else
          FilledButton(
            key: const Key('buzz-again'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: _start,
            child: const Text('Play again'),
          ),
      ],
    );
  }
}

String _signed(double c) => '${c >= 0 ? '+' : '−'}${c.abs().round()} ¢';

/// Flat to sharp, ±100 ¢: the window shaded green, the buzz a gold dot.
class _CentsMeter extends StatelessWidget {
  final double? cents;
  final double window;
  const _CentsMeter(this.cents, {required this.window});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 34,
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          double x(double c) => w / 2 + c.clamp(-100, 100) / 100 * (w / 2);
          final c = cents;
          return Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        color: Seventh.ground, borderRadius: BorderRadius.circular(10))),
              ),
              Positioned(
                left: x(-window),
                width: x(window) - x(-window),
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        color: Seventh.inTuneBg, borderRadius: BorderRadius.circular(10))),
              ),
              Positioned(
                left: w / 2 - 1,
                top: 4,
                bottom: 4,
                width: 2,
                child: const ColoredBox(color: Seventh.inTune),
              ),
              if (c != null)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 120),
                  left: x(c) - 10,
                  top: 7,
                  width: 20,
                  height: 20,
                  child: const DecoratedBox(
                      decoration:
                          BoxDecoration(shape: BoxShape.circle, color: Seventh.accent)),
                ),
              const Positioned(
                  left: 8,
                  top: 9,
                  child: Text('Flat', style: TextStyle(fontSize: 11, color: Seventh.muted))),
              const Positioned(
                  right: 8,
                  top: 9,
                  child: Text('Sharp', style: TextStyle(fontSize: 11, color: Seventh.muted))),
            ],
          );
        }),
      );
}
