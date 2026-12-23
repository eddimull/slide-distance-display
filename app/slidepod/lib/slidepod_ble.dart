import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'firmware_update.dart';
import 'pod_info.dart';

class SlideData {
  /// Sent as raw_mm when the ToF has no valid reading this cycle (the slide
  /// out of sight, often far out in Medium mode).
  static const noReading = 0xFFFF;

  final int rawMm;
  final int filtMm;
  final double position;

  /// Pitch the pod hears (rev 0.2+: accelerometer; rev 0.1: piezo), or
  /// null if silent / unclear.
  final double? pitchHz;

  /// True if the firmware sends pitch at all (8-byte payload). Older
  /// firmware sends 6 bytes.
  final bool hasPiezo;

  /// How hard the slide tube vibrates (mg), the window the pitch was found
  /// in (0.6.8+, 10-byte payload): Long Tones scores the volume's
  /// steadiness by it. Null from older firmware.
  final double? levelMg;

  /// Which way is down (mg, the accelerometer's x, y, z), low-passed
  /// (0.6.9+, 16-byte payload): Target Practice sees the horn lowered and
  /// raised by it. Null from older firmware or a pod without one.
  final List<double>? gravityMg;

  /// When the ToF reading and the pitch were taken, in the pod's own
  /// milliseconds, the low 16 bits (0.6.12+, 20-byte payload): see
  /// [PodClock]. Null from older firmware.
  final int? tofMs, pitchMs;

  /// False when the pod had no ToF reading ([noReading]).
  bool get hasRange => rawMm != noReading;

  const SlideData({
    required this.rawMm,
    required this.filtMm,
    required this.position,
    this.pitchHz,
    this.hasPiezo = false,
    this.levelMg,
    this.gravityMg,
    this.tofMs,
    this.pitchMs,
  });

  static List<double>? _gravity(ByteData d, int length) {
    if (length < 16) return null;
    final g = [
      for (var k = 0; k < 3; k++) d.getInt16(10 + 2 * k, Endian.little).toDouble()
    ];
    return g.every((v) => v == 0) ? null : g;
  }

  static SlideData fromBytes(List<int> bytes) {
    if (bytes.length < 6) return const SlideData(rawMm: 0, filtMm: 0, position: 0);
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    final hasPiezo = bytes.length >= 8;
    final pitch10 = hasPiezo ? data.getUint16(6, Endian.little) : 0;
    return SlideData(
      rawMm: data.getUint16(0, Endian.little),
      filtMm: data.getUint16(2, Endian.little),
      position: data.getUint16(4, Endian.little) / 10000.0,
      pitchHz: pitch10 > 0 ? pitch10 / 10.0 : null,
      hasPiezo: hasPiezo,
      levelMg: bytes.length >= 10 ? data.getUint16(8, Endian.little) / 10.0 : null,
      gravityMg: _gravity(data, bytes.length),
      tofMs: bytes.length >= 20 ? data.getUint16(16, Endian.little) : null,
      pitchMs: bytes.length >= 20 ? data.getUint16(18, Endian.little) : null,
    );
  }
}

/// A gesture on the pod's button.
enum PodButton { press, double, hold }

/// From the pod's button characteristic: [gesture, seq] (gesture 1 press,
/// 2 double, 3 hold). Null for anything else.
PodButton? podButtonFromBytes(List<int> b) => b.isEmpty
    ? null
    : switch (b[0]) {
        1 => PodButton.press,
        2 => PodButton.double,
        3 => PodButton.hold,
        _ => null,
      };

/// A page-turn key the pod sends a paired tablet, as a Bluetooth keyboard.
enum PageKey { none, next, previous }

/// Which keys turn the page: sheet-music apps listen for different ones.
enum KeyStyle {
  arrows('→ ←', 'Right / left arrows'),
  upDown('↓ ↑', 'Down / up arrows'),
  page('PgDn PgUp', 'Page Down / Page Up');

  final String short, label;
  const KeyStyle(this.short, this.label);
}

/// Who the pod's page-turn keys go to: the device connected to it as a
/// keyboard, if any. Only that device gets them, and it's whichever device
/// was paired in its own Bluetooth settings: not necessarily the phone the
/// app is on.
enum KeyHost {
  /// None connected: a page-turn gesture does nothing.
  none,

  /// Another device (a tablet).
  other,

  /// The device this app is on.
  thisDevice,
}

/// The pod's page-turn keys: a key per gesture (a gesture with a key goes
/// to the keyboard host, not the app), the style, and who the host is.
class PodKeys {
  final Map<PodButton, PageKey> keys;
  final KeyStyle style;
  final KeyHost host;
  const PodKeys(
      {this.keys = const {}, this.style = KeyStyle.arrows, this.host = KeyHost.none});

  PageKey operator [](PodButton b) => keys[b] ?? PageKey.none;
  bool get any => keys.values.any((k) => k != PageKey.none);

  /// Page-turn gestures would go nowhere right now.
  bool get unheard => host == KeyHost.none;

  PodKeys withKey(PodButton b, PageKey k) =>
      PodKeys(keys: {...keys, b: k}, style: style, host: host);
  PodKeys withStyle(KeyStyle s) => PodKeys(keys: keys, style: s, host: host);

  /// What the pod takes: [press, double, hold, style].
  List<int> toBytes() => [
        for (final b in PodButton.values) this[b].index,
        style.index,
      ];

  /// What the pod reads back: [press, double, hold, style, host] (host 0
  /// none, 1 another device, 2 this one).
  static PodKeys? fromBytes(List<int> b) {
    if (b.length < 4) return null;
    PageKey key(int v) => v < PageKey.values.length ? PageKey.values[v] : PageKey.none;
    return PodKeys(
      keys: {for (final (i, g) in PodButton.values.indexed) g: key(b[i])},
      style: b[3] < KeyStyle.values.length ? KeyStyle.values[b[3]] : KeyStyle.arrows,
      host: b.length > 4 && b[4] < KeyHost.values.length
          ? KeyHost.values[b[4]]
          : KeyHost.none,
    );
  }
}

abstract class SlidePodSource {
  Stream<SlideData> get dataStream;
  Stream<bool> get connectionStream;
  bool get connected;
  bool get isMock;
  Future<void> connectFirst();
  Future<void> disconnect();

  /// Holds the pod's LED at [rgb] (levels 0–255), or hands it back to the
  /// pod's own status colours when null. No-op if unsupported.
  Future<void> setLed((int, int, int)? rgb);

  /// Gestures on the pod's button (firmware 0.5.6 and up; see
  /// [PodInfo.buttons]).
  Stream<PodButton> get buttons;

  /// The pod's page-turn keys (firmware 0.5.6 and up; null otherwise),
  /// kept up to date (a tablet connecting or going).
  PodKeys? get keys;
  Stream<PodKeys?> get keysStream;

  /// Sets the page-turn keys (the pod saves them).
  Future<void> setKeys(PodKeys keys);

  /// Has the pod forget every tablet paired with it.
  Future<void> forgetTablets();

  /// The pod's LED brightness, 1–100 %, saved on the pod; null when its
  /// firmware (before 0.5.5) can't dim the LED.
  int? get ledBrightness;

  /// Sets the LED brightness (1–100 %). Takes effect at once, so it can
  /// follow a slider; the pod saves it once it stops changing.
  Future<void> setLedBrightness(int percent);

  /// The connected pod: its serial, name and firmware. Null when not
  /// connected, or on firmware before 0.3 (which can't say).
  PodInfo? get pod;

  /// Renames the connected pod (it advertises the new name from the next
  /// disconnect). Throws [StateError] if the pod can't be renamed, and
  /// [ArgumentError] for a name it won't take (see [podNameProblem]).
  Future<void> rename(String name);

  /// Flashes the pod's LED white a few times, to show which pod this is.
  Future<void> blink();

  /// The connected pod's battery, kept up to date (firmware 0.4 and up;
  /// null otherwise).
  PodPower? get power;
  Stream<PodPower?> get powerStream;

  /// Sends [image] (the [build] for this pod) and has the pod install it;
  /// it reboots into it, so the link drops. Throws [OtaException].
  Future<void> updateFirmware(Uint8List image, FirmwareBuild build,
      {void Function(double)? onProgress});

  /// Connects again to the last pod (after an update's reboot).
  Future<bool> reconnect();
  void dispose();
}

/// Flashes [setLed] white twice, then hands the LED back to the pod.
Future<void> blinkLed(Future<void> Function((int, int, int)?) setLed) async {
  for (var i = 0; i < 2; i++) {
    await setLed((255, 255, 255));
    await Future<void>.delayed(const Duration(milliseconds: 180));
    await setLed((0, 0, 0));
    await Future<void>.delayed(const Duration(milliseconds: 140));
  }
  await setLed(null);
}

// ── Mock source: triangle wave matching firmware sim ─────────────────────

class SlidePodMock implements SlidePodSource {
  Timer? _timer;
  final _rng = Random();
  double _rawMm = 300;
  double _targetMm = 300;
  double _speed = 4;
  int _holdTicks = 0;

  final _dataController = StreamController<SlideData>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();
  bool _connected = false;

  @override
  Stream<SlideData> get dataStream => _dataController.stream;
  @override
  Stream<bool> get connectionStream => _connectionController.stream;
  @override
  bool get connected => _connected;
  @override
  bool get isMock => true;

  PodInfo _pod = const PodInfo(
      serial: '000000000000', name: 'Mock pod', firmware: 'mock', hardware: 0);
  @override
  PodInfo? get pod => _connected ? _pod : null;

  @override
  Future<void> rename(String name) async {
    final problem = podNameProblem(name);
    if (problem != null) throw ArgumentError(problem);
    _pod = _pod.withName(name);
  }

  @override
  Future<void> blink() async {}

  @override
  Future<void> updateFirmware(Uint8List image, FirmwareBuild build,
          {void Function(double)? onProgress}) =>
      throw const OtaException('Mock pods have no firmware.');

  @override
  Future<bool> reconnect() async {
    await connectFirst();
    return true;
  }

  @override
  PodPower? get power => _connected
      ? const PodPower(percent: 72, usb: false, millivolts: 3960)
      : null;
  @override
  Stream<PodPower?> get powerStream =>
      _connectionController.stream.map((_) => power);

  @override
  Future<void> connectFirst() async {
    await Future.delayed(const Duration(milliseconds: 300));
    _connected = true;
    _connectionController.add(true);
    _pickNewTarget();
    _timer = Timer.periodic(const Duration(milliseconds: 20), _tick);
  }

  void _pickNewTarget() {
    _targetMm = 50 + _rng.nextDouble() * 500;
    _speed = 1 + _rng.nextDouble() * 9;
    _holdTicks = 0;
  }

  /// Calibration demo: instead of random moves, gliss in and out like a
  /// player would: start in 1st, out to 7th over 5 s and back over 5 s,
  /// then a breath. [sounding] says when the mock player is blowing.
  bool get glissMode => _glissTick >= 0;
  set glissMode(bool on) {
    if (on == glissMode) return;
    _glissTick = on ? 0 : -1;
  }

  int _glissTick = -1; // 20 ms ticks into the gliss cycle; -1 = off
  static const _glissCycle = 540; // 10.8 s

  bool get sounding => glissMode && _glissTick < 515;

  void _tick(Timer _) {
    if (glissMode) {
      _glissTick = (_glissTick + 1) % _glissCycle;
      final t = _glissTick;
      _rawMm = t < 15
          ? 50
          : t < 265
              ? 50 + 500 * (t - 15) / 250
              : 550 - 500 * ((t - 265) / 250).clamp(0.0, 1.0);
    } else if (_holdTicks > 0) {
      _holdTicks--;
      if (_holdTicks == 0) _pickNewTarget();
    } else {
      final dist = _targetMm - _rawMm;
      if (dist.abs() < _speed) {
        _rawMm = _targetMm;
        _holdTicks = 5 + _rng.nextInt(40);
      } else {
        _rawMm += dist.sign * _speed;
      }
    }

    final mm = _rawMm.round().clamp(50, 550);
    final pos = ((mm - 50) / 500.0).clamp(0.0, 1.0);
    _dataController.add(SlideData(
      rawMm: mm,
      filtMm: mm,
      position: pos,
    ));
  }

  @override
  Future<void> disconnect() async {
    _timer?.cancel();
    _timer = null;
    _connected = false;
    _connectionController.add(false);
  }

  @override
  Future<void> setLed((int, int, int)? rgb) async {}

  /// The mock has no button; tests and demos can press it.
  final _buttons = StreamController<PodButton>.broadcast();
  @override
  Stream<PodButton> get buttons => _buttons.stream;
  void press(PodButton b) => _buttons.add(b);

  PodKeys _keys = const PodKeys();
  final _keysCtl = StreamController<PodKeys?>.broadcast();
  @override
  PodKeys? get keys => _connected ? _keys : null;
  @override
  Stream<PodKeys?> get keysStream => _keysCtl.stream;
  @override
  Future<void> setKeys(PodKeys keys) async {
    _keys = PodKeys(keys: keys.keys, style: keys.style, host: _keys.host);
    _keysCtl.add(_keys);
  }

  @override
  Future<void> forgetTablets() async {}

  /// As if a device connected as the pod's keyboard (tests, demos).
  void setKeyHost(KeyHost h) {
    _keys = PodKeys(keys: _keys.keys, style: _keys.style, host: h);
    _keysCtl.add(_keys);
  }

  int _ledBrightness = 100;
  @override
  int? get ledBrightness => _connected ? _ledBrightness : null;
  @override
  Future<void> setLedBrightness(int percent) async =>
      _ledBrightness = percent.clamp(1, 100);

  @override
  void dispose() {
    _timer?.cancel();
    _buttons.close();
    _keysCtl.close();
    _dataController.close();
    _connectionController.close();
  }
}

// ── Real BLE source ─────────────────────────────────────────────────────

/// A connection attempt a newer one (or disposal) took over.
class _Superseded implements Exception {
  const _Superseded();
}

class SlidePodBle implements SlidePodSource {
  static final _svcUuid = Guid("d5e40001-7537-4463-a441-27f2d3140fab");
  static final _posUuid = Guid("d5e40002-7537-4463-a441-27f2d3140fab");
  static final _ledUuid = Guid("d5e40003-7537-4463-a441-27f2d3140fab");
  static final _nameUuid = Guid("d5e40004-7537-4463-a441-27f2d3140fab");
  static final _infoUuid = Guid("d5e40005-7537-4463-a441-27f2d3140fab");
  static final _powerUuid = Guid("d5e40006-7537-4463-a441-27f2d3140fab");
  static final _otaCtrlUuid = Guid("d5e40007-7537-4463-a441-27f2d3140fab");
  static final _otaDataUuid = Guid("d5e40008-7537-4463-a441-27f2d3140fab");
  static final _ledLevelUuid = Guid("d5e40009-7537-4463-a441-27f2d3140fab");
  static final _buttonUuid = Guid("d5e4000a-7537-4463-a441-27f2d3140fab");
  static final _keysUuid = Guid("d5e4000b-7537-4463-a441-27f2d3140fab");
  BluetoothCharacteristic? _keysChr;
  StreamSubscription? _keysSub;
  PodKeys? _keys;
  final _keysCtl = StreamController<PodKeys?>.broadcast();
  @override
  PodKeys? get keys => connected ? _keys : null;
  @override
  Stream<PodKeys?> get keysStream => _keysCtl.stream;
  StreamSubscription? _buttonSub;
  final _buttons = StreamController<PodButton>.broadcast();
  @override
  Stream<PodButton> get buttons => _buttons.stream;
  BluetoothCharacteristic? _otaCtrl, _otaData;
  PodPower? _power;
  StreamSubscription? _powerSub;
  final _powerController = StreamController<PodPower?>.broadcast();

  @override
  PodPower? get power => connected ? _power : null;
  @override
  Stream<PodPower?> get powerStream => _powerController.stream;
  BluetoothCharacteristic? _ledChr; // absent on older firmware
  BluetoothCharacteristic? _nameChr; // firmware 0.3 and up
  BluetoothCharacteristic? _ledLevelChr; // firmware 0.5.5 and up
  int? _ledBrightness;
  PodInfo? _pod;

  @override
  PodInfo? get pod => connected ? _pod : null;

  /// The name a scanned pod advertises (older firmware: "SlidePod").
  static String advertisedName(ScanResult r) {
    final adv = r.advertisementData.advName;
    if (adv.isNotEmpty) return adv;
    final p = r.device.platformName;
    return p.isNotEmpty ? p : 'SlidePod';
  }

  /// A scanned pod's serial, from its advert; null on older firmware and
  /// on the web (the browser's chooser doesn't pass adverts on).
  static String? advertisedSerial(ScanResult r) =>
      serialFromAdvert(r.advertisementData.manufacturerData);

  BluetoothDevice? _device;
  StreamSubscription? _notifySub;
  StreamSubscription? _stateSub;

  final _dataController = StreamController<SlideData>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();

  @override
  Stream<SlideData> get dataStream => _dataController.stream;
  @override
  Stream<bool> get connectionStream => _connectionController.stream;

  /// The Bluetooth link is up ([_linked]); the pod's set up and its data
  /// is on its way ([_ready]). Until then the app still says Connecting:
  /// the pod's identity, battery and settings are read first, and anything
  /// shown in between would show them missing ("old" firmware).
  bool _linked = false, _ready = false;
  @override
  bool get connected => _linked && _ready;

  /// The player wants this pod: if the link drops without them
  /// disconnecting (the pod rebooted, its battery dipped, out of range),
  /// it's connected again by itself. Off once they disconnect, and while
  /// an update reboots it ([reconnect] brings that one back).
  bool _keep = false;

  /// The attempt whose dropped link is being retried (null: none).
  int? _retryingFor;

  /// Bumped by each connect the player asks for, a disconnect and dispose:
  /// an attempt from before (a retry for the old pod, a setup that was
  /// still going) stops where it is.
  int _attempt = 0;
  bool _disposed = false;

  /// The player disconnected (until they connect again).
  bool _stopped = false;

  /// Trying to get a dropped link back.
  bool get reconnecting => _retryingFor != null;

  /// Retrying a dropped link: a wait, longer each try up to this.
  static const _maxRetryWait = Duration(seconds: 5);
  @override
  bool get isMock => false;

  Future<List<ScanResult>> scan({Duration timeout = const Duration(seconds: 4)}) async {
    if (kIsWeb) return scanWeb();
    await _bluetoothOn();
    final results = <ScanResult>[];
    final sub = FlutterBluePlus.onScanResults.listen((r) {
      for (final sr in r) {
        if (sr.device.platformName == 'SlidePod' ||
            sr.advertisementData.serviceUuids.contains(_svcUuid)) {
          if (!results.any((e) => e.device.remoteId == sr.device.remoteId)) {
            results.add(sr);
          }
        }
      }
    });
    // No withServices filter: Android's hardware 128-bit UUID filter drops
    // SlidePod's advert on some phones (seen on Samsung S21). We filter by
    // name/UUID in the listener above instead.
    await FlutterBluePlus.startScan(timeout: timeout);
    // startScan returns once scanning has *started*; wait for the timeout
    // to end it before dropping the listener.
    await FlutterBluePlus.isScanning.where((s) => !s).first;
    await sub.cancel();
    // Only where the service filter holds: Android ignores it and returns
    // every connected device (a watch, earbuds), which would be listed as
    // pods. There, firmware 0.6.10 keeps advertising instead.
    List<BluetoothDevice> system = const [];
    if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      try {
        system = await FlutterBluePlus.systemDevices([_svcUuid]);
      } catch (_) {
        // Not available: the scan's all there is.
      }
    }
    return withSystemPods(results, system, DateTime.now());
  }

  /// Waits for the phone to say whether Bluetooth is on: iOS doesn't know
  /// for a moment after the app starts, and a scan then finds nothing.
  /// Throws if it's off or not allowed.
  Future<void> _bluetoothOn() async {
    BluetoothAdapterState state;
    try {
      state = await FlutterBluePlus.adapterState
          .where((s) =>
              s != BluetoothAdapterState.unknown &&
              s != BluetoothAdapterState.turningOn)
          .first
          .timeout(const Duration(seconds: 3));
    } on TimeoutException {
      return; // let the scan try
    }
    switch (state) {
      case BluetoothAdapterState.on:
        return;
      case BluetoothAdapterState.unauthorized:
        throw Exception('Seventh may not use Bluetooth: allow it in Settings');
      case BluetoothAdapterState.unavailable:
        throw Exception('This device has no Bluetooth');
      default:
        throw Exception('Bluetooth is off: turn it on');
    }
  }

  /// What to tell the player when a connect fails: an iPhone whose
  /// pairing the pod no longer has (it forgot its paired devices, or made
  /// room for a newer one) refuses the pod until it's forgotten there too.
  static String problem(Object e) {
    final t = '$e';
    if (defaultTargetPlatform == TargetPlatform.iOS &&
        (t.contains('pairing') || t.contains('Encryption'))) {
      return 'This iPhone\'s pairing with the pod is out of date. In '
          'Settings › Bluetooth, tap ⓘ by the pod, Forget This Device, '
          'then connect again.';
    }
    return t.replaceFirst('Exception: ', '');
  }

  /// [scanned] plus pods the phone is connected to already (iOS and macOS,
  /// where the lookup filters by service), which don't advertise to a scan:
  /// iOS reconnects a pod it's paired with as a
  /// keyboard by itself as soon as the pod starts, and older firmware then
  /// stops advertising. Such a pod has no advert (so no serial) and is
  /// shown at full signal: it's connected to this phone, so it's near.
  @visibleForTesting
  static List<ScanResult> withSystemPods(
    List<ScanResult> scanned,
    List<BluetoothDevice> system,
    DateTime now,
  ) => [
    ...scanned,
    for (final d in system)
      if (!scanned.any((r) => r.device.remoteId == d.remoteId))
        ScanResult(
          device: d,
          advertisementData: AdvertisementData(
            advName: d.platformName,
            txPowerLevel: null,
            appearance: null,
            connectable: true,
            manufacturerData: const {},
            serviceData: const {},
            serviceUuids: [_svcUuid],
          ),
          rssi: -50,
          timeStamp: now,
        ),
  ];

  /// Device Information (0x180A): lets the web build read the pod's serial
  /// once the firmware reports one.
  static final _deviceInfoUuid = Guid("180a");

  /// Web Bluetooth has no background scan: startScan opens the browser's
  /// chooser and returns once the user has picked a pod (or closed it). The
  /// filters keep the chooser to SlidePods, and the browser only lets the
  /// page use services named here, so SlidePod's service must be listed
  /// or discoverServices finds nothing. Must run from a tap (the browser
  /// needs a user gesture) on an https page such as seventh.app/app.
  @visibleForTesting
  Future<List<ScanResult>> scanWeb() async {
    if (!await FlutterBluePlus.isSupported) {
      throw Exception('This browser has no Bluetooth: use Chrome or Edge');
    }
    final results = <ScanResult>[];
    final picked = Completer<void>();
    final sub = FlutterBluePlus.onScanResults.listen((r) {
      for (final sr in r) {
        if (!results.any((e) => e.device.remoteId == sr.device.remoteId)) {
          results.add(sr);
        }
      }
      if (results.isNotEmpty && !picked.isCompleted) picked.complete();
    }, onError: (_) {
      // The chooser was closed: nothing is coming.
      if (!picked.isCompleted) picked.complete();
    });
    try {
      await FlutterBluePlus.startScan(
        withServices: [_svcUuid],
        withNames: ['SlidePod'],
        webOptionalServices: [_svcUuid, _deviceInfoUuid],
      );
      // The pick arrives during startScan but reaches onScanResults a moment
      // after it returns (it's buffered); stopping now would drop it.
      await picked.future.timeout(const Duration(seconds: 3), onTimeout: () {});
    } catch (_) {
      // The user closed the chooser: same as finding nothing.
    } finally {
      await FlutterBluePlus.stopScan();
      await sub.cancel();
    }
    return results;
  }

  @override
  Future<void> connectFirst() async {
    final results = await scan();
    if (results.isEmpty) throw Exception('No SlidePod found');
    await connect(results.first.device);
  }

  Future<void> connect(BluetoothDevice device, {Duration? timeout}) {
    _stopped = false;
    return _connect(device, ++_attempt, timeout: timeout);
  }

  Future<void> _connect(BluetoothDevice device, int attempt,
      {Duration? timeout}) async {
    if (attempt != _attempt || _disposed) return;
    _device = device;

    _stateSub?.cancel();
    _stateSub = device.connectionState.listen((state) {
      final isConnected = state == BluetoothConnectionState.connected;
      if (_linked != isConnected) {
        _linked = isConnected;
        // Connected is told once the pod's set up (the end of connect).
        if (!isConnected) {
          _ready = false;
          _connectionController.add(false);
        }
      }
      if (!isConnected) {
        _notifySub?.cancel();
        _notifySub = null;
        if (_keep) _retry();
      }
    });

    _ready = false;
    await device.connect(
      license: License.nonprofit,
      autoConnect: false,
      timeout: timeout ?? const Duration(seconds: 35),
    );
    // Superseded (another pod, a disconnect): not this one's to set up or
    // tell, nor its link to keep (unless it's the same pod, being connected
    // again). What it set up is the newer attempt's to replace.
    Future<void> superseded() async {
      if (_disposed || _stopped || _device?.remoteId != device.remoteId) {
        await device.disconnect();
      }
    }

    try {
      final services = await device.discoverServices();
      await _setUp(services, attempt);
    } on _Superseded {
      await superseded();
      return;
    } catch (_) {
      if (attempt != _attempt || _disposed) {
        await superseded();
        return;
      }
      // Linked, but no readings coming (discovery or the subscription
      // failed): not connected. Let it go; a retry tries it all again.
      _notifySub?.cancel();
      _notifySub = null;
      await device.disconnect();
      rethrow;
    }
    if (attempt != _attempt || _disposed) {
      await superseded();
      return;
    }
    _keep = true;
    _ready = true;
    if (_linked) _connectionController.add(true);
  }

  /// Sets the pod up for [attempt]; throws [_Superseded] once a newer one
  /// (or disposal) took over, before touching anything more.
  Future<void> _setUp(List<BluetoothService> services, int attempt) async {
    void own() {
      if (attempt != _attempt || _disposed) throw const _Superseded();
    }

    own();
    _ledChr = null;
    _nameChr = null;
    _ledLevelChr = null;
    _ledBrightness = null;
    _otaCtrl = null;
    _otaData = null;
    _pod = null;
    for (final svc in services) {
      if (svc.serviceUuid != _svcUuid) continue;
      BluetoothCharacteristic? infoChr, powerChr, buttonChr, keysChr;
      for (final chr in svc.characteristics) {
        if (chr.characteristicUuid == _ledUuid) _ledChr = chr;
        if (chr.characteristicUuid == _nameUuid) _nameChr = chr;
        if (chr.characteristicUuid == _ledLevelUuid) _ledLevelChr = chr;
        if (chr.characteristicUuid == _buttonUuid) buttonChr = chr;
        if (chr.characteristicUuid == _keysUuid) keysChr = chr;
        if (chr.characteristicUuid == _infoUuid) infoChr = chr;
        if (chr.characteristicUuid == _powerUuid) powerChr = chr;
        if (chr.characteristicUuid == _otaCtrlUuid) _otaCtrl = chr;
        if (chr.characteristicUuid == _otaDataUuid) _otaData = chr;
      }
      await _readIdentity(infoChr);
      own();
      await _readLedBrightness();
      own();
      await _watchButton(buttonChr);
      own();
      await _watchKeys(keysChr);
      own();
      await _watchPower(powerChr);
      own();
      // Show which pod this is before the data (and the app's LED colours)
      // starts.
      await blink();
      own();
      for (final chr in svc.characteristics) {
        if (chr.characteristicUuid == _posUuid) {
          // A phone bonded with the pod (its keyboard host too) has its
          // subscription restored as the link's encrypted: writing it on
          // again changes nothing, and the pod (0.6.13) only sends to an app
          // it saw subscribe. Off, then on, it sees.
          // (The phone doesn't know it was restored: always.)
          await chr.setNotifyValue(false);
          await chr.setNotifyValue(true);
          own();
          _notifySub?.cancel();
          _notifySub = chr.onValueReceived.listen((bytes) {
            _dataController.add(SlideData.fromBytes(bytes));
          });
          return;
        }
      }
    }
  }

  Future<void> _readIdentity(BluetoothCharacteristic? infoChr) async {
    final nameChr = _nameChr;
    if (infoChr == null || nameChr == null) return;
    try {
      final name = utf8.decode(await nameChr.read(), allowMalformed: true);
      _pod = PodInfo.fromInfo(await infoChr.read(), name);
    } catch (_) {
      _pod = null; // identity is extra; never fail the connection over it
    }
  }

  Future<void> _watchKeys(BluetoothCharacteristic? chr) async {
    _keysSub?.cancel();
    _keysSub = null;
    _keysChr = chr;
    _keys = null;
    _keysCtl.add(null);
    if (chr == null) return;
    try {
      _keysSub = chr.onValueReceived.listen((b) {
        _keys = PodKeys.fromBytes(b) ?? _keys;
        _keysCtl.add(_keys);
      });
      await chr.setNotifyValue(true);
      _keys = PodKeys.fromBytes(await chr.read());
      _keysCtl.add(_keys);
    } catch (_) {
      _keysChr = null; // extra; never fail the connection over it
    }
  }

  @override
  Future<void> setKeys(PodKeys keys) async {
    final chr = _keysChr;
    if (chr == null || !_linked) {
      throw StateError('This SlidePod needs newer firmware for page turns.');
    }
    await chr.write(keys.toBytes());
    _keys = PodKeys.fromBytes(await chr.read()) ?? keys;
    _keysCtl.add(_keys);
  }

  @override
  Future<void> forgetTablets() async {
    final chr = _keysChr;
    if (chr == null || !_linked) return;
    await chr.write([0xFF]);
  }

  Future<void> _watchButton(BluetoothCharacteristic? chr) async {
    _buttonSub?.cancel();
    _buttonSub = null;
    if (chr == null) return;
    int? lastSeq;
    try {
      _buttonSub = chr.onValueReceived.listen((b) {
        final g = podButtonFromBytes(b);
        if (g == null) return;
        final seq = b.length > 1 ? b[1] : null;
        if (seq != null && seq == lastSeq) return; // the same one again
        lastSeq = seq;
        _buttons.add(g);
      });
      await chr.setNotifyValue(true);
    } catch (_) {
      // Extra; never fail the connection over it.
    }
  }

  Future<void> _readLedBrightness() async {
    final chr = _ledLevelChr;
    if (chr == null) return;
    try {
      final b = await chr.read();
      if (b.isNotEmpty) _ledBrightness = b[0].clamp(1, 100);
    } catch (_) {
      _ledLevelChr = null; // extra; never fail the connection over it
    }
  }

  @override
  int? get ledBrightness =>
      connected && _ledLevelChr != null ? _ledBrightness : null;

  /// The level waiting to go while a write is out: a slider sends faster
  /// than the link, so only the newest level is sent next.
  int? _levelQueued;
  bool _levelSending = false;

  @override
  Future<void> setLedBrightness(int percent) async {
    final chr = _ledLevelChr;
    if (chr == null || !_linked) return;
    _ledBrightness = percent.clamp(1, 100);
    _levelQueued = _ledBrightness;
    if (_levelSending) return;
    _levelSending = true;
    try {
      for (var level = _levelQueued; level != null; level = _levelQueued) {
        _levelQueued = null;
        await chr.write([level], withoutResponse: true);
      }
    } catch (_) {
      // Cosmetic; never let the LED break the data stream.
    } finally {
      _levelSending = false;
    }
  }

  Future<void> _watchPower(BluetoothCharacteristic? chr) async {
    _powerSub?.cancel();
    _powerSub = null;
    _power = null;
    _powerController.add(null);
    if (chr == null) return;
    try {
      _powerSub = chr.onValueReceived.listen((b) {
        _power = PodPower.fromBytes(b);
        _powerController.add(_power);
      });
      await chr.setNotifyValue(true);
      _power = PodPower.fromBytes(await chr.read());
      _powerController.add(_power);
    } catch (_) {
      // The battery is extra; never fail the connection over it.
    }
  }

  @override
  Future<void> rename(String name) async {
    final chr = _nameChr;
    final pod = _pod;
    if (chr == null || pod == null || !_linked) {
      throw StateError('This SlidePod needs newer firmware to be renamed.');
    }
    final problem = podNameProblem(name);
    if (problem != null) throw ArgumentError(problem);
    await chr.write(utf8.encode(name));
    // The pod reads back its name: the old one if it refused the new one.
    final now = utf8.decode(await chr.read(), allowMalformed: true);
    if (now != name) throw ArgumentError('The SlidePod didn\'t take that name.');
    _pod = pod.withName(now);
  }

  @override
  Future<void> blink() => blinkLed(setLed);

  @override
  Future<void> updateFirmware(Uint8List image, FirmwareBuild build,
      {void Function(double)? onProgress}) async {
    final ctrl = _otaCtrl, data = _otaData, device = _device;
    if (device == null || !_linked) {
      throw const OtaException('Connect to the SlidePod first.');
    }
    if (ctrl == null || data == null) {
      throw const OtaException(
          'This SlidePod needs a USB update once before it can update over Bluetooth.');
    }
    await ctrl.setNotifyValue(true);
    // It reboots into the update: the update screen reconnects it.
    _keep = false;
    final attempt = _attempt;
    try {
      await runOta(
        _BleOtaLink(ctrl, data,
            // The browser doesn't say the MTU; 240 fits Chrome's usual 247+.
            kIsWeb ? 240 : (device.mtuNow - 3 - 4).clamp(16, 500)),
        image,
        build,
        onProgress: onProgress,
      );
    } catch (_) {
      // Not updated: it's still the pod they connected, to keep (unless
      // they've disconnected meanwhile).
      if (attempt == _attempt && !_disposed) {
        _keep = true;
        if (!_linked) _retry();
      }
      rethrow;
    }
  }

  @override
  Future<bool> reconnect() async {
    final device = _device;
    if (device == null) return false;
    // The pod takes a few seconds to boot the new firmware.
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(const Duration(seconds: 3));
      try {
        await connect(device);
        return true;
      } catch (_) {
        // Not back yet.
      }
    }
    return false;
  }

  @override
  Future<void> setLed((int, int, int)? rgb) async {
    final chr = _ledChr;
    if (chr == null || !_linked) return;
    final payload = rgb == null ? [0] : [1, rgb.$1, rgb.$2, rgb.$3];
    try {
      await chr.write(payload, withoutResponse: true);
    } catch (_) {
      // Cosmetic; never let the LED break the data stream.
    }
  }

  /// Connects again after the link dropped by itself, until it's back or
  /// the player disconnects: a pod that's rebooting or out of range just
  /// isn't there yet.
  Future<void> _retry() async {
    final device = _device;
    // One retry for each attempt: an older one still sleeping gives up by
    // itself (its attempt's over) and doesn't stand in this one's way.
    final attempt = _attempt;
    if (_retryingFor == attempt || device == null) return;
    _retryingFor = attempt;
    // For this pod, as long as nothing newer has been asked for.
    bool mine() => attempt == _attempt && !_disposed && _keep;
    try {
      for (var k = 1; mine() && !_linked; k++) {
        final wait = Duration(seconds: k);
        await Future<void>.delayed(
            wait < _maxRetryWait ? wait : _maxRetryWait);
        if (!mine() || _linked) break;
        try {
          await _connect(device, attempt,
              timeout: const Duration(seconds: 10));
        } catch (_) {
          // Not there yet.
        }
      }
    } finally {
      if (_retryingFor == attempt) _retryingFor = null;
    }
  }

  @override
  Future<void> disconnect() async {
    _keep = false;
    _attempt++;
    _stopped = true;
    _notifySub?.cancel();
    _notifySub = null;
    await _device?.disconnect();
  }

  @override
  void dispose() {
    _keep = false;
    _attempt++;
    _disposed = true;
    _notifySub?.cancel();
    _stateSub?.cancel();
    _powerSub?.cancel();
    _buttonSub?.cancel();
    _buttons.close();
    _keysSub?.cancel();
    _keysCtl.close();
    _dataController.close();
    _connectionController.close();
    _powerController.close();
  }
}

class _BleOtaLink implements OtaLink {
  final BluetoothCharacteristic ctrl, dataChr;
  @override
  final int chunk;
  _BleOtaLink(this.ctrl, this.dataChr, this.chunk);

  @override
  Future<void> control(List<int> bytes) => ctrl.write(bytes);
  @override
  Future<void> data(List<int> bytes) => dataChr.write(bytes, withoutResponse: true);
  @override
  Stream<List<int>> get events => ctrl.onValueReceived;
}
