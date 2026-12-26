import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/key_signature.dart';
import 'package:slidepod/multitrack.dart';
import 'package:slidepod/scrolling_staff.dart';
import 'package:slidepod/staff_note.dart';

void main() {
  test('the signature: its letters in order, its name', () {
    // F C G D A E B; B E A D G C F.
    expect(const KeySig(3).letters, [3, 0, 4]);
    expect(const KeySig(-3).letters, [6, 2, 5]);
    expect(KeySig.c.letters, isEmpty);
    expect(
      [for (var f = -7; f <= 7; f++) KeySig(f).label],
      [
        'C♭', 'G♭', 'D♭', 'A♭', 'E♭', 'B♭', 'F', 'C', //
        'G', 'D', 'A', 'E', 'B', 'F♯', 'C♯',
      ],
    );
    expect(const KeySig(2).alterOf(3), 1); // F♯ in D
    expect(const KeySig(2).alterOf(6), 0);
    expect(const KeySig(-2).alterOf(6), -1); // B♭ in B♭
  });

  test('notes spelled in the key', () {
    // The same black key: F♯ in G, G♭ in D♭.
    expect(const KeySig(1).name(66), 'F♯4');
    expect(const KeySig(-5).name(66), 'G♭4');
    // In the key, its letter: C♭ in G♭, E♯ in F♯ (B♮, a white key, too).
    expect(const KeySig(-6).name(59), 'C♭4');
    expect(const KeySig(6).name(65), 'E♯4');
    // Out of it: ♯1, ♭3, ♯4, ♯5, ♭7.
    expect(KeySig.c.name(61), 'C♯4');
    expect(KeySig.c.name(63), 'E♭4');
    expect(KeySig.c.name(66), 'F♯4');
    expect(KeySig.c.name(68), 'G♯4');
    expect(KeySig.c.name(70), 'B♭4');
    expect(const KeySig(-1).name(59), 'B3'); // ♯4 in F: B♮
    // Where it's written: F♯ on F's place, G♭ on G's.
    expect(const KeySig(1).spell(66), (step: Clef.diatonic(65), alter: 1));
    expect(const KeySig(-5).spell(66), (step: Clef.diatonic(67), alter: -1));
  });

  test("on the bass staff: the signature's usual places", () {
    // Sharps F3 C3 G3 D3 A2 E3 B2; flats B2 E3 A2 D3 G2 C3 F2 (steps above
    // G2, the bottom line).
    expect(const KeySig(7).offsets(Clef.bass), [6, 3, 7, 4, 1, 5, 2]);
    expect(const KeySig(-7).offsets(Clef.bass), [2, 5, 1, 4, 0, 3, -1]);
  });

  test('accidentals against the key: none in it, a sign out of it', () {
    // In G: F♯ needs nothing; F♮ a natural, which holds to the barline; the
    // next bar, F♯ again plain.
    final st = ScrollingStaff(
      beat: 0,
      keySig: const KeySig(1),
      events: const [
        StaffEvent.note(54, 0, 1), // F♯3
        StaffEvent.note(53, 1, 1), // F3: natural
        StaffEvent.note(54, 2, 1), // F♯3 again: sharp
        StaffEvent.note(56, 3, 1), // G♯3: sharp
        StaffEvent.note(54, 4, 1), // the next bar: F♯3, plain
      ],
    );
    expect(st.accidentals(), {
      0: 'none',
      1: 'natural',
      2: 'sharp',
      3: 'sharp',
      4: 'none',
    });
    // In B♭: B♭ and E♭ plain; B♮ a natural.
    final flat = ScrollingStaff(
      beat: 0,
      keySig: const KeySig(-2),
      events: const [
        StaffEvent.note(58, 0, 1),
        StaffEvent.note(51, 1, 1),
        StaffEvent.note(59, 2, 1),
      ],
    );
    expect(flat.accidentals(), {0: 'none', 1: 'none', 2: 'natural'});
  });

  testWidgets('every chorale drawn in its key', (tester) async {
    for (final c in Chorale.all) {
      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              for (final p in c.parts)
                ScrollingStaff(
                  beat: 1,
                  keySig: c.keySig,
                  range: StaffRange.of(p, [Clef.bass], keySig: c.keySig),
                  events: [
                    for (final (j, m) in p.indexed)
                      StaffEvent.note(m, j * 1.0, j == 4 ? 2 : 1),
                  ],
                ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: c.id);
    }
  });
}
