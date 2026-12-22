import 'dart:math' as math;

import 'horn.dart';

/// One update: the ToF reading (null = the sensor had none) and the pitch
/// heard at the time (null = no note).
/// [freqT]: when [freq] was heard, where that's known and isn't [t] (a
/// 0.6.12+ pod finds a pitch over a window of sound, so it's from a little
/// before its packet's distance reading); null: at [t].
/// [level]: how loud the sound was then (mg of vibration, from the same
/// window as [freq], at [freqT]); null where the pod doesn't say.
typedef CalFrame = ({
  DateTime t,
  double? mm,
  double? freq,
  DateTime? freqT,
  double? level,
});

/// Records the guided glissing on a known [partial]: the player slides in
/// and out, as many times and breaths as they like, and each of the seven
/// position boxes fills with the (ToF, pitch) pairs heard there.
///
/// Because the partial is known, every frame's pitch gives the slide
/// extension directly, with no guessing from the (uncalibrated) ToF. The
/// order doesn't matter to [SlideCalibration.addGliss] (it bins by
/// semitone), and passes both ways cancel the pitch's lag behind the slide.
///
/// - **Stopping and starting** loses nothing: the boxes keep what they have.
/// - **Which partial?** The first breath must start in 1st (pitch alone
///   can't tell this partial in 1st from another one further out). After
///   that a breath can start anywhere: it counts once its ToF reading
///   agrees with what's been heard.
/// - **Too fast** samples are dropped quietly ([tooFast] says so while it
///   lasts); the boxes just fill slower.
/// - **Short arms:** boxes 1–[requiredBoxes] must fill. The note finishes
///   then unless 6th or 7th was started, which gets [graceSeconds] more
///   playing to fill; what isn't measured, the curve's straight-line
///   extension covers. A young player who can't reach out there shouldn't
///   have to wait (someone filling the boxes in order is finished at 5th:
///   decided, 2026-12-18).
/// - **A stuck sensor** (one reading while the pitch moves) empties the
///   boxes and says so ([sensorStuck]) until the reading moves again.
class GlissTake {
  final int partial;

  /// The horn being calibrated (its pedal sets the notes), played open.
  final Horn horn;

  /// How much later the pitch reading describes the slide than the ToF
  /// reading: the YIN window is 48 ms (centre 24 ms back) plus audio
  /// buffering. Each pitch is paired with the ToF reading this much
  /// earlier. Not yet measured on the phone.
  final Duration pitchLag;

  /// Where an earlier calibration puts the slide (semitones out) for a ToF
  /// reading, if there is one: before the first breath it tells a wrong
  /// note in 1st from this note further out, which sound the same.
  final double Function(double mm)? slideAt;

  GlissTake(this.partial,
      {this.horn = Horn.tenor,
      this.pitchLag = const Duration(milliseconds: 40),
      this.slideAt});

  /// A steady note this many frames running that's nowhere on this
  /// partial is a wrong note.
  static const int strayFrames = 6;

  /// The first breath counts once it's within this many semitones of 1st.
  static const double startRange = 0.7;

  /// Silence that ends a breath.
  static const gap = Duration(milliseconds: 150);

  /// A frame-to-frame step larger than this is a glitch or a new partial;
  /// [maxOutliers] in a row end the breath (the next frame starts another,
  /// which has to agree with the boxes again).
  static const double jumpSemis = 0.6;
  static const int maxOutliers = 4;

  /// Above this (semitones/s, either way) samples are dropped.
  static const double fastPace = 2.5;

  /// The pace is how far the pitch moved over this long: frame to frame
  /// (18 ms) a few cents of wobble on a held note reads as fast.
  static const Duration paceWindow = Duration(milliseconds: 300);

  /// Seconds of slow samples that fill one box: about two slow passes.
  static const double boxSeconds = 1.5;

  /// Boxes 1st to this must fill; the rest only if reached.
  static const int requiredBoxes = 5;

  /// Once the required boxes are full, how much more playing waits for a
  /// half-filled 6th or 7th before finishing without it.
  static const double graceSeconds = 4;

  /// A later breath agrees with the boxes when its pitch is within this of
  /// what earlier samples within [agreeMm] of its ToF reading said; or,
  /// somewhere not heard yet, within [extrapolateSemis] of a straight line
  /// through everything heard. (Another partial is ≥3.9 semitones off.)
  static const double agreeSemis = 1.5;
  static const double agreeMm = 20;
  static const double extrapolateSemis = 2;

  /// Seconds of slow samples in each box, 1st–7th.
  final _fill = List<double>.filled(7, 0);

  /// How full box [p] (1–7) is, 0–1.
  double boxFill(int p) => (_fill[p - 1] / boxSeconds).clamp(0.0, 1.0);

  /// (mm, semitones from pitch) pairs heard so far.
  final samples = <(double, double)>[];

  /// Slide readings this close share their pitch for [fitSamples].
  static const double spotMm = 4;

  /// [samples] for [SlideCalibration.addGliss], each pitch replaced by the
  /// mean pitch heard with the slide at that spot (within [spotMm]). On a
  /// held note the slide stays put while the pitch wobbles: binned by pitch
  /// as it is, one spot would spread into a flat step a few tenths of a
  /// semitone wide.
  List<(double, double)> get fitSamples {
    final sum = <int, double>{}, n = <int, int>{};
    int spot(double mm) => (mm / spotMm).floor();
    for (final (mm, s) in samples) {
      final k = spot(mm);
      sum[k] = (sum[k] ?? 0) + s;
      n[k] = (n[k] ?? 0) + 1;
    }
    return [for (final (mm, _) in samples) (mm, sum[spot(mm)]! / n[spot(mm)]!)];
  }

  /// Where the pitch puts the slide now (semitones), once the note is
  /// known to be this one: a wrong note can sound like this one further
  /// out, so the marker waits for the ToF to agree.
  double? get semis =>
      _inBreath && _trust == _Trust.trusted ? _semis : null;
  double? _semis;

  /// Whether the note being played isn't this one: off this partial, or on
  /// it by pitch but not by where the slide is.
  bool wrongNote = false;
  int _stray = 0;

  /// Whether the slide is moving too fast to count right now.
  bool tooFast = false;

  /// Whether a first breath has started in 1st with the sensor reading, so
  /// this partial is known and there's something to check later breaths
  /// against.
  bool get started => _started && samples.isNotEmpty;

  /// A breath that can't be placed yet: nothing heard near this slide
  /// reading and not enough to extrapolate. Going back to 1st places it.
  bool get lost =>
      _inBreath &&
      _trust == _Trust.pending &&
      _pending.length >= lostFrames;

  /// Pending frames (~0.3 s) before a breath counts as [lost].
  static const int lostFrames = 17;

  /// The slide reading stopped moving while the pitch went on moving: the
  /// sensor is stuck. The boxes were emptied; this stays until the reading
  /// moves again.
  bool sensorStuck = false;

  /// Looking back from the newest sample (at most [stuckWindow] of them),
  /// a pitch span of [stuckSemis] with the reading within [stuckMm] is a
  /// stuck sensor: the slide covers well over 100 mm in two semitones, and
  /// the ToF's noise is a few mm.
  static const int stuckWindow = 400;
  static const double stuckSemis = 2;
  static const double stuckMm = 10;

  /// 1st–5th are full: enough to move on (the button lights), though 6th
  /// and 7th may still be filling.
  bool get requiredFull => !sensorStuck && _requiredFull;

  /// All the required boxes are full, and the 6th and 7th are full, never
  /// reached, or given up on ([graceSeconds] after 1st–5th filled).
  bool get done {
    if (sensorStuck) return false;
    for (var p = 1; p <= requiredBoxes; p++) {
      if (boxFill(p) < 1) return false;
    }
    if (_graceUsed >= graceSeconds) return true;
    for (var p = requiredBoxes + 1; p <= 7; p++) {
      if (_fill[p - 1] > 0 && boxFill(p) < 1) return false;
    }
    return true;
  }

  /// The closed-slide ToF reading. Not where the pitch says 1st (that
  /// would fold the horn's tuning into the slide's geometry): the slide
  /// can't go in past its bumpers, so it's the most-closed readings heard
  /// near 1st, where it rests at each turn and each new note.
  double? get closedMm {
    final near = [
      for (final (mm, s) in samples)
        if (s.abs() <= startRange) mm,
    ];
    if (near.isEmpty) return null;
    // Most closed first: the ToF falls or rises as the slide goes out.
    near.sort(_rising ? (a, b) => a.compareTo(b) : (a, b) => b.compareTo(a));
    // The median of the few most closed: a stray reading can't set it.
    final k = math.min(near.length,
        math.max(5, (near.length * closedShare).round()));
    return near[k ~/ 2];
  }

  /// The share of readings near 1st that are taken as closed.
  static const double closedShare = 0.03;

  /// Whether the ToF reading rises as the slide goes out.
  bool get _rising {
    final (_, slope) = _line() ?? (0.0, 1.0);
    return slope > 0;
  }

  /// Least-squares line through the samples, mm = a + b·semitones, once
  /// they span a couple of positions.
  (double, double)? _line() {
    if (samples.length < 20) return null;
    var sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0, lo = 99.0, hi = -99.0;
    for (final (mm, s) in samples) {
      sx += s;
      sy += mm;
      sxx += s * s;
      sxy += s * mm;
      lo = math.min(lo, s);
      hi = math.max(hi, s);
    }
    if (hi - lo < 1.5) return null;
    final n = samples.length;
    final b = (n * sxy - sx * sy) / (n * sxx - sx * sx);
    return ((sy - b * sx) / n, b);
  }

  final _mmHist = <(DateTime, double)>[];
  bool _started = false;
  double _graceUsed = 0;

  // The breath being heard.
  bool _inBreath = false;
  _Trust _trust = _Trust.pending;
  final _pending = <(double, double, double)>[]; // mm, semis, seconds
  DateTime? _lastHeard, _lastT;
  double? _lastS;
  final _recent = <(DateTime, double)>[]; // this breath's pitch, newest last
  // A breath's first samples, until its pace is known.
  final _unpaced = <(double?, double, double)>[]; // mm, semis, seconds
  int _outliers = 0;

  void feed(CalFrame f) {
    final t = f.t;
    if (f.mm != null) _mmHist.add((t, f.mm!));
    final keep = t.subtract(pitchLag * 2 + const Duration(milliseconds: 200));
    while (_mmHist.length > 2 && _mmHist.first.$1.isBefore(keep)) {
      _mmHist.removeAt(0);
    }

    if (sensorStuck && _mmMoved) sensorStuck = false;

    final freq = f.freq;
    final s = freq == null || freq <= 30
        ? null
        : 12 * math.log(partial * horn.f0 / freq) / math.ln2;
    // A long enough gap ends the breath, even if it was never heard as
    // quiet (a dropped link sends one quiet frame at most).
    final last = _lastHeard;
    if (s != null && last != null && t.difference(last) >= gap) {
      wrongNote = false;
      _stray = 0;
      if (_inBreath) _endBreath();
    }
    if (s != null && (s < -1 || s > 7)) {
      // A note, but nowhere on this partial.
      _semis = null;
      if (++_stray >= strayFrames) wrongNote = true;
      _lastHeard = t;
      if (_inBreath) _outlier();
      return;
    }
    if (s == null) {
      _semis = null;
      tooFast = false;
      final last = _lastHeard;
      if (last == null || t.difference(last) >= gap) {
        wrongNote = false; // quiet: ready to try again
        _stray = 0;
        if (_inBreath) _endBreath();
      }
      return;
    }
    _stray = 0;
    _lastHeard = t;
    _semis = s;
    final mm = _mmAt(t.subtract(pitchLag));

    if (!_inBreath) {
      _startBreath(t, s);
      _take(mm, s, 0);
      return;
    }
    final step = s - _lastS!;
    if (step.abs() > jumpSemis) {
      _outlier();
      return;
    }
    _outliers = 0;
    final dt = math.min(t.difference(_lastT!).inMicroseconds / 1e6, 0.1);
    _lastS = s;
    _lastT = t;
    final pace = _paceAt(t, s);
    if (pace == null) {
      // Too early in the breath to know the pace: held until it is.
      _unpaced.add((mm, s, dt));
      return;
    }
    tooFast = pace > fastPace;
    _flushUnpaced(keep: !tooFast);
    if (!tooFast) _take(mm, s, dt);
  }

  /// The held first samples of a breath: counted if the pace was slow
  /// enough, else dropped.
  void _flushUnpaced({required bool keep}) {
    final held = List.of(_unpaced);
    _unpaced.clear();
    if (!keep) return;
    for (final (m, ps, pdt) in held) {
      if (sensorStuck || !_inBreath) return; // emptied meanwhile
      _take(m, ps, pdt);
    }
  }

  /// Whether the slide reading has moved over the recent history.
  bool get _mmMoved {
    if (_mmHist.length < 3) return false;
    var lo = double.infinity, hi = double.negativeInfinity;
    for (final (_, m) in _mmHist) {
      lo = math.min(lo, m);
      hi = math.max(hi, m);
    }
    return hi - lo > stuckMm * 2;
  }

  /// Empties the boxes (the "Start over" button).
  void restart() {
    _unpaced.clear();
    sensorStuck = false;
    _clear();
  }

  void _clear() {
    _unpaced.clear();
    _fill.fillRange(0, 7, 0);
    samples.clear();
    _started = false;
    _graceUsed = 0;
    _endBreath();
    wrongNote = false;
    _stray = 0;
    _semis = null;
  }

  void _startBreath(DateTime t, double s) {
    _inBreath = true;
    _trust = _Trust.pending;
    _pending.clear();
    _lastS = s;
    _lastT = t;
    _recent
      ..clear()
      ..add((t, s));
    _outliers = 0;
    tooFast = false;
  }

  /// Semitones a second over the last [paceWindow]; null until the breath
  /// is that long.
  ///
  /// Net movement, not the path: frame to frame a held note's wobble and
  /// vibrato add up to more than [fastPace]. Quick back-and-forth inside
  /// the window cancels here, but it cancels in the fit too: both ways land
  /// in the same bins, so their opposite pitch lags average out.
  double? _paceAt(DateTime t, double s) {
    _recent.add((t, s));
    final from = t.subtract(paceWindow);
    while (_recent.length > 2 && !_recent[1].$1.isAfter(from)) {
      _recent.removeAt(0);
    }
    final (t0, s0) = _recent.first;
    final span = t.difference(t0).inMicroseconds / 1e6;
    if (span < paceWindow.inMicroseconds / 1e6 * 0.9) return null;
    return (s - s0).abs() / span;
  }

  void _endBreath() {
    // A breath too short to have a pace: judged on what it covered.
    if (_unpaced.isNotEmpty && _recent.length >= 2) {
      final (t0, s0) = _recent.first;
      final (t1, s1) = _recent.last;
      final span = t1.difference(t0).inMicroseconds / 1e6;
      _flushUnpaced(keep: span >= 0.1 && (s1 - s0).abs() / span <= fastPace);
    }
    _unpaced.clear();
    _inBreath = false;
    _recent.clear();
    _pending.clear();
    _lastHeard = _lastT = null;
    _lastS = null;
    tooFast = false;
  }

  /// A sample from the current breath: counted, held until the breath is
  /// trusted, or dropped if it isn't.
  void _take(double? mm, double s, double dt) {
    switch (_trust) {
      case _Trust.rejected:
        _judge(mm, s);
        return;
      case _Trust.trusted:
        wrongNote = false;
        _count(mm, s, dt);
      case _Trust.pending:
        _pending.add((mm ?? double.nan, s, dt));
        final ok = _check(mm, s);
        if (ok == null) return;
        if (!ok) {
          _trust = _Trust.rejected;
          _pending.clear();
          _judge(mm, s);
          return;
        }
        _trust = _Trust.trusted;
        wrongNote = false;
        _started = true;
        final held = List.of(_pending);
        _pending.clear();
        for (final (m, ps, pdt) in held) {
          if (sensorStuck) return; // emptied meanwhile
          _count(m.isNaN ? null : m, ps, pdt);
        }
    }
  }

  /// A breath that didn't count: a wrong note, or (before the first breath,
  /// with no earlier calibration to place the slide) maybe just this note
  /// not started in 1st.
  void _judge(double? mm, double s) {
    if (started) {
      wrongNote = true;
      return;
    }
    if (_slideDisagrees(mm, s)) wrongNote = true;
  }

  /// Whether a breath is on this partial: null while it can't yet tell.
  bool? _check(double? mm, double s) {
    // The first breath: only one that starts in 1st. (Another partial
    // further out can sound like this one in 1st, but not from its start
    // there: coming in or out, it enters this partial's range at an end.)
    // An earlier note's calibration, where there is one, has to agree too:
    // pitch alone can't tell this note in 1st from the next partial up
    // further out.
    // And it waits for a slide reading to check that against: trusted on
    // pitch alone, a breath could run on into readings that disagree.
    if (!started) {
      if (_pending.first.$2.abs() > startRange) return false;
      if (mm == null) return null;
      return !_slideDisagrees(mm, s);
    }
    if (mm == null) return null;
    var sum = 0.0, n = 0;
    for (final (m, ps) in samples) {
      if ((m - mm).abs() <= agreeMm) {
        sum += ps;
        n++;
      }
    }
    if (n >= 5) return (s - sum / n).abs() <= agreeSemis;
    // Somewhere not heard before: the line through what has been.
    final line = _line();
    if (line != null) {
      final (a, b) = line;
      return (s - (mm - a) / b).abs() <= extrapolateSemis;
    }
    // Or, too little heard to extrapolate, an earlier note's calibration.
    final at = slideAt;
    if (at != null) return (at(mm) - s).abs() <= extrapolateSemis;
    return null;
  }

  bool _slideDisagrees(double? mm, double s) {
    final at = slideAt;
    return at != null && mm != null && (at(mm) - s).abs() > extrapolateSemis;
  }

  void _count(double? mm, double s, double dt) {
    if (sensorStuck) return;
    final wasFull = _requiredFull;
    if (mm != null) {
      samples.add((mm, s));
      _fill[boxOf(s) - 1] += dt;
      if (_stuck()) {
        // Everything heard since it stuck is wrong, and when it stuck
        // isn't known: start the note again once it reads.
        _clear();
        sensorStuck = true;
        return;
      }
    }
    if (wasFull) _graceUsed += dt;
  }

  bool _stuck() {
    var mLo = double.infinity, mHi = double.negativeInfinity;
    var sLo = double.infinity, sHi = double.negativeInfinity;
    final from = math.max(0, samples.length - stuckWindow);
    for (var i = samples.length - 1; i >= from; i--) {
      final (m, ps) = samples[i];
      mLo = math.min(mLo, m);
      mHi = math.max(mHi, m);
      if (mHi - mLo > stuckMm) return false; // it moves (the usual case)
      sLo = math.min(sLo, ps);
      sHi = math.max(sHi, ps);
      if (sHi - sLo >= stuckSemis) return true;
    }
    return false;
  }

  bool get _requiredFull {
    for (var p = 1; p <= requiredBoxes; p++) {
      if (boxFill(p) < 1) return false;
    }
    return true;
  }

  /// The position box (1–7) for [s] semitones out.
  static int boxOf(double s) => ((s + 0.5).floor() + 1).clamp(1, 7);

  void _outlier() {
    if (++_outliers >= maxOutliers) {
      // Another partial, most likely: what follows is a new breath, and
      // has to agree with the boxes again.
      _endBreath();
    }
  }

  /// Readings further apart than this don't bracket a moment: the sensor
  /// was blind in between (Medium mode runs at ~41 ms).
  static const _maxGap = Duration(milliseconds: 60);

  /// ToF reading at [t], interpolated from the recent history, or null if
  /// the sensor had none around then.
  double? _mmAt(DateTime t) {
    final h = _mmHist;
    if (h.isEmpty) return null;
    if (!t.isAfter(h.first.$1)) {
      return h.first.$1.difference(t) <= _maxGap ? h.first.$2 : null;
    }
    if (!t.isBefore(h.last.$1)) {
      return t.difference(h.last.$1) <= _maxGap ? h.last.$2 : null;
    }
    for (var i = h.length - 1; i > 0; i--) {
      final (t0, m0) = h[i - 1];
      if (!t.isBefore(t0)) {
        final (t1, m1) = h[i];
        if (t1.difference(t0) > _maxGap) return null;
        final span = t1.difference(t0).inMicroseconds;
        if (span <= 0) return m1;
        final a = (t.difference(t0).inMicroseconds / span).clamp(0.0, 1.0);
        return m0 + (m1 - m0) * a;
      }
    }
    return h.last.$2;
  }
}

enum _Trust { pending, trusted, rejected }
