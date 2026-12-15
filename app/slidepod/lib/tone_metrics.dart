import 'dart:math' as math;

/// Measures a held note for the training drills: how in tune it is, how
/// steady, how long it actually sounded, and how far it was lipped (the
/// note against what the horn plays where the slide is,
/// [SlideCalibration.lipCents]). Raw measurements only; each drill scores
/// them its own way.
///
/// Fed every pitch reading over the note ([add]). The attack ([attackMs]
/// from the first sound) is left out of tuning and steadiness: every note
/// starts a little off and settles.
class ToneMetrics {
  final int attackMs;

  /// Readings in a row that make a lipping reading (a moving median), so a
  /// single bad pitch or slide reading isn't "the most lipped".
  final int lipWindow;

  ToneMetrics({this.attackMs = 300, this.lipWindow = 5});

  int? _startMs, _lastMs, _firstSoundMs;

  /// Whether the last reading had a pitch: the time up to the next one is
  /// charged to it.
  bool _sounding = false;
  int _soundedMs = 0;
  final _cents = <double>[];
  final _lips = <double>[];
  final _recentLip = <double>[];
  double? _mostLipped;

  /// A reading at [ms]: [cents] from the target (null: no pitch), and
  /// [lipCents] how far the pitch is bent from where the slide is (null:
  /// no slide reading).
  void add(int ms, double? cents, {double? lipCents}) {
    _startMs ??= ms;
    final dt = _lastMs == null ? 0 : ms - _lastMs!;
    _lastMs = ms;
    if (_sounding) _soundedMs += dt;
    _sounding = cents != null;
    if (cents == null) {
      _recentLip.clear();
      return;
    }
    _firstSoundMs ??= ms;
    if (ms - _firstSoundMs! < attackMs) return;
    _cents.add(cents);
    if (lipCents == null) {
      // A gap in the slide readings: the window starts over.
      _recentLip.clear();
    } else {
      _lips.add(lipCents);
      _recentLip.add(lipCents);
      if (_recentLip.length > lipWindow) _recentLip.removeAt(0);
      if (_recentLip.length == lipWindow) {
        final m = _median(_recentLip);
        if (_mostLipped == null || m.abs() > _mostLipped!.abs()) {
          _mostLipped = m;
        }
      }
    }
  }

  /// Readings measured (after the attack).
  int get readings => _cents.length;

  /// How far off the note sat: the median, so a crack doesn't swing it.
  /// Null with nothing measured.
  double? get inTune => _cents.isEmpty ? null : _median(_cents);

  /// How much the pitch wandered: the standard deviation (± cents) about
  /// its own centre.
  double? get steadiness {
    if (_cents.length < 2) return null;
    final mean = _cents.reduce((a, b) => a + b) / _cents.length;
    final v =
        _cents.map((c) => (c - mean) * (c - mean)).reduce((a, b) => a + b) /
        _cents.length;
    return math.sqrt(v);
  }

  /// Ms the note sounded, of the time measured.
  int get soundedMs => _soundedMs;
  int get spanMs => _startMs == null ? 0 : _lastMs! - _startMs!;

  /// The share of the time the note sounded (0–1).
  double get held => spanMs == 0 ? 0 : _soundedMs / spanMs;

  /// The most lipped the note got (signed cents: + bent sharp), over
  /// [lipWindow] readings. Null without slide readings.
  double? get mostLipped => _mostLipped;

  /// The usual lipping: the median.
  double? get lipping => _lips.isEmpty ? null : _median(_lips);

  static double _median(List<double> xs) {
    final s = [...xs]..sort();
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
  }
}

/// Whether a note has settled: the pitch still for [holdMs]. Target
/// Practice shows where a shot landed only once it has.
///
/// Only the pitch has to hold still. The slide's reading wanders on its own
/// out past 5th (the crossbar is a weak return there: ±10 mm at 6th, ±30 mm
/// at 7th on a still slide), so asking it to be still too left shots
/// there never landing. Where the slide was is the median of its readings
/// over the still stretch, which most of that wander cancels out of.
class Settle {
  final int holdMs;

  /// How far the pitch may wander (cents) while still counting as still.
  final double centsTolerance;

  /// Readings each pitch is the median of; the longest pitch dropout (ms)
  /// that doesn't start it over.
  final int smooth, gapMs;

  Settle({
    this.holdMs = 400,
    this.centsTolerance = 8,
    this.smooth = 5,
    this.gapMs = 150,
  });

  final _window = <(int, double, double)>[];
  final _recent = <double>[];
  int? _lastPitchMs;
  (double mm, double cents)? _settled;

  /// Where it settled (the slide's median, the pitch's mean over the still
  /// stretch); null until then.
  (double mm, double cents)? get settled => _settled;
  bool get isSettled => _settled != null;

  void reset() {
    _window.clear();
    _recent.clear();
    _lastPitchMs = null;
    _settled = null;
  }

  /// A reading: the slide at [mm] and the pitch [cents] off (null: no
  /// pitch, which starts it over). Once settled it stays so until [reset].
  void add(int ms, double mm, double? cents) {
    if (_settled != null) return;
    // A pitch dropout this short (the pod's pitch blinks out on low notes)
    // doesn't start it over; a longer one does, whichever reading shows it
    // (the pitch coming back after one too).
    if (_lastPitchMs != null && ms - _lastPitchMs! > gapMs) {
      _window.clear();
      _recent.clear();
      _lastPitchMs = null;
    }
    if (cents == null) return;
    _lastPitchMs = ms;
    // Each reading as the median of the last few: a single stray (the
    // pod's pitch jumping octaves for a reading on a pedal, ±20¢ jitter
    // reading to reading) mustn't break the stillness.
    _recent.add(cents);
    if (_recent.length > smooth) _recent.removeAt(0);
    _window.add((ms, mm, ToneMetrics._median(_recent)));
    // Keep only the still stretch ending now: drop from the front while
    // the newest reading is out of range of any older one.
    while (_window.length > 1 && !_still()) {
      _window.removeAt(0);
    }
    if (_window.length > 1 && ms - _window.first.$1 >= holdMs) {
      final n = _window.length;
      _settled = (
        ToneMetrics._median([for (final w in _window) w.$2]),
        _window.map((w) => w.$3).reduce((a, b) => a + b) / n,
      );
    }
  }

  bool _still() {
    var lo = double.infinity, hi = -double.infinity;
    for (final (_, _, c) in _window) {
      lo = math.min(lo, c);
      hi = math.max(hi, c);
    }
    return hi - lo <= centsTolerance;
  }
}

/// Whether the slide's reading is steady enough to judge lipping by: its
/// readings over the last [windowMs] all within [toleranceCents] of each
/// other (as slide travel, in semitones from the calibration).
///
/// Lipping compares where the slide reads with the note played. On a still
/// slide out at 7th the reading wanders 30–70 mm (half a semitone and more:
/// on a rev 0.3 pod, 2026-12-14), which read as lipping from −84¢ to +25¢
/// on a steady note. Readings that aren't steady are left out of lipping;
/// a note with none is scored without it (Long Tones and Range rules v2).
/// Measured on that pod at 10¢ over 0.3 s: steady most of the time from
/// 1st to 4th, about half at 5th–6th, about 15% at 7th.
class SlideSteady {
  final int windowMs;
  final double toleranceCents;
  SlideSteady({this.windowMs = 300, this.toleranceCents = 10});

  final _window = <(int, double)>[];

  void reset() => _window.clear();

  /// A reading: the slide [semis] out (null: no reading, which starts it
  /// over). True when the slide has been steady for the whole window.
  bool add(int ms, double? semis) {
    if (semis == null) {
      _window.clear();
      return false;
    }
    _window.add((ms, semis));
    while (ms - _window.first.$1 > windowMs) {
      _window.removeAt(0);
    }
    // A full window: its oldest reading from about [windowMs] ago (the pod
    // sends ~31 a second out there, so allow one reading short).
    if (ms - _window.first.$1 < windowMs - 50) return false;
    var lo = double.infinity, hi = -double.infinity;
    for (final (_, s) in _window) {
      lo = math.min(lo, s);
      hi = math.max(hi, s);
    }
    return (hi - lo) * 100 <= toleranceCents;
  }
}
