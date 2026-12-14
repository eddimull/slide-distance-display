import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slidepod/metronome.dart';
import 'package:slidepod/scrolling_staff.dart';
import 'package:slidepod/tone_metrics.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Metronome', () {
    test('a click a beat, the bar\'s first accented, after the count-in', () {
      final clicks = <bool>[];
      final m = Metronome(click: ({required accent}) => clicks.add(accent));
      m.start(0, countIn: 4);
      expect(m.beat, -4);
      for (var t = 0; t <= 8000; t += 20) {
        m.tick(t);
      }
      // 4 count-in beats (-4..-1), then beats 0..4 by 8 s at 60 bpm.
      expect(clicks, [
        true,
        false,
        false,
        false,
        true,
        false,
        false,
        false,
        true,
      ]);
      expect(m.beat, closeTo(4, 1e-9));
    });

    test(
      'the click off: the beat goes on, quietly; kept on this phone',
      () async {
        final prefs = await SharedPreferences.getInstance();
        var clicks = 0;
        final m = Metronome(
          prefs: prefs,
          click: ({required accent}) => clicks++,
        );
        expect(m.clickOn, isTrue);
        await m.setClickOn(false);
        m.start(0);
        m.tick(3500);
        expect(clicks, 0);
        expect(m.beat, 3.5);
        expect(Metronome(prefs: prefs).clickOn, isFalse);
      },
    );

    test('tempo: 60 by default, kept to 40–120', () {
      final m = Metronome();
      expect(m.bpm, 60);
      m.setBpm(200);
      expect(m.bpm, 120);
      m.setBpm(10);
      expect(m.bpm, 40);
      m.setBpm(90);
      m.start(0);
      m.tick(2000);
      expect(m.beat, 3);
    });

    test('the click is a short WAV', () {
      final w = clickWav();
      expect(String.fromCharCodes(w.sublist(0, 4)), 'RIFF');
      expect(w.length, greaterThan(44));
      expect(clickWav(accent: true), isNot(equals(w)));
    });

    testWidgets('counts: gone, now, to come', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: BeatCounts(beat: 4.4))),
      );
      expect(find.byKey(const Key('count-5-now')), findsOneWidget);
      expect(find.bySemanticsLabel('Count 5 of 8'), findsOneWidget);
    });

    testWidgets('tempo and click on the setup', (tester) async {
      final m = Metronome(prefs: await SharedPreferences.getInstance());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TempoControl(metronome: m)),
        ),
      );
      await tester.tap(find.byKey(const Key('bpm-up')));
      await tester.pump();
      expect(find.text('64 bpm'), findsOneWidget);
      await tester.tap(find.byKey(const Key('click')));
      await tester.pump();
      expect(m.clickOn, isFalse);
    });
  });

  group('ToneMetrics', () {
    test('the attack is left out; the median is the tuning', () {
      final t = ToneMetrics(attackMs: 300);
      // A scoop up from -40 over the first 300 ms, then +3 or so.
      for (var ms = 0; ms < 300; ms += 20) {
        t.add(ms, -40 + ms / 10);
      }
      for (final (i, c) in [2.0, 4.0, 3.0, 3.0, 50.0, 3.0, 2.0].indexed) {
        t.add(300 + i * 20, c);
      }
      expect(t.readings, 7);
      expect(t.inTune, 3); // the crack to +50 doesn't move it
      expect(t.steadiness, greaterThan(10)); // but it isn't steady
    });

    test('steadiness: how far it wanders about its own centre', () {
      final t = ToneMetrics(attackMs: 0);
      for (final (i, c) in [8.0, 12.0, 8.0, 12.0].indexed) {
        t.add(i * 20, c);
      }
      expect(t.inTune, 10);
      expect(t.steadiness, closeTo(2, 1e-9));
    });

    test('held: the share of the time it sounded', () {
      final t = ToneMetrics(attackMs: 0);
      for (var ms = 0; ms <= 1000; ms += 100) {
        t.add(ms, ms >= 500 && ms < 800 ? null : 0);
      }
      // Dropped for 500–800 (sounding again at 800): 700 of 1000 ms.
      expect(t.spanMs, 1000);
      expect(t.held, closeTo(0.7, 1e-9));
    });

    test('time is charged to the reading it follows', () {
      // Silent, then sounding only at the last reading: nothing sounded.
      final a = ToneMetrics(attackMs: 0)
        ..add(0, null)
        ..add(1000, 0);
      expect(a.soundedMs, 0);
      expect(a.held, 0);
      // Sounding, then silent at the last reading: it sounded the second.
      final b = ToneMetrics(attackMs: 0)
        ..add(0, 0)
        ..add(1000, null);
      expect(b.soundedMs, 1000);
      expect(b.held, 1);
    });

    test('lipping needs readings in a row: a slide gap starts over', () {
      final t = ToneMetrics(attackMs: 0, lipWindow: 3);
      for (final (i, l) in [9.0, null, 9.0, 9.0, null, 9.0].indexed) {
        t.add(i * 20, 0, lipCents: l);
      }
      expect(t.mostLipped, isNull);
      expect(t.lipping, 9);
    });

    test('most lipped: over a few readings, so one bad one doesn\'t count', () {
      final t = ToneMetrics(attackMs: 0, lipWindow: 3);
      for (final (i, l) in [
        2.0,
        3.0,
        40.0,
        3.0,
        2.0,
        -6.0,
        -7.0,
        -6.0,
        1.0,
      ].indexed) {
        t.add(i * 20, 0, lipCents: l);
      }
      expect(t.mostLipped, -6);
      expect(t.lipping, 2);
    });
  });

  group('Settle', () {
    test('settles once slide and pitch hold still; shows the means', () {
      final s = Settle(holdMs: 400, mmTolerance: 2, centsTolerance: 8);
      // Landing: the slide still moving.
      for (var ms = 0; ms < 200; ms += 20) {
        s.add(ms, 300 + ms / 4, 0);
        expect(s.isSettled, isFalse);
      }
      // Still at 350 ± 1 mm, +5 ± 3 cents.
      var ms = 200;
      for (; ms < 600; ms += 20) {
        s.add(ms, ms.isEven && ms % 40 == 0 ? 351 : 349, ms % 40 == 0 ? 8 : 2);
      }
      expect(s.isSettled, isFalse);
      s.add(ms, 350, 5);
      expect(s.isSettled, isTrue);
      expect(s.settled!.$1, closeTo(350, 1));
      expect(s.settled!.$2, closeTo(5, 1));

      // Settled stays settled until reset.
      s.add(ms + 20, 500, 40);
      expect(s.isSettled, isTrue);
      s.reset();
      expect(s.isSettled, isFalse);
    });

    test('losing the note starts it over', () {
      final s = Settle(holdMs: 400);
      for (var ms = 0; ms < 300; ms += 20) {
        s.add(ms, 350, 0);
      }
      s.add(300, 350, null);
      for (var ms = 320; ms < 700; ms += 20) {
        s.add(ms, 350, 0);
      }
      expect(s.isSettled, isFalse);
      s.add(720, 350, 0);
      expect(s.isSettled, isTrue);
    });
  });

  group('ScrollingStaff', () {
    // Long Tones: each tone two tied whole notes, then a whole rest.
    final tones = [
      for (final (i, m) in [62, 61, 60, 59].indexed) ...[
        StaffEvent.note(m, i * 12.0, 8),
        StaffEvent.rest(i * 12.0 + 8, 4),
      ],
    ];

    test('notes split at barlines into values that can be drawn', () {
      ScrollingStaff st(List<StaffEvent> e) =>
          ScrollingStaff(events: e, beat: 0);
      List<(double, double, bool)> parts(StaffEvent e) => [
        for (final p in st([e]).piecesOf(e)) (p.start, p.beats, p.tied),
      ];
      // 8 counts from a downbeat: two tied whole notes.
      expect(parts(const StaffEvent.note(50, 0, 8)), [
        (0.0, 4.0, true),
        (4.0, 4.0, false),
      ]);
      // 4 beats from beat 1: a dotted half tied over to a quarter.
      expect(parts(const StaffEvent.note(50, 1, 4)), [
        (1.0, 3.0, true),
        (4.0, 1.0, false),
      ]);
      // A rest of 2 beats from beat 3: a quarter rest each side of the bar.
      expect(parts(const StaffEvent.rest(3, 2)), [
        (3.0, 1.0, true),
        (4.0, 1.0, false),
      ]);
      // A rest of 3 beats: a half then a quarter (no dotted rests).
      expect(parts(const StaffEvent.rest(0, 3)), [
        (0.0, 2.0, true),
        (2.0, 1.0, false),
      ]);
    });

    test('a flat holds to the barline: a natural cancels it', () {
      final st = ScrollingStaff(
        beat: 0,
        events: const [
          StaffEvent.note(61, 0, 1), // D♭4
          StaffEvent.note(62, 1, 1), // D4: needs a natural
          StaffEvent.note(62, 2, 1), // D4 again: nothing
          StaffEvent.note(61, 3, 1), // D♭4: the flat again
          StaffEvent.note(62, 4, 1), // next bar: D4 plain
          StaffEvent.note(49, 5, 1), // D♭3: another octave, its own flat
          StaffEvent.note(49, 6, 4), // tied over the bar
          StaffEvent.note(49, 10, 1), // after the tie, same bar: the flat again
        ],
      );
      expect(st.accidentals(), {
        0: 'flat',
        1: 'natural',
        2: 'none',
        3: 'flat',
        4: 'none',
        5: 'flat',
        6: 'none',
        7: 'flat',
      });
    });

    testWidgets('draws at any beat, including before and after the music', (
      tester,
    ) async {
      for (final beat in [-4.0, 0.0, 4.4, 30.0, 60.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                child: ScrollingStaff(events: tones, beat: beat),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      }
      expect(find.bySemanticsLabel('Bass clef, 4/4'), findsOneWidget);
    });
  });
}
