/// Where the tuner's readings have been lately, for Live's cents meter: the
/// lowest to the highest of the last [span], and their average.
///
/// The marker shows each reading as it comes, so nothing waits; the band
/// behind it is what makes a held note readable. Each reading carries
/// ~±2.5 cents of noise that measuring the pitch from 48 ms of sound can't
/// avoid (2026-12-16, pod 5688), and a smoothing filter that hid it would
/// put every bend 80-220 ms late.
class CentsBand {
  /// How far back the band looks: ~7 of the pod's 20 ms readings.
  static const span = Duration(milliseconds: 150);

  final _t = <DateTime>[];
  final _c = <double>[];
  int? _midi;

  /// Adds the reading at [time]: the note's [midi] and how far off it is.
  /// No note (null), or another note, starts the band afresh: one note's
  /// readings never stretch the next's band.
  void add(DateTime time, int? midi, double? cents) {
    if (midi == null || cents == null) {
      reset();
      return;
    }
    if (midi != _midi) reset();
    _midi = midi;
    _t.add(time);
    _c.add(cents);
    var old = 0;
    while (old < _t.length && time.difference(_t[old]) > span) {
      old++;
    }
    if (old > 0) {
      _t.removeRange(0, old);
      _c.removeRange(0, old);
    }
  }

  /// Lowest, highest and average cents over the last [span]; null until
  /// there are two readings of the note to span.
  ({double lo, double hi, double mid})? get range {
    if (_c.length < 2) return null;
    var lo = _c.first, hi = _c.first, sum = 0.0;
    for (final c in _c) {
      if (c < lo) lo = c;
      if (c > hi) hi = c;
      sum += c;
    }
    return (lo: lo, hi: hi, mid: sum / _c.length);
  }

  void reset() {
    _t.clear();
    _c.clear();
    _midi = null;
  }
}
