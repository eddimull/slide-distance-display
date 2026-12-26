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

  /// What it's drawn on: the fixed clef area covers the music scrolling
  /// under it in this colour.
  final Color background;

  /// Upright lines across the staff at their beats, over the notes (where
  /// a note landed, say).
  final List<({double beat, Color color})> marks;

  /// Text under the staff, centred on its beat.
  final List<({double beat, String text, Color color})> labels;

  /// The playhead drawn at [beat]; off for music that holds still.
  final bool playhead;

  const ScrollingStaff({
    super.key,
    required this.events,
    required this.beat,
    this.clef = Clef.bass,
    this.beatsPerBar = 4,
    this.space = 12,
    this.beatWidth = 1.35,
    this.range,
    this.background = Seventh.ground,
    this.marks = const [],
    this.labels = const [],
    this.playhead = true,
  });

  /// Room under the staff for [labels].
  static const labelHeight = 16.0;

  /// How [e] is notated: its parts (start, beats, tied on) after splitting
  /// at barlines into values that can be drawn.
  @visibleForTesting
  List<({double start, double beats, bool tied})> piecesOf(StaffEvent e) =>
      _ScrollPainter(this, _range)._pieces(e,
          e.midi == null ? _ScrollPainter._restValues : _ScrollPainter._noteValues);

  /// The accidental each note event is drawn with ('flat', 'natural' or
  /// 'none'), by index.
  @visibleForTesting
  Map<int, String> accidentals() => _ScrollPainter(this, _range)
      ._accidentals()
      .map((i, a) => MapEntry(i, a.name));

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
        height: r.height(space) + (labels.isEmpty ? 0 : labelHeight),
        child: CustomPaint(
          size: Size.infinite,
          painter: _ScrollPainter(this, r),
        ),
      ),
    );
  }
}

/// A note's or rest's parts as drawn: [beats] long from [start], tied to
/// the next part.
typedef _Piece = ({double start, double beats, bool tied});

/// The accidental a note is drawn with.
enum _Acc { none, flat, natural }

class _ScrollPainter extends CustomPainter {
  final ScrollingStaff st;
  final StaffRange range;
  _ScrollPainter(this.st, this.range);

  double get s => st.space;

  /// Note values that can be drawn, longest first, in beats: whole, dotted
  /// half, half, quarter (rests: no dotted half).
  static const _noteValues = [4.0, 3.0, 2.0, 1.0];
  static const _restValues = [4.0, 2.0, 1.0];

  /// [e] split at barlines, and each part into values that can be drawn
  /// ([values]), longest first; parts of a note are tied.
  List<_Piece> _pieces(StaffEvent e, List<double> values) {
    final out = <_Piece>[];
    var at = e.start;
    final bar = st.beatsPerBar.toDouble();
    while (at < e.end - 1e-6) {
      final toBar = bar - (at % bar);
      var left = math.min(toBar, e.end - at);
      while (left > 1e-6) {
        // The longest value that fits; under a quarter, what's left.
        final len = values.firstWhere(
          (v) => v <= left + 1e-6,
          orElse: () => left,
        );
        out.add((start: at, beats: len, tied: false));
        at += len;
        left -= len;
      }
    }
    return [
      for (final (i, p) in out.indexed)
        (start: p.start, beats: p.beats, tied: i < out.length - 1),
    ];
  }

  /// The accidental each note event is drawn with, by index. A flat holds
  /// for its line or space until the barline, so a later natural note
  /// there in the same bar needs a natural sign. Every event is walked,
  /// on screen or not, so the bar's state is right.
  Map<int, _Acc> _accidentals() {
    final out = <int, _Acc>{};
    final held = <int, bool>{}; // staff step -> flat in force
    var bar = -1;
    for (final (i, e) in st.events.indexed) {
      final b = e.start ~/ st.beatsPerBar;
      if (b != bar) {
        held.clear();
        bar = b;
      }
      final m = e.midi;
      if (m == null) continue;
      final step = Clef.diatonic(m);
      final flat = Clef.isFlat(m);
      final was = held[step] ?? false;
      out[i] = flat == was
          ? _Acc.none
          : flat
          ? _Acc.flat
          : _Acc.natural;
      held[step] = flat;
      // Tied over the barline, the accidental holds for the tied note
      // only: the next bar starts clear.
      final endBar = (e.end - 1e-6) ~/ st.beatsPerBar;
      if (endBar != b) {
        held.clear();
        bar = endBar;
      }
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
    // A note's head is centred on its beat: it reaches the playhead on it.
    double xOf(double b) => playX + (b - st.beat) * perBeat;

    for (var o = 0; o <= 8; o += 2) {
      canvas.drawLine(Offset(0, yOf(o)), Offset(w, yOf(o)), lineP);
    }

    // The music, clipped to the right of the head. A barline sits midway
    // between the bar's last beat and its downbeat's note, that note's
    // accidental included, so it touches neither.
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(head, 0, w, size.height));
    final acc = _accidentals();
    final firstBar = (st.beat - (playX - head) / perBeat) ~/ st.beatsPerBar;
    final lastBar = (st.beat + (w - playX) / perBeat) ~/ st.beatsPerBar + 1;
    for (var b = math.max(1, firstBar); b <= lastBar; b++) {
      final down = (b * st.beatsPerBar).toDouble();
      var reach = _headHalf;
      for (final (i, e) in st.events.indexed) {
        final a = acc[i] ?? _Acc.none;
        if ((e.start - down).abs() < 1e-6 && a != _Acc.none) {
          reach = _accReach(a);
        }
      }
      final x = xOf(down) - (perBeat - _headHalf + reach) / 2;
      canvas.drawLine(Offset(x, yOf(8)), Offset(x, yOf(0)), lineP);
    }
    // Under the notes, so they still read.
    final markP = Paint()..strokeWidth = math.max(2, s / 4);
    for (final m in st.marks) {
      final x = xOf(m.beat);
      canvas.drawLine(
        Offset(x, yOf(8) - s),
        Offset(x, yOf(0) + s),
        markP..color = m.color,
      );
    }
    final visible = Rect.fromLTRB(head - s * 4, 0, w + s * 4, size.height);
    for (final (i, e) in st.events.indexed) {
      if (xOf(e.end) < visible.left || xOf(e.start) > visible.right) continue;
      if (e.midi == null) {
        for (final p in _pieces(e, _restValues)) {
          _rest(canvas, p, xOf, yOf, ink);
        }
        continue;
      }
      final o = st.clef.offset(e.midi!);
      final pieces = _pieces(e, _noteValues);
      Offset? last;
      for (final p in pieces) {
        final x = xOf(p.start);
        _note(
          canvas,
          e.midi!,
          o,
          p.beats,
          x,
          yOf,
          ink,
          acc: p == pieces.first ? acc[i]! : _Acc.none,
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
            Offset(xOf(n.start), yOf(o2)),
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
      Paint()..color = st.background,
    );
    for (var o = 0; o <= 8; o += 2) {
      canvas.drawLine(Offset(0, yOf(o)), Offset(head, yOf(o)), lineP);
    }
    canvas.drawPath(
      StaffRange.glyph(st.clef).at(s * 0.3, yOf(st.clef.clefLine), s),
      ink,
    );
    _timeSig(canvas, s * 4.1, yOf);

    final staffH =
        size.height - (st.labels.isEmpty ? 0 : ScrollingStaff.labelHeight);
    for (final l in st.labels) {
      final x = xOf(l.beat);
      if (x < head || x > w) continue;
      final tp = TextPainter(
        text: TextSpan(
          text: l.text,
          style: Seventh.mono.copyWith(fontSize: 11, color: l.color),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, staffH + 1));
    }

    // The playhead.
    if (!st.playhead) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(playX, staffH / 2),
          width: 3,
          height: staffH - 4,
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

  Paint get _stroke => Paint()
    ..color = Seventh.text
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(1.4, s / 7)
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// Half a notehead's width, tilted (the stem sits inside it).
  double get _headHalf => s * 0.7;

  /// The gap between an accidental and its notehead (Behind Bars: about a
  /// quarter space).
  double get _accGap => s * 0.2;

  static const _flatWidth = 0.95, _naturalWidth = 0.6;

  /// How far left of its note's centre [a] reaches.
  double _accReach(_Acc a) =>
      _headHalf +
      _accGap +
      s *
          switch (a) {
            _Acc.flat => _flatWidth,
            _Acc.natural => _naturalWidth,
            _Acc.none => 0,
          };

  /// A note [beats] long (a value from [_noteValues]) centred at [x].
  void _note(
    Canvas canvas,
    int midi,
    int o,
    double beats,
    double x,
    double Function(num) yOf,
    Paint ink, {
    required _Acc acc,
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
    final whole = beats >= 4 - 1e-6;
    final open = beats >= 2 - 1e-6;
    final dotted = (beats - 3).abs() < 1e-6;
    canvas.save();
    canvas.translate(x, y);
    if (whole) {
      // A whole note: a wide ring, thick at the sides.
      canvas.rotate(-0.2);
      canvas.drawPath(
        Path.combine(
          PathOperation.difference,
          Path()..addOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: s * 1.7,
              height: s * 1.0,
            ),
          ),
          Path()..addOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: s * 0.75,
              height: s * 0.82,
            ),
          ),
        ),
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
    if (dotted) {
      // The dot sits in a space: up a step from a line.
      final dy = o.isEven ? yOf(o + 1) : y;
      canvas.drawCircle(Offset(x + s * 1.2, dy), s * 0.18, ink);
    }
    final fx = x - _accReach(acc);
    switch (acc) {
      case _Acc.flat:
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
          _stroke,
        );
      case _Acc.natural:
        final nx = fx, nw = s * _naturalWidth;
        canvas.drawPath(
          Path()
            ..moveTo(nx, y - s * 1.5)
            ..lineTo(nx, y + s * 0.5)
            ..moveTo(nx + nw, y - s * 0.5)
            ..lineTo(nx + nw, y + s * 1.5)
            ..moveTo(nx, y - s * 0.25)
            ..lineTo(nx + nw, y - s * 0.45)
            ..moveTo(nx, y + s * 0.45)
            ..lineTo(nx + nw, y + s * 0.25),
          _stroke,
        );
      case _Acc.none:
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
    final cy = above ? math.min(p0.dy, p1.dy) - l : math.max(p0.dy, p1.dy) + l;
    canvas.drawPath(
      Path()
        ..moveTo(p0.dx, p0.dy)
        ..quadraticBezierTo((p0.dx + p1.dx) / 2, cy, p1.dx, p1.dy),
      _stroke,
    );
  }

  /// A rest [p.beats] long: a whole rest hangs from the 4th line, centred
  /// in its time; a half rest sits on the middle line; a quarter rest is
  /// the zigzag, on its beat.
  void _rest(
    Canvas canvas,
    _Piece p,
    double Function(double) xOf,
    double Function(num) yOf,
    Paint ink,
  ) {
    if (p.beats >= 4 - 1e-6) {
      final x = xOf(p.start + p.beats / 2);
      canvas.drawRect(
        Rect.fromLTWH(x - s * 0.65, yOf(6), s * 1.3, s * 0.5),
        ink,
      );
    } else if (p.beats >= 2 - 1e-6) {
      final x = xOf(p.start);
      canvas.drawRect(
        Rect.fromLTWH(x - s * 0.65, yOf(4) - s * 0.5, s * 1.3, s * 0.5),
        ink,
      );
    } else {
      final x = xOf(p.start), y = yOf(4);
      canvas.drawPath(
        Path()
          ..moveTo(x - s * 0.3, y - s * 1.4)
          ..lineTo(x + s * 0.35, y - s * 0.6)
          ..lineTo(x - s * 0.25, y + s * 0.05)
          ..lineTo(x + s * 0.35, y + s * 0.75)
          ..quadraticBezierTo(
            x - s * 0.6,
            y + s * 0.4,
            x - s * 0.05,
            y + s * 1.3,
          ),
        _stroke..strokeWidth = math.max(1.8, s / 5),
      );
    }
  }

  @override
  bool shouldRepaint(_ScrollPainter old) =>
      old.st.beat != st.beat ||
      old.st.events != st.events ||
      old.st.space != st.space ||
      old.st.clef != st.clef ||
      old.st.background != st.background ||
      old.st.beatWidth != st.beatWidth ||
      old.st.beatsPerBar != st.beatsPerBar ||
      old.st.marks != st.marks ||
      old.st.labels != st.labels ||
      old.st.playhead != st.playhead ||
      old.range.top != range.top ||
      old.range.bottom != range.bottom;
}
