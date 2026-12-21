import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/pod_clock.dart';
import 'package:slidepod/slidepod_ble.dart';

void main() {
  DateTime at(int ms) => DateTime.fromMillisecondsSinceEpoch(1000000 + ms);
  int ms(DateTime t) => t.millisecondsSinceEpoch - 1000000;

  test('late packets: dated by the fastest one', () {
    final c = PodClock();
    // Readings every 10 ms, the pod's clock 5000 ms behind the phone's;
    // delivered in bunches every 50 ms (each held up to 50 ms).
    final got = <int>[];
    for (var k = 0; k < 100; k++) {
      final pod = 30000 + 10 * k;
      final taken = 5000 + 10 * k;
      final arrival = ((taken ~/ 50) + 1) * 50;
      got.add(ms(c.reading(pod & 0xFFFF, at(arrival))) - taken);
    }
    // Once a packet came straight through (the last in each bunch, 10 ms
    // late), every one is dated to within that.
    for (final e in got.skip(5)) {
      expect(e, inInclusiveRange(0, 10));
    }
  });

  test('the 16-bit stamps wrap: unwrapped', () {
    final c = PodClock();
    final dates = [
      for (var k = 0; k < 20; k++)
        ms(c.reading((65530 + 3 * k) & 0xFFFF, at(100 + 3 * k))),
    ];
    for (var k = 1; k < dates.length; k++) {
      expect(dates[k] - dates[k - 1], 3);
    }
  });

  test('the pitch: dated on the same clock', () {
    final c = PodClock();
    c.reading(2000, at(500));
    // Found in a window centred 30 ms before the reading.
    expect(ms(c.pitch(1970, at(500))!), 470);
    // Before any reading: unknown.
    expect(PodClock().pitch(1970, at(500)), isNull);
  });

  test('the clocks drift apart: followed', () {
    final c = PodClock();
    // The pod's clock 50 ppm slow: 1 ms behind every 20 s. Over 5 minutes
    // the dates stay within a couple of ms.
    for (var s = 0; s < 300 * 100; s++) {
      final phone = s * 10;
      final pod = (phone - phone ~/ 20000) & 0xFFFF;
      // Most 5 ms late, every 5th straight through.
      final d = ms(c.reading(pod, at(phone + (s % 5 == 0 ? 0 : 5))));
      if (s > 100) expect(d - phone, inInclusiveRange(-2, 2));
    }
  });

  test('never after it came; reset starts over', () {
    final c = PodClock();
    c.reading(1000, at(100));
    // A stamp ahead of the clock (a restart): not dated after arriving.
    expect(ms(c.reading(9000, at(110))), lessThanOrEqualTo(110));
    c.reset();
    expect(c.offset, isNull);
  });

  test('the packet: the stamps from 0.6.12, none before', () {
    final b = List<int>.filled(20, 0);
    b[16] = 0x34;
    b[17] = 0x12;
    b[18] = 0x78;
    b[19] = 0x56;
    final d = SlideData.fromBytes(b);
    expect(d.tofMs, 0x1234);
    expect(d.pitchMs, 0x5678);
    expect(SlideData.fromBytes(b.sublist(0, 16)).tofMs, isNull);
  });
}
