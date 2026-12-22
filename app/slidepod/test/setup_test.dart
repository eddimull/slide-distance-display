import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slidepod/main.dart';
import 'package:slidepod/setup_screen.dart';

void main() {
  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('first launch: meet the pod; skipping goes to Play',
      (tester) async {
    await phone(tester);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: HomePage(autoMock: false)));
    await tester.pumpAndSettle();
    expect(find.text('Meet your\nSlidePod.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('setup-skip')));
    await tester.pumpAndSettle();
    expect(find.text('Connect a SlidePod'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('setup_seen'), isTrue);
  });

  testWidgets('not for someone who has connected a pod before',
      (tester) async {
    await phone(tester);
    SharedPreferences.setMockInitialValues({'pod_last_serial': 'ABCD'});
    await tester.pumpWidget(const MaterialApp(home: HomePage(autoMock: false)));
    await tester.pumpAndSettle();
    expect(find.text('Meet your\nSlidePod.'), findsNothing);
  });

  testWidgets('fit, connect, move the slide out and back, then calibrate later',
      (tester) async {
    await phone(tester);
    final connection = ValueNotifier(false);
    final searching = ValueNotifier(false);
    final slide = ValueNotifier(0.0);
    var calibrated = 0;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => SetupScreen(
              connection: connection,
              searching: searching,
              slide: slide,
              onConnect: () => connection.value = true,
              onCalibrate: () async => calibrated++,
            ),
          )),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('setup-start')));
    await tester.pumpAndSettle();
    expect(find.text('Fit the pod'), findsOneWidget);
    expect(find.text('SETUP  /  01 OF 04'), findsOneWidget);

    await tester.tap(find.byKey(const Key('setup-mounted')));
    await tester.pumpAndSettle();
    expect(find.text('Connect your pod'), findsOneWidget);

    // Connecting moves on by itself.
    await tester.tap(find.byKey(const Key('setup-connect')));
    await tester.pumpAndSettle();
    expect(find.text('Move the slide'), findsOneWidget);
    FilledButton next() =>
        tester.widget<FilledButton>(find.byKey(const Key('setup-checked')));
    expect(next().onPressed, isNull);

    slide.value = 0.4;
    await tester.pumpAndSettle();
    expect(find.text('Now bring the slide back'), findsOneWidget);
    expect(next().onPressed, isNull);
    slide.value = 0.02;
    await tester.pumpAndSettle();
    expect(find.text('✓ Movement detected both ways'), findsOneWidget);

    await tester.tap(find.byKey(const Key('setup-checked')));
    await tester.pumpAndSettle();
    expect(find.text('Meet your horn'), findsOneWidget);
    await tester.tap(find.byKey(const Key('setup-calibrate')));
    await tester.pumpAndSettle();
    expect(calibrated, 1);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a closed slide reading past 1st (not calibrated yet) still passes',
      (tester) async {
    await phone(tester);
    final connection = ValueNotifier(true);
    final slide = ValueNotifier(0.15);
    await tester.pumpWidget(MaterialApp(
        home: SetupScreen(
      start: SetupStart.check,
      connection: connection,
      searching: ValueNotifier(false),
      slide: slide,
      onConnect: () {},
      onCalibrate: () async {},
    )));
    slide.value = 0.45;
    await tester.pumpAndSettle();
    expect(find.text('Now bring the slide back'), findsOneWidget);
    slide.value = 0.2;
    await tester.pumpAndSettle();
    expect(find.text('✓ Movement detected both ways'), findsOneWidget);
  });

  testWidgets('back from the check while connected: to fitting, past connect',
      (tester) async {
    await phone(tester);
    final connection = ValueNotifier(true);
    await tester.pumpWidget(MaterialApp(
        home: SetupScreen(
      connection: connection,
      searching: ValueNotifier(false),
      slide: ValueNotifier(0.0),
      onConnect: () {},
      onCalibrate: () async {},
    )));
    await tester.tap(find.byKey(const Key('setup-start')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('setup-mounted')));
    await tester.pumpAndSettle();
    expect(find.text('Move the slide'), findsOneWidget);
    await tester.tap(find.text('‹ Back'));
    await tester.pumpAndSettle();
    expect(find.text('Fit the pod'), findsOneWidget);
  });

  testWidgets('one step again (from the pod): it ends there', (tester) async {
    await phone(tester);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => SetupScreen(
              start: SetupStart.mount,
              connection: ValueNotifier(true),
              searching: ValueNotifier(false),
              slide: ValueNotifier(0.0),
              onConnect: () {},
              onCalibrate: () async {},
            ),
          )),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Fit the pod'), findsOneWidget);
    expect(find.textContaining('OF 04'), findsNothing);
    await tester.tap(find.byKey(const Key('setup-mounted')));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });
}
