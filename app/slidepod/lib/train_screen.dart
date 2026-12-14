import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'account.dart';
import 'account_screen.dart';
import 'gliss_take.dart';
import 'slide_calibration.dart';
import 'training.dart';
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

/// The Train tab: today's routine (signed in) or the way to sign in for one,
/// and every drill.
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
                title: const Text('Train', style: Seventh.tabTitle),
              ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 0, 4, 14),
                child: Text(
                  'A few minutes a day. No levels to unlock: every drill '
                  'measures you against your own last week.',
                  style: Seventh.bodyText,
                ),
              ),
              signedIn ? _routine(context) : _signIn(context, account),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text(
                  signedIn ? 'DRILLS' : "TRY A DRILL · RESULTS AREN'T KEPT",
                  style: Seventh.label,
                ),
              ),
              _drills(signedIn),
            ],
          ),
        );
      },
    );
  }

  Widget _card({required Widget child, Color color = Seventh.card}) => Container(
        decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(Seventh.cardRadius)),
        clipBehavior: Clip.antiAlias,
        child: child,
      );

  /// Signed out: the routine is an account's.
  Widget _signIn(BuildContext context, Account? account) => _card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('DAILY ROUTINE', style: Seventh.label),
              const SizedBox(height: 4),
              const Text('Sign in to train daily', style: Seventh.screenTitle),
              const SizedBox(height: 8),
              const Text(
                  'The daily routine and your training history are kept on '
                  'your account.',
                  style: Seventh.bodyText),
              if (account != null && account.available) ...[
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('train-sign-in'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(Seventh.buttonHeight),
                    backgroundColor: Seventh.accent,
                    foregroundColor: Seventh.onAccent,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Seventh.buttonRadius)),
                  ),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => AccountScreen(account: account))),
                  child: const Text('Sign in',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ],
            ],
          ),
        ),
      );

  /// Signed in: today's routine.
  Widget _routine(BuildContext context) {
    final t = train.training;
    final drills = t.routine;
    final done = t.doneToday;
    return _card(
      color: const Color(0xFF1B2530),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(done ? 'TODAY · DONE' : 'TODAY',
                style: Seventh.label.copyWith(color: Seventh.accentSoft)),
            const SizedBox(height: 4),
            const Text('Daily routine', style: Seventh.screenTitle),
            const SizedBox(height: 12),
            if (drills.isEmpty)
              const Text('No drills in your routine. Pick them in your '
                  'profile, under Training.', style: Seventh.bodyText)
            else
              _card(
                child: Column(children: [
                  for (final (i, d) in drills.indexed)
                    _row(d, number: i + 1, first: i == 0),
                ]),
              ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('train-start'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(Seventh.buttonHeight),
                backgroundColor: Seventh.accent,
                foregroundColor: Seventh.onAccent,
                disabledBackgroundColor: Seventh.raised,
                disabledForegroundColor: Seventh.muted,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Seventh.buttonRadius)),
              ),
              onPressed: t.playableRoutine.isEmpty ? null : onStart,
              child: Text(done ? 'Again' : 'Start session',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _drills(bool signedIn) => _card(
        child: Column(children: [
          for (final (i, d) in TrainDrill.values.indexed)
            _row(d,
                first: i == 0,
                onTap: d.playableOn(train.horn) && onDrill != null
                    ? () => onDrill!(d, kept: signedIn)
                    : null),
        ]),
      );

  Widget _row(TrainDrill d,
      {int? number, required bool first, VoidCallback? onTap}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('drill-${d.name}${number == null ? '' : '-routine'}'),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            border: first
                ? null
                : const Border(top: BorderSide(color: Seventh.line)),
          ),
          child: Row(children: [
            if (number != null) ...[
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                    color: Seventh.raised, shape: BoxShape.circle),
                child: Text('$number',
                    style: Seventh.mono.copyWith(fontSize: 13, color: Seventh.body)),
              ),
              const SizedBox(width: 12),
            ],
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
            if (!d.built)
              const SeventhTag('Soon')
            else if (!d.playableOn(train.horn))
              const SeventhTag('Not on alto')
            else if (onTap != null)
              const Icon(Icons.chevron_right, color: Seventh.muted),
          ]),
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
