import 'dart:async';

import 'gliss_take.dart' show CalFrame;
import 'pitch_drift.dart';
import 'slide_calibration.dart';
import 'upper_partials.dart';

/// Keeps the calibration up to date from everything played, whatever the
/// app is showing: Live, a game, a recording, even the calibration screen.
///
/// It's one subscription to the app's reading stream (the same frames the
/// games and the calibration screen get), opened once and kept for the
/// app's life, so no screen can starve it or feed it twice. Every reading
/// goes to both learners:
///
/// - [upper]: the upper partials' (5th–8th) tuning, from long steady notes.
/// - [drift]: the whole horn moving since it was calibrated (warming up,
///   cooling, the tuning slide), from steady notes on partials 2–4.
///
/// Whether the slide is still is worked out here, from the readings, not
/// from any screen's display.
///
/// During the calibration screen the learning goes on against the current
/// calibration; if a new one is finished it replaces that one and
/// [restart] starts both learners over from it. If it's cancelled
/// nothing was lost.
class CalibrationKeeper {
  final SlideCalibration cal;
  late final UpperPartialListener upper = UpperPartialListener(cal);
  late final DriftTracker drift = DriftTracker(cal);

  /// Called when the calibration learned something worth saving (an upper
  /// partial's tuning).
  final void Function()? onLearned;

  /// Called with each note the drift moved on.
  final void Function(DriftNote note)? onDrift;

  StreamSubscription<CalFrame>? _sub;

  CalibrationKeeper(this.cal,
      {required Stream<CalFrame> frames, this.onLearned, this.onDrift}) {
    _sub = frames.listen(feed);
  }

  /// Slide speed (semitones per second) under which it counts as still.
  static const double stillBelow = 0.5;

  /// The speed is the travel over this long: reading to reading, the
  /// sensor's jitter (a few mm) alone would look like a moving slide.
  static const speedSpan = Duration(milliseconds: 200);

  /// Recent readings (time, semitones), oldest first, over [speedSpan].
  final _recent = <(DateTime, double)>[];

  /// One reading. Called by the subscription; public for tests.
  void feed(CalFrame f) {
    final mm = f.mm;
    var still = false;
    if (mm == null) {
      // Blind, or the link dropped: whatever note was going ends here.
      _recent.clear();
    } else {
      final s = cal.semitonesFromMm(mm);
      _recent.add((f.t, s));
      while (_recent.length > 2 &&
          f.t.difference(_recent[1].$1) >= speedSpan) {
        _recent.removeAt(0);
      }
      // Still once there's a span to tell by, and it barely moved over it.
      final (t0, s0) = _recent.first;
      final dt = f.t.difference(t0).inMicroseconds / 1e6;
      still = dt >= speedSpan.inMicroseconds / 1e6 * 0.75 &&
          (s - s0).abs() / dt < stillBelow;
    }

    if (upper.feed(f.t, mm ?? 0, mm == null ? null : f.freq, still: still) !=
        null) {
      onLearned?.call();
    }
    final n = drift.feed(f.t, mm, f.freq, still: still);
    if (n != null) onDrift?.call(n);
  }

  /// Starts both learners over, with no drift: a new calibration was
  /// loaded (finished on the calibration screen, or synced from the
  /// account), or [newSource] (the pod, or the mock: the mock's horn isn't
  /// this one, and its notes weren't played, so the played time goes too).
  void restart({bool newSource = false}) {
    upper.reset();
    drift.reset();
    if (newSource) drift.forgetPlayed();
    _recent.clear();
  }

  void dispose() {
    _sub?.cancel();
    _sub = null;
  }
}
