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

/// Whether a note has settled: slide and pitch both still for [holdMs].
/// Target Practice shows where a shot landed only once it has.
class Settle {
  final int holdMs;

  /// How far the slide may move (mm) and the pitch wander (cents) while
  /// still counting as still.
  final double mmTolerance, centsTolerance;

  Settle({this.holdMs = 400, this.mmTolerance = 2, this.centsTolerance = 8});

  final _window = <(int, double, double)>[];
  (double mm, double cents)? _settled;

  /// Where it settled (the means over the still stretch); null until then.
  (double mm, double cents)? get settled => _settled;
  bool get isSettled => _settled != null;

  void reset() {
    _window.clear();
    _settled = null;
  }

  /// A reading: the slide at [mm] and the pitch [cents] off (null: no
  /// pitch, which starts it over). Once settled it stays so until [reset].
  void add(int ms, double mm, double? cents) {
    if (_settled != null) return;
    if (cents == null) {
      _window.clear();
      return;
    }
    _window.add((ms, mm, cents));
    // Keep only the still stretch ending now: drop from the front while
    // the newest reading is out of range of any older one.
    while (_window.length > 1 && !_still()) {
      _window.removeAt(0);
    }
    if (_window.length > 1 && ms - _window.first.$1 >= holdMs) {
      final n = _window.length;
      _settled = (
        _window.map((w) => w.$2).reduce((a, b) => a + b) / n,
        _window.map((w) => w.$3).reduce((a, b) => a + b) / n,
      );
    }
  }

  bool _still() {
    var mmLo = double.infinity, mmHi = -double.infinity;
    var cLo = double.infinity, cHi = -double.infinity;
    for (final (_, mm, c) in _window) {
      mmLo = math.min(mmLo, mm);
      mmHi = math.max(mmHi, mm);
      cLo = math.min(cLo, c);
      cHi = math.max(cHi, c);
    }
    return mmHi - mmLo <= mmTolerance && cHi - cLo <= centsTolerance;
  }
}
