import 'package:flutter/material.dart';

import 'live_view.dart' show LiveReading, PositionRail;
import 'staff_note.dart';
import 'take_style.dart' show centsLabel, prettyNote;
import 'ui/entry.dart';
import 'ui/seventh.dart';

/// The Play tab's home: what you're playing now, then the tools (Tuner,
/// Slide position, Record, Recordings), each its own screen.
class PlayHome extends StatelessWidget {
  final PreferredSizeWidget topBar;
  final bool connected;
  final LiveReading reading;

  /// Connect a pod; null while connecting.
  final VoidCallback? onConnect;
  final VoidCallback onTuner, onSlide, onRecord, onRecordings;

  /// How to fit the pod (shown while none is connected).
  final VoidCallback? onGuide;

  /// "3 saved", once the takes are counted.
  final String? recordingsSub;

  const PlayHome({
    super.key,
    required this.topBar,
    required this.connected,
    required this.reading,
    required this.onConnect,
    required this.onTuner,
    required this.onSlide,
    required this.onRecord,
    required this.onRecordings,
    this.recordingsSub,
    this.onGuide,
  });

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      children: [
        topBar,
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
                Seventh.gutter, 8, Seventh.gutter, 20),
            children: [
              _now(),
              const SizedBox(height: 14),
              const SectionLabel('Tools'),
              const SizedBox(height: 4),
              SeventhEntry(
                key: const Key('play-tuner'),
                icon: Icons.graphic_eq,
                title: 'Tuner',
                sub: 'Pitch, slide and lipping',
                onTap: onTuner,
              ),
              const SizedBox(height: 8),
              SeventhEntry(
                key: const Key('play-slide'),
                icon: Icons.straighten,
                title: 'Slide position',
                sub: 'The seven positions, big and in colour',
                onTap: onSlide,
              ),
              const SizedBox(height: 8),
              SeventhEntry(
                key: const Key('play-record'),
                icon: Icons.fiber_manual_record_outlined,
                title: 'Record',
                sub: connected ? 'Start a new take' : 'Connect a pod to record',
                onTap: connected ? onRecord : null,
              ),
              const SizedBox(height: 8),
              SeventhEntry(
                key: const Key('play-recordings'),
                icon: Icons.library_music_outlined,
                title: 'Recordings',
                sub: recordingsSub ?? 'Review a take',
                onTap: onRecordings,
              ),
            ],
          ),
        ),
      ],
    ),
  );

  /// The lead card: the note and its tuning, and where the slide is.
  Widget _now() {
    final note = reading.note;
    final cents = reading.cents;
    return HeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('NOW', style: Seventh.label)),
              TextButton(
                onPressed: onTuner,
                style: TextButton.styleFrom(
                    minimumSize: const Size(44, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 4)),
                child: const Text('Open tuner ›'),
              ),
            ],
          ),
          if (!connected) ...[
            const SizedBox(height: 4),
            const Text('Connect your SlidePod to see where your slide is '
                'and how it tunes.', style: Seventh.bodyText),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onConnect,
                child: Text(onConnect == null ? 'Connecting…' : 'Connect a SlidePod'),
              ),
            ),
            if (onGuide != null)
              Center(
                child: TextButton(
                  key: const Key('play-guide'),
                  onPressed: onGuide,
                  style: TextButton.styleFrom(foregroundColor: Seventh.muted),
                  child: const Text('How to fit the pod'),
                ),
              ),
          ] else ...[
            SizedBox(
              height: 96,
              child: Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        note == null ? '–' : prettyNote(note.name),
                        style: const TextStyle(
                          fontFamily: Seventh.titleFont,
                          fontFamilyFallback: Seventh.fallback,
                          fontSize: 60,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -2.5,
                          color: Seventh.text,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 6,
                    child: note == null
                        ? const SizedBox()
                        : FittedBox(
                            fit: BoxFit.contain,
                            child: StaffNote(note.midi,
                                space: 10, color: Seventh.text),
                          ),
                  ),
                ],
              ),
            ),
            Text(
              note == null || cents == null
                  ? 'Play a note'
                  : '${centsLabel(cents)} · ${_tune(cents)}',
              style: Seventh.screenTitle.copyWith(
                  color: cents == null ? Seventh.muted : Seventh.cents(cents)),
            ),
            const SizedBox(height: 12),
            PositionRail(reading.slide),
          ],
        ],
      ),
    );
  }

  static String _tune(double c) =>
      c.abs() < 10 ? 'In tune' : c > 0 ? 'Sharp' : 'Flat';
}
