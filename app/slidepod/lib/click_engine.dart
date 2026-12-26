import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'metronome.dart';

/// The phone's scheduled clicks (android/.../ClickEngine.kt, and iOS's in
/// ios/Runner/AppDelegate.swift): each sounds at the time it's given, the
/// audio path's own delay allowed for, so the click a player hears is on
/// the beat the drill keeps.
///
/// [open] starts its stream (null where there's none: the web, a failure;
/// the metronome's plain [ClickPlayer] stays). [on] gives a
/// [ClickScheduler] on a screen's clock; [close] stops it.
class NativeClicks {
  static const _ch = MethodChannel('app.seventh/clicks');

  /// How long after its time a click is heard (ms): what the stream's
  /// timestamps don't cover (the speaker's path). The phone's mic heard 19
  /// clicks 27.3 ms late, all within half a millisecond (Galaxy S21,
  /// 2026-12-20; the pod's pitch measured against the same mic, so the
  /// mic's own delay cancels). iOS's engine places each click by the
  /// output's own latency, the speaker's path included: none left (not yet
  /// measured).
  static int get heardLateMs =>
      defaultTargetPlatform == TargetPlatform.iOS ? 0 : 27;

  NativeClicks._();

  static Future<NativeClicks?> open() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return null;
    }
    try {
      final rate = await _ch.invokeMethod<int>('rate') ?? 48000;
      Uint8List pcm(bool accent) => Uint8List.sublistView(
        clickPcm(accent: accent, sampleRate: rate),
      );
      await _ch.invokeMethod('start', {
        'rate': rate,
        'beat': pcm(false),
        'accent': pcm(true),
      });
      return NativeClicks._();
    } catch (_) {
      return null;
    }
  }

  /// Clicks on a clock whose 0 is [epoch].
  ClickScheduler on(DateTime epoch) => _Scheduler(epoch.millisecondsSinceEpoch);

  /// How long the stream takes to play what's written now (ms; a check).
  Future<double?> latencyMs() async {
    try {
      return await _ch.invokeMethod<double>('latency');
    } catch (_) {
      return null;
    }
  }

  Future<void> close() async {
    try {
      await _ch.invokeMethod('stop');
    } catch (_) {}
  }
}

class _Scheduler implements ClickScheduler {
  final int epochMs;
  _Scheduler(this.epochMs);

  @override
  void at(int atMs, {required bool accent}) {
    NativeClicks._ch
        .invokeMethod('at', {'ms': epochMs + atMs, 'accent': accent})
        .catchError((_) {});
  }

  @override
  void cancelFrom(int fromMs) {
    // Before any time at all: every one.
    final ms = fromMs < -(1 << 40) ? -1 : epochMs + fromMs;
    NativeClicks._ch.invokeMethod('cancelFrom', {'ms': ms}).catchError((_) {});
  }
}
