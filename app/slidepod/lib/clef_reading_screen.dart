import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart';
import 'clef_reading.dart';
import 'gliss_take.dart';
import 'reference_tone.dart';
import 'staff_note.dart';
import 'take_style.dart' show noteName;
import 'ui/entry.dart';
import 'ui/seventh.dart';

/// What Clef reading needs from the app.
class ClefReadingInput {
  final Stream<CalFrame> frames;

  /// Turns the mic on when no pod hears the notes.
  final Future<void> Function()? ensureMic;

  const ClefReadingInput({required this.frames, this.ensureMic});
}

/// Where this phone keeps the last rounds (kept ones only).
const clefReadingRoundsKey = 'clef_reading_rounds';

/// What each clef's middle C is, said plainly (the study page, and a miss).
String clefTip(Clef c) => switch (c) {
      Clef.bass => 'Bass clef: middle C sits on one ledger line above the '
          'staff. The two dots wrap the F line.',
      Clef.tenor => 'Tenor clef: the middle of the C clef marks middle C, on '
          'the 4th line from the bottom.',
      Clef.alto => 'Alto clef: the middle of the C clef marks middle C, on '
          'the middle line.',
    };

String _clefName(Clef c) => switch (c) {
      Clef.bass => 'Bass',
      Clef.tenor => 'Tenor',
      Clef.alto => 'Alto',
    };

Widget _primary(String text, VoidCallback? onPressed, {Key? key}) => FilledButton(
      key: key,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(Seventh.buttonHeight),
        backgroundColor: Seventh.accent,
        foregroundColor: Seventh.onAccent,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Seventh.buttonRadius)),
      ),
      onPressed: onPressed,
      child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
    );

Widget _quiet(String text, VoidCallback? onPressed, {Key? key}) => FilledButton(
      key: key,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        backgroundColor: Seventh.raised,
        foregroundColor: Seventh.text,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Seventh.buttonRadius)),
      ),
      onPressed: onPressed,
      child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
    );

/// A row of choices, gold when picked.
class _Chips<T> extends StatelessWidget {
  final List<(T, String)> options;
  final bool Function(T) picked;
  final ValueChanged<T> onTap;
  final String keyPrefix;
  const _Chips(this.options,
      {required this.picked, required this.onTap, required this.keyPrefix});

  @override
  Widget build(BuildContext context) => Row(
        children: [
          for (final (i, (v, label)) in options.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Material(
                color: picked(v) ? Seventh.accent : Seventh.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Seventh.buttonRadius),
                  side: BorderSide(color: picked(v) ? Seventh.accent : Seventh.line),
                ),
                child: InkWell(
                  key: Key('$keyPrefix-${v is Enum ? v.name : v}'),
                  borderRadius: BorderRadius.circular(Seventh.buttonRadius),
                  onTap: () => onTap(v),
                  child: SizedBox(
                    height: 46,
                    child: Center(
                      child: Text(label,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: picked(v) ? Seventh.onAccent : Seventh.text)),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      );
}

/// Clef reading: pick the clefs and the seconds a note, start a round;
/// the study page and the last rounds below.
class ClefReadingScreen extends StatefulWidget {
  final ClefReadingInput input;

  /// Signed in, in a routine or picked to keep: the round is posted.
  final Account? account;

  /// Whether the result is kept (signed out: shown, not kept).
  final bool keep;

  /// A round was played to the end.
  final VoidCallback? onRoundPlayed;

  /// For tests: the deal.
  final math.Random? rng;

  const ClefReadingScreen({
    super.key,
    required this.input,
    this.account,
    this.keep = false,
    this.onRoundPlayed,
    this.rng,
  });

  @override
  State<ClefReadingScreen> createState() => _ClefReadingScreenState();
}

class _ClefReadingScreenState extends State<ClefReadingScreen> {
  static const _clefsKey = 'clef_reading_clefs', _secondsKey = 'clef_reading_seconds';
  SharedPreferences? _prefs;
  var _clefs = <Clef>{Clef.bass, Clef.tenor};
  var _seconds = 5;
  var _last = <Map<String, Object?>>[];

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      final saved = p.getStringList(_clefsKey);
      setState(() {
        _prefs = p;
        if (saved != null && saved.isNotEmpty) {
          _clefs = {for (final c in Clef.values) if (saved.contains(c.name)) c};
        }
        _seconds = p.getInt(_secondsKey) ?? _seconds;
        _last = _readLast(p);
      });
    });
  }

  static List<Map<String, Object?>> _readLast(SharedPreferences p) => [
        for (final s in p.getStringList(clefReadingRoundsKey) ?? const <String>[])
          (jsonDecode(s) as Map).cast<String, Object?>(),
      ];

  void _toggle(Clef c) {
    final next = {..._clefs};
    if (!next.remove(c)) next.add(c);
    if (next.isEmpty) return; // one at least
    setState(() => _clefs = next);
    _prefs?.setStringList(_clefsKey, [for (final c in next) c.name]);
  }

  void _setSeconds(int s) {
    setState(() => _seconds = s);
    _prefs?.setInt(_secondsKey, s);
  }

  String get _picked {
    final names = [for (final c in Clef.values) if (_clefs.contains(c)) _clefName(c)];
    final which = names.length == 1
        ? '${names.first} clef only'
        : 'Mixed: ${names.join(' and ')}, switching every note';
    return '$which · $_seconds\u00a0s a note';
  }

  Future<void> _start() async {
    await widget.input.ensureMic?.call();
    if (!mounted) return;
    final clefs = [for (final c in Clef.values) if (_clefs.contains(c)) c];
    while (true) {
      if (!mounted) return;
      final round = await Navigator.of(context).push<ClefRound>(MaterialPageRoute(
        builder: (_) => ClefRoundScreen(
            input: widget.input,
            clefs: clefs,
            seconds: _seconds,
            rng: widget.rng),
      ));
      if (round == null || !mounted) return;
      widget.onRoundPlayed?.call();
      final best = _last
          .where((r) => r['label'] == round.label && r['seconds'] == round.seconds)
          .map((r) => r['score'] as int)
          .fold<int?>(null, (a, b) => a == null || b > a ? b : a);
      if (widget.keep) await _remember(round);
      if (!mounted) return;
      final again = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => ClefResultScreen(
            round: round,
            best: best,
            keep: widget.keep,
            post: widget.keep && widget.account != null
                ? () => widget.account!.postTraining(clefReadingGame,
                    ClefReadingRules.version, round.log, round.score,
                    pod: widget.account!.podInUse?.call())
                : null),
      ));
      if (again != true) return;
    }
  }

  Future<void> _remember(ClefRound r) async {
    final p = _prefs ?? await SharedPreferences.getInstance();
    final entry = {'label': r.label, 'seconds': r.seconds, 'score': r.score};
    final next = [entry, ..._last].take(6).toList();
    await p.setStringList(clefReadingRoundsKey, [for (final e in next) jsonEncode(e)]);
    if (mounted) setState(() => _last = next);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Seventh.ground,
        appBar: AppBar(
          backgroundColor: Seventh.ground,
          foregroundColor: Seventh.text,
          title: const Text('Clef reading', style: Seventh.screenTitle),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(Seventh.gutter, 0, Seventh.gutter, 24),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Text(
                  'A note appears on the staff: play it on the horn before the '
                  'time runs out. Eight notes a round.',
                  style: Seventh.bodyText),
            ),
            HeroCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('CLEFS IN THIS ROUND', style: Seventh.label),
                  const SizedBox(height: 8),
                  _Chips<Clef>([for (final c in Clef.values) (c, _clefName(c))],
                      picked: _clefs.contains, onTap: _toggle, keyPrefix: 'clef'),
                  const SizedBox(height: 14),
                  const Text('SECONDS PER NOTE', style: Seventh.label),
                  const SizedBox(height: 8),
                  _Chips<int>([for (final s in ClefReadingRules.seconds) (s, '$s s')],
                      picked: (s) => s == _seconds,
                      onTap: _setSeconds,
                      keyPrefix: 'seconds'),
                  const SizedBox(height: 10),
                  Text(_picked,
                      key: const Key('clef-picked'),
                      style: Seventh.small.copyWith(fontSize: 13, color: Seventh.body)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _primary('Start round', _start, key: const Key('clef-start')),
            if (!widget.keep) ...[
              const SizedBox(height: 8),
              const Text("Signed out: the result is shown, not kept.",
                  textAlign: TextAlign.center, style: Seventh.small),
            ],
            const SizedBox(height: 12),
            SeventhEntry(
              key: const Key('clef-study'),
              icon: Icons.menu_book_outlined,
              title: 'Study a clef',
              sub: 'No clock: step through the notes and hear them',
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ClefStudyScreen())),
            ),
            if (_last.isNotEmpty) ...[
              const SizedBox(height: 8),
              const SectionLabel('LAST ROUNDS'),
              const SizedBox(height: 6),
              _Card(
                child: Column(
                  children: [
                    for (final (i, r) in _last.indexed)
                      _Line('${r['label']} · ${r['seconds']} s',
                          '${r['score']} / ${ClefReadingRules.notes}',
                          first: i == 0),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
}

class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
            color: Seventh.card, borderRadius: BorderRadius.circular(Seventh.cardRadius)),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
}

class _Line extends StatelessWidget {
  final String left, right;
  final bool first;
  const _Line(this.left, this.right, {this.first = false});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
            border: first ? null : const Border(top: BorderSide(color: Seventh.line))),
        child: Row(
          children: [
            Expanded(child: Text(left, style: const TextStyle(fontSize: 14, color: Seventh.text))),
            Text(right,
                style: const TextStyle(
                    fontFamily: Seventh.titleFont,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Seventh.text)),
          ],
        ),
      );
}

/// One round: each note on its staff, a clock, and what the horn plays.
/// Pops with the round; ended early, with nothing.
class ClefRoundScreen extends StatefulWidget {
  final ClefReadingInput input;
  final List<Clef> clefs;
  final int seconds;
  final math.Random? rng;

  /// For tests: the clock (ms).
  final int Function()? clock;

  const ClefRoundScreen({
    super.key,
    required this.input,
    required this.clefs,
    required this.seconds,
    this.rng,
    this.clock,
  });

  @override
  State<ClefRoundScreen> createState() => _ClefRoundScreenState();
}

class _ClefRoundScreenState extends State<ClefRoundScreen> {

  late final List<ClefCard> _deck =
      clefReadingDeck(widget.clefs, widget.rng ?? math.Random());
  late final StaffRange _range = StaffRange.of(
      [for (final c in widget.clefs) ...clefReadingNotes(c)], widget.clefs);
  final _played = <ClefNotePlayed>[];
  final _watch = Stopwatch()..start();
  final _tone = ReferenceTonePlayer();
  StreamSubscription<CalFrame>? _sub;
  Timer? _tick;

  int _index = 0;
  int _shownAt = 0;
  HeldNote _held = HeldNote();
  List<List<num?>> _readings = [];

  /// The note's done: what was played (null: time ran out).
  bool _answered = false;

  int get _now => widget.clock?.call() ?? _watch.elapsedMilliseconds;
  int get _limitMs => widget.seconds * 1000;
  ClefCard get _card => _deck[_index];

  @override
  void initState() {
    super.initState();
    _shownAt = _now;
    _sub = widget.input.frames.listen((f) => _reading(f.freq));
    _tick = Timer.periodic(const Duration(milliseconds: 50), (_) => _reading(null, tick: true));
  }

  @override
  void dispose() {
    _sub?.cancel();
    _tick?.cancel();
    _tone.dispose();
    super.dispose();
  }

  void _reading(double? hz, {bool tick = false}) {
    if (_answered) return;
    final ms = _now - _shownAt;
    if (ms >= _limitMs) {
      _finish();
      return;
    }
    // Only what's logged is judged, so the server judges the same: past
    // the cap (a pod reads ~100 times a second), a note isn't heard.
    if (!tick && _readings.length < ClefReadingRules.maxReadings) {
      final logged = hz == null ? null : (hz * 10).round() / 10;
      _readings.add([ms, logged]);
      _held.add(ms, logged);
      if (_held.answer != null) {
        _finish();
        return;
      }
    }
    if (mounted) setState(() {});
  }

  void _finish() {
    _answered = true;
    _played.add(ClefNotePlayed(_card, _held.answer, _readings));
    if (mounted) setState(() {});
  }

  Future<void> _next() async {
    // A tone (Hear) pauses the mic on Android: stop it and wake the mic
    // before the next note's clock starts.
    await _tone.stop();
    await widget.input.ensureMic?.call();
    if (!mounted) return;
    if (_index + 1 >= _deck.length) {
      Navigator.of(context).pop(ClefRound(widget.clefs, widget.seconds, _played));
      return;
    }
    setState(() {
      _index++;
      _answered = false;
      _held = HeldNote();
      _readings = [];
      _shownAt = _now;
    });
  }

  @override
  Widget build(BuildContext context) {
    final left = _answered
        ? (_played.last.mark == ClefMark.late ? 0 : _limitMs - (_held.at ?? 0))
        : math.max(0, _limitMs - (_now - _shownAt));
    final mark = _answered ? _played.last.mark : null;
    final clockColor = switch (mark) {
      ClefMark.right => Seventh.inTune,
      ClefMark.wrong || ClefMark.late => Seventh.off,
      null => left < 1000 ? Seventh.off : Seventh.accent,
    };
    final right = _played.where((p) => p.mark == ClefMark.right).length;
    final sounding = _held.sounding;
    final c = _card;
    return Scaffold(
      backgroundColor: Seventh.ground,
      appBar: AppBar(
        backgroundColor: Seventh.ground,
        foregroundColor: Seventh.text,
        title: const Text('Clef reading', style: Seventh.screenTitle),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text('$right / ${_played.length}',
                  key: const Key('clef-tally'),
                  style: Seventh.mono.copyWith(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Seventh.gutter, 0, Seventh.gutter, 24),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text('NOTE ${_index + 1} OF ${_deck.length}',
                    key: const Key('clef-count'), style: Seventh.label),
              ),
              Text('${(left / 1000).toStringAsFixed(1)} s',
                  style: Seventh.mono.copyWith(
                      fontSize: 18, fontWeight: FontWeight.w600, color: clockColor)),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: left / _limitMs,
              minHeight: 6,
              backgroundColor: Seventh.line,
              color: clockColor,
            ),
          ),
          const SizedBox(height: 12),
          HeroCard(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(c.clef.label.toUpperCase(),
                    key: const Key('clef-which'),
                    style: Seventh.label.copyWith(color: Seventh.muted)),
                const SizedBox(height: 6),
                Center(
                  child: StaffNote(c.midi,
                      key: const Key('clef-staff'),
                      clef: c.clef,
                      range: _range,
                      color: Seventh.text,
                      noteColor: mark == null
                          ? Seventh.accent
                          : mark == ClefMark.right
                              ? Seventh.inTune
                              : Seventh.off),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: Seventh.card, borderRadius: BorderRadius.circular(Seventh.cardRadius)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.music_note, color: Seventh.mint, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        switch (mark) {
                          null => 'Play the written note',
                          ClefMark.right => '${noteName(c.midi)} ✓',
                          ClefMark.wrong =>
                            'That was ${noteName(_played.last.played!)}. It’s ${noteName(c.midi)}',
                          ClefMark.late => 'Time’s up: it’s ${noteName(c.midi)}',
                        },
                        key: const Key('clef-headline'),
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: switch (mark) {
                              ClefMark.right => Seventh.inTune,
                              ClefMark.wrong || ClefMark.late => Seventh.off,
                              null => Seventh.text,
                            }),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                      color: Seventh.ground, borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      Text("YOU'RE PLAYING",
                          style: Seventh.label.copyWith(color: Seventh.muted, fontSize: 11)),
                      const Spacer(),
                      Text(sounding == null ? '–' : noteName(sounding),
                          key: const Key('clef-sounding'),
                          style: const TextStyle(
                              fontFamily: Seventh.titleFont,
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              color: Seventh.text)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                    mark == null
                        ? 'Any position counts. Hold the note for a moment so it’s heard.'
                        : clefTip(c.clef),
                    style: const TextStyle(fontSize: 13, height: 1.4, color: Seventh.body)),
                if (_answered) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                          child: _quiet('♪ Hear ${noteName(c.midi)}',
                              () => unawaited(_tone.play(c.midi)),
                              key: const Key('clef-hear'))),
                      const SizedBox(width: 8),
                      Expanded(
                          child: _primary(
                              _index + 1 >= _deck.length ? 'See results' : 'Next note',
                              _next,
                              key: const Key('clef-next'))),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A round's result: the score, by clef, and the notes missed. Pops true
/// for another round.
class ClefResultScreen extends StatefulWidget {
  final ClefRound round;

  /// The best kept before at these clefs and seconds.
  final int? best;
  final bool keep;

  /// Posts the round (null: not kept).
  final Future<Object?> Function()? post;

  const ClefResultScreen({
    super.key,
    required this.round,
    this.best,
    this.keep = false,
    this.post,
  });

  @override
  State<ClefResultScreen> createState() => _ClefResultScreenState();
}

class _ClefResultScreenState extends State<ClefResultScreen> {
  String? _posted;

  @override
  void initState() {
    super.initState();
    final post = widget.post;
    if (post != null) {
      post().then((_) {
        if (mounted) setState(() => _posted = 'Kept on your account.');
      }, onError: (Object e) {
        if (mounted) setState(() => _posted = 'Couldn’t send it: kept on this phone.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.round;
    final missed = r.notes.where((n) => n.mark != ClefMark.right).toList();
    final best = widget.best;
    return Scaffold(
      backgroundColor: Seventh.ground,
      appBar: AppBar(
        backgroundColor: Seventh.ground,
        foregroundColor: Seventh.text,
        automaticallyImplyLeading: false,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Seventh.gutter, 0, Seventh.gutter, 24),
        children: [
          Text('ROUND COMPLETE · ${r.label.toUpperCase()} · ${r.seconds} S',
              style: Seventh.label),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(children: [
              TextSpan(text: '${r.score} '),
              TextSpan(
                  text: '/ ${ClefReadingRules.notes}',
                  style: const TextStyle(fontSize: 36, color: Seventh.muted)),
            ]),
            key: const Key('clef-score'),
            style: const TextStyle(
                fontFamily: Seventh.titleFont,
                fontSize: 64,
                height: 1,
                letterSpacing: -2,
                fontWeight: FontWeight.w700,
                color: Seventh.text),
          ),
          const SizedBox(height: 8),
          if (best != null)
            Text(
                r.score > best
                    ? 'Best yet at this setting · before $best / ${ClefReadingRules.notes}'
                    : 'Your best here: $best / ${ClefReadingRules.notes}',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: r.score > best ? Seventh.inTune : Seventh.muted)),
          if (_posted != null || !widget.keep) ...[
            const SizedBox(height: 4),
            Text(widget.keep ? _posted! : 'Signed out: shown, not kept.',
                style: Seventh.small),
          ],
          const SizedBox(height: 14),
          _Card(
            child: Column(children: [
              for (final (i, c) in r.clefs.indexed)
                _Line(c.label,
                    () {
                      final (right, of) = r.byClef(c);
                      return '$right / $of';
                    }(),
                    first: i == 0),
            ]),
          ),
          if (missed.isNotEmpty) ...[
            const SizedBox(height: 12),
            const SectionLabel('MISSED'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final n in missed)
                  Container(
                    width: (MediaQuery.sizeOf(context).width - 2 * Seventh.gutter - 8) / 2,
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                    decoration: BoxDecoration(
                        color: Seventh.card,
                        borderRadius: BorderRadius.circular(Seventh.buttonRadius)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: 78,
                          child: FittedBox(
                          alignment: Alignment.centerLeft,
                          child: StaffNote(n.card.midi,
                              clef: n.card.clef,
                              space: 8,
                              range: StaffRange.of(
                                  clefReadingNotes(n.card.clef), [n.card.clef]),
                              color: Seventh.text,
                              noteColor: Seventh.off),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text.rich(TextSpan(children: [
                          TextSpan(text: '${_clefName(n.card.clef)} · ${noteName(n.card.midi)} '),
                          TextSpan(
                              text: n.played == null
                                  ? '(time)'
                                  : '(played ${noteName(n.played!)})',
                              style: const TextStyle(color: Seventh.muted)),
                        ]), style: const TextStyle(fontSize: 13, color: Seventh.text)),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          _primary('Done', () => Navigator.of(context).pop(false),
              key: const Key('clef-done')),
          const SizedBox(height: 8),
          _quiet('Again, new notes', () => Navigator.of(context).pop(true),
              key: const Key('clef-again')),
        ],
      ),
    );
  }
}

/// Study a clef: no clock. Step through F3 to F4 and switch clefs to see
/// the same sounding note move on the staff; ♪ plays it.
class ClefStudyScreen extends StatefulWidget {
  const ClefStudyScreen({super.key});

  @override
  State<ClefStudyScreen> createState() => _ClefStudyScreenState();
}

class _ClefStudyScreenState extends State<ClefStudyScreen> {
  static const _notes = [53, 55, 57, 58, 60, 62, 64, 65]; // F3 … F4
  static const _middleC = 4;
  static final _range = StaffRange.of(_notes, Clef.values);
  final _tone = ReferenceTonePlayer();
  Clef _clef = Clef.tenor;
  int _i = _middleC;

  @override
  void dispose() {
    _tone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = _notes[_i];
    return Scaffold(
      backgroundColor: Seventh.ground,
      appBar: AppBar(
        backgroundColor: Seventh.ground,
        foregroundColor: Seventh.text,
        title: const Text('Study a clef', style: Seventh.screenTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Seventh.gutter, 0, Seventh.gutter, 24),
        children: [
          _Chips<Clef>([for (final c in Clef.values) (c, _clefName(c))],
              picked: (c) => c == _clef,
              onTap: (c) => setState(() => _clef = c),
              keyPrefix: 'study-clef'),
          const SizedBox(height: 12),
          HeroCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(_clef.label.toUpperCase(), style: Seventh.label)),
                    const Text('Concert pitch', style: Seventh.small),
                  ],
                ),
                const SizedBox(height: 8),
                Center(
                  child: StaffNote(m,
                      key: const Key('study-staff'),
                      clef: _clef,
                      range: _range,
                      color: Seventh.text,
                      noteColor: Seventh.accent),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                        flex: 3,
                        child: _quiet('‹ Lower',
                            _i == 0 ? null : () => setState(() => _i--),
                            key: const Key('study-lower'))),
                    const SizedBox(width: 8),
                    Expanded(
                        flex: 3,
                        child: _primary('♪ ${noteName(m)}', () => unawaited(_tone.play(m)),
                            key: const Key('study-play'))),
                    const SizedBox(width: 8),
                    Expanded(
                        flex: 3,
                        child: _quiet('Higher ›',
                            _i == _notes.length - 1 ? null : () => setState(() => _i++),
                            key: const Key('study-higher'))),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(clefTip(_clef), key: const Key('study-tip'), style: Seventh.bodyText),
          ),
          const SizedBox(height: 12),
          _quiet('Back to middle C', () => setState(() => _i = _middleC)),
          const SizedBox(height: 16),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text(
                'Switch clefs to see the same sounding note move on the staff.',
                style: Seventh.small),
          ),
        ],
      ),
    );
  }
}
