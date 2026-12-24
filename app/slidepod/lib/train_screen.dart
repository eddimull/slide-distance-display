import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'account.dart';
import 'account_screen.dart';
import 'gliss_take.dart';
import 'slide_calibration.dart';
import 'training.dart';
import 'ui/entry.dart';
import 'ui/seventh.dart';

/// What the Train tab gets from the app (as [LearnContext] for Learn).
class TrainContext {
  final Stream<CalFrame> frames;
  final SlideCalibration cal;
  final Horn horn;
  final Training training;

  /// The online account (null: not offered here). The daily routine needs
  /// it; the drills can be tried without.
  final Account? account;

  /// Turns the mic on, for drills that need playing.
  final Future<void> Function()? ensureMic;

  /// The compact pod pill, for a drill's header.
  final WidgetBuilder? pod;

  /// Whether the pod is connected, and how to connect it.
  final ValueListenable<bool>? connection;
  final VoidCallback? connect;
  final ValueListenable<bool>? searching;

  /// The pod's vibration level with the latest frame (mg; null: none).
  final ValueListenable<double?>? level;

  const TrainContext({
    required this.frames,
    required this.cal,
    required this.training,
    this.horn = Horn.tenor,
    this.account,
    this.ensureMic,
    this.pod,
    this.connection,
    this.connect,
    this.searching,
    this.level,
  });
}

/// The Practice tab: today's routine (signed in) or the way to sign in for
/// one, and every drill on its own.
class TrainScreen extends StatelessWidget {
  final TrainContext train;

  /// The tab's top bar (title, pod, profile).
  final PreferredSizeWidget? topBar;

  /// Starts today's routine (null: nothing in it can be played yet).
  final VoidCallback? onStart;

  /// Opens a drill; [kept]: its result goes into the player's history.
  final void Function(TrainDrill drill, {required bool kept})? onDrill;

  const TrainScreen({
    super.key,
    required this.train,
    this.topBar,
    this.onStart,
    this.onDrill,
  });

  /// The drills as the tab lists them: the newest first.
  static const listed = [
    TrainDrill.multitrack,
    TrainDrill.multitrackF,
    TrainDrill.clefReading,
    TrainDrill.targetPractice,
    TrainDrill.longTones,
    TrainDrill.alternateUniverse,
    TrainDrill.rangeExpansion,
    TrainDrill.slideSpeed,
  ];

  /// Marked NEW in the list.
  static const _new = {
    TrainDrill.multitrack,
    TrainDrill.multitrackF,
    TrainDrill.clefReading,
  };

  static IconData icon(TrainDrill d) => switch (d) {
        TrainDrill.multitrack ||
        TrainDrill.multitrackF =>
          Icons.layers_outlined,
        TrainDrill.clefReading => Icons.queue_music,
        TrainDrill.targetPractice => Icons.track_changes,
        TrainDrill.longTones => Icons.horizontal_rule,
        TrainDrill.alternateUniverse => Icons.swap_horiz,
        TrainDrill.rangeExpansion => Icons.trending_up,
        TrainDrill.slideSpeed => Icons.swap_horizontal_circle_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final account = train.account;
    return ListenableBuilder(
      listenable: Listenable.merge([train.training, ?account]),
      builder: (context, _) {
        final signedIn = account?.signedIn ?? false;
        return Scaffold(
          backgroundColor: Seventh.ground,
          appBar: topBar ??
              AppBar(
                backgroundColor: Seventh.ground,
                automaticallyImplyLeading: false,
                title: const Text('Practice', style: Seventh.tabTitle),
              ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(Seventh.gutter, 4, Seventh.gutter, 24),
            children: [
              signedIn ? _routine(context) : _signIn(context, account),
              const SizedBox(height: 16),
              SectionLabel(signedIn ? 'INDIVIDUAL DRILLS' : "TRY A DRILL · RESULTS AREN'T KEPT"),
              const SizedBox(height: 6),
              _drills(signedIn),
            ],
          ),
        );
      },
    );
  }

  Widget _button(String text, VoidCallback? onPressed, {Key? key}) => FilledButton(
        key: key,
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(Seventh.buttonHeight),
          backgroundColor: Seventh.accent,
          foregroundColor: Seventh.onAccent,
          disabledBackgroundColor: Seventh.raised,
          disabledForegroundColor: Seventh.muted,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Seventh.buttonRadius)),
        ),
        onPressed: onPressed,
        child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      );

  /// Signed out: the routine is an account's.
  Widget _signIn(BuildContext context, Account? account) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: Seventh.card, borderRadius: BorderRadius.circular(Seventh.cardRadius)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('DAILY ROUTINE', style: Seventh.label.copyWith(color: Seventh.muted)),
            const SizedBox(height: 4),
            const Text('Sign in to practise daily', style: Seventh.screenTitle),
            const SizedBox(height: 8),
            const Text(
                'Your routine, streak and drill history are kept on your '
                'account.',
                style: Seventh.bodyText),
            if (account != null && account.available) ...[
              const SizedBox(height: 12),
              _button(
                'Sign in',
                () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => AccountScreen(account: account))),
                key: const Key('train-sign-in'),
              ),
            ],
          ],
        ),
      );

  void _edit(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RoutineScreen(training: train.training)));

  /// Signed in: today's routine.
  Widget _routine(BuildContext context) {
    final t = train.training;
    final drills = t.routine;
    final done = t.doneToday;
    return HeroCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(done ? 'TODAY · DONE' : 'TODAY · DAILY ROUTINE',
                    style: Seventh.label),
              ),
              TextButton(
                key: const Key('routine-edit'),
                style: TextButton.styleFrom(
                    foregroundColor: Seventh.accent,
                    minimumSize: const Size(44, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 8)),
                onPressed: () => _edit(context),
                child: const Text('Edit',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          Text(
              drills.isEmpty
                  ? 'Daily routine'
                  : '${drills.length} ${drills.length == 1 ? 'drill' : 'drills'}',
              key: const Key('routine-count'),
              style: Seventh.screenTitle),
          const SizedBox(height: 10),
          if (drills.isEmpty)
            const Text('Pick the drills for your routine.', style: Seventh.bodyText)
          else
            for (final (i, d) in drills.indexed)
              Padding(
                key: Key('drill-${d.name}-routine'),
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                          color: Seventh.raised, shape: BoxShape.circle),
                      child: Text('${i + 1}',
                          style: Seventh.mono.copyWith(fontSize: 12, color: Seventh.body)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(d.title,
                          style: TextStyle(
                              fontSize: 15,
                              color: d.playableOn(train.horn) ? Seventh.text : Seventh.muted)),
                    ),
                  ],
                ),
              ),
          const SizedBox(height: 12),
          drills.isEmpty
              ? _button('Pick drills', () => _edit(context), key: const Key('train-pick'))
              : _button(done ? 'Again' : 'Start routine',
                  t.playableRoutine.isEmpty ? null : onStart,
                  key: const Key('train-start')),
        ],
      ),
    );
  }

  Widget _drills(bool signedIn) => Column(
        children: [
          for (final (i, d) in listed.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            SeventhEntry(
              key: Key('drill-${d.name}'),
              icon: icon(d),
              title: d.title,
              sub: d.playableOn(train.horn) ? d.blurb : 'Not on alto',
              trailing: _new.contains(d)
                  ? const SeventhTag('NEW',
                      background: Seventh.mint, foreground: Seventh.onAccent)
                  : null,
              onTap: d.playableOn(train.horn) && onDrill != null
                  ? () => onDrill!(d, kept: signedIn)
                  : null,
            ),
          ],
        ],
      );
}

/// The daily routine's drills: a box each, ticked in, numbered in the order
/// they play (the drills' own order). Kept on the account.
class RoutineScreen extends StatelessWidget {
  final Training training;
  const RoutineScreen({super.key, required this.training});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: training,
        builder: (context, _) {
          final routine = training.routine;
          return Scaffold(
            backgroundColor: Seventh.ground,
            appBar: AppBar(
              backgroundColor: Seventh.ground,
              foregroundColor: Seventh.text,
              title: const Text('Daily routine', style: Seventh.screenTitle),
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(Seventh.gutter, 0, Seventh.gutter, 24),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 0, 4, 12),
                  child: Text(
                      "Pick the drills for each day's session. They play top to "
                      'bottom.',
                      style: Seventh.bodyText),
                ),
                Container(
                  decoration: BoxDecoration(
                      color: Seventh.card,
                      borderRadius: BorderRadius.circular(Seventh.cardRadius)),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (final (i, d) in TrainDrill.values.indexed)
                        _check(d, routine, first: i == 0),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                      routine.isEmpty
                          ? 'Pick at least one drill.'
                          : '${routine.length} ${routine.length == 1 ? 'drill' : 'drills'} '
                              '· saved to your account',
                      key: const Key('routine-summary'),
                      style: Seventh.small),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('routine-done'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(Seventh.buttonHeight),
                    backgroundColor: Seventh.accent,
                    foregroundColor: Seventh.onAccent,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Seventh.buttonRadius)),
                  ),
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Done',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          );
        },
      );

  Widget _check(TrainDrill d, List<TrainDrill> routine, {required bool first}) {
    final on = routine.contains(d);
    final number = on ? routine.indexOf(d) + 1 : null;
    return MergeSemantics(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: Key('routine-${d.name}'),
          onTap: () => training.setInRoutine(d, !on),
          child: Container(
            constraints: const BoxConstraints(minHeight: 60),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              border: first ? null : const Border(top: BorderSide(color: Seventh.line)),
            ),
            child: Row(
              children: [
                Checkbox(
                  value: on,
                  onChanged: (v) => training.setInRoutine(d, v ?? false),
                  activeColor: Seventh.accent,
                  checkColor: Seventh.onAccent,
                  side: const BorderSide(color: Seventh.muted, width: 2),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(d.title, style: Seventh.heading.copyWith(fontSize: 15)),
                      const SizedBox(height: 2),
                      Text(d.blurb, style: Seventh.small),
                    ],
                  ),
                ),
                if (number != null)
                  Text('$number',
                      style: Seventh.mono.copyWith(
                          fontSize: 13, fontWeight: FontWeight.w600, color: Seventh.accentSoft)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The Train tab's icon, with a dot while today's routine isn't done.
class TrainTabIcon extends StatelessWidget {
  final Training? training;
  final bool selected;
  const TrainTabIcon({super.key, required this.training, this.selected = false});

  @override
  Widget build(BuildContext context) {
    final icon = Icon(selected ? Icons.fitness_center : Icons.fitness_center_outlined);
    final t = training;
    if (t == null) return icon;
    return ListenableBuilder(
      listenable: t,
      builder: (context, _) => Badge(
        key: const Key('train-dot'),
        isLabelVisible: t.dot,
        smallSize: 9,
        backgroundColor: Seventh.accent,
        child: icon,
      ),
    );
  }
}
