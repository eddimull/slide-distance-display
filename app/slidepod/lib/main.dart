import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:audio_session/audio_session.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'account.dart';
import 'button_actions.dart';
import 'button_screen.dart';
import 'pod_sheet.dart';
import 'profile_screen.dart';
import 'calibration_screen.dart';
import 'firmware_screen.dart';
import 'flash_card_screen.dart';
import 'gliss_take.dart';
import 'high_scores.dart';
import 'high_scores_screen.dart';
import 'instruments_screen.dart';
import 'long_tones_screen.dart';
import 'range_screen.dart';
import 'slide_speed_screen.dart';
import 'target_screen.dart';
import 'learn_screen.dart';
import 'live_position.dart';
import 'live_view.dart';
import 'one_euro.dart';
import 'pitch_detector.dart';
import 'play_screen.dart';
import 'progress_screen.dart';
import 'setup_screen.dart';
import 'pod_clock.dart';
import 'pod_info.dart' show PodPower;
import 'position_colors.dart';
import 'record_screen.dart';
import 'seventh_api.dart';
import 'slide_calibration.dart';
import 'slidepod_ble.dart';
import 'take.dart';
import 'take_store.dart';
import 'takes_screen.dart';
import 'temperature.dart';
import 'train_screen.dart';
import 'training.dart';
import 'trombone_chart.dart';
import 'calibration_keeper.dart';
import 'cents_band.dart';
import 'clef_reading_screen.dart';
import 'multitrack_screen.dart';
import 'ui/seventh.dart';
import 'ui/top_bar.dart';

/// Sentry project key, given at build time (`--dart-define=SENTRY_DSN=…`; CI
/// passes the SENTRY_DSN secret). Without it nothing is reported.
const sentryDsn = String.fromEnvironment('SENTRY_DSN');

/// Release and dist names, when the build sets them (the web build does, so
/// they match the source maps CI uploads for it; see web.yml). Otherwise
/// Sentry's default: `slidepod@<version>+<build>`.
const sentryRelease = String.fromEnvironment('SENTRY_RELEASE');
const sentryDist = String.fromEnvironment('SENTRY_DIST');

/// iOS: one audio session for the whole app, playing and listening at
/// once. Left alone, the first tone set it to playback only (just_audio's
/// default), which takes the mic away, and with the mic off it went quiet
/// with the ringer switch. Out of the speaker, not the earpiece, alongside
/// other apps' audio. Android keeps its own way (focus per tone).
Future<void> _setUpIosAudio() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final session = await AudioSession.instance;
    await session.configure(AudioSessionConfiguration(
      avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
      avAudioSessionCategoryOptions:
          AVAudioSessionCategoryOptions.defaultToSpeaker |
              AVAudioSessionCategoryOptions.allowBluetoothA2dp |
              AVAudioSessionCategoryOptions.mixWithOthers,
      avAudioSessionMode: AVAudioSessionMode.defaultMode,
    ));
  } catch (_) {
    // Sound as the player's default has it.
  }
}

Future<void> main() async {
  LicenseRegistry.addLicense(() async* {
    for (final (font, file) in [
      ('Space Grotesk', 'fonts/OFL-SpaceGrotesk.txt'),
      ('Inter', 'fonts/OFL-Inter.txt'),
      ('JetBrains Mono', 'fonts/OFL-JetBrainsMono.txt'),
      ('Noto Music (♭ ♮ ♯)', 'fonts/OFL-NotoMusic.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks([font], await rootBundle.loadString(file));
    }
  });
  await _setUpIosAudio();
  if (sentryDsn.isEmpty) {
    runApp(const SlidePodApp());
    return;
  }
  await SentryFlutter.init(
    (o) {
      o.dsn = sentryDsn;
      o.environment = kReleaseMode ? 'production' : 'debug';
      if (sentryRelease.isNotEmpty) o.release = sentryRelease;
      if (sentryDist.isNotEmpty) o.dist = sentryDist;
      // No IPs or account details in events. Players can be young.
      o.sendDefaultPii = false;
      // A fifth of sessions traced; the API calls carry the trace on to
      // the server, so one trace spans the app and seventh-server.
      o.tracesSampleRate = 0.2;
      o.tracePropagationTargets
        ..clear()
        ..add('seventh.app');
    },
    appRunner: () => runApp(SentryWidget(child: const SlidePodApp())),
  );
}

class SlidePodApp extends StatelessWidget {
  const SlidePodApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Seventh',
      theme: Seventh.theme(),
      navigatorObservers: [SentryNavigatorObserver()],
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  /// Simulated SlidePod data instead of Bluetooth: debug builds only (as is
  /// the BLE/Mock switch). `--dart-define=MOCK=false` starts a debug build
  /// on the real thing.
  final bool autoMock;
  const HomePage({
    super.key,
    this.autoMock =
        kDebugMode && const bool.fromEnvironment('MOCK', defaultValue: true),
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late SlidePodSource _source = widget.autoMock ? SlidePodMock() : SlidePodBle();
  SlideData _data = const SlideData(rawMm: 0, filtMm: 0, position: 0);
  /// Scanning for, or connecting to, the pod. A notifier underneath, so
  /// screens pushed on top (the Learn levels) can show it too.
  final _searching = ValueNotifier(false);
  bool get _scanning => _searching.value;
  set _scanning(bool v) => _searching.value = v;
  bool _connected = false;

  /// [_connected], for screens pushed on top (the Learn levels) that don't
  /// rebuild with this one.
  final _connection = ValueNotifier(false);

  /// The slide now, 0 (1st) to 1 (7th), for the setup's movement check.
  final _slidePos = ValueNotifier(0.0);
  late String _status = widget.autoMock ? 'Mock mode' : 'Tap to connect';

  // Velocity tracking
  double _velocity = 0;

  /// The Tuner's speedometer (m/s now, and the fastest lately).
  var _speedo = SlideSpeedometer();
  double _prevPosition = 0;
  DateTime _prevTime = DateTime.now();
  static const _velocitySmoothing = 0.3;

  // Position history (rolling buffer for the trace), with each sample's
  // arrival time: the pod's rate changes with distance (a VL53L4CD reads
  // ~100/s near and ~31/s far), so the trace is laid out by time.
  final List<double> _posHistory = [];
  final List<DateTime> _timeHistory = [];
  static const _historySpan = Duration(seconds: 5);

  // Pitch detection
  final PitchDetector _pitchDetector = PitchDetector();
  StreamSubscription? _pitchSub;
  double? _detectedFreq;
  bool _micActive = false;
  // A take is recording: it needs the mic for its audio, whatever hears pitch.
  bool _recording = false;

  /// The connected pod hears the notes itself ([PodInfo.pitch]).
  bool get _podHears => !_source.isMock && (_source.pod?.pitch ?? false);

  // Mock pitch simulation
  final math.Random _mockRng = math.Random();
  int _mockPartial = 3;
  int _mockPartialTicks = 0;

  // Pitch history (normalized 0–1 matching position scale)
  final List<double?> _pitchHistory = [];

  // Maps ToF mm → slide position and the horn's partial tuning. The slide
  // map comes from the guided gliss calibration; the upper partials are
  // refined from steady notes while playing.
  final SlideCalibration _cal = SlideCalibration();
  // Keeps the calibration up to date from every reading, whatever screen is
  // open: the upper partials' tuning, and the horn's drift (warming up,
  // cooling, the tuning slide). Its own subscription to _frames, opened in
  // initState and held until dispose.
  late final CalibrationKeeper _keeper;
  // Calibration screen open: no background learning, and the readings go
  // to it through _frames.
  bool _calibrating = false;
  final _frames = StreamController<CalFrame>.broadcast();

  // The pod's vibration level with the latest frame (mg; null: no pod, or
  // firmware before 0.6.8). Long Tones reads it with each frame.
  final _podLevel = ValueNotifier<double?>(null);

  // Which way is down for the pod with the latest frame (mg; null: none).
  final _podGravity = ValueNotifier<List<double>?>(null);
  // Mock mode: the partial the calibration screen is asking for.
  int? _mockCalPartial;

  /// The horn the calibration wizard has chosen, for the mock's pitch.
  Horn? _mockCalHorn;
  bool _calPrompted = false;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _calPrompt;
  Future<void> _calLoaded = Future.value();
  // Easy mode: a limited display for new players learning positions.
  /// Slide position (the big, coloured view; the pod's LED follows the
  /// slide) rather than the Tuner. Only while a Play tool is open.
  bool _easy = false;

  /// The Play tool open (Tuner or Slide position); null: Play's home.
  _PlayTool? _playTool;
  // The pod's LED: the colour it's heading for and the one last sent
  // (they differ during a fade); null = the pod's own colours.
  // [_ledFresh] false = unknown, resend.
  (int, int, int)? _ledTarget, _ledShown;
  bool _ledFresh = false;
  Timer? _ledFade;
  // Latest lipping reading: (partial, cents), + = sharper than the slide.
  (int, double)? _lip;
  // Smoothing of the raw ToF reading (the pod sends it unfiltered).
  final OneEuroFilter _smooth = OneEuroFilter(deadband: 2);
  // When the pod last sent anything, and last had a ToF reading. Medium
  // mode sends every ~41 ms, so 100 ms of nothing means it's stuck.
  DateTime _lastPacket = DateTime.now();
  DateTime _lastRange = DateTime.now();
  static const _quietAfter = Duration(milliseconds: 100);
  // No ToF reading right now: the position comes from the pitch.
  bool _blind = false;
  // Mock mode only: the "real" slide geometry the mock pitch is generated
  // from, deliberately different from the default so calibration has work
  // to do.
  static const _mockTrueA = 80.0, _mockTrueB = 1150.0;
  // Calibration persistence. Mock data has its own fake geometry, so it
  // gets its own key and never pollutes the real instrument's calibration.
  SharedPreferences? _prefs;
  bool _calDirty = false;
  Timer? _calSaveTimer;

  /// Keeps updates coming when the pod goes quiet and the mic is off (a
  /// pod that hears the notes turns it off). The mic's stream used to be
  /// the only thing that updated then; without it, everything listening
  /// (the games' ticks) kept the last position and pitch, and a game could
  /// count a note held after it had stopped, while Bluetooth stalled.
  Timer? _quietTimer;
  String get _calKey => _source.isMock ? 'slide_cal_mock' : 'slide_cal';
  // Recorded takes; opened the first time the Takes tab is.
  Future<TakeStore>? _store;
  // High scores for the Learn games; opened on first use.
  Future<HighScores>? _scores;
  Future<(HighScores, Account)>? _learnReady;
  Future<Account>? _account;

  /// The online leaderboards account, opened once (and checked with the
  /// server in the background).
  Future<Account> _openAccount() => _account ??= (() async {
        final a = Account(SeventhApi(), await SharedPreferences.getInstance(),
            platform: seventhPlatform());
        // Each round says what it was played with: this build, and the pod.
        a.podInUse = () => _source.isMock ? null : _source.pod;
        a.conditions = () => _source.isMock
            ? null
            : PlayingConditions(
                driftCents: _cal.driftCents,
                driftNotes: _keeper.drift.notes.length,
                podTempC: _source.power?.tempC,
                playedSeconds: _keeper.drift.playedSeconds(DateTime.now()));
        unawaited(PackageInfo.fromPlatform()
            .then((p) => a.appBuild = '${p.version}+${p.buildNumber}')
            .then<void>((_) {}, onError: (Object _) {}));
        unawaited(a.refresh());
        return a;
      })();
  /// The player's training (daily routine, the Train tab's dot), once the
  /// account is open.
  Future<Training> _openTraining() => _training ??= (() async {
        final t = Training(await SharedPreferences.getInstance(),
            await _openAccount(), horn: () => _cal.horn);
        unawaited(t.load());
        return t;
      })();
  Future<Training>? _training;
  Training? _train;

  // Bottom tabs: Live, Takes, Learn, and Train (when it's on).
  int _tab = 0;
  // What the pod's button does; loaded at start.
  ButtonSettings? _buttonSettings;
  // Bumped to reload the Takes tab (a take recorded from the button).
  int _takesVersion = 0;
  // Easy mode's "Practise your positions" card, until it's closed.
  bool _practiceHidden = false;
  static const _practiceKey = 'ui_practice_card_hidden';
  // °F or °C for the pod's temperature: the player's choice (tap it), else
  // from the phone's region.
  bool? _fahrenheitChosen;
  static const _fahrenheitKey = 'ui_temp_fahrenheit';
  bool get _fahrenheit =>
      _fahrenheitChosen ??
      fahrenheitFor(WidgetsBinding.instance.platformDispatcher.locale);

  @override
  void initState() {
    super.initState();
    _openAccount().then((a) async {
      if (!mounted) return;
      setState(() => _acct = a);
      a.addListener(_applyHorn);
      if (trainingEnabled) {
        final t = await _openTraining();
        if (mounted) setState(() => _train = t);
      }
      // The account's instruments, then this phone's calibration with the
      // current one's.
      await a.loadInstruments();
      await _syncCal();
    });
    // Calibration keeps learning while you play: send it at most a minute
    // after it changes.
    _calSyncTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_calPushDue) _syncCal();
    });
    _listen();
    _loadCal();
    ButtonSettings.load().then((b) {
      if (mounted) setState(() => _buttonSettings = b);
    });
    SharedPreferences.getInstance().then((p) {
      _prefs ??= p;
      if (mounted) {
        setState(() {
          _practiceHidden = p.getBool(_practiceKey) ?? false;
          _fahrenheitChosen = p.getBool(_fahrenheitKey);
        });
        // The first launch: meet the pod. Not for anyone who's already
        // connected one or calibrated.
        final firstRun = !(p.getBool(_setupKey) ?? false) &&
            p.getString(_lastPodKey) == null &&
            p.getString('slide_cal') == null;
        p.setBool(_setupKey, true);
        if (firstRun) {
          WidgetsBinding.instance
              .addPostFrameCallback((_) => _openSetup());
        }
      }
    });
    _keeper = CalibrationKeeper(_cal,
        frames: _frames.stream,
        onLearned: () => _calDirty = true,
        onDrift: (n) {
          if (!kDebugMode) return;
          debugPrint('DRIFT p${n.partial} '
              'res=${n.residualCents.toStringAsFixed(1)} '
              'drift=${n.driftCents.toStringAsFixed(1)} '
              'temp=${_source.power?.tempC?.toStringAsFixed(2) ?? '-'} '
              'played5m=${_keeper.drift.playedSeconds(n.t).round()}');
        });
    // Samples arrive at 50 Hz; write at most every few seconds.
    _calSaveTimer =
        Timer.periodic(const Duration(seconds: 3), (_) => _saveCal());
    _pitchSub = _pitchDetector.pitchStream.listen((freq) {
      if (!mounted) return;
      _detectedFreq = freq;
      // The pod has gone quiet (the ToF blocking on a reading it can't get,
      // or older firmware that sends nothing then): let the mic, every
      // 20 ms, keep the display going from the pitch.
      if (_connected &&
          !_source.isMock &&
          DateTime.now().difference(_lastPacket) > _quietAfter) {
        _onReading(null);
      } else {
        // The mic's reading is the tuner's when the pod has no pitch: it,
        // not the next pod packet, moves the band (see [_onReading]).
        setState(() {
          if (_freqSource == 'mic') _addToBand(DateTime.now());
        });
      }
    });
    _quietTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!mounted || !_connected || _source.isMock || _micActive) return;
      if (DateTime.now().difference(_lastPacket) > _quietAfter) {
        // No pod reading and no pitch: the slide holds, nothing sounds.
        _onReading(null);
      }
    });
    if (widget.autoMock && _source.isMock) {
      _startMock();
    }
  }

  void _listen() {
    _source.dataStream.listen((raw) {
      if (mounted) _onReading(raw);
    });
    _source.buttons.listen((b) {
      // A page-turn key: the pod sends it to its keyboard host itself. With
      // no host it went nowhere: say so (the button screen says its own).
      final keys = _source.keys;
      if (keys != null && keys[b] != PageKey.none) {
        if (keys.unheard && mounted && !ButtonRouter.instance.paused) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(
              content: const Text('The page didn\'t turn: no device is '
                  'connected to the SlidePod as a keyboard.'),
              action: SnackBarAction(label: 'Set up', onPressed: _openButtons),
            ));
        }
        return;
      }
      final action = _buttonSettings?[b];
      if (mounted && action != null) {
        ButtonRouter.instance.dispatch(action, fallback: _buttonAction);
      }
    });
    _source.powerStream.listen((_) {
      if (mounted && _connected) setState(() => _status = _podStatus());
    });
    _source.connectionStream.listen((c) {
      if (mounted) {
        setState(() {
          _connected = c;
          _connection.value = c;
          _ledFresh = false; // new link: the pod starts on its own colours
          // A new link: the pod may have restarted, its clock with it.
          _podClock.reset();
          _podTimed = false;
          _ledFade?.cancel();
          final source = _source;
          _status = c
              ? (source.isMock ? 'Mock connected' : 'Connected')
              : source.isMock
                  ? 'Mock mode'
                  // Dropped by itself: it's being connected again.
                  : source is SlidePodBle && source.reconnecting
                      ? 'Reconnecting…'
                      : 'Disconnected';
          if (!c) {
            // The games keep the last frame until another comes: without
            // this one a hold could finish on the reading from before the
            // link dropped (the quiet watchdog stops with the link).
            _frames.add((t: DateTime.now(), mm: null, freq: null, freqT: null, level: null));
            _velocity = 0;
            _speedo = SlideSpeedometer();
            _posHistory.clear();
            _timeHistory.clear();
            _livePos.reset();
            _band.reset();
            _smooth.reset();
            _pitchHistory.clear();
            _lip = null;
            _blind = false;
          }
        });
        if (c) {
          _maybePromptCalibration();
        } else {
          _hideCalPrompt();
        }
      }
    });
  }

  /// One update of everything derived from the slide and the pitch. [raw]
  /// is a packet from the pod, or null when the pod has gone quiet and the
  /// mic drives the update instead (see [_pitchSub]).
  ///
  /// When the ToF has no reading (the pod sends [SlideData.noReading], or
  /// nothing at all: past 500 mm in Medium mode the crossbar can drop out
  /// for a while), the slide is placed from the pitch alone, on the partial
  /// nearest where it was last seen; with no note either it holds.
  void _onReading(SlideData? raw) {
    final now = DateTime.now();
    if (raw != null) _lastPacket = now;
    // When the reading was taken, not when it came: a 0.6.12+ pod says
    // (see PodClock); kept in order. The smoothing goes by it too: the
    // radio bunches packets, and by their arrival a bunch is all at once.
    var t = now;
    final stamp = raw?.tofMs;
    if (stamp != null) {
      t = _podClock.reading(stamp, now);
      _podTimed = true;
    }
    final lastT = _lastFrameT;
    if (lastT != null && t.isBefore(lastT)) t = lastT;
    _lastFrameT = t;
    double? filt;
    if (raw != null && raw.hasRange) {
      // A gap: start the smoothing afresh rather than glide from where the
      // slide was before it.
      if (t.difference(_lastRange) > const Duration(milliseconds: 150)) {
        _smooth.reset();
      }
      _lastRange = t;
      // Smooth the raw reading here (the pod sends it unfiltered), then map
      // through the calibrated geometry rather than the firmware's guess.
      filt = _smooth.update(raw.rawMm.toDouble(), t);
    }

    // Mock pitch: simulate a detected frequency in mock mode
    final mock = _source is SlidePodMock ? _source as SlidePodMock : null;
    mock?.glissMode = _mockCalPartial != null;
    if (_source.isMock && filt != null) {
      if (_mockCalPartial != null) {
        _mockPartial = _mockCalPartial!; // play what calibration asks for
      } else if (++_mockPartialTicks > 100 + _mockRng.nextInt(150)) {
        _mockPartial = 2 + _mockRng.nextInt(5); // partials 2–6
        _mockPartialTicks = 0;
      }
      // Pitch follows the slide's true (hidden) geometry, on the harmonic
      // series, with ±10 cents of lipping noise.
      final x = (filt - _mockTrueA) / _mockTrueB;
      final semis = 12 * math.log(1 + x) / math.ln2;
      final centsOff = (_mockRng.nextDouble() - 0.5) * 20;
      _detectedFreq = _mockPartial *
          (_mockCalPartial != null ? _mockCalHorn ?? _cal.horn : _cal.horn).f0 /
          math.pow(2, (semis * 100 - centsOff) / 1200);
      if (mock != null && mock.glissMode && !mock.sounding) {
        _detectedFreq = null;
      }
    }
    // A pod that hears (accelerometer) is the only source: the mic filling
    // its gaps would let the room and other players in.
    final freq = _podHears ? raw?.pitchHz : raw?.pitchHz ?? _detectedFreq;
    // The pod hears now: a mic left on is only listening to the room.
    if (raw != null && _podHears && _micActive && !_recording && _micHolds == 0) {
      _toggleMic();
    }

    final double position;
    // The slide for Live, not capped at 7th: a calibrated horn can play
    // 7th past 6 (B3 at 6.6 with a sharp 6th partial), and capped there it
    // would never reach 7th's window.
    final double liveSemis;
    double? pitchPos;
    (int, double)? lip;
    if (filt != null) {
      position = _cal.positionFromMm(filt);
      liveSemis = _cal.semitonesFromMm(filt);
      // Pitch → where this horn's slide would be for that note, and how far
      // that is from where the slide actually is (lipping).
      if (freq != null && freq > 30) {
        final hit = _cal.pitchSlide(freq, _cal.semitonesFromMm(filt));
        if (hit != null) pitchPos = hit.$2 / SlideCalibration.maxSemitones;
        lip = _cal.lipCents(filt, freq);
      }
    } else {
      final s = _cal.semitonesFromPitchNear(
          freq, _prevPosition * SlideCalibration.maxSemitones);
      position = s == null
          ? _prevPosition
          : (s / SlideCalibration.maxSemitones).clamp(0.0, 1.0);
      if (s != null) pitchPos = position;
      liveSemis = s ?? position * SlideCalibration.maxSemitones;
      // No lipping reading: it needs the ToF to compare against.
    }
    _blind = filt == null;
    _lip = lip;

    final d = SlideData(
      rawMm: filt != null ? raw!.rawMm : _data.rawMm,
      filtMm: filt != null ? filt.round() : _data.filtMm,
      position: position,
      pitchHz: raw?.pitchHz,
      hasPiezo: raw?.hasPiezo ?? _data.hasPiezo,
    );
    _livePos.horn = _cal.horn;
    _livePos.centre ??= (spot, midi) => _cal.expectedSemis(spot, midi: midi);
    _slide = _livePos.update(
        liveSemis.clamp(-1.0, Horn.slideEnd + 1),
        freq: freq,
        blind: filt == null,
        dtSec: now.difference(_prevTime).inMicroseconds / 1e6);
    _syncLed(_slide);
    final dt = now.difference(_prevTime).inMicroseconds / 1e6;
    if (dt > 0.001) {
      final delta = (d.position - _prevPosition).abs();
      final rawVel = delta / dt;
      _velocity = _velocity * (1 - _velocitySmoothing) + rawVel * _velocitySmoothing;
    }
    if (filt != null) _speedo.add(now.millisecondsSinceEpoch, filt.toDouble());
    _prevPosition = d.position;
    _prevTime = now;

    // The calibration keeper, the games, the recorder and the calibration
    // screen all listen to these.
    _podLevel.value = raw?.levelMg;
    _podGravity.value = raw?.gravityMg;
    DateTime? freqT;
    if (stamp != null) {
      // The pod's pitch, when its sound was (the middle of its window),
      // when it's the pod's: not the distance reading's time.
      final ps = raw?.pitchMs;
      if (ps != null && (_podHears || raw?.pitchHz != null)) {
        // Its own time, even after the distance reading's: a far reading
        // is an average, older than the pitch window can be.
        freqT = _podClock.pitch(ps, now);
      }
    }
    _frames.add((
      t: t,
      mm: filt,
      freq: freq,
      freqT: freqT,
      level: freqT != null ? raw?.levelMg : null,
    ));

    _posHistory.add(d.position);
    _pitchHistory.add(pitchPos);
    _timeHistory.add(now);
    var old = 0;
    while (old < _timeHistory.length - 2 &&
        now.difference(_timeHistory[old]) > _historySpan) {
      old++;
    }
    if (old > 0) {
      _posHistory.removeRange(0, old);
      _pitchHistory.removeRange(0, old);
      _timeHistory.removeRange(0, old);
    }

    // TEMP diagnostics (debug builds): read with adb logcat -s flutter.
    if (kDebugMode && ++_diagTick % 6 == 0) {
      debugPrint('DIAG ${now.millisecondsSinceEpoch % 100000} '
          'pkt=${raw == null ? 'none' : raw.hasRange ? raw.rawMm : 'noread'} '
          'filt=${filt?.toStringAsFixed(1) ?? '-'} '
          'pos=${(1 + 6 * position).toStringAsFixed(2)} '
          'freq=${freq?.toStringAsFixed(1) ?? '-'} vel=${(_velocity * 6).toStringAsFixed(2)}');
    }
    _slidePos.value = d.position;
    setState(() {
      _data = d;
      // A pod packet with no pitch of its own would add the mic's last
      // reading again, which [_pitchSub] added when it came.
      if (raw == null || _freqSource != 'mic') _addToBand(now);
    });
  }
  int _diagTick = 0;


  /// The pod's clock (0.6.12+): when its readings were taken.
  final _podClock = PodClock();
  DateTime? _lastFrameT;

  /// This link's readings say when they were taken.
  bool _podTimed = false;

  /// The pod firmware the calibration was made on. A firmware update can
  /// change how far readings come out (0.5.3 read 7th ~80 mm shorter than
  /// before, and an older calibration put in-tune 7th at 6.3), so a pod on
  /// different firmware asks for a fresh one.
  static const _calFirmwareKey = 'slide_cal_firmware';

  /// Records the firmware a new calibration was made on. Unknown (no pod
  /// info all through it), the last calibration's is cleared, so the next
  /// connection takes this one as made on the pod's firmware then.
  Future<void> _stampCalFirmware(String? fw) async {
    _prefs ??= await SharedPreferences.getInstance();
    if (fw == null) {
      await _prefs!.remove(_calFirmwareKey);
    } else {
      await _prefs!.setString(_calFirmwareKey, fw);
    }
  }

  /// Offers calibration, once per connection, when the real pod is
  /// connected and there's no saved calibration, or it was made on other
  /// firmware (checked after it has finished loading).
  Future<void> _maybePromptCalibration() async {
    await _calLoaded;
    if (!mounted || _calPrompted || _calibrating || !_connected || _source.isMock) {
      return;
    }
    final String message;
    if (!_cal.calibrated) {
      message = 'Calibrate your slide so positions read true';
    } else {
      final fw = _source.pod?.firmware;
      _prefs ??= await SharedPreferences.getInstance();
      final calFw = _prefs!.getString(_calFirmwareKey);
      if (fw == null) return;
      if (calFw == null) {
        // Made before this was kept: take it as made on this firmware.
        await _prefs!.setString(_calFirmwareKey, fw);
        return;
      }
      if (calFw == fw || !mounted) return;
      message = 'SlidePod firmware updated: recalibrate so positions read true';
    }
    _calPrompted = true;
    _calPrompt = ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      duration: const Duration(seconds: 12),
      action: SnackBarAction(label: 'Calibrate', onPressed: _openCalibration),
    ));
    _calPrompt!.closed.then((_) => _calPrompt = null);
  }

  void _hideCalPrompt() {
    _calPrompt?.close();
    _calPrompt = null;
  }

  Future<void> _loadCal() => _calLoaded = _doLoadCal();

  Future<void> _doLoadCal() async {
    _prefs ??= await SharedPreferences.getInstance();
    final json = _prefs!.getString(_calKey);
    if (!mounted) return;
    setState(() => json == null ? _cal.reset() : _cal.loadJson(json));
  }

  void _saveCal() {
    if (!_calDirty || _prefs == null) return;
    _calDirty = false;
    _prefs!.setString(_calKey, _cal.toJson());
    if (!_source.isMock) {
      // Changed on this phone: the account's copy is due an update.
      _acct?.calibrationChanged();
      _calPushDue = true;
    }
  }

  /// The calibration has changed since the account last had it.
  bool _calPushDue = false;
  Timer? _calSyncTimer;

  /// Brings the calibration and the current instrument's on the account
  /// together (signed in, with an instrument chosen): newest wins.
  /// [adoptLocal]: false when switching to another instrument, which
  /// starts uncalibrated if it has no calibration of its own.
  Future<void> _syncCal({bool adoptLocal = true}) async {
    final a = _acct;
    if (a == null || _source.isMock || !a.signedIn) return;
    await _calLoaded;
    // The horn this phone calibrated for first, so the account's kind
    // doesn't switch it back.
    if (a.currentInstrument case final i?) await _pushKind(i);
    _saveCal();
    _calPushDue = false;
    final load = await a.syncCalibration(_cal.calibrated ? _cal.toJson() : null,
        adoptLocal: adoptLocal);
    if (load == null || !mounted) return;
    setState(() => load.isEmpty ? _cal.reset() : _cal.loadJson(load));
    _keeper.restart(); // a new calibration: drift is measured from it
    _applyHorn();
    _prefs?.setString(_calKey, _cal.toJson());
  }

  /// The horn is the current instrument's kind, when signed in with one
  /// the app has a model of (or the kind a calibration here chose for it,
  /// until the account has it); otherwise what the calibration was made
  /// for (chosen at its start). Mock mode keeps its own.
  ///
  /// Only the horn changes, not the samples, so it isn't a new
  /// calibration: switching instruments runs this before the next one's
  /// calibration loads, and that must not look newer than the account's.
  void _applyHorn() {
    if (_source.isMock) return;
    final i = _acct?.currentInstrument;
    final h = Horn.ofKind(_pendingKind(i) ?? i?.kind);
    if (h == null || h == _cal.horn || !mounted) return;
    setState(() {
      _cal.horn = h;
      _livePos.horn = h;
    });
    _prefs?.setString(_calKey, _cal.toJson());
  }

  static const _pendingKindKey = 'instrument_kind_pending';

  /// The kind a calibration here chose for [i] that the account doesn't
  /// have yet (offline when it finished).
  String? _pendingKind(Instrument? i) {
    final s = _prefs?.getString(_pendingKindKey);
    if (i == null || s == null) return null;
    final m = jsonDecode(s) as Map<String, dynamic>;
    return m['id'] == i.id ? m['kind'] as String? : null;
  }

  /// Sets [i]'s kind on the account to the [kind] its calibration was made
  /// for; kept to retry (at the next sync) if that fails.
  Future<void> _pushKind(Instrument i, [String? kind]) async {
    final a = _acct;
    if (kind != null) {
      await _prefs?.setString(
          _pendingKindKey, jsonEncode({'id': i.id, 'kind': kind}));
    }
    final want = _pendingKind(i);
    if (a == null || !a.signedIn || want == null) return;
    if (i.kind != want) {
      try {
        await a.updateInstrument(i, {'kind': want});
      } catch (_) {
        return; // offline: next sync
      }
    }
    await _prefs?.remove(_pendingKindKey);
  }

  /// Plays [i] from now on: the last one's calibration is saved first, then
  /// [i]'s is loaded. A new first instrument takes the phone's.
  Future<void> _useInstrument(Instrument i, {bool isNew = false}) async {
    final a = _acct;
    if (a == null) return;
    if (a.currentInstrument?.id != i.id) await _syncCal();
    await a.chooseInstrument(i);
    await _syncCal(adoptLocal: isNew && a.instruments.length == 1);
  }

  Future<void> _openInstruments() async {
    final a = _acct;
    if (a == null) return;
    final pod = _source.pod;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => InstrumentsScreen(
              account: a,
              onChoose: _useInstrument,
              linkedPodId: pod == null ? null : a.linkedPod(pod.serial)?.id,
            )));
  }

  static const _setupKey = 'setup_seen';

  /// Meet your SlidePod: the whole setup, or one of its steps again.
  Future<void> _openSetup({SetupStart start = SetupStart.welcome}) async {
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: start == SetupStart.welcome,
      builder: (_) => SetupScreen(
        start: start,
        connection: _connection,
        searching: _searching,
        slide: _slidePos,
        onConnect: _scanAndConnect,
        onCalibrate: _openCalibration,
      ),
    ));
  }

  /// Opens a Play tool, or (null) goes back to Play's home.
  void _openTool(_PlayTool? tool) {
    setState(() {
      _playTool = tool;
      _easy = tool == _PlayTool.slide;
    });
    _syncLed(_slide);
  }

  /// The tabs, in order (Practice only when Training is on).
  static final _tabs = [
    _Tab.play,
    _Tab.learn,
    if (trainingEnabled) _Tab.practice,
    _Tab.progress,
  ];
  _Tab get _tabNow => _tabs[_tab.clamp(0, _tabs.length - 1)];

  /// The takes, as their own screen (Play › Recordings, Progress), or
  /// straight into recording one ([record]: Play › Record, the button).
  Future<void> _openRecordings({bool record = false}) async {
    final store = await (_store ??= TakeStore.open());
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ValueListenableBuilder<bool>(
        valueListenable: _connection,
        builder: (_, connected, _) => TakesScreen(
          store: store,
          cal: _cal,
          canRecord: connected,
          recordOnOpen: record,
          onRecord: ({title}) => _recordTake(store, title: title),
        ),
      ),
    ));
    if (mounted) setState(() => _takesVersion++);
  }

  /// Profile › Training, from Progress (signed in).
  Future<void> _openHistory() async {
    final t = await _openTraining();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ProfileTrainingScreen(training: t)));
  }

  /// In Easy mode the pod's LED shows the colour of the position shown
  /// ([slide], held at a boundary, so it doesn't flicker there); otherwise
  /// the pod runs its own status colours. A change of position fades
  /// across over [Seventh.positionFade], in [_ledSteps] writes, as the
  /// screen does.
  void _syncLed(int slide) {
    final want = _easy && _connected ? PositionColors.led[slide - 1] : null;
    if (_ledFresh && want == _ledTarget) return;
    // From the colour showing now (part way through a fade, if one is).
    final from = _ledFresh ? _ledShown : null;
    _ledTarget = want;
    _ledFresh = true;
    _ledFade?.cancel();
    if (want == null || from == null) {
      _ledShown = want;
      _source.setLed(want);
      return;
    }
    var step = 0;
    _ledFade = Timer.periodic(
        Seventh.positionFade ~/ _ledSteps, (t) {
      step++;
      _ledShown = PositionColors.mix(from, want, step / _ledSteps);
      _source.setLed(_ledShown);
      if (step >= _ledSteps) t.cancel();
    });
  }

  static const _ledSteps = 4;

  /// Opens the guided calibration (turns the mic on). The current
  /// calibration is kept unless a new one is finished.
  Future<void> _openCalibration() async {
    if (_calibrating) return;
    _hideCalPrompt();
    await _ensurePitch();
    if (!mounted) return;
    setState(() => _calibrating = true);
    // The firmware it's made on, read now: by the end the pod may have
    // dropped off (slept, rebooted), and an unstamped calibration would
    // keep the last one's firmware.
    final startFw = _source.pod?.firmware;
    final result = await Navigator.of(context).push<SlideCalibration>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CalibrationScreen(
          horn: _cal.horn,
          frames: _frames.stream,
          onListeningFor: (n) => _mockCalPartial = n,
          onHorn: (h) => _mockCalHorn = h,
          pod: (_) => _podPill(compact: true),
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      _calibrating = false;
      _mockCalPartial = null;
      _mockCalHorn = null;
      if (result != null) {
        _cal.loadJson(result.toJson());
        _keeper.restart(); // a new calibration: drift is measured from it
        _livePos.horn = _cal.horn;
      }
    });
    if (result != null) {
      // The horn chosen for it is the instrument's kind from now on (not
      // in mock mode: that calibration is only pretend).
      final i = _acct?.currentInstrument;
      if (!_source.isMock && i != null && i.kind != result.horn.kind) {
        await _pushKind(i, result.horn.kind);
      }
      _calDirty = true;
      _saveCal();
      if (!_source.isMock) {
        await _stampCalFirmware(_source.pod?.firmware ?? startFw);
      }
      await _syncCal();
    }
  }

  /// The Progress tab: recordings, training history, scores, profile.
  Widget _progressTab() => FutureBuilder<Account>(
        future: _openAccount(),
        builder: (context, snap) {
          final a = snap.data;
          return ListenableBuilder(
            listenable: a ?? _connection,
            builder: (context, _) {
              final signedIn = a?.signedIn ?? false;
              return ProgressScreen(
                key: ValueKey(_takesVersion),
                topBar: _topBar('Progress'),
                onRecordings: _openRecordings,
                onHistory:
                    trainingEnabled && signedIn ? _openHistory : null,
                historySub: !trainingEnabled
                    ? 'Not on this build'
                    : signedIn
                        ? 'Streak, practice days and each drill\'s trend'
                        : 'Sign in to keep your practice history',
                onScores: _openScores,
                onProfile: _openProfile,
              );
            },
          );
        },
      );

  /// The Learn tab: games for learning the positions.
  Widget _learnTab() => FutureBuilder<(HighScores, Account)>(
        future: _learnReady ??= (() async {
          final scores = await (_scores ??= HighScores.open());
          return (scores, await _openAccount());
        })(),
        builder: (context, snap) => snap.data == null
            ? const Center(child: CircularProgressIndicator())
            : LearnScreen(
                topBar: _topBar('Learn'),
                learn: LearnContext(
                    frames: _frames.stream,
                    cal: _cal,
                    horn: _cal.horn,
                    scores: snap.data!.$1,
                    account: snap.data!.$2,
                    ensureMic: _ensurePitch,
                    pod: (_) => _podPill(compact: true),
                    connection: _connection,
                    searching: _searching,
                    connect: _scanAndConnect,
                    openTuner: () {
                      setState(() => _tab = _tabs.indexOf(_Tab.play));
                      _openTool(_PlayTool.tuner);
                      unawaited(_ensurePitch()); // a lesson's tones paused it
                    },
                    micPitch: _pitchDetector.pitchStream,
                    holdMic: _holdMic),
                connected: _connected,
              ),
      );

  /// The Train tab: today's routine and the drills.
  Widget _trainTab() => FutureBuilder<Training>(
        future: _openTraining(),
        builder: (context, snap) => snap.data == null
            ? const Center(child: CircularProgressIndicator())
            : TrainScreen(
                topBar: _topBar('Practice'),
                onDrill: (d, {required kept}) => _playDrill(d, kept: kept),
                onStart: () => _playRoutine(snap.data!),
                train: TrainContext(
                    frames: _frames.stream,
                    cal: _cal,
                    horn: _cal.horn,
                    training: snap.data!,
                    account: snap.data!.account,
                    ensureMic: _ensurePitch,
                    pod: (_) => _podPill(compact: true),
                    connection: _connection,
                    searching: _searching,
                    connect: _scanAndConnect,
                    level: _podLevel),
              ),
      );

  /// Plays one drill; true if a round was played to the end. [kept]: its
  /// result is saved and posted (signed out: shown, then thrown away).
  Future<bool> _playDrill(TrainDrill drill, {required bool kept}) async {
    final scores = await (_scores ??= HighScores.open());
    final account = await _openAccount();
    if (!mounted || !drill.playableOn(_cal.horn)) return false;
    var played = false;
    switch (drill) {
      case TrainDrill.alternateUniverse:
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => FlashCardScreen(
              frames: _frames.stream,
              cal: _cal,
              scores: scores,
              account: kept ? account : null,
              spec: alternateUniverse,
              ensureMic: _ensurePitch,
              pod: (_) => _podPill(compact: true),
              keep: kept,
              onRoundOver: () => played = true),
        ));
      case TrainDrill.longTones:
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => LongTonesSetupScreen(
              input: LongTonesInput(
                  frames: _frames.stream,
                  cal: _cal,
                  level: _podLevel,
                  ensureMic: _ensurePitch),
              account: kept ? account : null,
              onSetPlayed: () => played = true),
        ));
      case TrainDrill.rangeExpansion:
        final training = await _openTraining();
        if (!mounted) return false;
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => RangeLevelsScreen(
              input: LongTonesInput(
                  frames: _frames.stream, cal: _cal, ensureMic: _ensurePitch),
              account: kept ? account : null,
              horn: _cal.horn,
              best: kept ? training.history?.range ?? const {} : const {},
              onRoundPlayed: () => played = true),
        ));
        if (kept) unawaited(training.load());
      case TrainDrill.targetPractice:
        final training = await _openTraining();
        if (!mounted) return false;
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => TargetLevelsScreen(
              input: TargetInput(
                  frames: _frames.stream,
                  cal: _cal,
                  gravity: _podGravity,
                  ensureMic: _ensurePitch),
              pod: () => _source.isMock ? null : _source.pod,
              account: kept ? account : null,
              horn: _cal.horn,
              best: kept ? training.history?.target ?? const {} : const {},
              onRoundPlayed: () => played = true),
        ));
        if (kept) unawaited(training.load());
      case TrainDrill.slideSpeed:
        final training = await _openTraining();
        if (!mounted) return false;
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => SpeedLevelsScreen(
              input: LongTonesInput(
                  frames: _frames.stream,
                  cal: _cal,
                  ensureMic: _ensurePitch,
                  // Dated readings and the pod's own pitch: the mic's
                  // lateness isn't dated.
                  timed: () => _podTimed && _podHears),
              pod: () => _source.isMock ? null : _source.pod,
              account: kept ? account : null,
              best: kept ? training.history?.speed ?? const {} : const {},
              onRoundPlayed: () => played = true),
        ));
        if (kept) unawaited(training.load());
      case TrainDrill.clefReading:
        final training = await _openTraining();
        if (!mounted) return false;
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ClefReadingScreen(
              input: ClefReadingInput(
                  frames: _frames.stream, ensureMic: _ensurePitch),
              account: kept ? account : null,
              keep: kept,
              onRoundPlayed: () => played = true),
        ));
        if (kept) unawaited(training.load());
      case TrainDrill.multitrack:
        final training = await _openTraining();
        if (!mounted) return false;
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => MultitrackKeysScreen(
            open: (chorale) => MultitrackScreen(
              chorale: chorale,
              input: MultitrackInput(
                  notes: LongTonesInput(
                      frames: _frames.stream,
                      cal: _cal,
                      ensureMic: _ensurePitch,
                      // As Movement: dated readings and the pod's own pitch.
                      timed: () => _podTimed && _podHears),
                  pcm: _pitchDetector.pcmStream,
                  sampleRate: _pitchDetector.sampleRate,
                  holdMic: _holdMic),
              pod: () => _source.isMock ? null : _source.pod,
              account: kept ? account : null,
              onRoundPlayed: () => played = true),
          ),
        ));
        if (kept) unawaited(training.load());
    }
    return played;
  }

  /// Today's routine: each drill in turn; done once every one was played.
  Future<void> _playRoutine(Training training) async {
    var all = true;
    for (final d in training.playableRoutine) {
      if (!mounted) return;
      if (!await _playDrill(d, kept: true)) {
        all = false;
        break; // backed out: the rest wait
      }
    }
    if (all) await training.markDoneToday();
  }

  /// Straight into the first game, from Easy mode's card.
  Future<void> _openPractice() async {
    final scores = await (_scores ??= HighScores.open());
    final account = await _openAccount();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => FlashCardScreen(
          frames: _frames.stream,
          cal: _cal,
          scores: scores,
          account: account,
          spec: _cal.horn.isAlto ? altoPositionFlashLevels.first : positionFlash,
          pod: (_) => _podPill(compact: true)),
    ));
  }

  void _toggleTempUnit() {
    final f = !_fahrenheit;
    setState(() => _fahrenheitChosen = f);
    _prefs?.setBool(_fahrenheitKey, f);
  }

  void _setPracticeHidden(bool hidden) {
    setState(() => _practiceHidden = hidden);
    _prefs?.setBool(_practiceKey, hidden);
    if (!hidden) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: const Text('Hidden. The games are always in Learn.'),
        action: SnackBarAction(
            label: 'Undo', onPressed: () => _setPracticeHidden(false)),
      ));
  }

  /// A button action no open screen took: start it from here.
  Future<void> _buttonAction(ButtonAction action) async {
    switch (action) {
      case ButtonAction.none:
      case ButtonAction.pageNext: // the pod's own (never stored here)
      case ButtonAction.pagePrevious:
        return;
      case ButtonAction.take:
        if (!_connected) return;
        // Into the recordings, recording: a saved take (the record screen
        // stops itself on the next press) opens there.
        await _openRecordings(record: true);
      case ButtonAction.learn:
        await _openPractice();
      case ButtonAction.playPause:
      case ButtonAction.nextTrack:
      case ButtonAction.previousTrack:
        await MediaKeys.send(action);
    }
  }

  Future<void> _openButtons() async {
    final settings = _buttonSettings;
    if (settings == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ButtonScreen(
              source: _source,
              settings: settings,
              hardware: _source.pod?.hardware,
              mediaKeys: MediaKeys.supported,
            )));
  }

  /// Records one take (turning the mic on for pitch and audio), titled
  /// [title] when it's another take of a piece.
  Future<Take?> _recordTake(TakeStore store, {String? title}) async {
    if (!_source.isMock) {
      if (!_micActive) {
        await _toggleMic();
      } else {
        // On, but playing a take back pauses the recorder (it loses audio
        // focus): make sure it's hearing before recording ("Record again").
        try {
          await _pitchDetector.start();
        } catch (_) {}
      }
    }
    if (!mounted) return null;
    _recording = true;
    try {
      return await Navigator.of(context).push<Take>(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => RecordScreen(
          frames: _frames.stream,
          pcm: _pitchDetector.pcmStream,
          sampleRate: _pitchDetector.sampleRate,
          cal: _cal,
          store: store,
          hearing: _micActive || _source.isMock || _data.hasPiezo,
          title: title,
        ),
      ));
    } finally {
      _recording = false;
    }
  }

  /// Screens holding the mic on ([_holdMic]).
  int _micHolds = 0;

  /// Turns the mic on and keeps it on, though the pod hears (Buzz it, play
  /// it listens to the mouthpiece there). Called again, it wakes a mic a
  /// tone paused. Call what it returns to let it go.
  Future<VoidCallback> _holdMic() async {
    _micHolds++;
    try {
      if (_micActive) {
        await _pitchDetector.start(); // resumes it if a tone paused it
      } else {
        await _toggleMic();
      }
    } catch (_) {
      // No mic: the buzz won't be heard; the screen says it's listening.
    }
    var held = true;
    return () {
      if (!held) return;
      held = false;
      _micHolds--;
      // Let go from a screen's dispose, mid-frame: the mic's turned off
      // once the frame's done, when this can rebuild.
      scheduleMicrotask(() {
        if (_micHolds == 0 && mounted && _podHears && _micActive && !_recording) {
          _toggleMic();
        } else if (_micActive && mounted) {
          // Staying on: woken, in case a sound the screen played (a take
          // heard back, the mix) paused the recorder on its way out.
          unawaited(_pitchDetector.start().catchError((_) {}));
        }
      });
    };
  }

  /// Something needs pitch: the mic, unless the pod hears the notes itself.
  /// A mic already on is woken if a tone paused it (on Android a tone
  /// takes audio focus and the recorder pauses).
  Future<void> _ensurePitch() async {
    if (_micActive) {
      try {
        await _pitchDetector.start(); // resumes it if a tone paused it
      } catch (_) {}
      return;
    }
    if (!_source.isMock && !_podHears) await _toggleMic();
  }

  Future<void> _startMock() async {
    setState(() {
      _scanning = true;
      _status = 'Starting mock…';
    });
    await _source.connectFirst();
    if (mounted) setState(() => _scanning = false);
    await _connectedTo();
  }

  void _switchSource(bool useMock) {
    _saveCal();
    _source.disconnect();
    _source.dispose();
    _source = useMock ? SlidePodMock() : SlidePodBle();
    _data = const SlideData(rawMm: 0, filtMm: 0, position: 0);
    _connected = false;
    _connection.value = false;
    _frames.add((t: DateTime.now(), mm: null, freq: null, freqT: null, level: null)); // see the listener
    _velocity = 0;
    _speedo = SlideSpeedometer();
    _posHistory.clear();
    _timeHistory.clear();
    _livePos.reset();
    _band.reset();
    _smooth.reset();
    _pitchHistory.clear();
    // Mock mode fakes _detectedFreq; don't carry it over to the real pod.
    _detectedFreq = null;
    _lip = null;
    _blind = false;
    _ledFresh = false;
    _keeper.restart(newSource: true);
    _hideCalPrompt();
    _calPrompted = false; // a different source: offer again if it needs it
    _status = useMock ? 'Mock mode' : 'Tap to connect';
    _listen();
    _loadCal();
    setState(() {});
    if (useMock) _startMock();
  }

  Future<void> _toggleMic() async {
    if (_micActive) {
      _pitchDetector.stop();
      setState(() {
        _micActive = false;
        _detectedFreq = null;
      });
    } else {
      try {
        await _pitchDetector.start();
        setState(() => _micActive = true);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Mic unavailable: $e')));
      }
    }
  }

  @override
  void dispose() {
    _ledFade?.cancel();
    _calSaveTimer?.cancel();
    _quietTimer?.cancel();
    _calSyncTimer?.cancel();
    _acct?.removeListener(_applyHorn);
    _saveCal();
    _keeper.dispose();
    _frames.close();
    _pitchSub?.cancel();
    _pitchDetector.dispose();
    _source.dispose();
    _pill.dispose();
    super.dispose();
  }

  static const _lastPodKey = 'pod_last_serial';

  /// Connection problems, wherever you are (Live also shows them in place).
  void _notice(String msg) {
    if (!mounted || (_tabNow == _Tab.play && _playTool != null)) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// The account, once opened (for the profile avatar).
  Account? _acct;

  PodLink get _podLink => _connected
      ? PodLink.on
      : _scanning
          ? PodLink.connecting
          : PodLink.off;

  /// What the pod pill shows. Game screens and sheets are routes of their
  /// own that build the pill from [_podPill]; they don't rebuild when this
  /// state does (once the pod drops, no frames come to rebuild them), so
  /// the pill listens here instead.
  final _pill = ValueNotifier<(PodLink, String?, PodPower?, bool)>(
      (PodLink.off, null, null, false));

  void _syncPill() => _pill.value = (
        _podLink,
        _source.pod?.name ?? (_source.isMock ? 'Mock pod' : null),
        _source.power,
        _scanning,
      );

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _syncPill();
  }

  /// The pod pill: tap to connect, or (connected) the pod sheet.
  Widget _podPill({bool compact = false}) =>
      ValueListenableBuilder<(PodLink, String?, PodPower?, bool)>(
        valueListenable: _pill,
        builder: (_, p, _) => PodPill(
          link: p.$1,
          name: p.$2,
          power: p.$3,
          compact: compact,
          onTap: p.$4 ? null : _scanAndConnect,
        ),
      );

  Widget _profile() => ProfileAvatar(account: _acct, onTap: _openProfile);

  /// The profile hub (the avatar on every tab).
  Future<void> _openProfile() async {
    final account = await _openAccount();
    final training = trainingEnabled ? await _openTraining() : null;
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ProfileScreen(
              account: account,
              training: training,
              onInstruments: _openInstruments,
              onScores: _openScores,
            )));
  }

  /// Scores, for the games you've unlocked (the profile button).
  Future<void> _openScores() async {
    final scores = await (_scores ??= HighScores.open());
    if (!mounted) return;
    final games = openScoreGames(scores, _cal.horn);
    final first = games.first;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => HighScoresScreen(
              scores: scores,
              gameId: first.id,
              title: first.title,
              subtitle: first.subtitle,
              account: _acct,
              games: games,
            )));
  }

  /// The top bar of each tab.
  PreferredSizeWidget _topBar(String title) =>
      SeventhTopBar(title: title, pod: _podPill(), profile: _profile());

  /// Connected: the pod's sheet (rename, blink, link, disconnect).
  Future<void> _openPodSheet() async {
    final account = await _openAccount();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => PodSheet(
        source: _source,
        account: account,
        onDisconnect: () => _source.disconnect(),
        onCalibrate: _openCalibration,
        onInstruments: _openInstruments,
        onButton: _buttonSettings == null ? null : _openButtons,
        onGuide: () => _openSetup(start: SetupStart.mount),
        onCheck: () => _openSetup(start: SetupStart.check),
        buttonSettings: _buttonSettings,
        onUpdate: _source.isMock
            ? null
            : (b) => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => FirmwareUpdateScreen(
                    source: _source, build: b, onRecalibrate: _openCalibration))),
      ),
    );
    if (mounted) setState(() => _status = _podStatus());
  }

  String _podStatus() {
    final name =
        _source.pod?.name ?? (_source.isMock ? 'Mock connected' : 'Connected');
    final power = _source.power;
    return power == null ? name : '$name · ${power.label}';
  }

  /// Just connected: remember the pod, and if it's linked to the account,
  /// tell the server it was seen (with its name and firmware).
  Future<void> _connectedTo() async {
    final pod = _source.pod;
    if (mounted) setState(() => _status = _podStatus());
    if (pod == null || _source.isMock) return;
    // Now the pod's firmware is known: a calibration made on other firmware
    // asks to be redone.
    unawaited(_maybePromptCalibration());
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(_lastPodKey, pod.serial);
    final account = await _openAccount();
    if (account.signedIn && account.pods.isEmpty) await account.loadPods();
    await account.podSeen(pod);
    // The instrument this pod is on, if one says so.
    final linked = account.linkedPod(pod.serial);
    if (linked != null && account.currentInstrument?.podId != linked.id) {
      for (final i in account.instruments) {
        if (i.podId == linked.id) {
          await _useInstrument(i);
          break;
        }
      }
    }
  }

  Future<void> _scanAndConnect() async {
    if (_connected) {
      await _openPodSheet();
      return;
    }
    if (_source.isMock) {
      await _startMock();
      return;
    }

    setState(() {
      _scanning = true;
      _status = 'Scanning…';
    });

    try {
      final ble = _source as SlidePodBle;
      final results = await ble.scan();

      if (results.isEmpty) {
        setState(() {
          _scanning = false;
          _status = 'No SlidePod found';
        });
        _notice('No SlidePod found. Is it switched on?');
        return;
      }

      if (results.length == 1) {
        setState(() => _status = 'Connecting…');
        await ble.connect(results.first.device);
        await _connectedTo();
      } else {
        _prefs ??= await SharedPreferences.getInstance();
        final account = await _openAccount();
        if (!mounted) return;
        final device = await showPodPicker(
          context,
          [for (final r in results) FoundPod.of(r)],
          lastSerial: _prefs!.getString(_lastPodKey),
          isMine: (serial) => account.linkedPod(serial) != null,
        );
        if (device != null) {
          setState(() => _status = 'Connecting…');
          await ble.connect(device);
          await _connectedTo();
        } else {
          setState(() => _status = 'Tap to connect');
        }
      }
    } catch (e) {
      final problem = SlidePodBle.problem(e);
      setState(() => _status = 'Error: $problem');
      _notice('Couldn\'t connect: $problem');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  /// Pitch to use: the pod's piezo (immune to room noise) when it hears
  /// something, otherwise this device's mic (web build only for now).
  double? get _freq =>
      _podHears ? _data.pitchHz : _data.pitchHz ?? _detectedFreq;
  String? get _freqSource => _data.pitchHz != null
      ? 'pod'
      : _detectedFreq != null
          ? 'mic'
          : null;

  /// The position shown: within ±0.6 of one counts as in it, and a note
  /// sounding picks the one it's in tune for ([LivePosition]).
  final _livePos = LivePosition();
  int _slide = 1;

  /// Where the tuner's readings have been lately, behind its marker.
  final _band = CentsBand();

  /// The tuner's reading now, into the band (no note starts it afresh).
  void _addToBand(DateTime now) {
    final (note, c) = _tunerNote();
    _band.add(now, note?.midi, c);
  }

  /// The note the tuner shows and how far off it is (cents); nulls when
  /// nothing clear sounds.
  (ChartNote?, double?) _tunerNote() {
    final freq = _freq;
    if (!_connected || freq == null || freq <= 30) return (null, null);
    // Where the note's played: the open position, or a valve's when the
    // pitch says the trigger is down.
    final (note, c) = TromboneChart.closestAtSpot(
        _livePos.spot ?? Spot(_slide), freq,
        horn: _cal.horn);
    return c.abs() < 100 ? (note, c) : (null, null);
  }

  @override
  Widget build(BuildContext context) {
    final slideNum = _connected ? _slide : null;
    // The smoothed speed only decays toward zero, and each small step of the
    // held position adds a blip; below 0.2 positions/s the slide is still.
    final velocityPosPerSec = _velocity * 6.0 < 0.2 ? 0.0 : _velocity * 6.0;

    // Find active note for tuner display
    final (activeNote, activeCents) = _tunerNote();
    final spot = _connected ? _livePos.spot : null;

    final live = SafeArea(
        child: Column(
          children: [
            // ── The tool's bar: back to Play, its name, the pod ──
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, Seventh.gutter, 0),
              child: Row(
                children: [
                  IconButton(
                    key: const Key('tool-back'),
                    tooltip: 'Back to Play',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => _openTool(null),
                  ),
                  Expanded(
                    child: Text(_easy ? 'Slide position' : 'Tuner',
                        style: Seventh.screenTitle.copyWith(fontSize: 24),
                        overflow: TextOverflow.ellipsis),
                  ),
                  if (kDebugMode) ...[
                    Tooltip(
                      message: 'Debug: simulated pod',
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Mock', style: Seventh.small),
                          Switch(
                            value: _source.isMock,
                            onChanged: (v) => _switchSource(v),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  _podPill(compact: true),
                ],
              ),
            ),

            Expanded(
              child: LiveView(
                connected: _connected,
                status: switch (_status) {
                  'Tap to connect' || 'Disconnected' => 'Not connected',
                  final s => s,
                },
                onConnect: _scanning ? null : _scanAndConnect,
                reading: LiveReading(
                  at: slideNum,
                  spot: spot,
                  horn: _cal.horn,
                  position: _data.position,
                  mm: _blind ? null : _data.filtMm,
                  note: activeNote,
                  cents: activeCents,
                  band: activeNote != null ? _band.range : null,
                  lipCents: activeNote != null ? _lip?.$2 : null,
                  freq: _freq,
                  freqSource: _freqSource,
                  speed: velocityPosPerSec,
                  speedMs: _blind ? 0 : _speedo.now,
                  speedPeak: _blind ? 0 : _speedo.peak,
                ),
                detail: !_easy,
                micActive: _micActive || _source.isMock,
                podHears: _podHears,
                isMock: _source.isMock,
                onMicToggle: _toggleMic,
                onPractice: _practiceHidden ? null : _openPractice,
                onHidePractice: () => _setPracticeHidden(true),
                calibrated: _cal.calibrated,
                upperLearned: _cal.learnedUpper.length,
                driftCents:
                    _keeper.drift.notes.isEmpty ? null : _cal.driftCents,
                onResetDrift: () => setState(_keeper.drift.reset),
                podTempC: _source.isMock ? null : _source.power?.tempC,
                fahrenheit: _fahrenheit,
                onToggleTempUnit: _toggleTempUnit,
                instrument: _acct?.currentInstrument?.name,
                onCalibrate: _openCalibration,
                positionHistory: _posHistory,
                pitchHistory: _pitchHistory,
                timeHistory: _timeHistory,
              ),
            ),
          ],
        ),
    );

    final playHome = PlayHome(
      topBar: _topBar('Play'),
      connected: _connected,
      reading: LiveReading(
        at: slideNum,
        spot: spot,
        horn: _cal.horn,
        position: _data.position,
        note: activeNote,
        cents: activeCents,
      ),
      onConnect: _scanning ? null : _scanAndConnect,
      onTuner: () => _openTool(_PlayTool.tuner),
      onSlide: () => _openTool(_PlayTool.slide),
      onRecord: () => _openRecordings(record: true),
      onRecordings: _openRecordings,
      onGuide: () => _openSetup(start: SetupStart.mount),
    );

    return Scaffold(
      body: switch (_tabNow) {
        _Tab.learn => _learnTab(),
        _Tab.practice => _trainTab(),
        _Tab.progress => _progressTab(),
        _Tab.play => _playTool == null
            ? playHome
            : PopScope(
                canPop: false,
                onPopInvokedWithResult: (didPop, _) {
                  if (!didPop) _openTool(null);
                },
                child: live,
              ),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab.clamp(0, _tabs.length - 1),
        onDestinationSelected: (i) {
          // Play again from Play: back to its home.
          if (i == _tab && _tabNow == _Tab.play && _playTool != null) {
            _openTool(null);
          }
          setState(() => _tab = i);
          // Back from playing takes: the recorder paused when playback took
          // audio focus, so the mic would look on but hear nothing.
          if (_micActive && !_source.isMock) {
            _pitchDetector.start().catchError((_) {});
          }
        },
        destinations: [
          for (final t in _tabs)
            switch (t) {
              _Tab.play => const NavigationDestination(
                  icon: Icon(Icons.graphic_eq), label: 'Play'),
              _Tab.learn => const NavigationDestination(
                  icon: Icon(Icons.school_outlined),
                  selectedIcon: Icon(Icons.school),
                  label: 'Learn'),
              _Tab.practice => NavigationDestination(
                  icon: TrainTabIcon(training: _train),
                  selectedIcon: TrainTabIcon(training: _train, selected: true),
                  label: 'Practice'),
              _Tab.progress => const NavigationDestination(
                  icon: Icon(Icons.insights_outlined),
                  selectedIcon: Icon(Icons.insights),
                  label: 'Progress'),
            },
        ],
      ),
    );
  }
}

/// The tabs along the bottom.
enum _Tab { play, learn, practice, progress }

/// Play's tools that show the live reading.
enum _PlayTool { tuner, slide }
