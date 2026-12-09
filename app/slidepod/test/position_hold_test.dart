import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/horn.dart';
import 'package:slidepod/position_colors.dart';

void main() {
  group('between positions', () {
    test('the shown position holds until the slide is clearly at another', () {
      // From 3rd (2.0) out toward 4th: still 3rd past the halfway point.
      expect(holdPosition(3, 2.55), 3);
      expect(holdPosition(3, 2.59), 3);
      expect(holdPosition(3, 2.61), 4);
      // And back: 4th until clearly 3rd.
      expect(holdPosition(4, 2.45), 4);
      expect(holdPosition(4, 2.39), 3);
      // Nothing shown before: the nearest.
      expect(holdPosition(null, 2.45), 3);
      // Noise around the halfway point never flips it.
      var held = holdPosition(null, 2.4);
      for (final s in [2.48, 2.53, 2.47, 2.56, 2.44, 2.52]) {
        held = holdPosition(held, s);
        expect(held, 3);
      }
    });

    test('the LED fades between two positions', () {
      final a = PositionColors.led[3], b = PositionColors.led[4];
      expect(PositionColors.mix(a, b, 0), a);
      expect(PositionColors.mix(a, b, 1), b);
      // 4th (0,255,0) to 5th (0,200,255), halfway.
      expect(PositionColors.mix(a, b, 0.5), (0, 228, 128));
    });
  });
}
