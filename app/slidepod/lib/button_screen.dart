import 'dart:async';

import 'package:flutter/material.dart';

import 'button_actions.dart';
import 'pod_button_diagram.dart';
import 'slidepod_ble.dart';
import 'ui/seventh.dart';

/// What the pod's button does: an action for each gesture. Pressing the
/// button here lights up the gesture it was (and does nothing else), so
/// the player can try the timing.
class ButtonScreen extends StatefulWidget {
  final SlidePodSource source;
  final ButtonSettings settings;

  /// The pod's board revision ([PodInfo.hardware]): which button to show,
  /// and how it turns back on (rev 0.3 wakes with its button; earlier
  /// boards have a switch).
  final int? hardware;
  bool get buttonWakes => (hardware ?? 0) >= 3;

  /// Media keys can be sent on this phone.
  final bool mediaKeys;

  const ButtonScreen({
    super.key,
    required this.source,
    required this.settings,
    this.hardware,
    bool? mediaKeys,
  }) : mediaKeys = mediaKeys ?? true;

  @override
  State<ButtonScreen> createState() => _ButtonScreenState();
}

class _ButtonScreenState extends State<ButtonScreen> {
  StreamSubscription<PodButton>? _sub;
  StreamSubscription<PodKeys?>? _keysSub;
  PodButton? _lit;
  Timer? _unlight;

  /// The pod's page-turn keys; null when its firmware has none.
  late PodKeys? _keys = widget.source.keys;

  /// What [b] does: its page-turn key (set on the pod) or the app's action.
  ButtonAction _action(PodButton b) {
    final k = _keys?[b] ?? PageKey.none;
    return k == PageKey.none ? widget.settings[b] : ButtonAction.ofKey(k);
  }

  @override
  void initState() {
    super.initState();
    ButtonRouter.instance.paused = true;
    _sub = widget.source.buttons.listen((b) {
      _unlight?.cancel();
      setState(() => _lit = b);
      _unlight = Timer(const Duration(milliseconds: 900),
          () => mounted ? setState(() => _lit = null) : null);
    });
    _keysSub = widget.source.keysStream.listen((k) {
      if (mounted) setState(() => _keys = k);
    });
  }

  @override
  void dispose() {
    ButtonRouter.instance.paused = false;
    _sub?.cancel();
    _keysSub?.cancel();
    _unlight?.cancel();
    super.dispose();
  }

  Future<void> _choose(PodButton b) async {
    final chosen = await showModalBottomSheet<ButtonAction>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: RadioGroup<ButtonAction>(
            groupValue: _action(b),
            onChanged: (a) => Navigator.pop(ctx, a),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(Seventh.gutter, 0, Seventh.gutter, 8),
                  child: Text(b.label, style: Seventh.heading),
                ),
                for (final a in ButtonAction.values)
                  if ((!a.isMedia || widget.mediaKeys) && (!a.isKey || _keys != null))
                    RadioListTile<ButtonAction>(
                      value: a,
                      title: Text(a.label),
                      subtitle: Text(a.detail, style: Seventh.small),
                    ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    );
    if (chosen == null || chosen == _action(b)) return;
    final keys = _keys;
    // Page turns go only to a device connected as the pod's keyboard, which
    // may not be this phone. Say so before it's set and silently does
    // nothing.
    if (chosen.isKey && (keys?.unheard ?? true)) {
      if (!mounted || !await _confirmNoHost(chosen)) return;
    }
    try {
      final next = chosen.isKey
          ? keys!.withKey(b, chosen.pageKey)
          : keys?.withKey(b, PageKey.none);
      if (chosen.isKey) {
        await widget.source.setKeys(next!);
        widget.settings.set(b, ButtonAction.none);
      } else {
        widget.settings.set(b, chosen);
        if (keys != null && keys[b] != PageKey.none) {
          await widget.source.setKeys(next!);
        }
      }
      // The first key on, or the last off: the pod restarts to be a
      // keyboard, or stop being one.
      if (keys != null &&
          next != null &&
          keys.any != next.any &&
          (widget.source.pod?.keyboardOnlyWithKeys ?? false)) {
        _say(next.any
            ? 'The SlidePod restarts as a keyboard too. It reconnects in a '
                'few seconds; then pair it in your tablet\'s Bluetooth '
                'settings.'
            : 'No page turns left: the SlidePod restarts without its '
                'keyboard. It reconnects in a few seconds.');
      }
    } catch (_) {
      _say('That didn\'t reach the SlidePod. Is it still connected?');
    }
    if (mounted) setState(() => _keys = widget.source.keys ?? _keys);
  }

  Future<bool> _confirmNoHost(ButtonAction a) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded, color: Seventh.close),
          title: const Text('No keyboard connection yet'),
          content: Text(
            'Page turns don\'t go through this app. The SlidePod sends them '
            'as a Bluetooth keyboard, only to the device it\'s paired and '
            'connected with as a keyboard, and nothing is right now.\n\n'
            'Until you pair it, ${a.label.toLowerCase()} won\'t do anything.\n\n'
            'Pair it in the Bluetooth settings of the device with your music '
            'on it: your tablet, or this phone if you read music here. Being '
            'connected to this app isn\'t enough.',
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Set it, I\'ll pair')),
          ],
        ),
      ) ??
      false;

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _setStyle(KeyStyle s) async {
    final keys = _keys;
    if (keys == null) return;
    try {
      await widget.source.setKeys(keys.withStyle(s));
      if (mounted) setState(() => _keys = widget.source.keys ?? keys.withStyle(s));
    } catch (_) {
      _say('That didn\'t reach the SlidePod. Is it still connected?');
    }
  }

  Future<void> _forget() async {
    try {
      await widget.source.forgetTablets();
      _say('Forgotten. Remove the SlidePod from the tablet\'s Bluetooth '
          'settings too, then pair it again.');
    } catch (_) {
      _say('That didn\'t reach the SlidePod. Is it still connected?');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Button')),
        body: ListenableBuilder(
          listenable: widget.settings,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(Seventh.gutter, 8, Seventh.gutter, 24),
            children: [
              if (podButtonDiagram(widget.hardware, pressed: _lit != null)
                  case final diagram?) ...[
                diagram,
                const SizedBox(height: 16),
              ],
              const Text(
                'Give each way of pressing the SlidePod\'s button an action. '
                'Press it now to see which one you did.',
                style: Seventh.bodyText,
              ),
              const SizedBox(height: 16),
              Container(
                decoration: BoxDecoration(
                    color: Seventh.raised,
                    borderRadius: BorderRadius.circular(Seventh.cardRadius)),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final (i, b) in PodButton.values.indexed)
                      _GestureRow(
                        gesture: b,
                        action: _action(b),
                        unheard: _keys?.unheard ?? true,
                        lit: _lit == b,
                        divider: i > 0,
                        onTap: () => _choose(b),
                      ),
                  ],
                ),
              ),
              if (_keys case final keys? when keys.any) ...[
                const SizedBox(height: 16),
                _PageTurner(
                  keys: keys,
                  podName: widget.source.pod?.name ?? 'SlidePod',
                  onStyle: _setStyle,
                  onForget: _forget,
                ),
              ],
              const SizedBox(height: 12),
              Text(
                [
                  'Double press: two presses close together. Hold: about '
                      'half a second, until the light flashes.',
                  'Hold for 5 seconds to turn the SlidePod off. '
                      '${widget.buttonWakes ? 'Press the button to turn it back on.' : 'Use its switch to turn it back on.'}',
                ].join('\n\n'),
                style: Seventh.small,
              ),
            ],
          ),
        ),
      );
}

/// Page turns: is the tablet there (and how to pair it), and which keys.
class _PageTurner extends StatelessWidget {
  final PodKeys keys;
  final String podName;
  final ValueChanged<KeyStyle> onStyle;
  final VoidCallback onForget;
  const _PageTurner(
      {required this.keys,
      required this.podName,
      required this.onStyle,
      required this.onForget});

  @override
  Widget build(BuildContext context) {
    final (icon, title, body, fg, bg) = switch (keys.host) {
      KeyHost.none => (
          Icons.warning_amber_rounded,
          'Page turns won\'t work yet',
          'No device is connected to the SlidePod as a keyboard, so page-turn '
              'presses go nowhere (its light flashes red). Being connected to '
              'this app doesn\'t count.\n\n'
              'On the device with your music (a tablet, or this phone), open '
              'Bluetooth settings and pair "$podName". It shows up as a '
              'keyboard. After that it reconnects by itself whenever both '
              'are on.',
          Seventh.close,
          Seventh.closeBg,
        ),
      KeyHost.other => (
          Icons.tablet_mac_outlined,
          'Page turns go to another device',
          'A device other than this phone, likely your tablet, is connected '
              'as the SlidePod\'s keyboard: pages turn there, not here. While '
              'it\'s connected it may hide its on-screen keyboard.',
          Seventh.inTune,
          Seventh.inTuneBg,
        ),
      KeyHost.thisDevice => (
          Icons.phone_android,
          'Page turns go to this phone',
          'This phone is connected as the SlidePod\'s keyboard: pages turn '
              'in the music app open here. While it\'s connected the phone '
              'may hide its on-screen keyboard.',
          Seventh.inTune,
          Seventh.inTuneBg,
        ),
    };
    return Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
        decoration: BoxDecoration(
            color: Seventh.raised,
            borderRadius: BorderRadius.circular(Seventh.cardRadius)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: bg, borderRadius: BorderRadius.circular(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(icon, size: 20, color: fg),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(title,
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w600, color: fg)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(body,
                      style: const TextStyle(
                          fontSize: 13, height: 1.4, color: Seventh.body)),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Text('Keys', style: TextStyle(fontSize: 13, color: Seventh.muted)),
            const SizedBox(height: 6),
            SegmentedButton<KeyStyle>(
              segments: [
                for (final s in KeyStyle.values)
                  ButtonSegment(
                      value: s, label: Text(s.short), tooltip: s.label),
              ],
              selected: {keys.style},
              showSelectedIcon: false,
              onSelectionChanged: (s) => onStyle(s.single),
            ),
            const SizedBox(height: 6),
            Text('${keys.style.label}: pick the keys your music app turns '
                'pages with.', style: Seventh.small),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: onForget,
                child: const Text('Forget paired devices'),
              ),
            ),
          ],
        ),
      );
  }
}

class _GestureRow extends StatelessWidget {
  final PodButton gesture;
  final ButtonAction action;
  final bool lit, divider;

  /// No keyboard host: a page-turn action here would do nothing.
  final bool unheard;
  final VoidCallback onTap;
  const _GestureRow({
    required this.gesture,
    required this.action,
    this.unheard = false,
    required this.lit,
    required this.divider,
    required this.onTap,
  });

  bool get _warn => action.isKey && unheard && !lit;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: lit ? Seventh.inTuneBg : null,
            border: divider ? const Border(top: BorderSide(color: Seventh.line)) : null,
          ),
          child: Row(
            children: [
              Icon(
                switch (gesture) {
                  PodButton.press => Icons.touch_app_outlined,
                  PodButton.double => Icons.ads_click,
                  PodButton.hold => Icons.pan_tool_alt_outlined,
                },
                size: 20,
                color: lit ? Seventh.inTune : Seventh.body,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(gesture.label,
                        style: const TextStyle(fontSize: 15, color: Seventh.text)),
                    if (_warn)
                      const Text('No keyboard connection: does nothing',
                          style: TextStyle(fontSize: 12, color: Seventh.close)),
                  ],
                ),
              ),
              if (_warn) ...[
                const Icon(Icons.warning_amber_rounded, size: 18, color: Seventh.close),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  lit ? 'Pressed' : action.label,
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: lit || action != ButtonAction.none
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: lit
                        ? Seventh.inTune
                        : action == ButtonAction.none
                            ? Seventh.muted
                            : Seventh.accent,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right, size: 20, color: Seventh.faint),
            ],
          ),
        ),
      );
}
