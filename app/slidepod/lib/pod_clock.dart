/// The pod's clock on the phone's: when each reading was really taken.
///
/// Since 0.6.12 every packet says when its ToF reading and its pitch were
/// taken, in the pod's own milliseconds (the low 16 bits: they wrap every
/// 65.5 s). The radio delivers packets late, and by how much varies: the
/// link's interval (50 ms, unless the phone grants a faster one) bunches
/// them, and a busy moment holds some back. The fastest a packet ever
/// comes is close to no delay at all, so the pod's clock is taken to be
/// the phone's minus the smallest (arrival - pod time) seen lately: that
/// packet arrived as it was sent, and every other one's lateness is known.
/// "Lately" so the two clocks' drift (crystals tens of ppm apart, a few ms
/// a minute) is followed.
class PodClock {
  /// How far back the smallest lateness is looked for.
  static const window = Duration(seconds: 20);

  /// The pod's time, unwrapped (ms), at the last stamp; null: none yet.
  int? _pod;

  /// Arrivals and how late they came (phone ms - pod ms), oldest first,
  /// over [window], kept so the smallest is at hand: each one has a
  /// larger lateness than the one before it (a later, smaller one makes
  /// the earlier ones moot).
  final _mins = <(int, int)>[];

  /// Starts over (a new connection: the pod may have restarted).
  void reset() {
    _pod = null;
    _mins.clear();
  }

  /// The pod time [stamp] (16-bit ms) near the last one, unwrapped.
  int _unwrap(int stamp) {
    final last = _pod;
    if (last == null) return stamp;
    var d = (stamp - last) & 0xFFFF;
    if (d >= 0x8000) d -= 0x10000;
    return last + d;
  }

  /// A packet's ToF reading taken at [tofStamp] arrived at [arrival]:
  /// when it was taken, on the phone's clock (never after [arrival]).
  DateTime reading(int tofStamp, DateTime arrival) {
    final pod = _unwrap(tofStamp);
    _pod = pod;
    final now = arrival.millisecondsSinceEpoch;
    final late = now - pod;
    while (_mins.isNotEmpty && _mins.last.$2 >= late) {
      _mins.removeLast();
    }
    _mins.add((now, late));
    while (now - _mins.first.$1 > window.inMilliseconds) {
      _mins.removeAt(0);
    }
    return _at(pod, now);
  }

  /// When a pitch found at [pitchStamp] (from the same packet as the last
  /// [reading]) was played, on the phone's clock.
  DateTime? pitch(int pitchStamp, DateTime arrival) {
    if (_pod == null || _mins.isEmpty) return null;
    return _at(_unwrap(pitchStamp), arrival.millisecondsSinceEpoch);
  }

  DateTime _at(int pod, int now) {
    final t = pod + _mins.first.$2;
    return DateTime.fromMillisecondsSinceEpoch(t < now ? t : now);
  }

  /// How late the packets come now, at the least (ms); null: none yet.
  int? get offset => _mins.isEmpty ? null : _mins.first.$2;
}
