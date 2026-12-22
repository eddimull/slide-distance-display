import 'package:flutter/material.dart';

import 'ui/entry.dart';
import 'ui/seventh.dart';

/// The Progress tab: what you've played and how it's going. Each row opens
/// a screen the app already has (recordings, training history, scores,
/// the profile).
class ProgressScreen extends StatelessWidget {
  final PreferredSizeWidget topBar;
  final VoidCallback onRecordings;

  /// Training history; null when Training is off. [historySub] says why
  /// it can't open (signed out).
  final VoidCallback? onHistory;
  final String historySub;
  final VoidCallback onScores;
  final VoidCallback onProfile;

  /// "3 saved", once the takes are counted.
  final String? recordingsSub;

  const ProgressScreen({
    super.key,
    required this.topBar,
    required this.onRecordings,
    required this.onHistory,
    required this.historySub,
    required this.onScores,
    required this.onProfile,
    this.recordingsSub,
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
              SeventhEntry(
                key: const Key('progress-recordings'),
                icon: Icons.library_music_outlined,
                title: 'Recordings',
                sub: recordingsSub ?? 'Listen, loop and review each note',
                onTap: onRecordings,
              ),
              const SizedBox(height: 8),
              SeventhEntry(
                key: const Key('progress-history'),
                icon: Icons.calendar_month_outlined,
                title: 'Practice history',
                sub: historySub,
                onTap: onHistory,
              ),
              const SizedBox(height: 8),
              SeventhEntry(
                key: const Key('progress-scores'),
                icon: Icons.emoji_events_outlined,
                title: 'Personal bests',
                sub: 'Your best in each game, and the leaderboards',
                onTap: onScores,
              ),
              const SizedBox(height: 18),
              SeventhEntry(
                key: const Key('progress-profile'),
                icon: Icons.person_outline,
                title: 'Player profile',
                sub: 'Instruments, pods and account',
                onTap: onProfile,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
