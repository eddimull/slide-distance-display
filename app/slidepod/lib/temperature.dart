import 'dart:ui' show Locale;

/// Regions that read the weather in °F: the US and its territories, and a
/// few others.
const _fahrenheitRegions = {
  'US', 'PR', 'GU', 'VI', 'AS', 'MP', 'UM', // US and territories
  'LR', 'BS', 'BZ', 'KY', 'PW', 'FM', 'MH',
};

/// Whether to show °F before the player has chosen: from the phone's region.
bool fahrenheitFor(Locale locale) =>
    _fahrenheitRegions.contains(locale.countryCode?.toUpperCase());

/// [celsius] as the player reads it, e.g. "48.2 °F" (non-breaking space).
String formatTemp(double celsius, {required bool fahrenheit}) => fahrenheit
    ? '${(celsius * 9 / 5 + 32).toStringAsFixed(1)}\u00A0°F'
    : '${celsius.toStringAsFixed(1)}\u00A0°C';

/// Above this the board is hotter than it gets from its own heat (about
/// 48 °C unplugged): 150 °F.
const hotCelsius = (150 - 32) * 5 / 9;

/// Whether [celsius] is above [hotCelsius].
bool isHot(double celsius) => celsius > hotCelsius;
