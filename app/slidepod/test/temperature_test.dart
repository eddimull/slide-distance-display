import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/horn.dart';
import 'package:slidepod/live_view.dart';
import 'package:slidepod/temperature.dart';
import 'package:slidepod/ui/seventh.dart';

/// The Live screen (detail) with the pod at [tempC]; tapping it flips °C/°F.
Widget live(double tempC) {
  var fahrenheit = false;
  return MaterialApp(
      home: Scaffold(
          body: StatefulBuilder(
              builder: (context, setState) => LiveView(
                    connected: true,
                    status: '',
                    onConnect: null,
                    reading: LiveReading(
                        position: 1 / 6,
                        at: 2,
                        horn: Horn.tenorF,
                        freq: 440.0 * math.pow(2, (47 - 69) / 12)),
                    detail: true,
                    micActive: true,
                    isMock: false,
                    onMicToggle: () {},
                    onPractice: null,
                    onHidePractice: () {},
                    calibrated: true,
                    upperLearned: 0,
                    onCalibrate: () {},
                    podTempC: tempC,
                    fahrenheit: fahrenheit,
                    onToggleTempUnit: () =>
                        setState(() => fahrenheit = !fahrenheit),
                    positionHistory: const [],
                    pitchHistory: const [],
                    timeHistory: const [],
                  ))));
}

void main() {
  test('°F in the US and its territories, °C elsewhere', () {
    expect(fahrenheitFor(const Locale('en', 'US')), isTrue);
    expect(fahrenheitFor(const Locale('es', 'PR')), isTrue);
    expect(fahrenheitFor(const Locale('en', 'GB')), isFalse);
    expect(fahrenheitFor(const Locale('en', 'CA')), isFalse);
    expect(fahrenheitFor(const Locale('de', 'DE')), isFalse);
    // No region: °C.
    expect(fahrenheitFor(const Locale('en')), isFalse);
  });

  test('formats in either unit', () {
    expect(formatTemp(48.2, fahrenheit: false), '48.2 °C');
    expect(formatTemp(48.2, fahrenheit: true), '118.8 °F');
    expect(formatTemp(0, fahrenheit: true), '32.0 °F');
    expect(formatTemp(-40, fahrenheit: true), '-40.0 °F');
  });

  test('hot past 150 °F', () {
    expect(isHot(65.5), isFalse); // 149.9 °F
    expect(isHot(65.6), isTrue); // 150.1 °F
    expect(isHot(48), isFalse); // the board's own heat
  });

  Color? color(WidgetTester tester, Finder f) =>
      tester.widget<Text>(f).style?.color;

  testWidgets('Live: tapping the temperature switches the unit',
      (tester) async {
    await tester.pumpWidget(live(25));
    final c = find.text('25.0 °C');
    await tester.scrollUntilVisible(c, 200);
    expect(c, findsOneWidget);
    expect(color(tester, c), Seventh.inTune);
    await tester.tap(c);
    await tester.pump();
    final f = find.text('77.0 °F');
    expect(f, findsOneWidget);
    expect(color(tester, f), Seventh.inTune);
    await tester.tap(f);
    await tester.pump();
    expect(find.text('25.0 °C'), findsOneWidget);
  });

  testWidgets('Live: the temperature turns red past 150 °F', (tester) async {
    await tester.pumpWidget(live(70));
    final c = find.text('70.0 °C');
    await tester.scrollUntilVisible(c, 200);
    expect(color(tester, c), Seventh.off);
    await tester.tap(c);
    await tester.pump();
    final f = find.text('158.0 °F');
    expect(color(tester, f), Seventh.off);
  });

  testWidgets('Live: the unit switches from the keyboard', (tester) async {
    await tester.pumpWidget(live(25));
    final c = find.text('25.0\u00A0°C');
    await tester.scrollUntilVisible(c, 200);
    Focus.of(tester.element(c)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.text('77.0\u00A0°F'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(find.text('25.0\u00A0°C'), findsOneWidget);
  });

  testWidgets('Live: a screen reader hears "hot" and how to switch',
      (tester) async {
    final semantics = tester.ensureSemantics();
    Future<void> check(double tempC, String text, Matcher m) async {
      await tester.pumpWidget(live(tempC));
      final f = find.text(text);
      await tester.scrollUntilVisible(f, 200);
      expect(tester.getSemantics(f), m);
    }

    await check(70, '70.0\u00A0°C',
        isSemantics(
            label: '70.0\u00A0°C', value: 'Hot', hint: 'Show in °F', isButton: true));
    await check(25, '25.0\u00A0°C',
        isSemantics(
            label: '25.0\u00A0°C', value: '', hint: 'Show in °F', isButton: true));
    semantics.dispose();
  });
}
