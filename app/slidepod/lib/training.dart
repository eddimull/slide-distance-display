import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account.dart';
import 'horn.dart';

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

  /// Whether the drill can be played yet (they arrive one at a time).
  bool get built => this == alternateUniverse;

  /// Whether [horn] can play it: built, and on a tenor or bass. The drills'
  /// notes and positions are the B♭ horn's; the alto would need its own,
  /// as Learn has.
  bool playableOn(Horn horn) => built && !horn.isAlto;
}

/// The player's training: which drills are in their daily routine, and
/// whether today's is done (the Train tab's dot). The daily routine needs
/// an account, so both are kept per player; signed out there is none.
///
/// Kept on this phone for now; the server keeps them once training rounds
/// are posted.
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
    account?.addListener(notifyListeners);
  }

  @override
  void dispose() {
    account?.removeListener(notifyListeners);
    super.dispose();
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
  }

  /// The drills in the routine that can be played now, on this horn.
  List<TrainDrill> get playableRoutine =>
      [for (final d in routine) if (d.playableOn(horn())) d];

  static String _day(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  /// Today's routine is done (on the player's own clock).
  bool get doneToday =>
      _player != null && prefs.getString(_key('done')) == _day(now());

  Future<void> markDoneToday() async {
    if (_player == null) return;
    await prefs.setString(_key('done'), _day(now()));
    notifyListeners();
  }

  /// The Train tab's dot: there's a routine to play today and it isn't done.
  bool get dot => playableRoutine.isNotEmpty && !doneToday;
}
