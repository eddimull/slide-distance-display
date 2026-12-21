import 'dart:math';

import 'horn.dart';

class ChartNote {
  final int partial;
  final String name;
  final int midi;
  final double freq;

  /// Where it's played: open position 1–7, or a valve's ([Spot]).
  final Spot spot;

  const ChartNote({
    required this.partial,
    required this.name,
    required this.midi,
    required this.freq,
    this.spot = const Spot(1),
  });
}

/// The notes a horn gives where: by default a B♭ tenor, open.
class TromboneChart {
  static const _noteNames = [
    'C', 'Db', 'D', 'Eb', 'E', 'F', 'Gb', 'G', 'Ab', 'A', 'Bb', 'B'
  ];

  static int midiAt(int partial, int position, {Horn horn = Horn.tenor}) =>
      horn.midiAt(partial, position);

  static String noteName(int midi) {
    final note = midi % 12;
    final octave = (midi ~/ 12) - 1;
    return '${_noteNames[note]}$octave';
  }

  static double frequency(int midi) => 440.0 * pow(2, (midi - 69) / 12);

  /// All notes at open [position] (partials 1–8).
  static List<ChartNote> notesAt(int position, {Horn horn = Horn.tenor}) =>
      notesAtSpot(Spot(position), horn: horn);

  /// All notes at [spot] (partials 1–8, or 1–[partials]).
  static List<ChartNote> notesAtSpot(Spot spot,
      {Horn horn = Horn.tenor, int partials = 8}) {
    return List.generate(partials, (i) {
      final p = i + 1;
      final m = horn.midiAtSpot(p, spot);
      return ChartNote(
        partial: p,
        name: noteName(m),
        midi: m,
        freq: frequency(m),
        spot: spot,
      );
    });
  }

  /// Find the closest note to a given frequency across all partials
  /// at a slide position. Returns the note and cents offset.
  static (ChartNote note, double cents) closestAt(int position, double freq,
          {Horn horn = Horn.tenor}) =>
      closestAtSpot(Spot(position), freq, horn: horn);

  static (ChartNote note, double cents) closestAtSpot(Spot spot, double freq,
      {Horn horn = Horn.tenor}) {
    // Up to the 16th partial (B♭5 in 1st), as the calibration hears them
    // ([SlideCalibration.topPartial]): at 8, nothing past B♭4 showed.
    final notes = notesAtSpot(spot, horn: horn, partials: 16);
    ChartNote best = notes.first;
    double bestCents = _centsFrom(notes.first.freq, freq).abs();
    for (final n in notes.skip(1)) {
      final c = _centsFrom(n.freq, freq).abs();
      if (c < bestCents) {
        best = n;
        bestCents = c;
      }
    }
    return (best, _centsFrom(best.freq, freq));
  }

  static double _centsFrom(double reference, double actual) =>
      1200 * log(actual / reference) / ln2;
}
