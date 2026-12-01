import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'slidepod_ble.dart';

/// What a gesture on the pod's button does.
enum ButtonAction {
  none('Nothing', 'Does nothing'),
  take('Start / stop a take', 'Starts recording a take; again saves it'),
  learn('Learn game', 'Opens a game, or starts its round'),
  playPause('Play / pause', 'Media on the phone: music, backing tracks, video'),
  nextTrack('Next track', 'Media on the phone'),
  previousTrack('Previous track', 'Media on the phone'),
  pageNext('Next page',
      'A key to a paired tablet: turns the page in a sheet-music app'),
  pagePrevious('Previous page', 'A key to a paired tablet: back a page');

  final String label, detail;
  const ButtonAction(this.label, this.detail);

  bool get isMedia =>
      this == playPause || this == nextTrack || this == previousTrack;

  /// Sent by the pod itself to a paired tablet, as a keyboard; set on the
  /// pod, not this phone.
  bool get isKey => this == pageNext || this == pagePrevious;

  PageKey get pageKey => switch (this) {
        pageNext => PageKey.next,
        pagePrevious => PageKey.previous,
        _ => PageKey.none,
      };

  static ButtonAction ofKey(PageKey k) => switch (k) {
        PageKey.next => pageNext,
        PageKey.previous => pagePrevious,
        PageKey.none => none,
      };
}

extension PodButtonLabel on PodButton {
  String get label => switch (this) {
        PodButton.press => 'Press',
        PodButton.double => 'Double press',
        PodButton.hold => 'Hold',
      };
}

/// Which action each gesture does, saved on this phone (the same for any
/// pod: they're the player's habits, not the pod's).
class ButtonSettings extends ChangeNotifier {
  final SharedPreferences? _prefs;
  final Map<PodButton, ButtonAction> _map;

  ButtonSettings._(this._prefs, this._map);

  static String _key(PodButton b) => 'button_${b.name}';

  /// Nothing assigned until the player chooses.
  static Future<ButtonSettings> load([SharedPreferences? prefs]) async {
    final p = prefs ?? await SharedPreferences.getInstance();
    return ButtonSettings._(p, {
      for (final b in PodButton.values)
        b: switch (ButtonAction.values.asNameMap()[p.getString(_key(b))]) {
          final a? when !a.isKey => a,
          _ => ButtonAction.none,
        },
    });
  }

  /// In memory only (tests).
  ButtonSettings.memory([Map<PodButton, ButtonAction>? map])
      : _prefs = null,
        _map = {
          for (final b in PodButton.values) b: map?[b] ?? ButtonAction.none
        };

  ButtonAction operator [](PodButton b) => _map[b] ?? ButtonAction.none;

  /// Page-turn keys live on the pod ([SlidePodSource.setKeys]), not here.
  void set(PodButton b, ButtonAction a) {
    if (a.isKey) a = ButtonAction.none;
    if (_map[b] == a) return;
    _map[b] = a;
    if (a == ButtonAction.none) {
      _prefs?.remove(_key(b));
    } else {
      _prefs?.setString(_key(b), a.name);
    }
    notifyListeners();
  }

  int get assigned =>
      _map.values.where((a) => a != ButtonAction.none).length;
}

/// Sends a button's action to whoever should handle it: the screen on top
/// if it handles that action (the record screen stops its take, a game
/// starts its round), else the home page's fallback.
class ButtonRouter {
  ButtonRouter._();
  static final instance = ButtonRouter._();

  final _claims = <_Claim>[];

  /// While set, gestures do nothing (the button settings screen, so trying
  /// the button there doesn't start a take).
  bool paused = false;

  /// [handle] gets [action] while this claim is the newest for it. Returns
  /// the release; call it in dispose.
  VoidCallback claim(ButtonAction action, VoidCallback handle) {
    final c = _Claim(action, handle);
    _claims.add(c);
    return () => _claims.remove(c);
  }

  /// Runs [action]: the newest claim for it, or [fallback]. Returns whether
  /// anything handled it.
  bool dispatch(ButtonAction action, {void Function(ButtonAction)? fallback}) {
    if (paused || action == ButtonAction.none) return false;
    for (final c in _claims.reversed) {
      if (c.action == action) {
        c.handle();
        return true;
      }
    }
    if (fallback == null) return false;
    fallback(action);
    return true;
  }

  @visibleForTesting
  void reset() {
    _claims.clear();
    paused = false;
  }
}

class _Claim {
  final ButtonAction action;
  final VoidCallback handle;
  _Claim(this.action, this.handle);
}

/// The phone's media keys (Android), for whatever app is playing.
class MediaKeys {
  static const _channel = MethodChannel('app.seventh/media_keys');

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Sends [action]'s key. False when it couldn't (no platform support).
  static Future<bool> send(ButtonAction action) async {
    if (!supported || !action.isMedia) return false;
    try {
      await _channel.invokeMethod<void>('send', action.name);
      return true;
    } catch (_) {
      return false;
    }
  }
}
