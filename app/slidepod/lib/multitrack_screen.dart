import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:just_audio/just_audio.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart';
import 'cents_band.dart';
import 'click_engine.dart';
import 'flash_card_screen.dart' show thousands;
import 'gliss_take.dart' show CalFrame;
import 'horn.dart' show holdPosition;
import 'long_tones_screen.dart' show LongTonesInput;
import 'metronome.dart';
import 'multitrack.dart';
import 'multitrack_store.dart';
import 'pod_info.dart';
import 'scrolling_staff.dart';
import 'seventh_api.dart';
import 'slide_speed.dart';
import 'slide_speed_screen.dart';
import 'sound_uri.dart';
import 'staff_note.dart' show StaffRange, Clef;
import 'take.dart' show wavBytes;
import 'take_store.dart' show TakeStore;
import 'target_practice.dart' show mmOff;
import 'ui/seventh.dart';

/// What Multitrack listens to: Movement's readings, plus the mic's sound
/// for the takes.
class MultitrackInput {
  final LongTonesInput notes;

  /// The mic's 16-bit mono PCM as it arrives, at [sampleRate].
  final Stream<Uint8List> pcm;
  final int sampleRate;

  /// Keeps the mic on while a part's recorded, though the pod hears the
  /// notes; call what it returns to let it go.
  final Future<VoidCallback> Function()? holdMic;

  const MultitrackInput({
    required this.notes,
    required this.pcm,
    this.sampleRate = 16000,
    this.holdMic,
  });
}

/// Why Multitrack can't be played: a note lands where the slide is.
String? multitrackCantPlay(PodInfo? pod) => pod == null
    ? 'Connect a pod: a note lands when the slide gets there.'
    : null;

/// The parts on one score, one bass staff each, the part [lit] bright and
/// the others dim (null: all bright); [beat] under the playhead (the
/// first note is beat [MultitrackRules.countIn]).
class MultitrackScore extends StatelessWidget {
  final Chorale chorale;
  final int? lit;
  final double beat;

  /// Each part passed: a tick by its number.
  final List<bool> passed;

  const MultitrackScore({
    super.key,
    this.chorale = Chorale.bFlat,
    this.lit,
    required this.beat,
    this.passed = const [],
  });

  static const _in = MultitrackRules.countIn;

  static List<StaffEvent> eventsOf(List<int> part) => [
    const StaffEvent.rest(0, _in * 1.0),
    for (final (j, m) in part.indexed)
      StaffEvent.note(
        m,
        _in + MultitrackRules.startOf(j) * 1.0,
        MultitrackRules.beats[j] * 1.0,
      ),
    // The bar the last note's in, rested out.
    const StaffEvent.rest(
      _in + MultitrackRules.length * 1.0,
      12.0 - _in - MultitrackRules.length,
    ),
  ];

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
    decoration: BoxDecoration(
      color: Seventh.card,
      borderRadius: BorderRadius.circular(Seventh.cardRadius),
    ),
    child: Column(
      children: [
        for (final (i, part) in chorale.parts.indexed)
          Opacity(
            opacity: lit == null || lit == i ? 1 : 0.3,
            child: Row(
              children: [
                SizedBox(
                  width: 30,
                  child: Column(
                    children: [
                      Text(
                        '${i + 1}',
                        key: Key('multitrack-score-part-$i'),
                        textAlign: TextAlign.center,
                        style: Seventh.mono.copyWith(
                          fontWeight: FontWeight.w700,
                          color: lit == i ? Seventh.accent : Seventh.body,
                        ),
                      ),
                      if (i < passed.length && passed[i])
                        const Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: Seventh.inTune,
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: ScrollingStaff(
                    events: eventsOf(part),
                    beat: beat,
                    range: StaffRange.of(part, [
                      Clef.bass,
                    ], keySig: chorale.keySig),
                    keySig: chorale.keySig,
                    background: Seventh.card,
                    space: 8,
                    beatWidth: 1.75,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// Multitrack's first step: which key, each a chorale of its own.
class MultitrackKeysScreen extends StatelessWidget {
  /// The chorale's screen, once its key is picked.
  final Widget Function(Chorale chorale) open;

  const MultitrackKeysScreen({super.key, required this.open});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Seventh.ground,
    appBar: AppBar(
      backgroundColor: Seventh.ground,
      foregroundColor: Seventh.text,
      title: const Text('Multitrack', style: Seventh.screenTitle),
    ),
    body: ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text('CHOOSE YOUR KEY', style: Seventh.label),
        ),
        Container(
          decoration: BoxDecoration(
            color: Seventh.card,
            borderRadius: BorderRadius.circular(Seventh.cardRadius),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final c in Chorale.all)
                ListTile(
                  key: Key('multitrack-key-${c.id}'),
                  leading: SizedBox(
                    width: 40,
                    child: Text(
                      c.keyName,
                      textAlign: TextAlign.center,
                      style: Seventh.screenTitle,
                    ),
                  ),
                  title: Text(c.title, style: Seventh.heading),
                  subtitle: Text(c.chords.join(' – '), style: Seventh.small),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: Seventh.muted,
                  ),
                  onTap: () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute<void>(builder: (_) => open(c))),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Multitrack's home: the chorale, its parts to record, and the mixes made.
class MultitrackScreen extends StatefulWidget {
  final MultitrackInput input;
  final Account? account;
  final PodInfo? Function() pod;
  final VoidCallback? onRoundPlayed;
  final SharedPreferences? prefs;
  final void Function({required bool accent})? click;
  final Future<NativeClicks?> Function()? openClicks;
  final Future<MultitrackStore> Function()? openStore;

  /// The chorale recorded: each its own drill.
  final Chorale chorale;

  const MultitrackScreen({
    super.key,
    required this.input,
    required this.pod,
    this.chorale = Chorale.bFlat,
    this.account,
    this.onRoundPlayed,
    this.prefs,
    this.click,
    this.openClicks,
    this.openStore,
  });

  @override
  State<MultitrackScreen> createState() => _MultitrackScreenState();
}

class _MultitrackScreenState extends State<MultitrackScreen> {
  late MultitrackSession _session = MultitrackSession(widget.chorale);

  /// Each part's kept take's sound (null: none).
  List<Int16List?> _audio = List.filled(4, null);
  DateTime _started = DateTime.now();
  Metronome? _metronome;
  int? _delay;
  MultitrackStore? _store;
  List<MixSummary> _mixes = const [];
  final _player = _MixPlayer();
  bool _starting = false;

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
    () async {
      final s = await (widget.openStore ?? MultitrackStore.open)();
      final mixes = _mine(await s.list());
      if (mounted) {
        setState(() {
          _store = s;
          _mixes = mixes;
        });
      }
    }();
  }

  @override
  void dispose() {
    _metronome?.dispose();
    _player.dispose();
    super.dispose();
  }

  /// The clicks a take plays to, as Movement's: a pod that dates its
  /// readings with clicks on their beat line up as they are; otherwise the
  /// practice bar's delay is allowed for (measured the first time).
  Future<({NativeClicks? native})?> _clicks(Metronome m) async {
    final input = widget.input.notes;
    final native = await (input.timed?.call() ?? false
        ? (widget.openClicks ?? NativeClicks.open)()
        : Future<NativeClicks?>.value());
    if (!mounted) {
      await native?.close();
      return null;
    }
    if (native == null && _delay == null) {
      final d = await Navigator.of(context).push<int>(
        MaterialPageRoute(
          builder: (_) => SpeedPracticeScreen(
            input: input,
            metronome: m,
            click: widget.click,
          ),
        ),
      );
      if (d == null || !mounted) return null;
      final p = widget.prefs ?? await SharedPreferences.getInstance();
      await p.setInt(speedDelayKey, d);
      if (!mounted) return null;
      setState(() => _delay = d);
    }
    return (native: native);
  }

  Future<void> _record(int part) async {
    final m = _metronome;
    if (m == null || _starting) return;
    setState(() => _starting = true);
    try {
      await _player.stop();
      final c = await _clicks(m);
      if (c == null || !mounted) return;
      final native = c.native;
      try {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => MultitrackTakeScreen(
              input: widget.input,
              part: part,
              session: _session,
              metronome: m,
              click: widget.click,
              delayMs: native != null
                  ? (m.clickOn ? NativeClicks.heardLateMs : 0)
                  : _delay ?? 0,
              scheduleClicks: native?.on,
              onTake: (notes, audio) {
                final kept = _session.add(part, notes);
                if (kept) _audio[part] = audio;
                return kept;
              },
            ),
          ),
        );
      } finally {
        await native?.close();
      }
      if (mounted) setState(() {});
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  /// This chorale's mixes, of all those kept.
  List<MixSummary> _mine(List<MixSummary> all) => [
    for (final m in all)
      if (m.chorale == widget.chorale.id) m,
  ];

  /// All four passed: mixed, kept on the phone, posted, and heard.
  Future<void> _finish() async {
    final s = _session;
    if (!s.done) return;
    widget.onRoundPlayed?.call();
    final rate = widget.input.sampleRate;
    final tracks = [for (final a in _audio) ?a];
    final wav = tracks.length == s.best.length
        ? wavBytes(mixTracks(tracks).buffer.asUint8List(), rate)
        : null;
    final made = DateTime.now();
    final mix = (
      id: TakeStore.newId(made),
      chorale: s.chorale.id,
      made: made,
      score: s.score,
      tries: s.totalTries,
      parts: s.log,
    );
    final store = _store;
    if (wav != null && store != null) {
      try {
        await store.save(mix, wav);
      } catch (_) {
        // Not kept, but still heard below.
      }
    }
    final a = widget.account;
    final pod = widget.pod();
    final signedIn = a != null && a.signedIn;
    final log = s.log;
    final durationMs = made.difference(_started).inMilliseconds;
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MultitrackEndScreen(
          session: MultitrackSession.fromLog(log, s.chorale),
          wav: wav,
          keepNote: signedIn
              ? null
              : 'Signed out: the mix is kept on this phone, the score '
                    "isn't posted.",
          post: signedIn && pod != null
              ? (score) => a.postTraining(
                  s.chorale.game,
                  MultitrackRules.version,
                  log,
                  score,
                  pod: pod,
                  durationMs: durationMs,
                )
              : null,
        ),
      ),
    );
    if (!mounted) return;
    final mixes = store == null ? _mixes : _mine(await store.list());
    if (!mounted) return;
    setState(() {
      // A new multitrack from scratch.
      _session = MultitrackSession(s.chorale);
      _audio = List.filled(4, null);
      _started = DateTime.now();
      _mixes = mixes;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cant = multitrackCantPlay(widget.pod());
    final m = _metronome;
    final s = _session;
    final passed = [for (var i = 0; i < 4; i++) s.passed(i)];
    final count = passed.where((p) => p).length;
    return Scaffold(
      backgroundColor: Seventh.ground,
      appBar: AppBar(
        backgroundColor: Seventh.ground,
        foregroundColor: Seventh.text,
        title: const Text('Multitrack', style: Seventh.screenTitle),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text(
              '${s.chorale.title}. Record each part to the click. '
              'Every note clean to pass. Then hear all four.',
              style: Seventh.bodyText,
            ),
          ),
          MultitrackScore(
            chorale: s.chorale,
            beat: MultitrackRules.countIn - 0.6,
            passed: passed,
          ),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: Seventh.card,
              borderRadius: BorderRadius.circular(Seventh.cardRadius),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, part) in s.chorale.parts.indexed)
                  _partRow(i, part, enabled: cant == null && m != null),
              ],
            ),
          ),
          if (m != null) ...[
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: m,
              builder: (context, _) => Container(
                decoration: BoxDecoration(
                  color: Seventh.card,
                  borderRadius: BorderRadius.circular(Seventh.cardRadius),
                ),
                child: SwitchListTile(
                  key: const Key('multitrack-click'),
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
          if (cant != null) ...[
            const SizedBox(height: 12),
            Text(cant, style: Seventh.small.copyWith(color: Seventh.close)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('multitrack-finish'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(Seventh.buttonHeight),
              backgroundColor: Seventh.accent,
              foregroundColor: Seventh.onAccent,
              disabledBackgroundColor: Seventh.raised,
              disabledForegroundColor: Seventh.muted,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Seventh.buttonRadius),
              ),
            ),
            onPressed: s.done && !_starting ? _finish : null,
            child: Text(
              s.done ? 'Hear all four' : '$count of 4 parts passed',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
          if (_mixes.isNotEmpty) ...[
            const SizedBox(height: 22),
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text('YOUR MIXES', style: Seventh.label),
            ),
            Container(
              decoration: BoxDecoration(
                color: Seventh.card,
                borderRadius: BorderRadius.circular(Seventh.cardRadius),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (i, mix) in _mixes.indexed) _mixRow(mix, i == 0),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _partRow(int i, List<int> part, {required bool enabled}) {
    final s = _session;
    final passed = s.passed(i);
    return Semantics(
      button: true,
      child: InkWell(
        key: Key('multitrack-part-$i'),
        onTap: enabled && !_starting ? () => _record(i) : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 58),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            border: i == 0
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
                      'Part ${i + 1}',
                      style: Seventh.heading.copyWith(fontSize: 15),
                    ),
                    Text(_session.chorale.partNotes(i), style: Seventh.small),
                  ],
                ),
              ),
              if (passed)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      thousands(s.pointsOf(i)),
                      key: Key('multitrack-points-$i'),
                      style: Seventh.mono.copyWith(
                        fontWeight: FontWeight.w600,
                        color: Seventh.inTune,
                      ),
                    ),
                    Text(
                      'again for more',
                      style: Seventh.small.copyWith(fontSize: 11),
                    ),
                  ],
                )
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.fiber_manual_record,
                      size: 14,
                      color: enabled ? Seventh.off : Seventh.faint,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Record',
                      style: Seventh.heading.copyWith(
                        fontSize: 14,
                        color: enabled ? Seventh.text : Seventh.faint,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// A saved mix again: heard, with its breakdown.
  Future<void> _openMix(MixSummary mix) async {
    final MultitrackSession session;
    try {
      // A chorale this app doesn't have: nothing to show it on.
      final c = Chorale.byId(mix.chorale);
      if (c == null) return;
      session = MultitrackSession.fromLog(mix.parts!, c);
    } catch (_) {
      return; // A damaged file: nothing to show.
    }
    await _player.stop();
    final wav = await _store?.wav(mix.id);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MultitrackEndScreen(session: session, wav: wav),
      ),
    );
  }

  Widget _mixRow(MixSummary mix, bool first) {
    final d = mix.made;
    String two(int v) => v.toString().padLeft(2, '0');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      decoration: BoxDecoration(
        border: first
            ? null
            : const Border(top: BorderSide(color: Seventh.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: Key('multitrack-mix-open-${mix.id}'),
              // Mixes saved before the notes were kept have no breakdown.
              onTap: mix.parts == null ? null : () => _openMix(mix),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${d.year}-${two(d.month)}-${two(d.day)} '
                    '${two(d.hour)}:${two(d.minute)}',
                    style: Seventh.mono.copyWith(color: Seventh.text),
                  ),
                  Text(
                    '${thousands(mix.score)} points · ${mix.tries} tries',
                    style: Seventh.small,
                  ),
                ],
              ),
            ),
          ),
          ListenableBuilder(
            listenable: _player,
            builder: (context, _) => IconButton(
              key: Key('multitrack-mix-play-${mix.id}'),
              tooltip: _player.playing == mix.id ? 'Stop' : 'Play',
              color: Seventh.accent,
              icon: Icon(
                _player.playing == mix.id
                    ? Icons.stop_rounded
                    : Icons.play_arrow_rounded,
              ),
              onPressed: () async {
                if (_player.playing == mix.id) return _player.stop();
                final wav = await _store?.wav(mix.id);
                if (wav != null) await _player.play(mix.id, wav);
              },
            ),
          ),
          IconButton(
            tooltip: 'Share',
            color: Seventh.body,
            icon: const Icon(Icons.ios_share),
            onPressed: () async {
              final wav = await _store?.wav(mix.id);
              if (wav != null) await shareMix(wav, mix.id);
            },
          ),
        ],
      ),
    );
  }
}

/// Shares a mix through the system share sheet.
Future<void> shareMix(Uint8List wav, String id) async {
  try {
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            wav,
            mimeType: 'audio/wav',
            name: 'multitrack-$id.wav',
          ),
        ],
        fileNameOverrides: ['multitrack-$id.wav'],
      ),
    );
  } catch (_) {
    // Nowhere to share to: nothing to do.
  }
}

/// Plays one mix at a time; [playing] is its id (null: none).
class _MixPlayer extends ChangeNotifier {
  AudioPlayer? _p;
  StreamSubscription<PlayerState>? _sub;
  String? playing;

  /// How far into what's playing.
  Duration get position => _p?.position ?? Duration.zero;

  Future<void> play(String id, Uint8List wav) async {
    try {
      final p = _p ??= AudioPlayer();
      _sub ??= p.playerStateStream.listen((s) {
        if (s.processingState == ProcessingState.completed) {
          playing = null;
          notifyListeners();
        }
      });
      await p.stop();
      await p.setAudioSource(AudioSource.uri(await wavUri(wav, 'mix_$id')));
      playing = id;
      notifyListeners();
      unawaited(p.play());
    } catch (_) {
      playing = null;
      notifyListeners();
    }
  }

  Future<void> stop() async {
    playing = null;
    notifyListeners();
    try {
      await _p?.stop();
    } catch (_) {}
  }

  @override
  void dispose() {
    _sub?.cancel();
    _p?.dispose();
    super.dispose();
  }
}

/// Records one part: a bar's count-in, its five notes to the click, judged
/// as Movement judges a pass. Not clean: again, after a moment to see why.
/// Clean: back to the chorale. Each take goes to [onTake] (true: kept).
class MultitrackTakeScreen extends StatefulWidget {
  final MultitrackInput input;
  final int part;
  final MultitrackSession session;
  final Metronome metronome;
  final void Function({required bool accent})? click;
  final int Function()? clock;
  final int delayMs;
  final ClickScheduler Function(DateTime epoch)? scheduleClicks;
  final bool Function(List<SpeedNote> notes, Int16List? audio) onTake;

  const MultitrackTakeScreen({
    super.key,
    required this.input,
    required this.part,
    required this.session,
    required this.metronome,
    required this.onTake,
    this.click,
    this.clock,
    this.delayMs = 0,
    this.scheduleClicks,
  });

  /// How long a take's result shows before the next (or the way back).
  static const resultMs = 3000;

  @override
  State<MultitrackTakeScreen> createState() => _MultitrackTakeScreenState();
}

class _MultitrackTakeScreenState extends State<MultitrackTakeScreen>
    with SingleTickerProviderStateMixin {
  static const _in = MultitrackRules.countIn,
      _len = MultitrackRules.length,
      _early = SpeedRules.earlyBeats;
  late final Ticker _ticker;
  StreamSubscription<CalFrame>? _sub;
  StreamSubscription<Uint8List>? _pcmSub;
  ClickPlayer? _player;
  void Function({required bool accent})? _click;
  ClickScheduler? _scheduler;
  VoidCallback? _releaseMic;
  final _epoch = DateTime.now();

  final _pitches = SpeedPitchLog();
  List<List<SpeedReading>> _readings = [];
  int _passStart = 0;
  int _take = 0;

  /// The take's judged notes (null: still playing), whether its audio is
  /// in and it's been handed over, and when its result stops showing.
  List<SpeedNote>? _judged;
  bool _handed = false, _kept = false;
  int? _resultUntil;
  bool _finished = false;

  /// The take's sound once handed over, to hear it back; and whether
  /// that's been asked for, which holds the result until the player says
  /// what next.
  Int16List? _audio;
  bool _held = false;

  /// The take was judged but the mic didn't record all of it: it isn't
  /// counted, and waits for the player.
  bool _micMissed = false;
  final _playback = _MixPlayer();

  // The mic's sound: its chunks since the take's count-in, and when its
  // first sample was (ms, the screen's clock): the earliest any chunk
  // puts it, as a chunk comes as late as the phone gets round to it.
  var _pcm = BytesBuilder(copy: true);
  int _pcmSamples = 0;
  double? _pcmStart;

  // The latest chunk's: where it puts the first sample, and when it came.
  // Far later than [_pcmStart]: sound went missing in between.
  double? _pcmLastStart;
  int? _pcmLastAt;

  // Live.
  int? _position;
  final _speed = SlideSpeedometer();
  double? _cents;
  final _band = CentsBand();

  Metronome get _m => widget.metronome;
  LongTonesInput get _input => widget.input.notes;
  List<int> get _notes => widget.session.chorale.parts[widget.part];
  int get _now =>
      widget.clock?.call() ?? DateTime.now().difference(_epoch).inMilliseconds;
  int get _waitMs => _scheduler != null ? 150 : widget.delayMs;

  @override
  void initState() {
    super.initState();
    _input.ensureMic?.call();
    () async {
      final release = await widget.input.holdMic?.call();
      if (!mounted) {
        release?.call();
      } else {
        _releaseMic = release;
      }
    }();
    _m.click = _click = ({required bool accent}) => widget.click != null
        ? widget.click!(accent: accent)
        : (_player ??= ClickPlayer()).click(accent: accent);
    _scheduler = widget.scheduleClicks?.call(_epoch);
    _m.scheduler = _scheduler;
    // The last note's last beat is the last click.
    _m.lastBeat = _len - 1;
    _m.bpm = MultitrackRules.bpm;
    _startTake();
    _sub = _input.frames.listen(_frame);
    _pcmSub = widget.input.pcm.listen(_addPcm);
    _ticker = createTicker((_) => _tick())..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _sub?.cancel();
    _pcmSub?.cancel();
    _releaseMic?.call();
    if (identical(_m.click, _click)) {
      _m.stop();
      _m.click = null;
      _m.scheduler = null;
      _m.lastBeat = null;
    }
    _player?.dispose();
    _playback.dispose();
    super.dispose();
  }

  /// The mic on and recording: playing a take back takes Android's audio
  /// focus and the recorder pauses; held again, it's woken. The new hold
  /// first, then the old let go, so the mic is never let go between.
  Future<void> _wakeMic() async {
    final hold = widget.input.holdMic;
    if (hold == null) return;
    final release = await hold();
    if (!mounted) {
      release();
      return;
    }
    final old = _releaseMic;
    _releaseMic = release;
    old?.call();
  }

  /// The take heard back: no going on by itself after.
  void _playBack() {
    final a = _audio;
    if (a == null) return;
    setState(() {
      _held = true;
      _resultUntil = null;
    });
    _playback.play(
      'take',
      wavBytes(a.buffer.asUint8List(), widget.input.sampleRate),
    );
  }

  Future<void> _again() async {
    await _playback.stop();
    await _wakeMic();
    if (!mounted) return;
    setState(() {
      _held = false;
      _startTake();
    });
  }

  void _back() {
    _playback.stop();
    _finished = true;
    Navigator.of(context).pop();
  }

  void _startTake() {
    _take++;
    _audio = null;
    _micMissed = false;
    // Woken for every take after the first (held since initState).
    if (_take > 1) unawaited(_wakeMic());
    _readings = [for (final _ in _notes) <SpeedReading>[]];
    _judged = null;
    _handed = false;
    _kept = false;
    // The sound before this take isn't needed: dropped, and the clock
    // found again from this take's chunks (the mic may have paused in
    // between: its old clock would be off by the pause).
    _pcmStart = null;
    _pcmLastStart = null;
    _pcmLastAt = null;
    _pcm = BytesBuilder(copy: true);
    _pcmSamples = 0;
    final from = _now + (_scheduler != null ? Metronome.lookaheadMs : 0);
    _m.start(from, countIn: _in);
    _passStart = from + (_in * _m.msPerBeat).round();
  }

  void _addPcm(Uint8List chunk) {
    if (chunk.isEmpty) return;
    final rate = widget.input.sampleRate;
    _pcm.add(chunk);
    _pcmSamples += chunk.length ~/ 2;
    final now = _now;
    final start = now - _pcmSamples * 1000 / rate;
    if (_pcmStart == null || start < _pcmStart!) _pcmStart = start;
    _pcmLastStart = start;
    _pcmLastAt = now;
  }

  /// Sound lost in the take, past what chunks coming late explain (ms).
  static const _pcmGapMs = 250;

  /// The take's sound, around its notes; null: the mic didn't record all
  /// of it (none, a pause, or it stopped before the end).
  Int16List? _takeAudio() {
    final start = _pcmStart;
    final lastStart = _pcmLastStart, lastAt = _pcmLastAt;
    if (start == null || lastStart == null || lastAt == null) return null;
    if (_pcmSamples == 0) return null;
    // Started after the take's sound begins, or stopped before it ends.
    if (start > _passStart + takeAudioFromMs + _pcmGapMs) return null;
    if (lastAt < _passStart + takeAudioToMs) return null;
    // A gap: the latest chunk puts the start well after the earliest.
    if (lastStart - start > _pcmGapMs) return null;
    final bytes = _pcm.toBytes();
    final pcm = Int16List.view(bytes.buffer, 0, bytes.length ~/ 2);
    return takeAudio(pcm, widget.input.sampleRate, start.round(), _passStart);
  }

  void _frame(CalFrame f) {
    if (_finished) return;
    final now =
        (widget.clock == null ? f.t.difference(_epoch).inMilliseconds : _now) -
        widget.delayMs;
    _pitches.addFrame(f, now);
    final beat = (now - _passStart) / _m.msPerBeat;
    final raw = f.mm;
    if (raw != null) {
      _position = holdPosition(_position, _input.cal.semitonesFromMm(raw));
      _speed.add(now, raw);
    }
    final at = MultitrackRules.noteAt(beat);
    final playing = _judged == null && at != null;
    final live = _notes[at ?? (beat < 0 ? 0 : _notes.length - 1)];
    final c = speedCentsOff(f.freq, live);
    _cents = c != null && c.abs() <= 50 ? c : null;
    _band.add(f.t, _cents == null ? null : live, _cents);
    if (!playing) return;
    final j = at;
    final midi = _notes[j];
    final mm = raw == null || raw > SpeedRules.slideJudgedToMm
        ? null
        // Any spot this horn gives the note, a valve's too: on an F horn
        // C3 is 1st with the trigger as much as 6th without.
        : mmOff(_input.cal, midi, raw) ?? double.infinity;
    final ms = ((beat - MultitrackRules.startOf(j)) * _m.msPerBeat).round();
    final r = _readings[j];
    if (r.isNotEmpty && ms < r.last.ms) return;
    r.add((ms: ms, mm: mm, cents: speedCentsOff(f.freq, midi)));
  }

  void _tick() {
    if (_finished) return;
    final now = _now;
    if (_resultUntil case final until?) {
      if (now >= until) {
        _resultUntil = null;
        if (takePassed(_judged!)) {
          _finished = true;
          Navigator.of(context).pop();
          return;
        }
        _startTake();
      }
      setState(() {});
      return;
    }
    if (_m.running) _m.tick(now);
    final msPerBeat = 60000 / MultitrackRules.bpm;
    if (_judged == null &&
        (now - _waitMs - _passStart) / msPerBeat >= _len - _early) {
      _m.stop();
      // Every note starts on beat j (the half note is the last), so its
      // beat is as judgeSpeedPass puts it; its readings run to its end.
      _judged = judgeSpeedPass(
        _notes,
        _readings,
        start: _passStart,
        msPerBeat: msPerBeat,
        pitches: _pitches,
      );
    }
    if (_judged != null &&
        !_handed &&
        now >= _passStart + takeAudioToMs + 100) {
      _handed = true;
      _audio = _takeAudio();
      if (_audio == null) {
        // Never a take without its sound: not counted, and nothing goes
        // on until the player says.
        _micMissed = true;
        _held = true;
      } else {
        _kept = widget.onTake(_judged!, _audio);
        _resultUntil = now + MultitrackTakeScreen.resultMs;
      }
    }
    setState(() {});
  }

  Widget _button({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) => OutlinedButton.icon(
    key: key,
    style: OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(Seventh.buttonHeight),
      foregroundColor: Seventh.text,
      side: const BorderSide(color: Seventh.line),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Seventh.buttonRadius),
      ),
    ),
    onPressed: onPressed,
    icon: Icon(icon, size: 18),
    label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
  );

  @override
  Widget build(BuildContext context) {
    final judged = _judged;
    final beat = judged != null
        ? _len.toDouble()
        : (_now - widget.delayMs - _passStart) / _m.msPerBeat;
    final passed = takePassed(judged ?? const []);
    final s = widget.session;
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
                          'PART ${widget.part + 1} OF 4 · TAKE $_take',
                          key: const Key('multitrack-take'),
                          style: Seventh.label,
                        ),
                        const SizedBox(height: 2),
                        const Text('Multitrack', style: Seventh.screenTitle),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('multitrack-stop'),
                    tooltip: 'Stop',
                    color: Seventh.muted,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              MultitrackScore(
                chorale: s.chorale,
                lit: widget.part,
                beat: beat + _in,
                passed: [for (var i = 0; i < 4; i++) s.passed(i)],
              ),
              const SizedBox(height: 10),
              BeatCounts(
                counts: beat < 0 ? _in : _len,
                beat: judged != null
                    ? null
                    : beat < 0
                    ? beat + _in
                    : beat,
              ),
              const SizedBox(height: 12),
              SpeedLiveCard(
                position: _position,
                speed: _speed.now,
                peak: _speed.peak,
                lastMove: null,
                cents: _cents,
                band: _cents == null ? null : _band.range,
              ),
              const SizedBox(height: 12),
              if (judged != null) ...[
                Text(
                  _micMissed
                      ? "The mic didn't record that take, so it doesn't count"
                      : passed
                      ? _kept || !s.passed(widget.part)
                            ? 'Clean! ${thousands(takePoints(judged))} points'
                            : 'Clean, ${thousands(takePoints(judged))}: '
                                  'your ${thousands(s.pointsOf(widget.part))} '
                                  'take stays'
                      : _held
                      ? 'Not clean'
                      : 'Not clean. Again…',
                  key: const Key('multitrack-verdict'),
                  style: Seventh.heading.copyWith(
                    color: _micMissed
                        ? Seventh.off
                        : passed
                        ? Seventh.inTune
                        : Seventh.close,
                  ),
                ),
                const SizedBox(height: 8),
                MultitrackBreakdown.take(
                  chorale: s.chorale,
                  part: widget.part,
                  take: judged,
                  // The sound starts takeAudioFromMs before beat 0.
                  cursor: _playback.playing == null
                      ? null
                      : (_playback.position.inMilliseconds + takeAudioFromMs) /
                            _m.msPerBeat,
                ),
                if (_handed && _audio != null) ...[
                  const SizedBox(height: 10),
                  _button(
                    key: const Key('multitrack-take-play'),
                    icon: _playback.playing == null
                        ? Icons.play_arrow_rounded
                        : Icons.stop_rounded,
                    label: _playback.playing == null ? 'Play it back' : 'Stop',
                    onPressed: _playback.playing == null
                        ? _playBack
                        : _playback.stop,
                  ),
                ],
                if (_held) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _button(
                          key: const Key('multitrack-take-again'),
                          icon: Icons.fiber_manual_record,
                          label: 'Record again',
                          onPressed: _again,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _button(
                          key: const Key('multitrack-take-back'),
                          icon: Icons.arrow_back_rounded,
                          label: 'Back',
                          onPressed: _back,
                        ),
                      ),
                    ],
                  ),
                ],
              ] else if (beat >= -_early)
                Row(
                  children: [
                    for (final (j, midi) in _notes.indexed)
                      Expanded(
                        child: SpeedHoldBox(
                          key: Key('multitrack-hold-$j'),
                          midi: midi,
                          fill:
                              ((beat - MultitrackRules.startOf(j)) /
                                      (MultitrackRules.beats[j] - _early))
                                  .clamp(0.0, 1.0),
                          note: measureSpeedNote(
                            _readings[j],
                            next: speedNextCents(_notes, j),
                          ),
                        ),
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

/// All four parts in: the score, how many tries, the mix to hear and
/// share, and the leaderboard.
/// Each part's kept take on its staff: a line where each note landed
/// (green near the beat, amber off it, red out at the edge) and, under
/// the note, how sharp or flat it sat.
class MultitrackBreakdown extends StatelessWidget {
  final Chorale chorale;

  /// The takes shown: part number, then its notes as played.
  final List<(int, List<SpeedNote>)> takes;

  /// Where a take playing back has got to (beats from its first note):
  /// a blue line there. Null: not playing.
  final double? cursor;

  /// The playing-back line's colour.
  static const cursorColor = Color(0xFF64B5F6);

  /// Every part's kept take.
  MultitrackBreakdown({
    super.key,
    required MultitrackSession session,
    this.cursor,
  }) : chorale = session.chorale,
       takes = [
         for (final (i, b) in session.best.indexed)
           if (b != null) (i, b),
       ];

  /// One take of [part], as soon as it's judged.
  MultitrackBreakdown.take({
    super.key,
    this.chorale = Chorale.bFlat,
    required int part,
    required List<SpeedNote> take,
    this.cursor,
  }) : takes = [(part, take)];

  static const _bpm = MultitrackRules.bpm;

  /// "♯12¢", "♭8¢", "0¢"; "–" for no pitch.
  static String centsLabel(double? c) {
    if (c == null) return '–';
    final r = c.round();
    if (r == 0) return '0¢';
    return r > 0 ? '♯$r¢' : '♭${-r}¢';
  }

  /// The landing line's colour: X or 10, 9 to 7, then 6 or late.
  static Color timingColor(int arriveMs) {
    final d = arriveMs.abs();
    if (d <= SpeedRules.timingRings[1]) return Seventh.inTune;
    if (d <= SpeedRules.timingRings.last) return Seventh.close;
    return Seventh.off;
  }

  /// The label's colour: the pitch's ring alone.
  static Color pitchColor(double? cents) {
    if (cents == null) return Seventh.off;
    final r = SpeedRules.ring(null, cents);
    if (r >= 10) return Seventh.inTune;
    if (r >= 8) return Seventh.close;
    return Seventh.off;
  }

  @override
  Widget build(BuildContext context) {
    const first = MultitrackScore._in * 1.0;
    final perMs = 1 / SpeedRules.msPerBeat(_bpm);
    return Container(
      key: const Key('multitrack-breakdown'),
      padding: const EdgeInsets.fromLTRB(0, 10, 12, 10),
      decoration: BoxDecoration(
        color: Seventh.card,
        borderRadius: BorderRadius.circular(Seventh.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, take) in takes)
            if (chorale.parts[i] case final part)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 30,
                      child: Text(
                        '${i + 1}',
                        textAlign: TextAlign.center,
                        style: Seventh.mono.copyWith(
                          fontWeight: FontWeight.w700,
                          color: Seventh.body,
                        ),
                      ),
                    ),
                    Expanded(
                      child: ScrollingStaff(
                        key: Key('multitrack-breakdown-$i'),
                        // The notes and the bar's rest: no count-in.
                        events: MultitrackScore.eventsOf(part).sublist(1),
                        beat: first - 0.35,
                        range: StaffRange.of(part, [
                          Clef.bass,
                        ], keySig: chorale.keySig),
                        keySig: chorale.keySig,
                        background: Seventh.card,
                        space: 8,
                        beatWidth: 2.2,
                        playhead: false,
                        marks: [
                          for (final (j, n) in take.indexed)
                            if (n.arriveMs case final a?)
                              (
                                beat:
                                    first +
                                    MultitrackRules.startOf(j) +
                                    a * perMs,
                                color: timingColor(a),
                              ),
                          if (cursor case final c?)
                            (beat: first + c, color: cursorColor),
                        ],
                        labels: [
                          for (final (j, n) in take.indexed)
                            (
                              beat: first + MultitrackRules.startOf(j),
                              text: centsLabel(n.cents),
                              color: pitchColor(n.cents),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          const Padding(
            padding: EdgeInsets.only(left: 14),
            child: Text(
              'Line: where the note landed · ♯ sharp · ♭ flat',
              style: Seventh.small,
            ),
          ),
        ],
      ),
    );
  }
}

class MultitrackEndScreen extends StatefulWidget {
  final MultitrackSession session;
  final Uint8List? wav;
  final String? keepNote;
  final Future<PostedRound?> Function(int score)? post;

  const MultitrackEndScreen({
    super.key,
    required this.session,
    this.wav,
    this.keepNote,
    this.post,
  });

  @override
  State<MultitrackEndScreen> createState() => _MultitrackEndScreenState();
}

class _MultitrackEndScreenState extends State<MultitrackEndScreen>
    with SingleTickerProviderStateMixin {
  // The blue line follows the mix as it plays.
  late final Ticker _ticker;

  PostedRound? _posted;
  String? _postError;
  bool _posting = false;
  final _player = _MixPlayer();
  static const _id = 'end';

  @override
  void initState() {
    super.initState();
    // Frames only while it plays.
    _ticker = createTicker((_) => setState(() {}));
    _player.addListener(() {
      if (!mounted) return;
      final on = _player.playing != null;
      if (on && !_ticker.isActive) _ticker.start();
      if (!on && _ticker.isActive) _ticker.stop();
      setState(() {});
    });
    if (widget.post != null) _post();
    // Heard straight away: that's what it was all for.
    if (widget.wav case final w?) _player.play(_id, w);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _post() async {
    setState(() => _posting = true);
    try {
      final p = await widget.post!(widget.session.score);
      if (mounted) setState(() => _posted = p);
    } on ApiException catch (e) {
      if (mounted) setState(() => _postError = e.message);
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  /// Where the mix has got to (beats from the first note); null: not
  /// playing. Its sound starts takeAudioFromMs before beat 0.
  double? _cursor() {
    if (_player.playing == null) return null;
    return (_player.position.inMilliseconds + takeAudioFromMs) /
        SpeedRules.msPerBeat(MultitrackRules.bpm);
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
    final s = widget.session;
    final online = _online;
    final wav = widget.wav;
    return Scaffold(
      backgroundColor: Seventh.ground,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text(s.chorale.title.toUpperCase(), style: Seventh.label),
            const SizedBox(height: 4),
            const Text('All four parts', style: Seventh.screenTitle),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  thousands(s.score),
                  key: const Key('multitrack-score'),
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
              '${s.totalTries} ${s.totalTries == 1 ? 'try' : 'tries'} · '
              '${s.inTune} of 20 notes in the 10',
              key: const Key('multitrack-tries'),
              style: Seventh.small,
            ),
            if (online != null && online.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                online,
                key: const Key('multitrack-online'),
                style: Seventh.small.copyWith(
                  color: widget.post == null ? Seventh.close : Seventh.body,
                ),
              ),
            ],
            const SizedBox(height: 14),
            if (wav != null)
              ListenableBuilder(
                listenable: _player,
                builder: (context, _) {
                  final on = _player.playing != null;
                  return FilledButton.icon(
                    key: const Key('multitrack-play'),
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
                    onPressed: () =>
                        on ? _player.stop() : _player.play(_id, wav),
                    icon: Icon(
                      on ? Icons.stop_rounded : Icons.play_arrow_rounded,
                    ),
                    label: Text(on ? 'Stop' : 'Play all four'),
                  );
                },
              )
            else
              const Text(
                "The mic didn't record: no mix to hear.",
                style: Seventh.small,
              ),
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(
                color: Seventh.card,
                borderRadius: BorderRadius.circular(Seventh.cardRadius),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < s.best.length; i++)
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
                              'Part ${i + 1}',
                              style: Seventh.heading.copyWith(fontSize: 15),
                            ),
                          ),
                          SizedBox(
                            width: 80,
                            child: Text(
                              '${s.tries[i]} ${s.tries[i] == 1 ? 'try' : 'tries'}',
                              textAlign: TextAlign.right,
                              style: Seventh.small,
                            ),
                          ),
                          SizedBox(
                            width: 72,
                            child: Text(
                              thousands(s.pointsOf(i)),
                              textAlign: TextAlign.right,
                              style: Seventh.mono.copyWith(
                                fontWeight: FontWeight.w600,
                                color: Seventh.inTune,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            MultitrackBreakdown(session: s, cursor: _cursor()),
            const SizedBox(height: 18),
            if (wav != null) ...[
              OutlinedButton.icon(
                key: const Key('multitrack-share'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(Seventh.buttonHeight),
                  foregroundColor: Seventh.text,
                  side: const BorderSide(color: Seventh.line),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Seventh.buttonRadius),
                  ),
                ),
                onPressed: () => shareMix(wav, TakeStore.newId(DateTime.now())),
                icon: const Icon(Icons.ios_share),
                label: const Text('Share the mix'),
              ),
              const SizedBox(height: 10),
            ],
            OutlinedButton(
              key: const Key('multitrack-done'),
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
