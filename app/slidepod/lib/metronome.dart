import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sound_uri.dart';
import 'take.dart';
import 'ui/seventh.dart';

/// The training drills' metronome. The beat is always shown; the click is
/// the player's choice ([clickOn], kept on this phone): on the phone's own
/// mic the click is heard with the note, so a player may turn it off.
///
/// Driven by the drill's clock: [tick] with the time in ms, as rounds are
/// ([FlashCardRound.update]). Beat 0 is the first downbeat after [start].
class Metronome extends ChangeNotifier {
  int bpm;
  final int beatsPerBar;

  /// Plays a click; [accent] on the bar's first beat.
  void Function({required bool accent})? click;

  /// Plays clicks at given times instead of [click] playing each as its
  /// beat's reached: each is handed over [lookaheadMs] ahead, so it sounds
  /// on its beat, not when a tick finds the beat gone by plus however long
  /// the phone's audio takes.
  ///
  /// The lookahead must be more than the scheduler's stream is written
  /// ahead, or every click comes too late to place and plays late: at 150
  /// ms each was heard 105 ms late on a Galaxy S21 (its stream is ~280 ms
  /// ahead; measured through the phone's mic, 2026-12-20). At 500 they're
  /// placed, and steady. It also rides out a slow frame or two.
  ClickScheduler? scheduler;
  static const lookaheadMs = 500;

  /// Beats past this aren't clicked (null: every one): a drill whose bar
  /// ends there and that counts the next one in itself.
  int? lastBeat;

  bool _clickOn;
  final SharedPreferences? _prefs;

  static const _clickKey = 'training_click';
  static const minBpm = 40, maxBpm = 120;

  Metronome({
    this.bpm = 60,
    this.beatsPerBar = 4,
    this.click,
    SharedPreferences? prefs,
  }) : _prefs = prefs,
       _clickOn = prefs?.getBool(_clickKey) ?? true;

  bool get clickOn => _clickOn;

  Future<void> setClickOn(bool on) async {
    _clickOn = on;
    notifyListeners();
    await _prefs?.setBool(_clickKey, on);
  }

  void setBpm(int b) {
    bpm = b.clamp(minBpm, maxBpm);
    notifyListeners();
  }

  double get msPerBeat => 60000 / bpm;

  int? _startMs;
  int _lastClicked = -1 << 30;
  double _beat = 0;

  /// When beat 0 is (ms; null: stopped).
  int? get startMs => _startMs;

  bool get running => _startMs != null;

  /// Beats since beat 0 (negative before it).
  double get beat => _beat;

  /// Starts at [nowMs] with [countIn] beats before beat 0 (clicked too;
  /// the first not if [firstClicked]: it was handed to the [scheduler]
  /// already, to be on time).
  void start(int nowMs, {int countIn = 0, bool firstClicked = false}) {
    // A scheduler's clicks still to come were for the last start.
    scheduler?.cancelFrom(firstClicked ? nowMs + 1 : nowMs);
    _startMs = nowMs + (countIn * msPerBeat).round();
    _lastClicked = -countIn - (firstClicked ? 0 : 1);
    _beat = -countIn.toDouble();
    tick(nowMs);
  }

  void stop() {
    _startMs = null;
    scheduler?.cancelFrom(-1 << 52);
    notifyListeners();
  }

  /// When beat [b] is (ms).
  int timeOf(int b) => _startMs! + (b * msPerBeat).round();

  /// Beat at [nowMs]; clicks each beat as it's reached.
  double beatAt(int nowMs) =>
      _startMs == null ? 0 : (nowMs - _startMs!) / msPerBeat;

  void tick(int nowMs) {
    if (_startMs == null) return;
    _beat = beatAt(nowMs);
    final s = scheduler;
    // The beats to click: reached, or with a scheduler about to be.
    final upTo = s == null ? _beat.floor() : beatAt(nowMs + lookaheadMs).floor();
    final last = lastBeat;
    while (_lastClicked < upTo) {
      final b = ++_lastClicked;
      if (!_clickOn || (last != null && b > last)) continue;
      final accent = b % beatsPerBar == 0;
      if (s != null) {
        s.at(timeOf(b), accent: accent);
      } else if (b == upTo) {
        // Without one, a beat gone by isn't clicked late (a slow tick).
        click?.call(accent: accent);
      }
    }
    notifyListeners();
  }
}

/// Plays clicks at set times (ms, on the clock the metronome runs on).
abstract interface class ClickScheduler {
  /// A click at [atMs]: on time if it's far enough ahead, else at once.
  void at(int atMs, {required bool accent});

  /// Drops the clicks from [fromMs] on that haven't sounded yet.
  void cancelFrom(int fromMs);
}

/// A short woodblock-like click: [accent] higher and louder.
Uint8List clickWav({bool accent = false, int sampleRate = 22050}) =>
    wavBytes(
      clickPcm(accent: accent, sampleRate: sampleRate).buffer.asUint8List(),
      sampleRate,
    );

/// [clickWav]'s samples.
Int16List clickPcm({bool accent = false, int sampleRate = 22050}) {
  final n = sampleRate * 40 ~/ 1000;
  final f = accent ? 1760.0 : 1320.0;
  final amp = accent ? 0.9 : 0.6;
  final pcm = Int16List(n);
  for (var i = 0; i < n; i++) {
    final t = i / sampleRate;
    final env = math.exp(-t * 140);
    pcm[i] = (math.sin(2 * math.pi * f * t) * env * amp * 32767).round().clamp(
      -32768,
      32767,
    );
  }
  return pcm;
}

/// Plays [clickWav]s: a player each for the accent and the beat, loaded
/// once, so a click starts without decoding.
class ClickPlayer {
  Future<AudioPlayer>? _beat, _accent;
  bool _disposed = false;

  Future<AudioPlayer> _load(bool accent) async {
    final p = AudioPlayer();
    await p.setAudioSource(
      AudioSource.uri(
        await wavUri(clickWav(accent: accent), accent ? 'accent' : 'click'),
      ),
    );
    return p;
  }

  /// Errors (no audio output) are swallowed: the beat is shown anyway.
  /// Clicks while a player loads share that load.
  Future<void> click({required bool accent}) async {
    if (_disposed) return;
    try {
      final p = await (accent
          ? (_accent ??= _load(true))
          : (_beat ??= _load(false)));
      // Disposed while it loaded: [dispose] releases it; don't play.
      if (_disposed) return;
      await p.seek(Duration.zero);
      p.play();
    } catch (_) {}
  }

  /// Releases the players, including any still loading.
  void dispose() {
    _disposed = true;
    for (final f in [_beat, _accent]) {
      f?.then((p) => p.dispose(), onError: (_) {});
    }
  }
}

/// The counts of a held note, 1 to [counts]: those gone filled, the one
/// now lit, those to come outlined.
class BeatCounts extends StatelessWidget {
  final int counts;

  /// Beats into the note (0 = its first count); null: not playing it.
  final double? beat;

  const BeatCounts({super.key, this.counts = 8, required this.beat});

  @override
  Widget build(BuildContext context) {
    final now = beat?.floor();
    return Semantics(
      label: now == null || now < 0 || now >= counts
          ? null
          : 'Count ${now + 1} of $counts',
      excludeSemantics: true,
      child: Row(
        children: [
          for (var i = 0; i < counts; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Container(
                key: Key('count-${i + 1}${i == now ? '-now' : ''}'),
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i == now
                      ? Seventh.accent
                      : now != null && i < now
                      ? Seventh.raised
                      : null,
                  border: now == null || i > now
                      ? Border.all(color: Seventh.line)
                      : null,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: i == now
                      ? [
                          BoxShadow(
                            color: Seventh.accent.withValues(alpha: .3),
                            spreadRadius: 3,
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  '${i + 1}',
                  style: Seventh.mono.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: i == now ? Seventh.onAccent : Seventh.muted,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The tempo control and the click switch, for a drill's setup.
class TempoControl extends StatelessWidget {
  final Metronome metronome;
  const TempoControl({super.key, required this.metronome});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: metronome,
    builder: (context, _) {
      final m = metronome;
      Widget step(IconData icon, String tip, int by, String key) => IconButton(
        key: Key(key),
        tooltip: tip,
        color: Seventh.text,
        onPressed:
            (by < 0 ? m.bpm > Metronome.minBpm : m.bpm < Metronome.maxBpm)
            ? () => m.setBpm(m.bpm + by)
            : null,
        icon: Icon(icon),
      );
      return Column(
        children: [
          Row(
            children: [
              const Expanded(child: Text('Tempo', style: Seventh.heading)),
              step(Icons.remove, 'Slower', -4, 'bpm-down'),
              SizedBox(
                width: 72,
                child: Text(
                  '${m.bpm} bpm',
                  key: const Key('bpm'),
                  textAlign: TextAlign.center,
                  style: Seventh.mono.copyWith(color: Seventh.text),
                ),
              ),
              step(Icons.add, 'Faster', 4, 'bpm-up'),
            ],
          ),
          MergeSemantics(
            child: Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Click', style: Seventh.heading),
                      SizedBox(height: 2),
                      Text(
                        'The beat is always shown. Off, the phone stays '
                        'quiet.',
                        style: Seventh.small,
                      ),
                    ],
                  ),
                ),
                Switch(
                  key: const Key('click'),
                  activeThumbColor: Seventh.ground,
                  activeTrackColor: Seventh.accent,
                  value: m.clickOn,
                  onChanged: m.setClickOn,
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
