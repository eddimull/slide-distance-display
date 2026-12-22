import 'package:flutter/material.dart';

import 'flash_card_screen.dart' show ordinal;
import 'horn.dart';
import 'reference_tone.dart';
import 'staff_note.dart';
import 'take_style.dart';
import 'ui/entry.dart';
import 'ui/seventh.dart';

/// The clef [horn]'s parts are read in: alto clef for the alto.
Clef clefFor(Horn horn) => horn == Horn.alto ? Clef.alto : Clef.bass;

/// A lesson's page: back, a label naming the horn, the title and a line on
/// what it's about, then its cards.
class _LessonPage extends StatelessWidget {
  final Horn horn;
  final String title, sub;
  final List<Widget> children;
  final Widget? bottom;
  const _LessonPage(
      {required this.horn,
      required this.title,
      required this.sub,
      required this.children,
      this.bottom});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Seventh.ground,
        appBar: AppBar(
            backgroundColor: Seventh.ground, foregroundColor: Seventh.text),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(
              Seventh.gutter, 0, Seventh.gutter, 24),
          children: [
            Text('LESSON · ${horn.label.toUpperCase()}', style: Seventh.label),
            const SizedBox(height: 4),
            Text(title, style: Seventh.tabTitle),
            const SizedBox(height: 6),
            Text(sub,
                style: const TextStyle(
                    fontSize: 15, height: 1.5, color: Seventh.body)),
            const SizedBox(height: 16),
            for (final (i, c) in children.indexed) ...[
              if (i > 0) const SizedBox(height: 12),
              c,
            ],
          ],
        ),
        bottomNavigationBar: bottom == null
            ? null
            : SafeArea(
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: bottom)),
      );
}

/// A plain card: a gold label, then its content.
class _Card extends StatelessWidget {
  final String label;
  final List<Widget> children;
  final bool hero;
  const _Card(this.label, this.children, {this.hero = false});

  @override
  Widget build(BuildContext context) {
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: Seventh.label),
        for (final c in children) ...[const SizedBox(height: 10), c],
      ],
    );
    if (hero) return HeroCard(padding: const EdgeInsets.all(16), child: body);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: Seventh.card,
          borderRadius: BorderRadius.circular(Seventh.cardRadius)),
      child: body,
    );
  }
}

const _prose = TextStyle(fontSize: 15, height: 1.5, color: Seventh.text);

/// A "♪ F3" button: plays a tone.
class _ToneButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onPressed;
  const _ToneButton(this.label,
      {super.key, required this.onPressed, this.selected = false});

  @override
  Widget build(BuildContext context) => FilledButton(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          backgroundColor: selected ? Seventh.accent : Seventh.raised,
          foregroundColor: selected ? Seventh.onAccent : Seventh.text,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Seventh.buttonRadius)),
        ),
        onPressed: onPressed,
        child: Text('♪ $label',
            maxLines: 1,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      );
}

/// A small dark box: a gold heading and a line.
class _Tip extends StatelessWidget {
  final String head, text;
  const _Tip(this.head, this.text);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
            color: Seventh.ground, borderRadius: BorderRadius.circular(12)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(head,
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600, color: Seventh.accent)),
            const SizedBox(height: 2),
            Text(text, style: const TextStyle(fontSize: 13, color: Seventh.muted)),
          ],
        ),
      );
}

/// Why one slide position plays many notes: the partials in 1st, and one
/// note in two places, each out of tune its own way.
class HarmonicSeriesScreen extends StatefulWidget {
  final Horn horn;
  const HarmonicSeriesScreen({super.key, this.horn = Horn.tenor});

  @override
  State<HarmonicSeriesScreen> createState() => _HarmonicSeriesScreenState();
}

class _HarmonicSeriesScreenState extends State<HarmonicSeriesScreen> {
  final _tone = ReferenceTonePlayer();

  /// The partial shown on the staff (2–5).
  int _partial = 2;

  Horn get _h => widget.horn;

  @override
  void dispose() {
    _tone.dispose();
    super.dispose();
  }

  void _hear(int partial) {
    setState(() => _partial = partial);
    _tone.play(_h.midiAt(partial, 1));
  }

  @override
  Widget build(BuildContext context) {
    final clef = clefFor(_h);
    return _LessonPage(
      horn: _h,
      title: 'Harmonic series',
      sub: 'Why one slide position plays many notes.',
      children: [
        _Card('ONE POSITION, MANY NOTES', hero: true, [
          const Text(
              'Keep the slide in 1st. Your lips pick the note: each one up is '
              'the next partial.',
              style: _prose),
          Center(
            child: StaffNote(_h.midiAt(_partial, 1),
                key: const Key('harmonics-staff'),
                clef: clef,
                color: Seventh.accent,
                range: StaffRange.of(
                    [for (var n = 2; n <= 5; n++) _h.midiAt(n, 1)], [clef])),
          ),
          Text('${ordinal(_partial)} partial · ${noteName(_h.midiAt(_partial, 1))}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Seventh.muted)),
          Row(
            children: [
              for (var n = 2; n <= 5; n++) ...[
                if (n > 2) const SizedBox(width: 6),
                Expanded(
                  child: _ToneButton(noteName(_h.midiAt(n, 1)),
                      key: Key('partial-$n'),
                      selected: n == _partial,
                      onPressed: () => _hear(n)),
                ),
              ],
            ],
          ),
        ]),
      ],
    );
  }
}

/// What in tune sounds like, and fixing it with the slide.
class IntonationScreen extends StatefulWidget {
  final Horn horn;

  /// Opens the Tuner (null: no button).
  final VoidCallback? openTuner;
  const IntonationScreen({super.key, this.horn = Horn.tenor, this.openTuner});

  @override
  State<IntonationScreen> createState() => _IntonationScreenState();
}

class _IntonationScreenState extends State<IntonationScreen> {
  final _tone = ReferenceTonePlayer();

  /// The last one heard: -20, 0 or 20 cents.
  int? _heard;

  @override
  void dispose() {
    _tone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.horn;
    // The 3rd partial in 1st: F3 on a tenor or bass, B♭3 on an alto.
    final midi = h.midiAt(3, 1);
    final name = noteName(midi);
    void hear(int cents) {
      setState(() => _heard = cents);
      _tone.play(midi, cents: cents);
    }

    final tuner = widget.openTuner;
    return _LessonPage(
      horn: h,
      title: 'Intonation',
      sub: 'Hear what in tune sounds like, then fix it with the slide.',
      bottom: tuner == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton(
                  key: const Key('open-tuner'),
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52)),
                  onPressed: () {
                    Navigator.of(context).pop();
                    tuner();
                  },
                  child: const Text('Open the Tuner'),
                ),
                const SizedBox(height: 8),
                const Text('The Tuner shows if you\'re lipping it',
                    style: TextStyle(fontSize: 12, color: Seventh.muted)),
              ],
            ),
      children: [
        _Card('HEAR THE CENTRE', hero: true, [
          Text(
              'Here\'s $name three ways, 20 cents apart. Hear how the one in '
              'tune rings.',
              style: _prose),
          Center(child: StaffNote(midi, clef: clefFor(h), color: Seventh.accent)),
          Row(
            children: [
              for (final (i, (c, label)) in const [
                (-20, 'Flat'),
                (0, 'In tune'),
                (20, 'Sharp'),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _ToneButton(label,
                      key: Key('tone-$c'),
                      selected: _heard == c,
                      onPressed: () => hear(c)),
                ),
              ],
            ],
          ),
        ]),
        const _Card('FIX IT WITH THE SLIDE', [
          Row(
            children: [
              Expanded(child: _Tip('Flat?', '↑ Slide in')),
              SizedBox(width: 8),
              Expanded(child: _Tip('Sharp?', '↓ Slide out')),
            ],
          ),
          Text(
              'Let the note ring: don\'t squeeze it into tune with your lips.',
              style: _prose),
        ]),
      ],
    );
  }
}
