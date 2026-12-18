import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/cents_band.dart';

void main() {
  final t0 = DateTime(2026, 12, 16);
  DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

  test('spans the lowest to the highest reading, with their average', () {
    final b = CentsBand();
    b.add(at(0), 50, 4);
    expect(b.range, isNull, reason: 'one reading spans nothing');
    b.add(at(20), 50, -2);
    b.add(at(40), 50, 1);
    expect(b.range, (lo: -2.0, hi: 4.0, mid: 1.0));
  });

  test('forgets readings older than its span', () {
    final b = CentsBand();
    b.add(at(0), 50, 30);
    for (var ms = 20; ms <= 200; ms += 20) {
      b.add(at(ms), 50, 0);
    }
    expect(b.range!.hi, 0, reason: 'the 30 is 200 ms old');
  });

  test('a new note or silence starts it afresh', () {
    final b = CentsBand();
    b.add(at(0), 50, 20);
    b.add(at(20), 50, 22);
    b.add(at(40), 52, -5);
    expect(b.range, isNull, reason: 'the old note is gone');
    b.add(at(60), 52, -3);
    expect(b.range, (lo: -5.0, hi: -3.0, mid: -4.0));
    b.add(at(80), null, null);
    expect(b.range, isNull);
  });
}
