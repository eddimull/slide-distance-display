import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart';
import 'horn.dart';
import 'seventh_api.dart';

/// Whether the Train tab is shown. Off in release builds until its drills
/// are built; `--dart-define=TRAINING=true` turns it on.
const trainingEnabled = bool.fromEnvironment('TRAINING', defaultValue: kDebugMode);

/// The Training drills. Training is practice you come back to, not lessons:
/// no levels to unlock, every drill measured against your own last week.
enum TrainDrill {
  targetPractice('Target Practice', 'Archery for the slide: land, reset, again'),
  longTones('Long Tones', '8 counts, 4 rest, down a register'),
  alternateUniverse('Alternate Universe', 'The usual position is off: find another'),
  rangeExpansion('Range Expansion', 'Climb or dive, an octave slurred');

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

  /// Whether the drill can be played yet (they arrive one at a time).
  bool get built => this == alternateUniverse;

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

  Training(this.prefs, this.account,
      {DateTime Function()? now, Horn Function()? horn})
      : now = now ?? DateTime.now,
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

  /// Loads the player's training from the server, sending what changed
  /// here while offline first. Offline: keeps what it has.
  Future<void> load() async {
    final a = account, player = _player;
    if (a == null || player == null) return;
    try {
      if (prefs.getBool(_key('routine_unsent')) ?? false) {
        await a.putTrainingRoutine([for (final d in routine) d.wire]);
        await prefs.remove(_key('routine_unsent'));
      }
      for (final day in prefs.getStringList(_key('done_unsent')) ?? const <String>[]) {
        await a.putTrainingDay(day);
        await prefs.setStringList(_key('done_unsent'), [
          for (final d in prefs.getStringList(_key('done_unsent'))!)
            if (d != day) d,
        ]);
      }
      final h = await a.training(localDay(now()));
      if (_disposed || _player != player) return;
      final r = h.routine;
      if (r != null) {
        await prefs.setStringList(_key('routine'), [
          for (final d in TrainDrill.values)
            if (r.contains(d.wire)) d.name,
        ]);
      }
      if (h.days.contains(localDay(now()))) {
        await prefs.setString(_key('done'), localDay(now()));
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

  String _key(String what) => 'training_${what}_$_player';

  /// The drills in the daily routine, in the drills' order. Every drill
  /// until the player picks.
  List<TrainDrill> get routine {
    if (_player == null) return const [];
    final saved = prefs.getStringList(_key('routine'));
    if (saved == null) return TrainDrill.values;
    return [
      for (final d in TrainDrill.values)
        if (saved.contains(d.name)) d,
    ];
  }

  Future<void> setInRoutine(TrainDrill drill, bool on) async {
    if (_player == null) return;
    final next = {...routine.map((d) => d.name)};
    on ? next.add(drill.name) : next.remove(drill.name);
    await prefs.setStringList(_key('routine'), [
      for (final d in TrainDrill.values)
        if (next.contains(d.name)) d.name,
    ]);
    notifyListeners();
    try {
      await account!.putTrainingRoutine([for (final d in routine) d.wire]);
    } on ApiException {
      await prefs.setBool(_key('routine_unsent'), true);
    }
  }

  /// The drills in the routine that can be played now, on this horn.
  List<TrainDrill> get playableRoutine =>
      [for (final d in routine) if (d.playableOn(horn())) d];

  /// Today's routine is done (on the player's own clock).
  bool get doneToday =>
      _player != null && prefs.getString(_key('done')) == localDay(now());

  /// The whole routine was played today: the day counts (streak, calendar).
  Future<void> markDoneToday() async {
    if (_player == null) return;
    final today = localDay(now());
    await prefs.setString(_key('done'), today);
    notifyListeners();
    try {
      await account!.putTrainingDay(today);
    } on ApiException {
      await prefs.setStringList(_key('done_unsent'), {
        ...?prefs.getStringList(_key('done_unsent')),
        today,
      }.toList());
      return;
    }
    await load();
  }

  /// The Train tab's dot: there's a routine to play today and it isn't done.
  bool get dot => playableRoutine.isNotEmpty && !doneToday;
}
