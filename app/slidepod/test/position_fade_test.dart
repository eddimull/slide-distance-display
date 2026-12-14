import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/live_view.dart' show positionFadeLayout;

Widget fade(Object position, AnimatedSwitcherLayoutBuilder layout) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        layoutBuilder: layout,
        child: Text('$position', key: ValueKey(position)),
      ),
    );

void main() {
  testWidgets('a slide wobbling 7, 6, 7, 6, 7 inside one fade', (tester) async {
    // 7 shown in full, then 6, and back to 7 while it's still fading out.
    await tester.pumpWidget(fade(7, positionFadeLayout));
    await tester.pumpAndSettle();
    for (final p in [6, 7, 6, 7]) {
      await tester.pumpWidget(fade(p, positionFadeLayout));
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(find.text('7'), findsOneWidget);
    expect(find.text('6'), findsNothing);
  });

  testWidgets('the plain stack breaks on it (why the layout is needed)', (
    tester,
  ) async {
    Widget plain(Widget? cur, List<Widget> prev) =>
        Stack(children: [...prev, ?cur]);
    await tester.pumpWidget(fade(7, plain));
    await tester.pumpAndSettle();
    for (final p in [6, 7, 6]) {
      await tester.pumpWidget(fade(p, plain));
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(tester.takeException(), isNotNull);
  });
}
