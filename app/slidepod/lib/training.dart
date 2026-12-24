import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart';
import 'horn.dart';
import 'multitrack.dart' show Chorale;
import 'seventh_api.dart';

/// Whether the Train tab is shown: in every build;
/// `--dart-define=TRAINING=false` hides it.
const trainingEnabled = bool.fromEnvironment('TRAINING', defaultValue: true);

/// The Training drills. Training is practice you come back to, not lessons:
/// no levels to unlock, every drill measured against your own last week.
enum TrainDrill {
  targetPractice(
    'Target Practice',
    'Archery for the slide: land, reset, again',
  ),
  longTones('Long Tones', '8 counts, 4 rest, down a register'),
  alternateUniverse(
    'Alternate Universe',
    'The usual position is off: find another',
  ),
  rangeExpansion('Range Expansion', 'Climb or dive, an octave slurred'),
  slideSpeed('Movement', 'A figure to the click, faster each time'),
  clefReading('Clef reading', 'Bass, tenor and alto, against the clock'),
  multitrack('Multitrack · B♭', 'Record four parts, then hear them together'),
  multitrackF('Multitrack · F', 'Bach: four parts, then hear them together');

  final String title, blurb;
  const TrainDrill(this.title, this.blurb);

  /// The drill's name on the server: alternate_universe.
  String get wire =>
      name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');

  static TrainDrill? fromWire(String w) {
    for (final d in values) {
      if (d.wire == w) return d;
    }
    return null;
  }

  /// A Multitrack's chorale (one drill a key); null: not a Multitrack.
  Chorale? get chorale => switch (this) {
    multitrack => Chorale.bFlat,
    multitrackF => Chorale.f,
    _ => null,
  };

  /// Whether a routine the player hasn't picked has it: every drill but
  /// the Multitracks, four parts recorded being too long for every day.
  bool get inDefaultRoutine => chorale == null;

  /// The routine until the player picks.
  static List<TrainDrill> get defaultRoutine =>
      [for (final d in values) if (d.inDefaultRoutine) d];

  /// Whether the drill can be played yet (they arrived one at a time).
  bool get built => true;

  /// Whether [horn] can play it: built, and on a tenor or bass. The drills'
  /// notes and positions are the B♭ horn's; the alto would need its own,
  /// as Learn has.
  bool playableOn(Horn horn) => built && !horn.isAlto;
}

/// The player's training: which drills are in their daily routine, whether
/// today's is done (the Train tab's dot), and their history. The daily
/// routine needs an account, so all of it is the player's; signed out there
/// is none.
///
/// The server keeps it; this phone keeps a copy, so the tab works offline.
/// A change made offline is sent the next time it's loaded.
class Training extends ChangeNotifier {
  final SharedPreferences prefs;
  final Account? account;

  /// The time, for "today" (swappable for tests).
  final DateTime Function() now;

  /// The horn being played (which drills it can play).
  final Horn Function() horn;

  Training(
    this.prefs,
    this.account, {
    DateTime Function()? now,
    Horn Function()? horn,
  }) : now = now ?? DateTime.now,
       horn = horn ?? (() => Horn.tenor) {
    account?.addListener(_accountChanged);
  }

  @override
  void dispose() {
    _disposed = true;
    account?.removeListener(_accountChanged);
    super.dispose();
  }

  bool _disposed = false;

  /// The player [history] was loaded for.
  int? _loadedFor;

  void _accountChanged() {
    if (_player != _loadedFor) {
      _history = null;
      _loadedFor = null;
      if (_player != null) unawaited(load());
    }
    notifyListeners();
  }

  TrainingHistory? _history;

  /// The player's history as last loaded ([load]); null before it is.
  TrainingHistory? get history => _history;

  /// Edits to the routine made here (this run): a load adopts the server's
  /// routine only if none was made while it was loading.
  int _rev = 0;

  /// Routine edits still being sent.
  int _sending = 0;

  /// The load running, so loads run one at a time.
  Future<void>? _sync;

  /// Loads the player's training from the server, sending what changed
  /// here while offline first. Offline: keeps what it has.
  Future<void> load() {
    final next = (_sync ?? Future<void>.value()).then((_) => _load());
    _sync = next;
    return next;
  }

  /// [player]'s preference [what] (fixed when a call starts, so a sign-out
  /// or switch partway through doesn't move it to someone else).
  static String _keyOf(String what, int player) => 'training_${what}_$player';

  Future<void> _load() async {
    final a = account, player = _player;
    if (a == null || player == null) return;
    String k(String what) => _keyOf(what, player);
    bool still() => !_disposed && _player == player;
    try {
      if (prefs.getBool(k('routine_unsent')) ?? false) {
        final rev = _rev;
        await a.putTrainingRoutine([for (final d in routine) d.wire]);
        if (!still()) return;
        if (_rev == rev) await prefs.remove(k('routine_unsent'));
      }
      for (final day
          in prefs.getStringList(k('done_unsent')) ?? const <String>[]) {
        await a.putTrainingDay(day);
        if (!still()) return;
        await prefs.setStringList(k('done_unsent'), [
          for (final d
              in prefs.getStringList(k('done_unsent')) ?? const <String>[])
            if (d != day) d,
        ]);
      }
      final rev = _rev;
      final h = await a.training(localDay(now()));
      if (!still()) return;
      // The server's routine, unless it was changed here meanwhile (that
      // change is on its way, or waiting to be sent).
      if (_rev == rev &&
          _sending == 0 &&
          !(prefs.getBool(k('routine_unsent')) ?? false)) {
        final r = h.routine;
        if (r == null) {
          await prefs.remove(k('routine'));
        } else {
          await prefs.setStringList(k('routine'), [
            for (final d in TrainDrill.values)
              if (r.contains(d.wire)) d.name,
          ]);
        }
      }
      if (h.days.contains(localDay(now()))) {
        await prefs.setString(k('done'), localDay(now()));
      }
      _history = h;
      _loadedFor = player;
      notifyListeners();
    } on ApiException {
      // Offline or refused: the copy here stands.
    }
  }

  int? get _player => account?.signedIn == true ? account!.player!.id : null;

  /// Signed in: the daily routine is the player's.
  bool get hasRoutine => _player != null;

  String _key(String what) => _keyOf(what, _player!);

  /// The drills in the daily routine, in the drills' order. Until the
  /// player picks, [TrainDrill.defaultRoutine].
  List<TrainDrill> get routine {
    if (_player == null) return const [];
    final saved = prefs.getStringList(_key('routine'));
    if (saved == null) return TrainDrill.defaultRoutine;
    return [
      for (final d in TrainDrill.values)
        if (saved.contains(d.name)) d,
    ];
  }

  Future<void> setInRoutine(TrainDrill drill, bool on) async {
    final player = _player;
    if (player == null) return;
    final rev = ++_rev;
    _sending++;
    try {
      final next = {...routine.map((d) => d.name)};
      on ? next.add(drill.name) : next.remove(drill.name);
      await prefs.setStringList(_keyOf('routine', player), [
        for (final d in TrainDrill.values)
          if (next.contains(d.name)) d.name,
      ]);
      notifyListeners();
      await account!.putTrainingRoutine([for (final d in routine) d.wire]);
      // Sent: nothing waits, unless a newer edit is still on its way.
      if (_rev == rev) await prefs.remove(_keyOf('routine_unsent', player));
    } on ApiException {
      await prefs.setBool(_keyOf('routine_unsent', player), true);
    } finally {
      _sending--;
    }
  }


  /// The drills in the routine that can be played now, on this horn.
  List<TrainDrill> get playableRoutine => [
    for (final d in routine)
      if (d.playableOn(horn())) d,
  ];

  /// Today's routine is done (on the player's own clock).
  bool get doneToday =>
      _player != null && prefs.getString(_key('done')) == localDay(now());

  /// The whole routine was played today: the day counts (streak, calendar).
  Future<void> markDoneToday() async {
    final player = _player;
    if (player == null) return;
    final unsent = _keyOf('done_unsent', player);
    final today = localDay(now());
    await prefs.setString(_key('done'), today);
    notifyListeners();
    try {
      await account!.putTrainingDay(today);
    } on ApiException {
      await prefs.setStringList(
        unsent,
        {...?prefs.getStringList(unsent), today}.toList(),
      );
      return;
    }
    await load();
  }

  /// The Train tab's dot: there's a routine to play today and it isn't done.
  bool get dot => playableRoutine.isNotEmpty && !doneToday;
}
