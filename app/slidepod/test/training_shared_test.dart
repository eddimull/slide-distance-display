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
    test('settles once the pitch holds still; the slide is its median', () {
      final s = Settle(holdMs: 400, centsTolerance: 8);
      // Landing: the pitch still sliding in from well off.
      for (var ms = 0; ms < 200; ms += 20) {
        s.add(ms, 300 + ms / 4, 90 - ms / 4);
        expect(s.isSettled, isFalse);
      }
      // Pitch still at +5 ± 3 cents; the slide's reading wandering ±30 mm
      // with an outlier (as out at 7th): it settles all the same.
      var ms = 200;
      for (; ms < 800 && !s.isSettled; ms += 20) {
        final k = ms ~/ 20;
        s.add(ms, k == 15 ? 900 : 650 + (k.isEven ? 30 : -30), k.isEven ? 8 : 2);
        // Not before 400 ms of it held still.
        if (ms < 600) expect(s.isSettled, isFalse);
      }
      expect(s.isSettled, isTrue);
      expect(s.settled!.$1, closeTo(650, 30)); // the median, not 900's pull
      expect(s.settled!.$2, closeTo(5, 1));

      // Settled stays settled until reset.
      s.add(ms + 20, 500, 40);
      expect(s.isSettled, isTrue);
      s.reset();
      expect(s.isSettled, isFalse);
    });

    test('the pitch wandering keeps it from settling', () {
      final s = Settle(holdMs: 400, centsTolerance: 8);
      for (var ms = 0; ms < 1000; ms += 20) {
        s.add(ms, 350, (ms ~/ 20).isEven ? 6 : -6);
      }
      expect(s.isSettled, isFalse);
    });

    test('losing the note starts it over; a blink of a dropout doesn\'t',
        () {
      final s = Settle(holdMs: 400);
      for (var ms = 0; ms < 300; ms += 20) {
        s.add(ms, 350, 0);
      }
      // Gone for 200 ms: over.
      for (var ms = 300; ms < 500; ms += 20) {
        s.add(ms, 350, null);
      }
      for (var ms = 500; ms < 900; ms += 20) {
        s.add(ms, 350, 0);
      }
      expect(s.isSettled, isFalse);
      s.add(920, 350, 0);
      expect(s.isSettled, isTrue);

      // Over the limit, gone, and back before a null shows it (as the
      // review found: pitch to 352, nulls to 480, back at 512): over too.
      final u = Settle(holdMs: 400);
      for (var ms = 0; ms <= 352; ms += 32) {
        u.add(ms, 350, 0);
      }
      for (var ms = 384; ms <= 480; ms += 32) {
        u.add(ms, 350, null);
      }
      for (var ms = 512; ms < 900; ms += 32) {
        u.add(ms, 350, 0);
      }
      expect(u.isSettled, isFalse); // 512 + 400 not reached yet
      u.add(928, 350, 0);
      expect(u.isSettled, isTrue);

      // A 40 ms blink (the pod's pitch on a pedal) rides through.
      final t = Settle(holdMs: 400);
      for (var ms = 0; ms <= 420; ms += 20) {
        t.add(ms, 350, ms == 200 || ms == 220 ? null : 0);
      }
      expect(t.isSettled, isTrue);
    });

    test('a pedal: jitter and the odd octave-jumping reading still settle',
        () {
      // As an F1 on a rev 0.3 pod: −30 ± 12¢, every 7th reading +3700.
      final s = Settle(holdMs: 500, centsTolerance: 30);
      var ms = 0;
      for (var k = 0; k < 60 && !s.isSettled; k++, ms += 10) {
        const jitter = [-12.0, 8.0, -4.0, 12.0, -8.0, 2.0];
        s.add(ms, 25, k % 7 == 6 ? 3700.0 : -30 + jitter[k % 6]);
      }
      expect(s.isSettled, isTrue);
      expect(s.settled!.$2, closeTo(-30, 8));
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

  group('SlideSteady', () {
    test('steady once a full window holds within the tolerance', () {
      final s = SlideSteady(windowMs: 300, toleranceCents: 10);
      var ms = 0;
      // Not yet a full window.
      for (; ms < 240; ms += 30) {
        expect(s.add(ms, (ms ~/ 30).isEven ? 2.0 : 2.05), isFalse);
      }
      for (; ms < 600; ms += 30) {
        s.add(ms, (ms ~/ 30).isEven ? 2.0 : 2.08);
      }
      expect(s.add(ms, 2.04), isTrue);
    });

    test('a wandering reading (7th) is not steady; a gap starts over', () {
      final s = SlideSteady(windowMs: 300, toleranceCents: 10);
      var steady = 0;
      for (var ms = 0; ms < 3000; ms += 32) {
        if (s.add(ms, (ms ~/ 32).isEven ? 5.8 : 6.2)) steady++;
      }
      expect(steady, 0);
      final t = SlideSteady(windowMs: 300, toleranceCents: 10);
      for (var ms = 0; ms < 400; ms += 30) {
        t.add(ms, 3.0);
      }
      t.add(400, null);
      expect(t.add(430, 3.0), isFalse);
    });
  });
}
