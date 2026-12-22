import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'seventh.dart';

/// The one cents meter (Live, games, Review): a −50…+50 ¢ track with the
/// close (±25) and in-tune (±10) bands, and a marker in the tuning colour.
/// [cents] null: no note, no marker.
///
/// [band]: where the readings have been lately ([CentsBand]), drawn behind
/// the marker as a faint bar from lowest to highest in the tuning colour of
/// their average, with a tick at the average. The marker never waits for
/// it; it's what makes a held note readable.
///
/// [ticks]: the Tuner's look, as the prototype draws it: a tick every
/// 2.5 ¢ (longer every 12.5), the centre's in mint over a mint wash for
/// ±10 ¢, and a tall needle.
class CentsMeter extends StatelessWidget {
  final double? cents;
  final ({double lo, double hi, double mid})? band;
  final bool labels;
  final bool ticks;
  const CentsMeter(
      {super.key,
      required this.cents,
      this.band,
      this.labels = true,
      this.ticks = false});

  @override
  Widget build(BuildContext context) {
    final c = cents;
    return Semantics(
      label: c == null ? 'No note' : '${signedCents(c)}, ${tuningWord(c)}',
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: ticks ? 44 : 18,
            width: double.infinity,
            child: CustomPaint(
                painter: ticks
                    ? _TickPainter(c, c == null ? null : band)
                    : _MeterPainter(c, c == null ? null : band)),
          ),
          if (labels) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('−50¢', style: Seventh.mono.copyWith(fontSize: 11, color: Seventh.muted)),
                Text('0', style: Seventh.mono.copyWith(fontSize: 11, color: Seventh.muted)),
                Text('+50¢', style: Seventh.mono.copyWith(fontSize: 11, color: Seventh.muted)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _MeterPainter extends CustomPainter {
  final double? cents;
  final ({double lo, double hi, double mid})? band;
  _MeterPainter(this.cents, this.band);

  @override
  void paint(Canvas canvas, Size size) {
    const trackH = 10.0;
    final top = (size.height - trackH) / 2;
    final w = size.width;
    double x(double c) => w / 2 + (c.clamp(-50, 50) / 50) * (w / 2);
    final r = const Radius.circular(trackH / 2);
    canvas.drawRRect(RRect.fromLTRBR(0, top, w, top + trackH, r),
        Paint()..color = Seventh.raised);
    canvas.drawRRect(RRect.fromLTRBR(x(-25), top, x(25), top + trackH, r),
        Paint()..color = const Color(0xFF2B2A24));
    canvas.drawRect(Rect.fromLTRB(x(-10), top, x(10), top + trackH),
        Paint()..color = Seventh.inTuneBg);
    final b = band;
    if (b != null) {
      final colour = Seventh.cents(b.mid);
      // At least the marker's width, so a dead-steady note still shows it.
      final mid = x(b.mid);
      final lo = math.min(x(b.lo), mid - 3), hi = math.max(x(b.hi), mid + 3);
      canvas.drawRRect(
          RRect.fromLTRBR(lo, top - 2, hi, top + trackH + 2, const Radius.circular(3)),
          Paint()..color = colour.withValues(alpha: 0.3));
      canvas.drawRect(Rect.fromLTRB(mid - 1, top - 2, mid + 1, top + trackH + 2),
          Paint()..color = colour.withValues(alpha: 0.75));
    }
    final c = cents;
    if (c != null) {
      final m = x(c);
      canvas.drawRRect(
          RRect.fromLTRBR(m - 2, 0, m + 2, size.height, const Radius.circular(2)),
          Paint()..color = Seventh.cents(c));
    }
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.cents != cents || old.band != band;
}

/// "+4¢", "−18¢" (with a real minus).
String signedCents(double c) {
  final n = c.round();
  return n > 0 ? '+$n¢' : n < 0 ? '−${-n}¢' : '0¢';
}

/// "in tune", "close", "off".
String tuningWord(double c) {
  final a = c.abs();
  return a < 10
      ? 'in tune'
      : a < 25
          ? 'close'
          : 'off';
}

class _TickPainter extends CustomPainter {
  final double? cents;
  final ({double lo, double hi, double mid})? band;
  _TickPainter(this.cents, this.band);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // Ticks inset so the needle's cap stays on the canvas at ±50.
    const inset = 4.0;
    double x(double c) => inset + (c.clamp(-50, 50) + 50) / 100 * (w - 2 * inset);
    final base = h - 6;

    // The centre: a soft mint wash over ±10 ¢.
    canvas.drawRRect(
        RRect.fromLTRBR(x(-10), 2, x(10), base + 2, const Radius.circular(6)),
        Paint()..color = Seventh.mint.withValues(alpha: 0.15));

    // The trail: where the last 150 ms have been, full height in the
    // tuning colour of their average, so a held note reads steady though
    // the needle flickers. Its average gets a line of its own (drawn over
    // the ticks, below).
    final b = band;
    if (b != null) {
      final colour = Seventh.cents(b.mid);
      final mid = x(b.mid);
      final lo = math.min(x(b.lo), mid - 4), hi = math.max(x(b.hi), mid + 4);
      canvas.drawRRect(
          RRect.fromLTRBR(lo, 2, hi, base + 2, const Radius.circular(4)),
          Paint()..color = colour.withValues(alpha: 0.32));
    }

    for (var i = 0; i <= 40; i++) {
      final cx = x(-50 + i * 2.5);
      final long = i % 5 == 0;
      canvas.drawLine(
          Offset(cx, base),
          Offset(cx, base - (long ? h * 0.55 : h * 0.24)),
          Paint()
            ..color = i == 20 ? Seventh.mint : const Color(0xFF82949A)
            ..strokeWidth = i == 20 ? 2 : 1);
    }

    if (b != null) {
      final mid = x(b.mid);
      canvas.drawLine(
          Offset(mid, 2),
          Offset(mid, base + 2),
          Paint()
            ..color = Seventh.cents(b.mid).withValues(alpha: 0.85)
            ..strokeWidth = 2);
    }

    // The needle: each reading as it comes (it never waits for the trail).
    final c = cents;
    if (c != null) {
      final m = x(c);
      canvas.drawLine(
          Offset(m, 1),
          Offset(m, base + 4),
          Paint()
            ..color = Seventh.cents(c)
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round);
    }
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.cents != cents || old.band != band;
}
