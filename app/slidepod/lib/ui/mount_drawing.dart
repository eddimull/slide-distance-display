import 'package:flutter/material.dart';

import 'seventh.dart';

/// The slide from the side with the pod fitted: the mouthpiece at the
/// left, the pod under the upper tube against the fixed brace, its beam
/// running to the moving brace. [slide] (0 = 1st, 1 = 7th) moves the outer
/// slide. Drawn in the design's 428 × 250 box.
class MountDrawing extends StatelessWidget {
  final double slide;

  /// Name the braces too (the fitting guide), not only the pod.
  final bool braces;

  const MountDrawing({super.key, this.slide = 0, this.braces = true});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'A trombone slide with the mouthpiece at the left. The SlidePod '
        'sits under the upper tube against the fixed brace, its sensor '
        'facing the moving brace.',
    child: Container(
      decoration: BoxDecoration(
        gradient: const RadialGradient(
          center: Alignment(-0.12, -0.16),
          radius: 0.9,
          colors: [Color(0xFF34454A), Color(0xFF1E282D)],
        ),
        borderRadius: BorderRadius.circular(Seventh.cardRadius),
      ),
      clipBehavior: Clip.antiAlias,
      child: AspectRatio(
        aspectRatio: 428 / 250,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: slide.clamp(0, 1)),
          duration: const Duration(milliseconds: 120),
          builder: (_, s, _) =>
              CustomPaint(painter: _MountPainter(s, braces)),
        ),
      ),
    ),
  );
}

class _MountPainter extends CustomPainter {
  final double slide;
  final bool braces;
  _MountPainter(this.slide, this.braces);

  static const _brass = [
    Color(0xFFA76A31), Color(0xFFFFE6A3), Color(0xFFE0AD60),
    Color(0xFF976029), Color(0xFFEDBE78),
  ];
  static const _brassStops = [0.0, 0.24, 0.5, 0.8, 1.0];
  static const _silver = [
    Color(0xFF748794), Color(0xFFFFFFFF), Color(0xFFCCD7DF),
    Color(0xFF687986), Color(0xFFE3EDF5), Color(0xFF93A6B1),
  ];
  static const _silverStops = [0.0, 0.22, 0.44, 0.7, 0.93, 1.0];

  Paint _across(Rect r, List<Color> c, List<double> s) => Paint()
    ..shader = LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: c, stops: s)
        .createShader(r);

  Paint _along(Rect r) => Paint()
    ..shader = const LinearGradient(
      colors: [Color(0xFFAD783C), Color(0xFFFFE5AC), Color(0xFF976129)],
      stops: [0, 0.36, 1],
    ).createShader(r);

  void _tube(Canvas c, Rect r) =>
      c.drawRect(r, _across(r, _brass, _brassStops));

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 428, size.height / 250);
    canvas.translate(78, 5);

    // Dots on the ground.
    final dot = Paint()..color = const Color(0x2EFFFFFF);
    for (var x = -78.0 + 7; x < 350; x += 14) {
      for (var y = -5.0 + 7; y < 245; y += 14) {
        canvas.drawCircle(Offset(x, y), 0.7, dot);
      }
    }

    // The inner slide (silver), the fixed brace and the outer tubes'
    // fixed ends.
    final inner = Paint()..color = const Color(0xFFA6B5B9);
    canvas.drawRect(const Rect.fromLTWH(0, 54, 380, 14), inner);
    canvas.drawRect(const Rect.fromLTWH(-78, 177, 458, 14), inner);
    const brace = Rect.fromLTWH(55, 61, 11, 122);
    canvas.drawRect(brace, _along(brace));
    _tube(canvas, const Rect.fromLTWH(0, 51, 141, 20));
    _tube(canvas, const Rect.fromLTWH(-78, 174, 219, 20));

    // The mouthpiece.
    final silverR = const Rect.fromLTWH(-67, 38, 72, 46);
    final silver = _across(silverR, _silver, _silverStops);
    final rim = Paint()
      ..color = const Color(0xFF52636E)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6;
    void part(Path p) {
      canvas.drawPath(p, silver);
      canvas.drawPath(p, rim);
    }
    part(Path()
      ..moveTo(-44, 54)
      ..lineTo(3, 56)
      ..lineTo(3, 66)
      ..lineTo(-44, 68)
      ..close());
    part(Path()
      ..moveTo(-62, 40)
      ..quadraticBezierTo(-43, 41, -37, 52)
      ..lineTo(-33, 53)
      ..lineTo(-33, 69)
      ..lineTo(-37, 70)
      ..quadraticBezierTo(-43, 81, -62, 82)
      ..close());
    part(Path()..addRRect(RRect.fromRectAndRadius(
        const Rect.fromLTWH(-67, 38, 9, 46), const Radius.circular(4))));
    part(Path()..addRRect(RRect.fromRectAndRadius(
        const Rect.fromLTWH(-37, 51, 5, 20), const Radius.circular(1))));
    part(Path()..addRRect(RRect.fromRectAndRadius(
        const Rect.fromLTWH(-3, 49, 8, 24), const Radius.circular(1))));

    // The outer slide: its brace at 170 in 1st, 320 in 7th.
    final end = 170 + 150 * slide;
    canvas.save();
    canvas.translate(end - 266, 0);
    const moving = Rect.fromLTWH(266, 60, 12, 123);
    canvas.drawRect(moving, _along(moving));
    _tube(canvas, const Rect.fromLTWH(249, 50, 200, 22));
    _tube(canvas, const Rect.fromLTWH(249, 173, 200, 22));
    canvas.restore();

    // The pod.
    final body = Paint()..color = const Color(0xFF11181E);
    final edge = Paint()
      ..color = const Color(0xFF64757C)
      ..style = PaintingStyle.stroke;
    for (final r in [
      RRect.fromRectAndRadius(
          const Rect.fromLTWH(66, 70, 77, 52), const Radius.circular(9)),
      RRect.fromRectAndRadius(
          const Rect.fromLTWH(81, 45, 44, 35), const Radius.circular(5)),
      RRect.fromRectAndRadius(
          const Rect.fromLTWH(47, 81, 31, 25), const Radius.circular(4)),
    ]) {
      canvas.drawRRect(r, body);
      canvas.drawRRect(r, edge);
    }
    canvas.drawCircle(const Offset(86, 101), 8,
        Paint()..color = const Color(0xFF38444C));
    canvas.drawCircle(const Offset(86, 101), 8,
        Paint()
          ..color = const Color(0xFF78878C)
          ..style = PaintingStyle.stroke);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(138, 88, 7, 18), const Radius.circular(3)),
        Paint()..color = const Color(0xFF95EAD2));

    // The beam, dashed, to the moving brace.
    final beam = Paint()
      ..color = Seventh.mint
      ..strokeWidth = 2;
    for (var x = 146.0; x < end; x += 8) {
      canvas.drawLine(Offset(x, 97), Offset((x + 4).clamp(0, end), 97), beam);
    }

    // Labels.
    final lead = Paint()
      ..color = Seventh.accent
      ..strokeWidth = 1;
    void label(String t, Offset at, {bool gold = false, bool centre = false}) {
      final tp = TextPainter(
        text: TextSpan(
          text: t,
          style: TextStyle(
            fontFamily: Seventh.bodyFont,
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: gold ? Seventh.accent : const Color(0xFFF7F3DF),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas,
          at - Offset(centre ? tp.width / 2 : 0, tp.height * 0.8));
    }

    label('Mouthpiece', const Offset(-68, 116));
    canvas.drawLine(const Offset(-51, 88), const Offset(-51, 99), lead);
    label('Upper tube', const Offset(0, 25));
    canvas.drawLine(const Offset(36, 32), const Offset(36, 50), lead);
    label('SlidePod', const Offset(102, 150), gold: true, centre: true);
    canvas.drawLine(const Offset(102, 125), const Offset(102, 136), lead);
    if (braces) {
      label('Fixed brace', const Offset(15, 222));
      canvas.drawLine(const Offset(60, 207), const Offset(60, 141), lead);
      label('Moving brace', Offset((end - 48).clamp(110, 230), 222));
      canvas.drawLine(
          Offset(end + 6, 207), Offset(end + 6, 142), lead);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MountPainter old) =>
      old.slide != slide || old.braces != braces;
}
