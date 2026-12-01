import 'package:flutter/material.dart';

import 'ui/seventh.dart';

/// Where the button is on the player's pod, drawn to scale from the
/// boards: rev 0.1's BOOT button (next to RESET, which only restarts it),
/// and rev 0.3's side button, pressed through a pin in the pod's bell-side
/// wall. Null for boards with no picture (or no button).
Widget? podButtonDiagram(int? hardware, {bool pressed = false}) =>
    switch (hardware) {
      1 => PodButtonDiagram._(_rev1, pressed: pressed),
      3 => PodButtonDiagram._(_rev3, pressed: pressed),
      _ => null,
    };

class PodButtonDiagram extends StatelessWidget {
  final _Drawing _drawing;
  final bool pressed;
  const PodButtonDiagram._(this._drawing, {this.pressed = false});

  @override
  Widget build(BuildContext context) => Semantics(
        label: _drawing.caption,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          decoration: BoxDecoration(
              color: Seventh.card,
              borderRadius: BorderRadius.circular(Seventh.cardRadius)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 230,
                child: CustomPaint(painter: _Painter(_drawing, pressed)),
              ),
              const SizedBox(height: 10),
              Text(_drawing.caption, style: Seventh.small, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
}

/// A part, in mm on the drawing (x right, y down).
class _Part {
  final Rect r;
  final String? label;
  final bool button, dim;
  final double radius;
  const _Part(this.r, {this.label, this.button = false, this.dim = false, this.radius = 0.4});
}

class _Label {
  final Offset at; // the part's edge the leader starts from (mm)
  final String text;
  final bool left; // text to the left of the drawing
  final bool accent;
  const _Label(this.at, this.text, {required this.left, this.accent = false});
}

class _Drawing {
  final Size size; // mm
  final double corner;
  final List<_Part> parts;
  final List<_Label> labels;
  final List<(Offset, String)> notes; // small text on the drawing (mm)
  final String caption;
  const _Drawing(this.size, this.corner, this.parts, this.labels, this.notes, this.caption);
}

Rect _c(double x, double y, double w, double h) =>
    Rect.fromCenter(center: Offset(x, y), width: w, height: h);

// rev 0.1: 30 × 50 mm, parts from hardware/slidepod.kicad_pcb before the
// rev 0.2 respin (89b28e4^), origin at the board's top-left corner.
final _rev1 = _Drawing(
  const Size(30, 50),
  1.0,
  [
    _Part(_c(15, 10.95, 15.4, 20.5), label: 'ESP32', dim: true),
    _Part(_c(13, 25.6, 0.8, 1.6), dim: true),
    _Part(_c(15, 25.6, 0.8, 1.6), dim: true),
    _Part(_c(17, 25.6, 0.8, 1.6), dim: true),
    _Part(_c(15, 30.5, 4.4, 2.4), dim: true),
    _Part(_c(25, 36, 4.5, 6), dim: true),
    _Part(_c(4.4, 25.6, 5.1, 5.1), dim: true, radius: 0.6),
    _Part(_c(25.6, 25.6, 5.1, 5.1), button: true, radius: 0.6),
    _Part(const Rect.fromLTRB(-1.2, 30.1, 6.5, 39.1), dim: true, radius: 1.2),
    _Part(const Rect.fromLTRB(26.9, 42, 31.4, 48.6), dim: true, radius: 0.4),
  ],
  [
    const _Label(Offset(1.85, 25.6), 'RESET\nrestarts it', left: true),
    const _Label(Offset(-1.2, 34.6), 'USB-C', left: true),
    const _Label(Offset(28.15, 25.6), 'BOOT\nyour button', left: false, accent: true),
    const _Label(Offset(31.4, 45.3), 'Power\nswitch', left: false),
  ],
  [(const Offset(15, 27.6), 'LEDs')],
  'Rev 0.1: BOOT is the button, right of the lights. RESET, on the '
  'left, restarts the pod and can\'t be given an action.',
);

// rev 0.3: the pod seen from above, the slide running up the page toward
// the crossbar (where the sensor faces). The bell side (the player's left)
// is on the left. From hardware/mount/slidepod_mount_rev03f.py: about
// 28 × 45 mm, the button pin 8 mm from the brace end, the USB-C opposite.
final _rev3 = _Drawing(
  const Size(28, 45),
  4.0,
  [
    _Part(_c(14, 2.2, 9, 2.4), dim: true),
    // The pin through the +X wall: 3 mm wide, 0.8 mm proud.
    _Part(const Rect.fromLTRB(-1.4, 35.45, 0.6, 38.45), button: true, radius: 0.5),
    // The USB-C, in its notch on the -X side.
    _Part(const Rect.fromLTRB(26.2, 31.6, 28.6, 40.4), dim: true, radius: 0.8),
  ],
  [
    const _Label(Offset(-1.4, 36.95), 'Button\nbell side', left: true, accent: true),
    const _Label(Offset(28.6, 36), 'USB-C', left: false),
  ],
  [
    (const Offset(14, 6.2), 'sensor, toward\nthe crossbar'),
    (const Offset(14, 42.5), 'brace end'),
  ],
  'Rev 0.3: the button is on the bell side of the pod, near the brace. '
  'The USB-C is on the other side.',
);

class _Painter extends CustomPainter {
  final _Drawing d;
  final bool pressed;
  _Painter(this.d, this.pressed);

  static const _labelW = 84.0;

  @override
  void paint(Canvas canvas, Size size) {
    // Room for labels either side; the board scaled to fit the middle.
    final avail = Size(size.width - 2 * _labelW, size.height);
    final s = [avail.width / (d.size.width + 3), avail.height / (d.size.height + 1)]
        .reduce((a, b) => a < b ? a : b);
    final origin = Offset((size.width - d.size.width * s) / 2,
        (size.height - d.size.height * s) / 2);
    Offset p(Offset mm) => origin + mm * s;
    Rect r(Rect mm) => Rect.fromPoints(p(mm.topLeft), p(mm.bottomRight));

    final board = RRect.fromRectAndRadius(
        r(Offset.zero & d.size), Radius.circular(d.corner * s));
    canvas.drawRRect(board, Paint()..color = Seventh.raised);
    canvas.drawRRect(
        board,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Seventh.line);

    final glow = pressed ? Seventh.inTune : Seventh.accent;
    for (final part in d.parts) {
      final rr = RRect.fromRectAndRadius(r(part.r), Radius.circular(part.radius * s));
      if (part.button) {
        canvas.drawRRect(rr.inflate(4), Paint()..color = glow.withValues(alpha: 0.22));
        canvas.drawRRect(rr, Paint()..color = glow);
      } else {
        canvas.drawRRect(rr, Paint()..color = Seventh.line);
        canvas.drawRRect(
            rr,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1
              ..color = Seventh.faint);
      }
      if (part.label case final l?) {
        _text(canvas, l, r(part.r).center, Seventh.muted, 11, center: true);
      }
    }
    for (final (at, text) in d.notes) {
      _text(canvas, text, p(at), Seventh.faint, 10, center: true);
    }

    for (final l in d.labels) {
      final from = p(l.at);
      final x = l.left ? _labelW - 6 : size.width - _labelW + 6;
      final color = l.accent ? glow : Seventh.muted;
      canvas.drawLine(
          from,
          Offset(x, from.dy),
          Paint()
            ..color = color.withValues(alpha: l.accent ? 0.9 : 0.5)
            ..strokeWidth = 1);
      _text(canvas, l.text, Offset(x + (l.left ? -4 : 4), from.dy), color, 12,
          alignRight: l.left, bold: l.accent);
    }
  }

  void _text(Canvas canvas, String text, Offset at, Color color, double size,
      {bool center = false, bool alignRight = false, bool bold = false}) {
    final tp = TextPainter(
      text: TextSpan(
          text: text,
          style: TextStyle(
              fontFamily: Seventh.bodyFont,
              color: color,
              fontSize: size,
              height: 1.2,
              fontWeight: bold ? FontWeight.w600 : FontWeight.w400)),
      textAlign: center
          ? TextAlign.center
          : alignRight
              ? TextAlign.right
              : TextAlign.left,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: center ? 200 : _labelW - 10);
    final dx = center
        ? at.dx - tp.width / 2
        : alignRight
            ? at.dx - tp.width
            : at.dx;
    tp.paint(canvas, Offset(dx, at.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(_Painter old) => old.d != d || old.pressed != pressed;
}
