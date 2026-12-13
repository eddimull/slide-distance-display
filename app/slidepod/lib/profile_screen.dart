import 'package:flutter/material.dart';

import 'account.dart';
import 'account_screen.dart';
import 'seventh_api.dart';
import 'training.dart';
import 'ui/seventh.dart';

AppBar _bar(String title) => AppBar(
      backgroundColor: Seventh.ground,
      foregroundColor: Seventh.text,
      title: Text(title, style: Seventh.screenTitle),
    );

Widget _card(List<Widget> rows) => Container(
      decoration: BoxDecoration(
          color: Seventh.card,
          borderRadius: BorderRadius.circular(Seventh.cardRadius)),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        for (final (i, r) in rows.indexed)
          DecoratedBox(
            decoration: BoxDecoration(
                border: i == 0
                    ? null
                    : const Border(top: BorderSide(color: Seventh.line))),
            child: r,
          ),
      ]),
    );

/// One row of a list card: title, a line under it, and a chevron if it
/// opens something.
class _Row extends StatelessWidget {
  final String title;
  final String? sub;
  final IconData? icon;
  final VoidCallback? onTap;
  final Widget? trailing;
  const _Row(this.title,
      {super.key, this.sub, this.icon, this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              if (icon != null) ...[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                      color: Seventh.raised,
                      borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, size: 20, color: Seventh.body),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: Seventh.heading.copyWith(
                            color: onTap == null && trailing == null
                                ? Seventh.muted
                                : Seventh.text)),
                    if (sub != null) ...[
                      const SizedBox(height: 2),
                      Text(sub!, style: Seventh.small),
                    ],
                  ],
                ),
              ),
              ?trailing,
              if (trailing == null && onTap != null)
                const Icon(Icons.chevron_right, color: Seventh.muted),
            ]),
          ),
        ),
      );
}

/// The profile: who's signed in, and a page each for Training,
/// Instruments, Pods and the account. Opened from the avatar on every tab.
class ProfileScreen extends StatelessWidget {
  final Account account;
  final Training? training;

  /// Opens the instruments (the app owns which one is being played).
  final VoidCallback? onInstruments;

  /// Opens the Learn games' scores.
  final VoidCallback? onScores;

  const ProfileScreen({
    super.key,
    required this.account,
    this.training,
    this.onInstruments,
    this.onScores,
  });

  void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([account, ?training]),
        builder: (context, _) {
          final signedIn = account.signedIn;
          final t = training;
          String needs(String s) => signedIn ? s : 'Sign in to use';
          final instruments = account.instruments;
          final pods = account.pods;
          return Scaffold(
            backgroundColor: Seventh.ground,
            appBar: _bar('Profile'),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                _who(context, signedIn),
                const SizedBox(height: 16),
                _card([
                  if (t != null && trainingEnabled)
                    _Row('Training',
                        key: const Key('profile-training'),
                        icon: Icons.fitness_center,
                        sub: needs(t.doneToday
                            ? "Today's routine done"
                            : 'Daily routine and history'),
                        onTap: signedIn
                            ? () => _push(context, ProfileTrainingScreen(training: t))
                            : null),
                  _Row('Instruments',
                      key: const Key('profile-instruments'),
                      icon: Icons.music_note_outlined,
                      sub: needs(instruments.isEmpty
                          ? 'None yet'
                          : instruments.map((i) => i.name).join(' · ')),
                      onTap: signedIn ? onInstruments : null),
                  _Row('Pods',
                      key: const Key('profile-pods'),
                      icon: Icons.sensors,
                      sub: needs(pods.isEmpty
                          ? 'None linked'
                          : pods.map((p) => p.name ?? p.serial).join(' · ')),
                      onTap: signedIn
                          ? () => _push(context, PodsScreen(account: account))
                          : null),
                  _Row('Account',
                      key: const Key('profile-account'),
                      icon: Icons.person_outline,
                      sub: signedIn
                          ? 'Leaderboard name, sign out, delete'
                          : 'Sign in with Apple or Google',
                      onTap: () => _push(context, AccountScreen(account: account))),
                  if (onScores != null)
                    _Row('Learn scores',
                        key: const Key('profile-scores'),
                        icon: Icons.emoji_events_outlined,
                        sub: 'Your best in each game, and the leaderboards',
                        onTap: onScores),
                ]),
              ],
            ),
          );
        },
      );

  Widget _who(BuildContext context, bool signedIn) {
    final name = account.player?.displayName;
    final provider = switch (account.provider) {
      'google' => 'Signed in with Google',
      'apple' => 'Signed in with Apple',
      _ => 'Signed in',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      child: Row(children: [
        Container(
          width: 64,
          height: 64,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: signedIn ? const Color(0xFF2A3A4E) : Seventh.card,
              shape: BoxShape.circle),
          child: signedIn && name != null && name.isNotEmpty
              ? Text(name.characters.first.toUpperCase(),
                  style: const TextStyle(
                      fontFamily: Seventh.titleFont,
                      fontSize: 26,
                      fontWeight: FontWeight.w600,
                      color: Seventh.accentSoft))
              : const Icon(Icons.person_outline, size: 30, color: Seventh.body),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  signedIn ? (name ?? 'No leaderboard name yet') : 'Not signed in',
                  style: Seventh.screenTitle.copyWith(fontSize: 22)),
              Text(signedIn ? provider : 'Your training, instruments and pods '
                  'are kept on your account.',
                  style: Seventh.small.copyWith(fontSize: 13)),
            ],
          ),
        ),
      ]),
    );
  }
}

/// Profile › Training: the daily routine (and, with training rounds kept,
/// the streak, practice days and trends).
class ProfileTrainingScreen extends StatelessWidget {
  final Training training;
  const ProfileTrainingScreen({super.key, required this.training});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: training,
        builder: (context, _) {
          final routine = training.routine;
          return Scaffold(
            backgroundColor: Seventh.ground,
            appBar: _bar('Training'),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                _card([
                  _Row('Daily routine',
                      key: const Key('profile-routine'),
                      sub: routine.isEmpty
                          ? 'Pick the drills in it'
                          : routine.map((d) => d.title).join(' · '),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => RoutineSettingsScreen(training: training)))),
                ]),
              ],
            ),
          );
        },
      );
}

/// Pick the drills in the daily routine.
class RoutineSettingsScreen extends StatelessWidget {
  final Training training;
  const RoutineSettingsScreen({super.key, required this.training});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: training,
        builder: (context, _) {
          final routine = training.routine;
          return Scaffold(
            backgroundColor: Seventh.ground,
            appBar: _bar('Daily routine'),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 0, 4, 14),
                  child: Text('Pick the drills in your daily routine.',
                      style: Seventh.bodyText),
                ),
                _card([
                  for (final d in TrainDrill.values)
                    _Row(d.title,
                        key: Key('routine-${d.name}'),
                        sub: d.blurb,
                        onTap: () => training.setInRoutine(d, !routine.contains(d)),
                        trailing: Switch(
                          value: routine.contains(d),
                          activeThumbColor: Seventh.ground,
                          activeTrackColor: Seventh.accent,
                          onChanged: (on) => training.setInRoutine(d, on),
                        )),
                ]),
              ],
            ),
          );
        },
      );
}

/// Profile › Pods: the pods linked to the account. Rename or unlink one;
/// link a new one from its sheet while it's connected.
class PodsScreen extends StatelessWidget {
  final Account account;
  const PodsScreen({super.key, required this.account});

  Future<void> _rename(BuildContext context, LinkedPod pod) async {
    final field = TextEditingController(text: pod.name ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Rename pod'),
        content: TextField(
            key: const Key('pod-name'),
            controller: field,
            autofocus: true,
            maxLength: 24,
            decoration: const InputDecoration(hintText: 'Bass pod')),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.of(dialog).pop(field.text.trim()),
              child: const Text('Save')),
        ],
      ),
    );
    if (name == null || name.isEmpty || name == pod.name || !context.mounted) {
      return;
    }
    await _try(context, () => account.renamePod(pod, name));
  }

  Future<void> _unlink(BuildContext context, LinkedPod pod) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Unlink ${pod.name ?? 'this pod'}?'),
        content: const Text('It stays as it is; it just isn\'t on your '
            'account any more. Link it again from its sheet.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: const Text('Unlink')),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;
    await _try(context, () => account.unlinkPod(pod));
  }

  Future<void> _try(BuildContext context, Future<void> Function() f) async {
    try {
      await f();
    } on ApiException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: account,
        builder: (context, _) {
          final pods = account.pods;
          return Scaffold(
            backgroundColor: Seventh.ground,
            appBar: _bar('Pods'),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                if (pods.isEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(4, 0, 4, 0),
                    child: Text(
                        'No pods linked. Connect your pod, then link it from '
                        'its sheet (tap the pod at the top of any tab).',
                        style: Seventh.bodyText),
                  )
                else
                  _card([
                    for (final p in pods)
                      _Row(p.name ?? 'Unnamed pod',
                          key: Key('pod-${p.id}'),
                          sub: [
                            p.serial,
                            if (p.firmware != null) 'firmware ${p.firmware}',
                          ].join(' · '),
                          trailing: PopupMenuButton<String>(
                            tooltip: 'More',
                            icon: const Icon(Icons.more_vert, color: Seventh.muted),
                            onSelected: (v) => v == 'rename'
                                ? _rename(context, p)
                                : _unlink(context, p),
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'rename', child: Text('Rename')),
                              PopupMenuItem(value: 'unlink', child: Text('Unlink')),
                            ],
                          )),
                  ]),
              ],
            ),
          );
        },
      );
}
