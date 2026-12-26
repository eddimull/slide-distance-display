import 'clef.dart';

/// A note as written: its staff step ([Clef.diatonic]'s count: C0 = 0,
/// D0 = 1 …) and its accidental (−1 flat, 0 natural, 1 sharp).
typedef Spelled = ({int step, int alter});

/// A major key's signature: [fifths] sharps (positive) or flats (negative).
/// Notes are spelled in the key: one in it takes the key's letter; one out
/// of it is spelled as a major key's usual chromatic notes are: ♯1, ♭3,
/// ♯4, ♯5, ♭7 (the leading tones of ii, V and vi; V7 of IV's seventh).
class KeySig {
  final int fifths;
  const KeySig(this.fifths) : assert(fifths >= -7 && fifths <= 7);

  static const c = KeySig(0);

  /// Letters (C = 0 … B = 6) in the order sharps are added; flats the
  /// other way.
  static const _sharpOrder = [3, 0, 4, 1, 5, 2, 6]; // F C G D A E B
  static const _natural = [0, 2, 4, 5, 7, 9, 11];
  static const _letters = 'CDEFGAB';

  /// The letters the signature alters, in the order it's written.
  List<int> get letters => fifths >= 0
      ? _sharpOrder.sublist(0, fifths)
      : _sharpOrder.reversed.toList().sublist(0, -fifths);

  /// The signature's accidental on [letter] (C = 0 … B = 6).
  int alterOf(int letter) => letters.contains(letter) ? fifths.sign : 0;

  /// The tonic's letter and pitch class.
  int get _tonicLetter => (4 * fifths) % 7;
  int get _tonicPc => (7 * fifths) % 12;

  /// Scale step (0–6 from the tonic) and accidental against the key, for
  /// each chromatic degree (semitones above the tonic).
  static const _chromatic = {
    1: (0, 1), // ♯1
    3: (2, -1), // ♭3
    6: (3, 1), // ♯4
    8: (4, 1), // ♯5
    10: (6, -1), // ♭7
  };
  static const _scale = [0, 2, 4, 5, 7, 9, 11];

  Spelled spell(int midi) {
    final degree = (midi - _tonicPc) % 12;
    final scaleStep = _scale.indexOf(degree);
    final step = scaleStep >= 0 ? scaleStep : _chromatic[degree]!.$1;
    final letter = (_tonicLetter + step) % 7;
    var alter = (midi - _natural[letter]) % 12;
    if (alter > 6) alter -= 12;
    final octave = (midi - alter - _natural[letter]) ~/ 12 - 1;
    return (step: octave * 7 + letter, alter: alter);
  }

  /// [midi]'s name as spelled: F♯3, C♭4.
  String name(int midi) {
    final s = spell(midi);
    final acc = switch (s.alter) {
      -2 => '𝄫',
      -1 => '♭',
      1 => '♯',
      2 => '𝄪',
      _ => '',
    };
    return '${_letters[s.step % 7]}$acc${s.step ~/ 7}';
  }

  /// The key's name: B♭, F♯.
  String get label {
    final t = _letters[_tonicLetter];
    final a = alterOf(_tonicLetter);
    return a < 0
        ? '$t♭'
        : a > 0
        ? '$t♯'
        : t;
  }

  /// Each of the signature's accidentals, in order, as steps above [clef]'s
  /// bottom line. Bass clef's: sharps from A2 to G3, flats from F2 to E3.
  List<int> offsets(Clef clef) {
    // Where the bass clef's window sits, as steps above its bottom line;
    // the C clefs keep the same lines and spaces of their own staff.
    final (lo, hi) = fifths > 0 ? (1, 7) : (-1, 5);
    assert(hi - lo == 6);
    return [for (final l in letters) lo + (l - clef.bottomLine - lo) % 7];
  }

  @override
  bool operator ==(Object other) => other is KeySig && other.fifths == fifths;

  @override
  int get hashCode => fifths.hashCode;
}
