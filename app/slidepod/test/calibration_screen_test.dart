import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/calibration_screen.dart';
import 'package:slidepod/staff_note.dart';
import 'package:slidepod/gliss_take.dart';
import 'package:slidepod/slide_calibration.dart';

import 'sim_horn.dart';

void main() {
  late StreamController<CalFrame> frames;
  late List<int?> asked;
  SlideCalibration? result;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    frames = StreamController<CalFrame>.broadcast();
    addTearDown(frames.close);
    asked = [];
    result = null;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.push<SlideCalibration>(
                context,
                MaterialPageRoute(
                  builder: (_) => CalibrationScreen(
                    frames: frames.stream,
                    onListeningFor: asked.add,
                  ),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Which trombone?'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('Calibrate your slide'), findsOneWidget);
    await tester.tap(find.text('Start'));
    await tester.pump();
  }

  /// Sends [f] to the screen, pumping now and then; returns the cues seen.
  Future<Set<String>> play(WidgetTester tester, List<CalFrame> f) async {
    final cues = <String>{};
    for (final (i, frame) in f.indexed) {
      frames.add(frame);
      if (i % 20 == 0) {
        await tester.pump();
        for (final c in ['Start in 1st', 'Fill the boxes', 'Slower', 'Got it!']) {
          if (find.text(c).evaluate().isNotEmpty) cues.add(c);
        }
      }
    }
    await tester.pump();
    return cues;
  }

  testWidgets('in and out, with a breath and a rush, through all three notes',
      (tester) async {
    await open(tester);
    var start = DateTime(2026, 11, 20);
    DateTime next() => start = start.add(const Duration(minutes: 1));
    for (final (i, n) in SlideCalibration.glissPartials.indexed) {
      expect(find.text(['B♭2', 'F3', 'B♭3'][i]), findsOneWidget);
      expect(find.text('Start in 1st'), findsOneWidget);
      // Rushed: the screen says slower, and the boxes stay near empty.
      final rushed = await play(
          tester, pathFrames(n, inAndOut(passes: 2, seconds: 1), start: next()));
      expect(rushed, contains('Slower'));
      // Then in and out slowly, with a breath at 4th on the way.
      final slow = await play(
        tester,
        pathFrames(n, inAndOut(), start: next(),
            quiet: (t) => t > 3.0 && t < 3.4),
      );
      expect(slow, containsAll(['Fill the boxes', 'Got it!']));
      // Held there until the player moves on.
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Got it!'), findsOneWidget);
      await tester.tap(find.text(
          i == 2 ? 'Finish calibration' : 'Next partial'));
      await tester.pump();
    }

    expect(find.text('Slide calibrated'), findsOneWidget);
    expect(asked, [null, 2, 3, 4, null]); // none asked on the instructions
    await tester.tap(find.text('Start playing'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.calibrated, isTrue);
    expect(result!.glissedPartials, [2, 3, 4]);
    for (final p in [1, 2, 4, 6]) {
      expect(result!.semitonesFromMm(mmAt(p - 1.0)), closeTo(p - 1.0, 0.05),
          reason: 'position $p');
    }
  });

  testWidgets('start over empties the boxes', (tester) async {
    await open(tester);
    await play(tester, pathFrames(2, inAndOut(passes: 1)));
    expect(find.text('Fill the boxes'), findsOneWidget);
    await tester.tap(find.text('Start over'));
    await tester.pump();
    expect(find.text('Start in 1st'), findsOneWidget);
  });

  testWidgets('a wrong note says which to play, on a staff too',
      (tester) async {
    await open(tester);
    expect(find.byType(StaffNote), findsOneWidget);
    // F3 on the B♭2 note: nowhere on the 2nd partial.
    final seen = await play(tester, pathFrames(3, [(0, 0), (1.5, 0)]));
    expect(seen, isNot(contains('Fill the boxes')));
    expect(find.text('Wrong note: play B♭2'), findsNothing); // quiet again
    final f = pathFrames(3, [(0, 0), (1.5, 0)],
        start: DateTime(2026, 11, 21));
    for (final frame in f.take(30)) {
      frames.add(frame);
    }
    await tester.pump(); // the frames arrive
    await tester.pump(); // and show
    expect(find.text('Wrong note: play B♭2'), findsOneWidget);
  });

  testWidgets('Next partial waits for the boxes; start over when done stays',
      (tester) async {
    await open(tester);
    FilledButton next() => tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Next partial'));
    expect(next().onPressed, isNull);
    await play(tester, pathFrames(2, inAndOut()));
    expect(find.text('Got it!'), findsWidgets);
    expect(next().onPressed, isNotNull);
    // Pressed by keyboard or screen reader: a tap can't reach it.
    tester
        .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Start over'))
        .onPressed!();
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    expect(find.text('B♭2'), findsOneWidget); // didn't move on
    expect(find.text('Start in 1st'), findsOneWidget);
  });

  testWidgets('landscape: the note page scrolls instead of overflowing',
      (tester) async {
    await open(tester);
    tester.view.physicalSize = const Size(844, 390) * 3;
    await play(tester, pathFrames(2, inAndOut(passes: 1)));
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('Start over'), 100);
    expect(find.text('Start over').hitTestable(), findsOneWidget);
  });

  testWidgets("a stuck sensor says the pod can't see the slide",
      (tester) async {
    await open(tester);
    final t0 = DateTime(2026, 11, 20);
    final f = [
      for (final fr in pathFrames(2, inAndOut(passes: 1)))
        fr.t.difference(t0).inMilliseconds > 3000
            ? (t: fr.t, mm: 2.0, freq: fr.freq, freqT: null, level: null)
            : fr,
    ];
    await play(tester, f.take(f.length - 30).toList());
    expect(find.text("Pod can't see the slide"), findsOneWidget);
  });

  testWidgets('the marker reads out the position it is over', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    await play(tester, pathFrames(2, [(0, 0), (0.5, 0), (2.5, 2), (4, 2)]).take(180).toList());
    expect(find.bySemanticsLabel('Slide at 3rd'), findsOneWidget);
    // The staff follows the slide: B♭2 in 1st is A♭2 in 3rd.
    expect(find.text('A♭2'), findsOneWidget);
    handle.dispose();
  });
}
