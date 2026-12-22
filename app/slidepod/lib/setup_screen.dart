import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'ui/mount_drawing.dart';
import 'ui/seventh.dart';
import 'ui/top_bar.dart' show SeventhBrand;

/// Where the setup starts: the first launch's welcome, or one step of it
/// opened again later (from the pod's page).
enum SetupStart { welcome, mount, check }

/// Meet your SlidePod: fit it, connect it, check it sees the slide, then
/// calibrate (or not yet). Each step one thing, a picture and a line or
/// two. Shown on the first launch; its steps again from the pod's page.
class SetupScreen extends StatefulWidget {
  final SetupStart start;
  final ValueListenable<bool> connection;
  final ValueListenable<bool> searching;

  /// The slide now, 0 (1st) to 1 (7th).
  final ValueListenable<double> slide;

  final VoidCallback onConnect;

  /// Opens the calibration; done when it's closed.
  final Future<void> Function() onCalibrate;

  const SetupScreen({
    super.key,
    this.start = SetupStart.welcome,
    required this.connection,
    required this.searching,
    required this.slide,
    required this.onConnect,
    required this.onCalibrate,
  });

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

enum _Step { welcome, mount, connect, check, horn }

class _SetupScreenState extends State<SetupScreen> {
  late _Step _step = switch (widget.start) {
    SetupStart.welcome => _Step.welcome,
    SetupStart.mount => _Step.mount,
    SetupStart.check => _Step.check,
  };

  /// Only this step was asked for (from the pod's page): it ends there.
  bool get _single => widget.start != SetupStart.welcome;

  /// The movement check: out [_outBy] from the nearest seen, then back to
  /// within [_inBy] of it. Measured from where the slide was, not from
  /// 1st on the map: before calibrating, a pod on another horn or mount
  /// can read closed as well out from the map's 1st.
  bool _wentOut = false, _cameBack = false;
  double? _low;
  static const _outBy = 0.25, _inBy = 0.1;

  @override
  void initState() {
    super.initState();
    _low = widget.slide.value;
    widget.slide.addListener(_onSlide);
    widget.connection.addListener(_onConnection);
  }

  @override
  void dispose() {
    widget.slide.removeListener(_onSlide);
    widget.connection.removeListener(_onConnection);
    super.dispose();
  }

  void _onSlide() {
    if (_step != _Step.check || _cameBack) return;
    final s = widget.slide.value;
    if (!_wentOut && (_low == null || s < _low!)) _low = s;
    if (s >= _low! + _outBy && !_wentOut) setState(() => _wentOut = true);
    if (_wentOut && s <= _low! + _inBy) setState(() => _cameBack = true);
  }

  void _onConnection() {
    // Connected while on the connect step: on to the check.
    if (widget.connection.value && _step == _Step.connect) {
      _go(_Step.check);
    } else {
      setState(() {});
    }
  }

  void _go(_Step s) => setState(() {
        if (s == _Step.check) {
          _wentOut = _cameBack = false;
          _low = widget.slide.value;
        }
        _step = s;
      });

  void _done() => Navigator.of(context).pop();

  /// The step before step [i] of the steps after the welcome; connecting
  /// is skipped while connected (it has nothing to do then).
  void _back(int i) {
    const steps = [_Step.mount, _Step.connect, _Step.check, _Step.horn];
    if (i <= 0) return _go(_Step.welcome);
    final prev = steps[i - 1];
    _go(prev == _Step.connect && widget.connection.value ? _Step.mount : prev);
  }

  /// After fitting: connect, unless it already is.
  void _afterMount() {
    if (_single) return _done();
    _go(widget.connection.value ? _Step.check : _Step.connect);
  }

  @override
  Widget build(BuildContext context) {
    final steps = [_Step.mount, _Step.connect, _Step.check, _Step.horn];
    final i = steps.indexOf(_step);
    return PopScope(
      canPop: _step == _Step.welcome || _single,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // Back: the step before (the welcome before fitting).
        _back(i);
      },
      child: Scaffold(
        backgroundColor: Seventh.ground,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                Seventh.gutter, 8, Seventh.gutter, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      if (_step == _Step.welcome)
                        const Expanded(child: SeventhBrand())
                      else ...[
                        if (!_single && i > 0)
                          TextButton(
                            onPressed: () => _back(i),
                            child: const Text('‹ Back'),
                          ),
                        const Spacer(),
                      ],
                      if (_step == _Step.welcome)
                        Text('FIRST SESSION', style: Seventh.label)
                      else
                        TextButton(
                          key: const Key('setup-exit'),
                          onPressed: _done,
                          style: TextButton.styleFrom(
                              foregroundColor: Seventh.muted),
                          child: Text(_single ? 'Done' : 'Exit setup'),
                        ),
                    ],
                  ),
                ),
                if (i >= 0 && !_single) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (var j = 0; j < steps.length; j++) ...[
                        if (j > 0) const SizedBox(width: 5),
                        Expanded(
                          child: Container(
                            height: 4,
                            decoration: BoxDecoration(
                              color: j <= i
                                  ? Seventh.accent
                                  : const Color(0xFF465154),
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text('SETUP  /  0${i + 1} OF 04', style: Seventh.label),
                ],
                const SizedBox(height: 10),
                Expanded(child: _body()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const _h1 = TextStyle(
    fontFamily: Seventh.titleFont,
    fontFamilyFallback: Seventh.fallback,
    fontSize: 34,
    height: 1.07,
    fontWeight: FontWeight.w700,
    letterSpacing: -1.4,
    color: Seventh.text,
  );

  Widget _page(List<Widget> top, List<Widget> bottom) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              children: [
                for (final w in top) ...[w, const SizedBox(height: 14)],
              ],
            ),
          ),
          for (final w in bottom) ...[const SizedBox(height: 6), w],
        ],
      );

  Widget _primary(String label, VoidCallback? onTap, {Key? key}) =>
      FilledButton(key: key, onPressed: onTap, child: Text(label));

  Widget _plain(String label, VoidCallback? onTap, {Key? key}) => TextButton(
        key: key,
        onPressed: onTap,
        style: TextButton.styleFrom(foregroundColor: Seventh.muted),
        child: Text(label),
      );

  Widget _card(List<Widget> children) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Seventh.card,
          borderRadius: BorderRadius.circular(Seventh.cardRadius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );

  Widget _body() => switch (_step) {
        _Step.welcome => _page([
            const MountDrawing(slide: 0.64),
            const Text('Meet your\nSlidePod.', style: _h1),
            const Text(
                'See where your slide lands and hear how it affects your '
                'tuning. Let\'s fit the sensor to your horn.',
                style: Seventh.bodyText),
          ], [
            _primary('Set up my SlidePod →', () => _go(_Step.mount),
                key: const Key('setup-start')),
            _plain('Explore without a pod', _done,
                key: const Key('setup-skip')),
            const Center(
                child: Text('No account needed', style: Seventh.small)),
          ]),
        _Step.mount => _page([
            const Text('Fit the pod', style: _h1),
            const MountDrawing(slide: 0.64),
            const Text(
                'Place the pod under the upper tube against the fixed '
                'brace. Secure the tube and brace straps.',
                style: Seventh.bodyText),
            _card([
              Text('Check the direction',
                  style: Seventh.heading.copyWith(color: Seventh.mint)),
              const SizedBox(height: 6),
              const Text(
                  'The sensor window should face the moving brace. Keep '
                  'the space between them clear.',
                  style: Seventh.bodyText),
            ]),
          ], [
            _primary(
                _single
                    ? 'Done'
                    : widget.connection.value
                        ? 'Check movement'
                        : 'Continue to Bluetooth',
                _afterMount,
                key: const Key('setup-mounted')),
          ]),
        _Step.connect => ValueListenableBuilder<bool>(
            valueListenable: widget.searching,
            builder: (_, searching, _) => _page([
              const Text('Connect your pod', style: _h1),
              const Text(
                  'Turn on your SlidePod and keep it near your phone. Allow '
                  'Bluetooth access when asked.',
                  style: Seventh.bodyText),
              _card([
                Text('NEARBY DEVICE', style: Seventh.label),
                const SizedBox(height: 8),
                Text(searching ? 'Looking for your pod…' : 'SlidePod',
                    style: Seventh.screenTitle),
                const SizedBox(height: 14),
                _primary(searching ? 'Connecting…' : 'Connect',
                    searching ? null : widget.onConnect,
                    key: const Key('setup-connect')),
              ]),
              _plain('Review placement', () => _go(_Step.mount)),
            ], [
              _plain('Continue without a pod', _done),
            ]),
          ),
        _Step.check => ValueListenableBuilder<double>(
            valueListenable: widget.slide,
            builder: (_, s, _) => _page([
              const Text('Move the slide', style: _h1),
              const Text(
                  'Move the slide out a short distance, then come back. '
                  'You don\'t need to play yet.',
                  style: Seventh.bodyText),
              MountDrawing(slide: s, braces: false),
              _card([
                Text(
                  _cameBack
                      ? '✓ Movement detected both ways'
                      : _wentOut
                          ? 'Now bring the slide back'
                          : 'Keep moving outward',
                  key: const Key('setup-feedback'),
                  style: Seventh.heading.copyWith(
                      color: _cameBack ? Seventh.mint : Seventh.text),
                ),
                if (!widget.connection.value) ...[
                  const SizedBox(height: 6),
                  const Text('The pod isn\'t connected.',
                      style: Seventh.small),
                ],
              ]),
            ], [
              _primary(_single ? 'Done' : 'Continue',
                  _cameBack ? (_single ? _done : () => _go(_Step.horn)) : null,
                  key: const Key('setup-checked')),
              if (!_single)
                _plain('Check the mount again', () => _go(_Step.mount)),
            ]),
          ),
        _Step.horn => _page([
            const Text('Meet your horn', style: _h1),
            const Text(
                'You can start playing now, or fine-tune how Seventh reads '
                'your slide.',
                style: Seventh.bodyText),
            _card([
              const Text('Personal calibration', style: Seventh.screenTitle),
              const SizedBox(height: 8),
              const Text(
                  'For accurate slide recordings, cover positions 1–5 on the '
                  '2nd, 3rd and 4th partials. You can stop at fifth '
                  'position: sixth and seventh are optional.',
                  style: Seventh.bodyText),
            ]),
          ], [
            _primary('Start calibration', () async {
              await widget.onCalibrate();
              if (mounted) _done();
            }, key: const Key('setup-calibrate')),
            _plain('Use estimated positions for now', _done,
                key: const Key('setup-later')),
          ]),
      };
}
