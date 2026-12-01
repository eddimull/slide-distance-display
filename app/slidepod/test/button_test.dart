import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slidepod/button_actions.dart';
import 'package:slidepod/button_screen.dart';
import 'package:slidepod/pod_info.dart';
import 'package:slidepod/slidepod_ble.dart';

void main() {
  tearDown(ButtonRouter.instance.reset);

  test('reads the pod\'s gestures and button count', () {
    expect(podButtonFromBytes([1, 7]), PodButton.press);
    expect(podButtonFromBytes([2, 8]), PodButton.double);
    expect(podButtonFromBytes([3, 9]), PodButton.hold);
    expect(podButtonFromBytes([0, 1]), isNull);
    expect(podButtonFromBytes([]), isNull);

    PodInfo info(String json) => PodInfo.fromInfo(utf8.encode(json), 'P')!;
    expect(info('{"serial":"90DA7260D980","fw":"0.5.6","hw":1,"btn":1}').buttons, 1);
    // Older firmware, and rev 0.2: no button.
    expect(info('{"serial":"90DA7260D980","fw":"0.5.4","hw":1}').buttons, 0);
    expect(info('{"serial":"90DA7260D980","fw":"0.5.6","hw":2,"btn":0}').buttons, 0);
    expect(info('{"serial":"90DA7260D980","btn":1}').withName('Q').buttons, 1);
  });

  test('settings start empty and are saved', () async {
    SharedPreferences.setMockInitialValues({});
    final s = await ButtonSettings.load();
    expect(PodButton.values.map((b) => s[b]), everyElement(ButtonAction.none));
    expect(s.assigned, 0);
    s.set(PodButton.press, ButtonAction.take);
    s.set(PodButton.hold, ButtonAction.playPause);
    s.set(PodButton.hold, ButtonAction.none);

    final again = await ButtonSettings.load();
    expect(again[PodButton.press], ButtonAction.take);
    expect(again[PodButton.hold], ButtonAction.none);
    expect(again.assigned, 1);
  });

  test('the newest screen to claim an action gets it, else the fallback', () {
    final r = ButtonRouter.instance;
    final log = <String>[];
    void fallback(ButtonAction a) => log.add('home ${a.name}');

    r.dispatch(ButtonAction.take, fallback: fallback);
    final releaseA = r.claim(ButtonAction.take, () => log.add('A'));
    final releaseB = r.claim(ButtonAction.take, () => log.add('B'));
    r.claim(ButtonAction.learn, () => log.add('game'));
    r.dispatch(ButtonAction.take, fallback: fallback);
    releaseB();
    r.dispatch(ButtonAction.take, fallback: fallback);
    releaseA();
    r.dispatch(ButtonAction.take, fallback: fallback);
    r.dispatch(ButtonAction.learn, fallback: fallback);
    r.dispatch(ButtonAction.none, fallback: fallback);
    r.paused = true;
    r.dispatch(ButtonAction.learn, fallback: fallback);

    expect(log, ['home take', 'B', 'A', 'home take', 'game']);
  });

  testWidgets('the button screen shows presses and sets actions',
      (tester) async {
    final pod = SlidePodMock();
    addTearDown(pod.dispose);
    final settings = ButtonSettings.memory();
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => ButtonScreen(source: pod, settings: settings))),
          child: const Text('Open'),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    // Trying the button here doesn't set anything off.
    expect(ButtonRouter.instance.paused, isTrue);
    expect(find.text('Nothing'), findsNWidgets(3));

    pod.press(PodButton.double);
    await tester.pump(); // the stream delivers
    await tester.pump(); // the row lights
    expect(find.text('Pressed'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Pressed'), findsNothing);

    await tester.ensureVisible(find.text('Hold'));
    await tester.tap(find.text('Hold'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play / pause'));
    await tester.pumpAndSettle();
    expect(settings[PodButton.hold], ButtonAction.playPause);
    expect(find.text('Play / pause'), findsOneWidget);
    expect(find.textContaining('Use its switch'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(ButtonRouter.instance.paused, isFalse);
  });

  testWidgets('no media keys where the phone can\'t send them',
      (tester) async {
    final pod = SlidePodMock();
    addTearDown(pod.dispose);
    await tester.pumpWidget(MaterialApp(
        home: ButtonScreen(
            source: pod,
            settings: ButtonSettings.memory(),
            hardware: 3,
            mediaKeys: false)));
    await tester.scrollUntilVisible(find.textContaining('turn it back on'), 200);
    expect(find.textContaining('Press the button to turn it back on'), findsOneWidget);
    await tester.ensureVisible(find.text('Press'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Press'));
    await tester.pumpAndSettle();
    expect(find.text('Start / stop a take'), findsOneWidget);
    expect(find.text('Play / pause'), findsNothing);
  });

  testWidgets('shows where the button is on rev 0.1 and 0.3', (tester) async {
    final pod = SlidePodMock();
    addTearDown(pod.dispose);
    Future<void> show(int? hw) => tester.pumpWidget(MaterialApp(
        home: ButtonScreen(
            key: ValueKey(hw),
            source: pod,
            settings: ButtonSettings.memory(),
            hardware: hw)));
    await show(1);
    expect(find.textContaining('BOOT is the button'), findsOneWidget);
    await show(3);
    expect(find.textContaining('bell side of the pod'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('turn it back on'), 200);
    expect(find.textContaining('Press the button to turn it back on'), findsOneWidget);
    // No picture for a board we don't have one of.
    await show(null);
    expect(find.textContaining('Rev 0.'), findsNothing);
  });

  test('page-turn keys go to and from the pod\'s bytes', () {
    const k = PodKeys(
        keys: {PodButton.press: PageKey.next, PodButton.hold: PageKey.previous},
        style: KeyStyle.page);
    expect(k.toBytes(), [1, 0, 2, 2]);
    final back = PodKeys.fromBytes([1, 0, 2, 2, 2])!;
    expect(back[PodButton.press], PageKey.next);
    expect(back[PodButton.double], PageKey.none);
    expect(back[PodButton.hold], PageKey.previous);
    expect(back.style, KeyStyle.page);
    expect(back.host, KeyHost.thisDevice);
    expect(back.unheard, isFalse);
    expect(PodKeys.fromBytes([1, 0, 0, 0, 1])!.host, KeyHost.other);
    expect(PodKeys.fromBytes([1, 0, 0, 0, 0])!.unheard, isTrue);
    expect(PodKeys.fromBytes([1, 0, 0, 0])!.unheard, isTrue);
    expect(back.any, isTrue);
    expect(PodKeys.fromBytes([0, 0, 0, 0])!.any, isFalse);
    expect(PodKeys.fromBytes([9, 0, 0, 7])!.style, KeyStyle.arrows);
    expect(PodKeys.fromBytes([1, 2]), isNull);
  });

  testWidgets('a gesture can turn pages on a paired tablet', (tester) async {
    final pod = SlidePodMock();
    addTearDown(pod.dispose);
    await tester.runAsync(pod.connectFirst);
    final settings = ButtonSettings.memory({PodButton.press: ButtonAction.take});
    await tester.pumpWidget(MaterialApp(
        home: ButtonScreen(source: pod, settings: settings, hardware: 1)));
    expect(find.text('Page turns won\'t work yet'), findsNothing);

    // Press: from the app's take to the pod's next page.
    await tester.ensureVisible(find.text('Press'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Press'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Next page'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next page'));
    await tester.pumpAndSettle();
    // Nothing's connected as its keyboard: it says so first.
    expect(find.text('No keyboard connection yet'), findsOneWidget);
    await tester.tap(find.text('Set it, I\'ll pair'));
    await tester.pumpAndSettle();
    expect(pod.keys![PodButton.press], PageKey.next);
    expect(find.text('No keyboard connection: does nothing'), findsOneWidget);
    expect(settings[PodButton.press], ButtonAction.none);
    expect(find.text('Next page'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Page turns won\'t work yet'), 200);
    expect(find.textContaining('pair "Mock pod"'), findsOneWidget);

    pod.setKeyHost(KeyHost.other);
    await tester.pumpAndSettle();
    expect(find.text('Page turns go to another device'), findsOneWidget);
    expect(find.text('No keyboard connection: does nothing'), findsNothing);
    pod.setKeyHost(KeyHost.thisDevice);
    await tester.pumpAndSettle();
    expect(find.text('Page turns go to this phone'), findsOneWidget);

    await tester.ensureVisible(find.text('PgDn PgUp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PgDn PgUp'));
    await tester.pumpAndSettle();
    expect(pod.keys!.style, KeyStyle.page);

    // And back to an app action: the pod's key is cleared.
    await tester.ensureVisible(find.text('Press'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Press'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Learn game'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Learn game'));
    await tester.pumpAndSettle();
    expect(pod.keys![PodButton.press], PageKey.none);
    expect(settings[PodButton.press], ButtonAction.learn);
    expect(find.text('Page turns go to this phone'), findsNothing);
    await tester.runAsync(pod.disconnect);
  });

  test('page actions are never kept on the phone', () {
    final s = ButtonSettings.memory();
    s.set(PodButton.hold, ButtonAction.pageNext);
    expect(s[PodButton.hold], ButtonAction.none);
  });

  test('the mock pod\'s button', () async {
    final pod = SlidePodMock();
    final got = <PodButton>[];
    final sub = pod.buttons.listen(got.add);
    pod.press(PodButton.hold);
    await Future<void>.delayed(Duration.zero);
    expect(got, [PodButton.hold]);
    await sub.cancel();
    pod.dispose();
  });
}
