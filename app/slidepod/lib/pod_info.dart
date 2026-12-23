import 'dart:convert';

/// Who a SlidePod is: its serial (the chip's factory MAC, 12 hex digits),
/// its name, and its firmware. Firmware before 0.3 reports none of this.
class PodInfo {
  final String serial;
  final String name;
  final String? firmware;
  final int? hardware;

  /// Takes firmware updates over Bluetooth (0.5 and up).
  final bool ota;

  /// How many buttons the app can give actions to (0.5.6 and up; rev 0.2
  /// boards have none).
  final int buttons;

  /// Hears the notes itself (0.6.0 and up on rev 0.2+ boards: an
  /// accelerometer on the slide tube). Then pitch comes from the pod and
  /// the phone's mic isn't needed for it.
  final bool pitch;

  /// The distance sensor it found at boot ("VL53L1X", "VL53L4CD"; 0.6.6
  /// and up), for tracing a round back to the hardware.
  final String? sensor;
  const PodInfo({
    required this.serial,
    required this.name,
    this.firmware,
    this.hardware,
    this.ota = false,
    this.buttons = 0,
    this.pitch = false,
    this.sensor,
  });

  /// The last 4 digits of the serial: what a new pod's name ends in, and
  /// how the app tells pods with the same name apart.
  String get code => shortCode(serial);

  PodInfo withName(String name) => PodInfo(
    serial: serial,
    name: name,
    firmware: firmware,
    hardware: hardware,
    ota: ota,
    buttons: buttons,
    pitch: pitch,
    sensor: sensor,
  );

  /// From the pod's info characteristic, e.g.
  /// `{"serial":"7CDFA1E23F2A","fw":"0.3.0","hw":2,"tof":"VL53L4CD"}`, and
  /// its name.
  /// Sends how hard the tube vibrates with each reading (0.6.8 and up),
  /// which Long Tones needs to score the volume.
  bool get level => firmwareAtLeast(firmware, '0.6.8');

  /// Sends which way is down (0.6.9 and up, with an accelerometer): Target
  /// Practice sees the horn lowered and raised between shots by it.
  bool get tilt => pitch && firmwareAtLeast(firmware, '0.6.9');

  /// The pod's a Bluetooth keyboard only while a gesture has a page-turn
  /// key, and restarts to become one or stop (0.6.14+): an iPhone pairs
  /// with any keyboard and hides its on-screen one.
  bool get keyboardOnlyWithKeys => firmwareAtLeast(firmware, '0.6.14');

  static PodInfo? fromInfo(List<int> info, String name) {
    try {
      final m = jsonDecode(utf8.decode(info)) as Map<String, dynamic>;
      final serial = m['serial'];
      if (serial is! String || !validSerial(serial)) return null;
      return PodInfo(
        serial: serial.toUpperCase(),
        name: name,
        firmware: m['fw'] as String?,
        hardware: (m['hw'] as num?)?.toInt(),
        ota: m['ota'] == 1,
        buttons: (m['btn'] as num?)?.toInt() ?? 0,
        pitch: m['pitch'] == 1,
        sensor: m['tof'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

/// The company ID the pod's manufacturer data is sent under (0xFFFF, the
/// Bluetooth SIG's "no company" ID for testing).
const podCompanyId = 0xFFFF;

extension PodInfoApi on PodInfo {
  /// What the server records of the pod: in the registry, and with each
  /// round played with it.
  Map<String, Object?> toApi() => {
        'serial': serial,
        'firmware': ?firmware,
        'hardware': ?hardware,
        'sensor': ?sensor,
      };
}

/// Longest pod name, in UTF-8 bytes (the firmware's limit).
const podNameMaxBytes = 20;

bool validSerial(String s) => RegExp(r'^[0-9A-Fa-f]{12}$').hasMatch(s);

String shortCode(String serial) => serial.length >= 4
    ? serial.substring(serial.length - 4).toUpperCase()
    : serial;

/// The serial a pod advertises in its manufacturer data (6 bytes, in the
/// order they're written), or null for older firmware.
String? serialFromAdvert(Map<int, List<int>> manufacturerData) {
  final b = manufacturerData[podCompanyId];
  if (b == null || b.length != 6) return null;
  return [
    for (final x in b) x.toRadixString(16).padLeft(2, '0'),
  ].join().toUpperCase();
}

/// Why [name] can't be a pod's name, or null if it can. The pod applies the
/// same rule (1–20 bytes of UTF-8, no control characters, not blank).
String? podNameProblem(String name) {
  if (name.trim().isEmpty) return 'Give it a name.';
  if (utf8.encode(name).length > podNameMaxBytes) {
    return 'That name is too long.';
  }
  if (name.runes.any((r) => r < 0x20 || r == 0x7F)) {
    return 'That name has characters a SlidePod can\'t show.';
  }
  return null;
}

/// The pod's battery, from firmware 0.4: [percent] is 0–100, or null when
/// it can't tell (no battery fitted). On USB power ([usb]) it's charging and
/// [percent] is the pod's estimate (0.4.1 and up; 0.4.0 just reads high),
/// until [charged].
class PodPower {
  final int? percent;
  final bool usb;
  final bool charged;
  final int millivolts;

  /// The board's temperature (°C) from the pod's accelerometer, firmware
  /// 0.6.7 and up; null when it doesn't say. It's inside the pod's case on
  /// the slide, so it follows the room, the hand and the horn slowly: a
  /// factor to log next to the pitch drift, not the horn's temperature.
  final double? tempC;
  const PodPower(
      {required this.percent,
      required this.usb,
      this.charged = false,
      required this.millivolts,
      this.tempC});

  /// From the power characteristic: percent (0xFF = unknown), flags (bit 0:
  /// USB), mV (u16 LE), then (0.6.7) temperature in 0.01 °C (i16 LE,
  /// −32768 = unknown).
  static PodPower? fromBytes(List<int> b) {
    if (b.length < 4) return null;
    double? temp;
    if (b.length >= 6) {
      final raw = (b[4] | (b[5] << 8)).toSigned(16);
      if (raw != -32768) temp = raw / 100;
    }
    return PodPower(
      percent: b[0] <= 100 ? b[0] : null,
      usb: b[1] & 1 == 1,
      charged: b[1] & 3 == 3,
      millivolts: b[2] | (b[3] << 8),
      tempC: temp,
    );
  }

  /// Worth warning about: under 15 %, and not charging.
  bool get low => !usb && percent != null && percent! < 15;

  /// As the app shows it: "72 %", "Charging, 64 %", "Charged", or "–"
  /// when unknown.
  String get label => usb
      ? charged
          ? 'Charged'
          : percent == null
              ? 'Charging'
              : 'Charging, $percent\u00A0%'
      : percent == null
          ? '–'
          : '$percent\u00A0%';
}

/// Whether firmware [fw] ("0.6.8") is [min] or later; null: unknown, no.
bool firmwareAtLeast(String? fw, String min) {
  if (fw == null) return false;
  List<int> parts(String v) =>
      [for (final p in v.split('.')) int.tryParse(p.split(RegExp('[^0-9]')).first) ?? 0];
  final a = parts(fw), b = parts(min);
  for (var i = 0; i < b.length; i++) {
    final x = i < a.length ? a[i] : 0;
    if (x != b[i]) return x > b[i];
  }
  return true;
}
