import 'package:flutter/material.dart';

import 'account.dart';
import 'account_screen.dart';
import 'flash_card_screen.dart' show thousands;
import 'take_style.dart' show noteName;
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
    borderRadius: BorderRadius.circular(Seventh.cardRadius),
  ),
  clipBehavior: Clip.antiAlias,
  child: Column(
    children: [
      for (final (i, r) in rows.indexed)
        DecoratedBox(
          decoration: BoxDecoration(
            border: i == 0
                ? null
                : const Border(top: BorderSide(color: Seventh.line)),
          ),
          child: r,
        ),
    ],
  ),
);

/// One row of a list card: title, a line under it, and a chevron if it
/// opens something.
class _Row extends StatelessWidget {
  final String title;
  final String? sub;
  final IconData? icon;
  final VoidCallback? onTap;
  final Widget? trailing;
  const _Row(
    this.title, {
    super.key,
    this.sub,
    this.icon,
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            if (icon != null) ...[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Seventh.raised,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 20, color: Seventh.body),
              ),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Seventh.heading.copyWith(
                      color: onTap == null && trailing == null
                          ? Seventh.muted
                          : Seventh.text,
                    ),
                  ),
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
          ],
        ),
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
                _Row(
                  'Training',
                  key: const Key('profile-training'),
                  icon: Icons.fitness_center,
                  sub: needs(
                    t.doneToday
                        ? "Today's routine done"
                        : 'Daily routine and history',
                  ),
                  onTap: signedIn
                      ? () => _push(context, ProfileTrainingScreen(training: t))
                      : null,
                ),
              _Row(
                'Instruments',
                key: const Key('profile-instruments'),
                icon: Icons.music_note_outlined,
                sub: needs(
                  instruments.isEmpty
                      ? 'None yet'
                      : instruments.map((i) => i.name).join(' · '),
                ),
                onTap: signedIn ? onInstruments : null,
              ),
              _Row(
                'Pods',
                key: const Key('profile-pods'),
                icon: Icons.sensors,
                sub: needs(
                  pods.isEmpty
                      ? 'None linked'
                      : pods.map((p) => p.name ?? p.serial).join(' · '),
                ),
                onTap: signedIn
                    ? () => _push(context, PodsScreen(account: account))
                    : null,
              ),
              _Row(
                'Account',
                key: const Key('profile-account'),
                icon: Icons.person_outline,
                sub: signedIn
                    ? 'Leaderboard name, sign out, delete'
                    : 'Sign in with Apple or Google',
                onTap: () => _push(context, AccountScreen(account: account)),
              ),
              if (onScores != null)
                _Row(
                  'Learn scores',
                  key: const Key('profile-scores'),
                  icon: Icons.emoji_events_outlined,
                  sub: 'Your best in each game, and the leaderboards',
                  onTap: onScores,
                ),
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
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: signedIn ? const Color(0xFF2A3A4E) : Seventh.card,
              shape: BoxShape.circle,
            ),
            child: signedIn && name != null && name.isNotEmpty
                ? Text(
                    name.characters.first.toUpperCase(),
                    style: const TextStyle(
                      fontFamily: Seventh.titleFont,
                      fontSize: 26,
                      fontWeight: FontWeight.w600,
                      color: Seventh.accentSoft,
                    ),
                  )
                : const Icon(
                    Icons.person_outline,
                    size: 30,
                    color: Seventh.body,
                  ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  signedIn
                      ? (name ?? 'No leaderboard name yet')
                      : 'Not signed in',
                  style: Seventh.screenTitle.copyWith(fontSize: 22),
                ),
                Text(
                  signedIn
                      ? provider
                      : 'Your training, instruments and pods '
                            'are kept on your account.',
                  style: Seventh.small.copyWith(fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Profile › Training: the streak, the practice calendar (days the whole
/// routine was done), each drill's trend, the last sessions, and the daily
/// routine's settings. Loaded from the server on opening.
class ProfileTrainingScreen extends StatefulWidget {
  final Training training;
  const ProfileTrainingScreen({super.key, required this.training});

  @override
  State<ProfileTrainingScreen> createState() => _ProfileTrainingScreenState();
}

class _ProfileTrainingScreenState extends State<ProfileTrainingScreen> {
  /// The month the calendar shows (its first day).
  late DateTime _month;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final now = widget.training.now();
    _month = DateTime(now.year, now.month);
    widget.training.load().whenComplete(() {
      if (mounted) setState(() => _loading = false);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.training,
    builder: (context, _) {
      final t = widget.training;
      final h = t.history;
      final routine = t.routine;
      return Scaffold(
        backgroundColor: Seventh.ground,
        appBar: _bar('Training'),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            if (h == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 16),
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : const Text(
                        "Your training history couldn't be loaded. "
                        "Check the connection and open this page again.",
                        key: Key('training-offline'),
                        style: Seventh.bodyText,
                      ),
              )
            else ...[
              _stats(h),
              const SizedBox(height: 16),
              _calendar(h),
              const SizedBox(height: 16),
              _heading('TRENDS · 8 WEEKS'),
              _trends(h),
              const SizedBox(height: 16),
              _heading('RECENT SESSIONS'),
              _sessions(h),
              const SizedBox(height: 16),
            ],
            _card([
              _Row(
                'Daily routine',
                key: const Key('profile-routine'),
                sub: routine.isEmpty
                    ? 'Pick the drills in it'
                    : routine.map((d) => d.title).join(' · '),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => RoutineSettingsScreen(training: t),
                  ),
                ),
              ),
            ]),
          ],
        ),
      );
    },
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Text(text, style: Seventh.label),
  );

  Widget _box(Widget child, {EdgeInsets padding = const EdgeInsets.all(12)}) =>
      Container(
        padding: padding,
        decoration: BoxDecoration(
          color: Seventh.card,
          borderRadius: BorderRadius.circular(14),
        ),
        child: child,
      );

  static String _days(int n) => n == 1 ? '1 day' : '$n days';

  Widget _stats(TrainingHistory h) {
    final now = widget.training.now();
    final month = localDay(DateTime(now.year, now.month)).substring(0, 7);
    final thisMonth = h.days.where((d) => d.startsWith(month)).length;
    Widget stat(String key, String value, String label, {Color? color}) =>
        Expanded(
          child: _box(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  key: Key('stat-$key'),
                  style: Seventh.mono.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: color ?? Seventh.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(label, style: Seventh.small.copyWith(fontSize: 11)),
              ],
            ),
          ),
        );
    return Row(
      children: [
        stat('streak', _days(h.streak), 'Streak', color: Seventh.close),
        const SizedBox(width: 8),
        stat('longest', _days(h.longest), 'Longest'),
        const SizedBox(width: 8),
        stat('month', _days(thisMonth), 'This month'),
      ],
    );
  }

  static const _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July', //
    'August', 'September', 'October', 'November', 'December',
  ];

  /// The month's days, Monday first; a practiced day is green, today ringed.
  Widget _calendar(TrainingHistory h) {
    final now = widget.training.now();
    final today = DateTime(now.year, now.month, now.day);
    final thisMonth = DateTime(now.year, now.month);
    final done = h.days.toSet();
    final first = _month;
    final days = DateTime(first.year, first.month + 1, 0).day;
    final lead = first.weekday - 1; // Monday = 0
    final cells = ((lead + days) / 7).ceil() * 7;
    // Back as far as the history goes (about 13 months).
    final earliest = DateTime(now.year, now.month - 12);

    Widget arrow(IconData icon, String key, String tip, DateTime? to) =>
        SizedBox(
          width: 44,
          height: 32,
          child: IconButton(
            key: Key(key),
            tooltip: tip,
            padding: EdgeInsets.zero,
            iconSize: 20,
            color: Seventh.muted,
            disabledColor: Seventh.line,
            onPressed: to == null ? null : () => setState(() => _month = to),
            icon: Icon(icon),
          ),
        );

    return _box(
      padding: const EdgeInsets.all(14),
      Column(
        children: [
          Row(
            children: [
              arrow(
                Icons.chevron_left,
                'cal-prev',
                'Previous month',
                first.isAfter(earliest)
                    ? DateTime(first.year, first.month - 1)
                    : null,
              ),
              Expanded(
                child: Text(
                  '${_monthNames[first.month - 1]} ${first.year}',
                  key: const Key('cal-month'),
                  textAlign: TextAlign.center,
                  style: Seventh.heading.copyWith(fontSize: 15),
                ),
              ),
              arrow(
                Icons.chevron_right,
                'cal-next',
                'Next month',
                first.isBefore(thisMonth)
                    ? DateTime(first.year, first.month + 1)
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: 1.15,
            children: [
              for (final w in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Center(
                  child: Text(w, style: Seventh.small.copyWith(fontSize: 11)),
                ),
              for (var i = 0; i < cells; i++)
                _day(i - lead + 1, days, done, today),
            ],
          ),
        ],
      ),
    );
  }

  Widget _day(int n, int days, Set<String> done, DateTime today) {
    if (n < 1 || n > days) return const SizedBox.shrink();
    final date = DateTime(_month.year, _month.month, n);
    final practiced = done.contains(localDay(date));
    final isToday = date == today;
    // Read out what the colours and ring show.
    final label = [
      '${_monthNames[date.month - 1]} $n',
      if (isToday) 'today',
      if (practiced) 'routine done',
    ].join(', ');
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        key: Key('cal-${localDay(date)}${practiced ? '-done' : ''}'),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: practiced ? Seventh.inTuneBg : null,
          borderRadius: BorderRadius.circular(10),
          border: isToday ? Border.all(color: Seventh.accent, width: 2) : null,
        ),
        child: Text(
          '$n',
          style: Seventh.mono.copyWith(
            fontSize: 13,
            fontWeight: isToday ? FontWeight.w600 : null,
            color: practiced
                ? Seventh.inTune
                : isToday
                ? Seventh.text
                : date.isAfter(today)
                ? Seventh.faint
                : Seventh.muted,
          ),
        ),
      ),
    );
  }

  /// What each drill's trend measures, and how its value reads.
  static String _measure(TrainDrill d) => switch (d) {
    TrainDrill.alternateUniverse => 'Best round',
    TrainDrill.longTones => 'Average tone',
    TrainDrill.rangeExpansion => 'Highest',
    TrainDrill.targetPractice => 'Group size',
    TrainDrill.slideSpeed => 'Best round',
  };

  /// A trend's value as it reads: a note for Range Expansion.
  static String _value(TrainDrill d, int v) => switch (d) {
    TrainDrill.rangeExpansion => noteName(v),
    TrainDrill.targetPractice => '$v mm',
    _ => thousands(v),
  };

  Widget _trends(TrainingHistory h) {
    final rows = <Widget>[];
    for (final MapEntry(key: wire, value: weeks) in h.trends.entries) {
      final d = TrainDrill.fromWire(wire);
      final played = weeks.whereType<int>().toList();
      if (d == null || played.isEmpty) continue;
      final was = played.length > 1 ? ' · was ${_value(d, played.first)}' : '';
      rows.add(
        Container(
          key: Key('trend-${d.name}'),
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.title,
                      style: Seventh.heading.copyWith(fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    Text('${_measure(d)}$was', style: Seventh.small),
                  ],
                ),
              ),
              SizedBox(
                width: 78,
                height: 28,
                child: CustomPaint(
                  painter: _Spark(
                    weeks,
                    lowerIsBetter: d == TrainDrill.targetPractice,
                  ),
                ),
              ),
              SizedBox(
                width: 64,
                child: Text(
                  _value(d, played.last),
                  textAlign: TextAlign.right,
                  style: Seventh.mono.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Seventh.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (rows.isEmpty) {
      return _box(
        const Text(
          'Play a drill while signed in and its trend shows here.',
          style: Seventh.bodyText,
        ),
      );
    }
    return _card(rows);
  }

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  /// "Sat, Dec 12".
  static String _dayLabel(String day) {
    final d = DateTime.parse(day);
    return '${_weekdays[d.weekday - 1]}, '
        '${_monthNames[d.month - 1].substring(0, 3)} ${d.day}';
  }

  /// "Alternate Universe 4,860", "Range Expansion up to B4 · down to E1".
  static String _sessionLine(
    ({String drill, int rounds, int? best, int? lowest}) d,
  ) {
    final drill = TrainDrill.fromWire(d.drill);
    final title = drill?.title ?? d.drill;
    if (drill == TrainDrill.rangeExpansion) {
      final parts = [
        if (d.best != null) 'up to ${noteName(d.best!)}',
        if (d.lowest != null) 'down to ${noteName(d.lowest!)}',
      ];
      return parts.isEmpty ? title : '$title ${parts.join(' · ')}';
    }
    if (drill == TrainDrill.targetPractice) {
      return d.best == null ? title : '$title group ${d.best} mm';
    }
    return d.best == null ? title : '$title ${thousands(d.best!)}';
  }

  Widget _sessions(TrainingHistory h) {
    if (h.sessions.isEmpty) {
      return _box(const Text('No sessions yet.', style: Seventh.bodyText));
    }
    return _card([
      for (final s in h.sessions)
        _Row(
          _dayLabel(s.day),
          key: Key('session-${s.day}'),
          sub: [for (final d in s.drills) _sessionLine(d)].join(' · '),
          trailing: Text(
            '${s.minutes} min',
            style: Seventh.mono.copyWith(fontSize: 13, color: Seventh.body),
          ),
        ),
    ]);
  }
}

/// A drill's 8 weeks as a line, best at the top; gaps skipped.
class _Spark extends CustomPainter {
  final List<int?> weeks;
  /// A group: smaller is better, so it's drawn upside down.
  final bool lowerIsBetter;
  const _Spark(this.weeks, {this.lowerIsBetter = false});

  @override
  void paint(Canvas canvas, Size size) {
    final pts = [
      for (final (i, w) in weeks.indexed)
        if (w != null) (i, w),
    ];
    if (pts.isEmpty) return;
    final lo = pts.map((p) => p.$2).reduce((a, b) => a < b ? a : b);
    final hi = pts.map((p) => p.$2).reduce((a, b) => a > b ? a : b);
    Offset at((int, int) p) => Offset(
      weeks.length < 2 ? 0 : p.$1 * size.width / (weeks.length - 1),
      hi == lo
          ? size.height / 2
          : lowerIsBetter
          ? 3 + (p.$2 - lo) / (hi - lo) * (size.height - 6)
          : size.height - 3 - (p.$2 - lo) / (hi - lo) * (size.height - 6),
    );
    final path = Path()..moveTo(at(pts.first).dx, at(pts.first).dy);
    for (final p in pts.skip(1)) {
      path.lineTo(at(p).dx, at(p).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = Seventh.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(at(pts.last), 3, Paint()..color = Seventh.accent);
  }

  @override
  bool shouldRepaint(_Spark old) => old.weeks != weeks;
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
              child: Text(
                'Pick the drills in your daily routine.',
                style: Seventh.bodyText,
              ),
            ),
            _card([
              for (final d in TrainDrill.values)
                MergeSemantics(
                  child: _Row(
                    d.title,
                    key: Key('routine-${d.name}'),
                    sub: d.blurb,
                    onTap: () => training.setInRoutine(d, !routine.contains(d)),
                    trailing: Switch(
                      value: routine.contains(d),
                      activeThumbColor: Seventh.ground,
                      activeTrackColor: Seventh.accent,
                      onChanged: (on) => training.setInRoutine(d, on),
                    ),
                  ),
                ),
            ]),
          ],
        ),
      );
    },
  );
}

/// Profile › Pods: the pods linked to the account; unlink one here. A pod
/// is renamed and linked from its sheet while it's connected (its name
/// lives on the pod, so a rename made only here would come undone).
class PodsScreen extends StatefulWidget {
  final Account account;
  const PodsScreen({super.key, required this.account});

  @override
  State<PodsScreen> createState() => _PodsScreenState();
}

class _PodsScreenState extends State<PodsScreen> {
  Account get account => widget.account;

  @override
  void initState() {
    super.initState();
    // A load that failed at sign-in (offline) would leave the list empty:
    // fetch it again each time the page opens.
    account.loadPods();
  }

  Future<void> _unlink(BuildContext context, LinkedPod pod) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Unlink ${pod.name ?? 'this pod'}?'),
        content: const Text(
          'It stays as it is; it just isn\'t on your '
          'account any more. Link it again from its sheet.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Unlink'),
          ),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;
    try {
      await account.unlinkPod(pod);
    } on ApiException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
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
                  style: Seventh.bodyText,
                ),
              )
            else
              _card([
                for (final p in pods)
                  _Row(
                    p.name ?? 'Unnamed pod',
                    key: Key('pod-${p.id}'),
                    sub: [
                      p.serial,
                      if (p.firmware != null) 'firmware ${p.firmware}',
                    ].join(' · '),
                    trailing: IconButton(
                      key: Key('unlink-${p.id}'),
                      tooltip: 'Unlink ${p.name ?? 'this pod'}',
                      icon: const Icon(Icons.link_off, color: Seventh.muted),
                      onPressed: () => _unlink(context, p),
                    ),
                  ),
              ]),
            if (pods.isNotEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 12, 4, 0),
                child: Text(
                  'Rename a pod from its sheet while it\'s connected.',
                  style: Seventh.small,
                ),
              ),
          ],
        ),
      );
    },
  );
}
