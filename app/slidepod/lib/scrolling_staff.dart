import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'staff_note.dart';
import 'ui/seventh.dart';

/// A note or a rest on a [ScrollingStaff], from beat [start] for [beats].
class StaffEvent {
  /// The note; null: a rest.
  final int? midi;
  final double start, beats;

  /// Slurred into the next note (drawn as an arc to it).
  final bool slurToNext;

  const StaffEvent.note(
    int this.midi,
    this.start,
    this.beats, {
    this.slurToNext = false,
  });
  const StaffEvent.rest(this.start, this.beats)
    : midi = null,
      slurToNext = false;

  double get end => start + beats;
}

/// The music scrolling past a fixed playhead, in 4/4: the clef and time
/// signature stay put at the left, and [beat] is under the playhead. Notes
/// longer than what's left of their bar are tied over the barline (8 counts:
/// two tied whole notes). Drawn from paths, as [StaffNote].
class ScrollingStaff extends StatelessWidget {
  final List<StaffEvent> events;
  final double beat;
  final Clef clef;
  final int beatsPerBar;

  /// Gap between staff lines.
  final double space;

  /// Horizontal room per beat, in spaces.
  final double beatWidth;

  /// What the staff reaches (sized to every note, so it doesn't jump).
  final StaffRange? range;

  const ScrollingStaff({
    super.key,
    required this.events,
    required this.beat,
    this.clef = Clef.bass,
    this.beatsPerBar = 4,
    this.space = 12,
    this.beatWidth = 1.35,
    this.range,
  });

  StaffRange get _range =>
      range ??
      StaffRange.of(
        [
          for (final e in events)
            if (e.midi != null) e.midi!,
        ],
        [clef],
      );

  @override
  Widget build(BuildContext context) {
    final r = _range;
    // Whole notes have no stems: a little less above and below.
    return Semantics(
      label: '${clef.label}, $beatsPerBar/4',
      child: SizedBox(
        height: r.height(space),
        child: CustomPaint(
          size: Size.infinite,
          painter: _ScrollPainter(this, r),
        ),
      ),
    );
  }
}

/// A note's parts as drawn: [beats] long from [start], tied to the next.
typedef _Piece = ({double start, double beats, bool tied});

class _ScrollPainter extends CustomPainter {
  final ScrollingStaff st;
  final StaffRange range;
  _ScrollPainter(this.st, this.range);

  double get s => st.space;

  /// Split [e] at barlines into notated values (whole, half, quarter…).
  List<_Piece> _pieces(StaffEvent e) {
    final out = <_Piece>[];
    var at = e.start;
    final bar = st.beatsPerBar.toDouble();
    while (at < e.end - 1e-6) {
      final toBar = bar - (at % bar);
      final len = math.min(toBar, e.end - at);
      at += len;
      out.add((start: at - len, beats: len, tied: at < e.end - 1e-6));
    }
    return out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    double yOf(num o) => s * 0.3 + (range.top - o) * s / 2;
    final ink = Paint()..color = Seventh.text;
    final lineP = Paint()
      ..color = Seventh.muted
      ..strokeWidth = math.max(1, s / 8);

    // The fixed head: clef and time signature.
    final head = s * 6;
    final playX = head + s * 5;
    final perBeat = s * st.beatWidth * 2;
    double xOf(double b) => playX + (b - st.beat) * perBeat;

    for (var o = 0; o <= 8; o += 2) {
      canvas.drawLine(Offset(0, yOf(o)), Offset(w, yOf(o)), lineP);
    }

    // The music, clipped to the right of the head.
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(head, 0, w, size.height));
    final firstBar = (st.beat - (playX - head) / perBeat) ~/ st.beatsPerBar;
    final lastBar = (st.beat + (w - playX) / perBeat) ~/ st.beatsPerBar + 1;
    for (var b = math.max(1, firstBar); b <= lastBar; b++) {
      final x = xOf(b * st.beatsPerBar.toDouble());
      canvas.drawLine(Offset(x, yOf(8)), Offset(x, yOf(0)), lineP);
    }
    final visible = Rect.fromLTRB(head - s * 4, 0, w + s * 4, size.height);
    for (final (i, e) in st.events.indexed) {
      if (xOf(e.end) < visible.left || xOf(e.start) > visible.right) continue;
      if (e.midi == null) {
        for (final p in _pieces(e)) {
          _rest(canvas, p, xOf, yOf, ink);
        }
        continue;
      }
      final pieces = _pieces(e);
      Offset? last;
      for (final p in pieces) {
        final x = xOf(p.start) + s * 1.4;
        final o = st.clef.offset(e.midi!);
        _note(
          canvas,
          e.midi!,
          o,
          p.beats,
          x,
          yOf,
          ink,
          lineP,
          flat: p == pieces.first,
        );
        final at = Offset(x, yOf(o));
        if (last != null) _arc(canvas, last, at, above: o < 4);
        last = at;
      }
      if (e.slurToNext && i + 1 < st.events.length) {
        final n = st.events[i + 1];
        if (n.midi != null) {
          final o2 = st.clef.offset(n.midi!);
          _arc(
            canvas,
            last!,
            Offset(xOf(n.start) + s * 1.4, yOf(o2)),
            above: true,
            lift: s * 1.4,
          );
        }
      }
    }
    canvas.restore();

    // The head drawn over anything scrolled under it.
    canvas.drawRect(
      Rect.fromLTRB(0, 0, head, size.height),
      Paint()..color = Seventh.ground,
    );
    for (var o = 0; o <= 8; o += 2) {
      canvas.drawLine(Offset(0, yOf(o)), Offset(head, yOf(o)), lineP);
    }
    canvas.drawPath(
      StaffRange.glyph(st.clef).at(s * 0.3, yOf(st.clef.clefLine), s),
      ink,
    );
    _timeSig(canvas, s * 4.1, yOf);

    // The playhead.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(playX, size.height / 2),
          width: 3,
          height: size.height - 4,
        ),
        const Radius.circular(2),
      ),
      Paint()..color = Seventh.accent,
    );
  }

  void _timeSig(Canvas canvas, double x, double Function(num) yOf) {
    for (final (n, o) in [(st.beatsPerBar, 6), (4, 2)]) {
      final tp = TextPainter(
        text: TextSpan(
          text: '$n',
          style: TextStyle(
            fontFamily: Seventh.titleFont,
            fontSize: s * 2.3,
            height: 1,
            fontWeight: FontWeight.w700,
            color: Seventh.text,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, yOf(o) - tp.height / 2));
    }
  }

  void _note(
    Canvas canvas,
    int midi,
    int o,
    double beats,
    double x,
    double Function(num) yOf,
    Paint ink,
    Paint lineP, {
    required bool flat,
  }) {
    final y = yOf(o);
    final ledger = Paint()
      ..color = Seventh.muted
      ..strokeWidth = math.max(1.2, s / 8);
    for (final l in st.clef.ledgers(midi)) {
      canvas.drawLine(
        Offset(x - s * 1.05, yOf(l)),
        Offset(x + s * 1.05, yOf(l)),
        ledger,
      );
    }
    final open = beats >= 2 - 1e-6;
    final whole = beats >= 4 - 1e-6;
    canvas.save();
    canvas.translate(x, y);
    if (whole) {
      // A whole note: a wide ring, thick at the sides.
      final outer = Rect.fromCenter(
        center: Offset.zero,
        width: s * 1.7,
        height: s * 1.0,
      );
      final inner = Path()
        ..addOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: s * 0.75,
            height: s * 0.82,
          ),
        );
      canvas.rotate(-0.2);
      canvas.drawPath(
        Path.combine(PathOperation.difference, Path()..addOval(outer), inner),
        ink,
      );
    } else {
      canvas.rotate(-0.35);
      final r = Rect.fromCenter(
        center: Offset.zero,
        width: s * 1.32,
        height: s * 0.92,
      );
      if (open) {
        canvas.drawPath(
          Path.combine(
            PathOperation.difference,
            Path()..addOval(r),
            Path()..addOval(
              Rect.fromCenter(
                center: Offset.zero,
                width: s * 1.05,
                height: s * 0.45,
              ),
            ),
          ),
          ink,
        );
      } else {
        canvas.drawOval(r, ink);
      }
    }
    canvas.restore();
    if (!whole) {
      final stem = Paint()
        ..color = Seventh.text
        ..strokeWidth = math.max(1.4, s / 7);
      final end = yOf(StaffRange.stemEnd(o));
      final sx = o >= 4 ? x - s * 0.6 : x + s * 0.6;
      canvas.drawLine(
        Offset(sx, y + (o >= 4 ? s * 0.15 : -s * 0.15)),
        Offset(sx, end),
        stem,
      );
    }
    if (flat && Clef.isFlat(midi)) {
      final fx = x - s * 1.95;
      canvas.drawPath(
        Path()
          ..moveTo(fx, y - s * 1.9)
          ..lineTo(fx, y + s * 0.55)
          ..cubicTo(
            fx + s * 0.85,
            y + s * 0.1,
            fx + s * 0.95,
            y - s * 0.55,
            fx + s * 0.35,
            y - s * 0.55,
          )
          ..cubicTo(
            fx + s * 0.15,
            y - s * 0.55,
            fx,
            y - s * 0.35,
            fx,
            y - s * 0.15,
          ),
        Paint()
          ..color = Seventh.text
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.4, s / 7)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  /// A tie or slur from [a] to [b], [above] or below the heads.
  void _arc(
    Canvas canvas,
    Offset a,
    Offset b, {
    required bool above,
    double? lift,
  }) {
    final d = above ? -1.0 : 1.0;
    final l = lift ?? s * 0.9;
    final p0 = a + Offset(s * 0.5, d * s * 0.7);
    final p1 = b + Offset(-s * 0.5, d * s * 0.7);
    final c = Offset((p0.dx + p1.dx) / 2, math.min(p0.dy, p1.dy) + d * l);
    if (!above) {
      // Below: the control under the lower end.
      final cy = math.max(p0.dy, p1.dy) + l;
      canvas.drawPath(
        Path()
          ..moveTo(p0.dx, p0.dy)
          ..quadraticBezierTo(c.dx, cy, p1.dx, p1.dy),
        Paint()
          ..color = Seventh.text
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.4, s / 7)
          ..strokeCap = StrokeCap.round,
      );
      return;
    }
    canvas.drawPath(
      Path()
        ..moveTo(p0.dx, p0.dy)
        ..quadraticBezierTo(c.dx, c.dy, p1.dx, p1.dy),
      Paint()
        ..color = Seventh.text
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.4, s / 7)
        ..strokeCap = StrokeCap.round,
    );
  }

  /// A whole rest hangs from the 4th line mid-bar; a half rest sits on the
  /// middle line.
  void _rest(
    Canvas canvas,
    _Piece p,
    double Function(double) xOf,
    double Function(num) yOf,
    Paint ink,
  ) {
    final whole = p.beats >= 4 - 1e-6;
    final x = whole ? xOf(p.start + p.beats / 2) : xOf(p.start) + s * 1.4;
    final r = whole
        ? Rect.fromLTWH(x - s * 0.65, yOf(6), s * 1.3, s * 0.5)
        : Rect.fromLTWH(x - s * 0.65, yOf(4) - s * 0.5, s * 1.3, s * 0.5);
    canvas.drawRect(r, ink);
  }

  @override
  bool shouldRepaint(_ScrollPainter old) =>
      old.st.beat != st.beat ||
      old.st.events != st.events ||
      old.st.space != st.space ||
      old.st.clef != st.clef;
}
