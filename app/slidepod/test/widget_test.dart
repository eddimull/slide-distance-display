import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slidepod/main.dart';

void main() {
  testWidgets('App renders without errors', (WidgetTester tester) async {
    // A phone's screen (390 × 844), so all of Play's tools are on it.
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'setup_seen': true});
    await tester.pumpWidget(const MaterialApp(
      home: HomePage(autoMock: false),
    ));
    // Play's home: the pod pill and the card both connect; the tools are
    // listed, each its own screen.
    expect(find.text('Connect'), findsOneWidget);
    expect(find.text('Connect a SlidePod'), findsOneWidget);
    for (final tool in ['Tuner', 'Slide position', 'Record', 'Recordings']) {
      expect(find.text(tool), findsOneWidget);
    }
    // The Tuner says so when there's no pod.
    await tester.tap(find.text('Tuner'));
    await tester.pump();
    expect(find.text('Connect your SlidePod'), findsOneWidget);
    expect(find.text('Not connected'), findsOneWidget);
  });

  testWidgets('no calibration prompt for the mock, only for a real pod',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'setup_seen': true});
    await tester.pumpWidget(const MaterialApp(home: HomePage(autoMock: true)));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Calibrate your slide so positions read true'),
        findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Slide position shows the position and tuning; Tuner adds more',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'setup_seen': true});
    await tester.pumpWidget(const MaterialApp(home: HomePage(autoMock: true)));
    await tester.pump(const Duration(seconds: 2));

    await tester.tap(find.text('Slide position'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('POSITION'), findsOneWidget);
    expect(find.text('PLAYING'), findsOneWidget);
    expect(find.text('LAST 4 SECONDS'), findsNothing);

    // Back to Play, then the Tuner: the trace and calibration too.
    await tester.tap(find.byKey(const Key('tool-back')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Tuner'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('POSITION'), findsOneWidget);
    expect(find.text('LAST 4 SECONDS'), findsOneWidget);
    expect(find.textContaining('alibrat'), findsWidgets);

    // Stop the mock's timers before the test ends.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('tabs: Play, Learn, Practice, Progress; Slide position has a '
      'practice card', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'setup_seen': true});
    await tester.pumpWidget(const MaterialApp(home: HomePage(autoMock: true)));
    await tester.pump(const Duration(seconds: 2));

    expect(find.byType(NavigationBar), findsOneWidget);
    for (final tab in ['Play', 'Learn', 'Practice', 'Progress']) {
      expect(
          find.descendant(
              of: find.byType(NavigationBar), matching: find.text(tab)),
          findsOneWidget);
    }
    await tester.tap(find.text('Slide position'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Practise your positions'), findsOneWidget);

    // Closing it hides it, says where the games are, and remembers. (The
    // test screen is short: scroll the card into view first.)
    await tester.ensureVisible(find.byTooltip('Hide this card'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('Hide this card'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Practise your positions'), findsNothing);
    expect(find.text('Hidden. The games are always in Learn.'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('ui_practice_card_hidden'), isTrue);

    // Undo brings it back (once the snackbar has slid in).
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Practise your positions'), findsOneWidget);

    // The Learn tab lists the games.
    await tester.tap(find.text('Learn'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Fundamentals'), findsOneWidget);

    // Progress opens what you've played.
    await tester.tap(find.text('Progress'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Recordings'), findsOneWidget);
    expect(find.text('Personal bests'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
