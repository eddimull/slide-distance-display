import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'horn.dart';
import 'temperature.dart';
import 'note_diagnosis.dart' show ordinal;
import 'staff_note.dart';
import 'take_style.dart' show prettyNote;
import 'trombone_chart.dart';
import 'ui/cents_meter.dart';
import 'ui/seventh.dart';
import 'slide_speed_screen.dart' show SlideSpeedDial, SlideSpeedometer;

/// What the Live tab shows, from the pod and the pitch.
class LiveReading {
  /// Slide position 0 (1st) to 1 (7th).
  final double position;

  /// Smoothed distance; null while the ToF has no echo.
  final int? mm;

  /// The note heard and how far off it is; null when nothing clear.
  final ChartNote? note;
  final double? cents;

  /// Lowest, highest and average cents of the note's last 150 ms, behind
  /// the meter's marker ([CentsBand]); null until there's a span.
  final ({double lo, double hi, double mid})? band;

  /// Pitch vs what the horn gives where the slide is (+ = sharper).
  final double? lipCents;
  final double? freq;

  /// 'pod' or 'mic'.
  final String? freqSource;

  /// Slide speed now, positions per second.
  final double speed;

  /// For the speedometer: the slide's speed now and the fastest lately
  /// (m/s), as Movement's [SlideSpeedometer] reads them.
  final double speedMs, speedPeak;

  const LiveReading({
    required this.position,
    this.mm,
    this.note,
    this.cents,
    this.band,
    this.lipCents,
    this.freq,
    this.freqSource,
    this.speed = 0,
    this.speedMs = 0,
    this.speedPeak = 0,
    this.at,
    this.spot,
    this.horn = Horn.tenor,
  });

  /// Where the note's played, when a valve's ("T2": the pitch says the
  /// trigger is down); else the open [slide].
  final Spot? spot;
  final Horn horn;

  /// The valve position being played, if any.
  Spot? get valve => spot != null && spot!.tubing != Tubing.open ? spot : null;

  /// The position to show, when the caller has decided it (Live's ±0.6,
  /// [LivePosition]); otherwise the nearest.
  final int? at;

  /// 1–7.
  int get slide => at ?? (1 + (position * 6).round()).clamp(1, 7);

  /// 1.00–7.00.
  double get exact => 1 + position * 6;
}

/// The Live tab's body: the position, the rail, what you're playing and
/// how in tune; Detail adds the partials, the last 4 seconds and
/// calibration. See the Live board of the app design.
class LiveView extends StatelessWidget {
  final bool connected;

  /// Shown when not connected: "Not connected", "No SlidePod found", …
  final String status;
  final VoidCallback? onConnect;
  final LiveReading reading;
  final bool detail;

  final bool micActive;

  /// The pod hears the notes itself: no mic button.
  final bool podHears;
  final bool isMock;
  final VoidCallback onMicToggle;

  /// Opens Position Flash; null hides the card (Simple only).
  final VoidCallback? onPractice;
  final VoidCallback onHidePractice;

  final bool calibrated;
  final int upperLearned;
  final VoidCallback onCalibrate;

  /// The horn's pitch drift since calibrating (cents), once it's been
  /// heard; null until then. [onResetDrift] puts it back to 0.
  final double? driftCents;
  final VoidCallback? onResetDrift;

  /// The pod's temperature (°C), when it says, shown in °F when
  /// [fahrenheit]. Tapping it calls [onToggleTempUnit].
  final double? podTempC;
  final bool fahrenheit;
  final VoidCallback? onToggleTempUnit;

  /// The instrument whose calibration this is (signed in).
  final String? instrument;

  /// Positions (0–1) and pitch positions (0–1, null where silent), oldest
  /// first, with each sample's time. The pod's rate isn't fixed (~31-103
  /// readings/s), so the trace is drawn against [timeHistory].
  final List<double> positionHistory;
  final List<double?> pitchHistory;
  final List<DateTime> timeHistory;

  const LiveView({
    super.key,
    required this.connected,
    required this.status,
    required this.onConnect,
    required this.reading,
    required this.detail,
    required this.micActive,
    this.podHears = false,
    required this.isMock,
    required this.onMicToggle,
    required this.onPractice,
    required this.onHidePractice,
    required this.calibrated,
    required this.upperLearned,
    required this.onCalibrate,
    this.driftCents,
    this.onResetDrift,
    this.podTempC,
    this.fahrenheit = false,
    this.onToggleTempUnit,
    this.instrument,
    required this.positionHistory,
    required this.pitchHistory,
    required this.timeHistory,
  });

  @override
  Widget build(BuildContext context) {
    if (!connected) return _NotConnected(status: status, onConnect: onConnect);
    final r = reading;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(Seventh.gutter, 14, Seventh.gutter, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The Tuner leads with the note; Slide position with where
                // the slide is.
                if (detail) ...[
                  // The partials in this position stand beside the tuner,
                  // highest at the top, the one sounding lit.
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _TunerCard(r)),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 46,
                          child: _Partials(
                              spot: r.spot ?? Spot(r.slide),
                              horn: r.horn,
                              active: r.note),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  _HowCard(r),
                  const SizedBox(height: 16),
                ],
                _PositionBlock(r),
                const SizedBox(height: 14),
                PositionRail(r.slide),
                const SizedBox(height: 16),
                if (!detail) _PlayingCard(r, detail: false),
                const SizedBox(height: 14),
                if (!detail && onPractice != null)
                  _PracticeCard(onOpen: onPractice!, onHide: onHidePractice),
                if (detail) ...[
                  _TraceCard(
                      positions: positionHistory,
                      pitches: pitchHistory,
                      times: timeHistory,
                      speed: r.speed),
                  const SizedBox(height: 10),
                  _CalibrationLine(
                      calibrated: calibrated,
                      upperLearned: upperLearned,
                      driftCents: driftCents,
                      onResetDrift: onResetDrift,
                      podTempC: podTempC,
                      fahrenheit: fahrenheit,
                      onToggleTempUnit: onToggleTempUnit,
                      instrument: instrument,
                      onCalibrate: onCalibrate),
                ],
              ],
            ),
          ),
        ),
        _MicRow(
          active: micActive,
          podHears: podHears,
          isMock: isMock,
          hearing: r.note != null,
          onToggle: onMicToggle,
        ),
      ],
    );
  }
}

class _NotConnected extends StatelessWidget {
  final String status;
  final VoidCallback? onConnect;
  const _NotConnected({required this.status, required this.onConnect});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                    color: Seventh.card, borderRadius: BorderRadius.circular(20)),
                child: const Icon(Icons.bluetooth, color: Seventh.muted, size: 30),
              ),
              const SizedBox(height: 18),
              const Text('Connect your SlidePod', style: Seventh.screenTitle),
              const SizedBox(height: 6),
              Text(status, textAlign: TextAlign.center, style: Seventh.small),
              const SizedBox(height: 4),
              const Text(
                'Switch it on and keep it near the phone.',
                textAlign: TextAlign.center,
                style: Seventh.small,
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: 200,
                child: FilledButton(onPressed: onConnect, child: const Text('Connect')),
              ),
            ],
          ),
        ),
      );
}

/// The position fade's stack: the new position over the old ones fading
/// out. A slide wobbling across a line (7, 6, 7, 6 inside one fade) leaves
/// two 7s fading out; two children with one key break the tree (the home
/// page goes red), so only the newest of each is kept.
@visibleForTesting
Widget positionFadeLayout(Widget? current, List<Widget> previous) {
  final seen = <Key?>{current?.key};
  final kept = [
    for (final w in previous.reversed)
      if (seen.add(w.key)) w,
  ].reversed;
  return Stack(alignment: Alignment.centerLeft, children: [...kept, ?current]);
}

class _PositionBlock extends StatelessWidget {
  final LiveReading r;
  const _PositionBlock(this.r);

  @override
  Widget build(BuildContext context) {
    final v = r.valve;
    return Semantics(
        label: v == null
            ? '${ordinal(r.slide)} position'
            : '${ordinal(v.position)} position with the ${v.tubing.name}',
        excludeSemantics: true,
        child: Row(
          children: [
            // Fixed size: "T4" is scaled down to fit, and the block mustn't
            // change height when it does.
            SizedBox(
              width: 92,
              height: 108,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                // A new position fades in over the old one.
                child: AnimatedSwitcher(
                  duration: Seventh.positionFade,
                  layoutBuilder: positionFadeLayout,
                  child: Text(v?.label ?? '${r.slide}',
                      key: ValueKey(v?.label ?? r.slide),
                      style: Seventh.mono.copyWith(
                          fontSize: 120,
                          height: 0.9,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -4,
                          color: Seventh.position(r.slide))),
                ),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(v == null ? 'POSITION' : v.tubing.name.toUpperCase(),
                      style: Seventh.label),
                  Text(ordinal(v?.position ?? r.slide),
                      style: Seventh.screenTitle.copyWith(fontSize: 26)),
                  Text(
                    [
                      r.exact.toStringAsFixed(2),
                      r.mm == null ? 'no echo' : '${r.mm} mm',
                    ].join(' · '),
                    style: Seventh.mono.copyWith(fontSize: 13, color: Seventh.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
  }
}

/// The seven positions, the current one lit; a change fades across.
class PositionRail extends StatelessWidget {
  final int slide;
  const PositionRail(this.slide, {super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Row(
          children: [
            for (var p = 1; p <= 7; p++) ...[
              if (p > 1) const SizedBox(width: 4),
              Expanded(
                child: Column(
                  children: [
                    SizedBox(
                      height: 14,
                      child: Center(
                        child: AnimatedContainer(
                          duration: Seventh.positionFade,
                          curve: Curves.easeInOut,
                          height: p == slide ? 14 : 8,
                          decoration: BoxDecoration(
                            color: Seventh.position(p)
                                .withValues(alpha: p == slide ? 1 : 0.28),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    AnimatedDefaultTextStyle(
                        duration: Seventh.positionFade,
                        style: Seventh.mono.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p == slide ? Seventh.text : Seventh.muted),
                        child: Text('$p')),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
}

/// The Tuner's staff spans E2 to F4, a ledger line or two either side:
/// big enough to read. Notes past it are written an octave in, 8va or 8vb.
const _staffLo = 40, _staffHi = 65;
final _staffRange = StaffRange.of(
    [for (var m = _staffLo; m <= _staffHi; m++) m], const [Clef.bass]);

/// How tall the Tuner's staff is drawn.
const tunerStaffHeight = 120.0;

/// The staff the Tuner and the Play tab show the note on: one size
/// whatever the note (null: none, the staff kept), [tunerStaffHeight] tall.
Widget tunerStaff(int? midi, {double height = tunerStaffHeight, double? width}) {
  final (m, octave) = StaffNote.within(midi ?? 53, _staffLo, _staffHi);
  return SizedBox(
    height: height,
    width: width,
    child: FittedBox(
      fit: BoxFit.contain,
      child: StaffNote(m,
          key: const Key('tuner-staff'),
          space: 14,
          range: _staffRange,
          octave: octave,
          showNote: midi != null,
          color: Seventh.text),
    ),
  );
}

/// The Tuner's lead card, as the prototype draws it: the note big beside
/// its staff, then "+3¢ · In tune" with the Hz, the meter, and what to do
/// in plain words. Every row a fixed size, so nothing moves note to note.
class _TunerCard extends StatelessWidget {
  final LiveReading r;
  const _TunerCard(this.r);

  static String _tune(double c) =>
      c.abs() < 10 ? 'In tune' : c > 0 ? 'Sharp' : 'Flat';

  /// Flat → slide in, sharp → slide out (as the hint tag said).
  static String _hint(double c) {
    final a = c.abs();
    if (a < 10) return 'Right in the centre. Hold it steady.';
    final little = a < 25 ? ' a little' : '';
    return c < 0
        ? 'A bit low: slide in$little.'
        : 'A bit high: slide out$little.';
  }

  @override
  Widget build(BuildContext context) {
    final note = r.note;
    final c = r.cents;
    final hearing = note != null && c != null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: Seventh.heroGradient,
        border: Border.all(color: Seventh.heroLine),
        borderRadius: BorderRadius.circular(Seventh.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('PLAYING', style: Seventh.label),
          SizedBox(
            height: 112,
            child: Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      hearing ? prettyNote(note.name) : '–',
                      key: const Key('tuner-note'),
                      style: Seventh.screenTitle.copyWith(
                          fontSize: 64,
                          height: 1.05,
                          letterSpacing: -2.5,
                          fontWeight: FontWeight.w700,
                          color: hearing ? Seventh.text : Seventh.faint),
                    ),
                  ),
                ),
                tunerStaff(hearing ? note.midi : null, height: 112, width: 150),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  hearing ? '${signedCents(c)} · ${_tune(c)}' : 'Play a note',
                  key: const Key('tuner-cents'),
                  style: TextStyle(
                      fontFamily: Seventh.titleFont,
                      fontFamilyFallback: Seventh.fallback,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: hearing ? Seventh.cents(c) : Seventh.muted),
                ),
              ),
              if (hearing && r.freq != null)
                Text('${r.freq!.toStringAsFixed(1)} Hz',
                    style: Seventh.mono.copyWith(fontSize: 13, color: Seventh.muted)),
            ],
          ),
          const SizedBox(height: 8),
          CentsMeter(
              cents: hearing ? c : null,
              band: hearing ? r.band : null,
              ticks: true),
          const SizedBox(height: 10),
          Text(
            hearing ? _hint(c) : ' ',
            key: const Key('tuner-hint'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, color: Seventh.body),
          ),
          const SizedBox(height: 4),
          Text(
            hearing
                ? [?r.freqSource, '${ordinal(note.partial)} partial'].join(' · ')
                : ' ',
            style: Seventh.mono.copyWith(fontSize: 12, color: Seventh.muted),
          ),
        ],
      ),
    );
  }
}

class _PlayingCard extends StatelessWidget {
  final LiveReading r;
  final bool detail;
  const _PlayingCard(this.r, {required this.detail});

  @override
  Widget build(BuildContext context) {
    final note = r.note;
    final c = r.cents;
    final hearing = note != null && c != null;
    final body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Fixed height whether or not a note sounds, so nothing jumps.
          SizedBox(
            height: detail ? 96 : 74,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text('PLAYING', style: Seventh.label),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          hearing ? prettyNote(note.name) : '–',
                          style: Seventh.screenTitle.copyWith(
                              fontSize: detail ? 48 : 40,
                              height: 1.1,
                              fontWeight: FontWeight.w700,
                              color: hearing ? Seventh.text : Seventh.faint),
                        ),
                      ),
                    ],
                  ),
                ),
                if (hearing)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _HintTag(c),
                      const SizedBox(height: 4),
                      Text(signedCents(c),
                          style: Seventh.mono.copyWith(
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              color: Seventh.cents(c))),
                    ],
                  )
                else
                  const Text('Play a note', style: Seventh.small),
              ],
            ),
          ),
          // The Tuner: the note on the staff too, on a row of its own so
          // the hint beside the note can't squeeze it. One size whatever
          // the note: far ones are written an octave in, marked.
          if (detail) ...[
            const SizedBox(height: 6),
            Center(child: tunerStaff(hearing ? note.midi : null, height: 104)),
          ],
          const SizedBox(height: 10),
          CentsMeter(cents: hearing ? c : null, band: hearing ? r.band : null),
          if (detail) ...[
            const SizedBox(height: 10),
            const Divider(),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    hearing
                        ? [
                            '${r.freq?.toStringAsFixed(1)} Hz',
                            ?r.freqSource,
                            '${ordinal(note.partial)} partial',
                          ].join(' · ')
                        : '–',
                    style: Seventh.mono.copyWith(fontSize: 12, color: Seventh.muted),
                  ),
                ),
              ],
            ),
          ],
        ],
      );
    if (!detail) return _Card(child: body);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: Seventh.heroGradient,
        border: Border.all(color: Seventh.heroLine),
        borderRadius: BorderRadius.circular(Seventh.cardRadius),
      ),
      child: body,
    );
  }
}

/// How the note was played, beside how in tune: lipped (the pitch against
/// what the horn gives where the slide is) and how fast the slide moves.
class _HowCard extends StatelessWidget {
  final LiveReading r;
  const _HowCard(this.r);

  @override
  Widget build(BuildContext context) {
    final lip = r.note != null ? r.lipCents : null;
    return IntrinsicHeight(
      child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _Stat(
            label: 'LIPPING',
            value: lip == null ? '–' : signedCents(lip),
            color: lip == null
                ? Seventh.faint
                : lip.abs() < 10
                    ? Seventh.inTune
                    : Seventh.cents(lip),
            sub: lip == null
                ? 'Play to see'
                : lip.abs() < 10
                    ? 'Centred on the slide'
                    // Lipped down: the horn's sharp where the slide is,
                    // so out (and let it ring); lipped up, in.
                    : lip > 0
                        ? 'Lipped up: slide in'
                        : 'Lipped down: slide out',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _Card(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('SLIDE SPEED', style: Seventh.label),
                const SizedBox(height: 6),
                SlideSpeedDial(speed: r.speedMs, peak: r.speedPeak),
              ],
            ),
          ),
        ),
      ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label, value, sub;
  final Color color;
  const _Stat(
      {required this.label,
      required this.value,
      required this.sub,
      required this.color});

  @override
  Widget build(BuildContext context) => _Card(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Seventh.label),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value,
                  style: Seventh.mono.copyWith(
                      fontSize: 24, fontWeight: FontWeight.w600, color: color)),
            ),
            const SizedBox(height: 2),
            Text(sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Seventh.small),
          ],
        ),
      );
}

/// What to do about the tuning: flat → slide in, sharp → slide out.
class _HintTag extends StatelessWidget {
  final double cents;
  const _HintTag(this.cents);

  @override
  Widget build(BuildContext context) {
    final a = cents.abs();
    final (IconData icon, String text) = a < 10
        ? (Icons.check, 'In tune')
        : cents < 0
            ? (Icons.arrow_upward, a < 25 ? 'Slide in a little' : 'Slide in')
            : (Icons.arrow_downward, a < 25 ? 'Slide out a little' : 'Slide out');
    final fg = Seventh.cents(cents);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
          color: Seventh.centsBg(cents),
          borderRadius: BorderRadius.circular(Seventh.tagRadius)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 6),
          Text(text,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg)),
        ],
      ),
    );
  }
}

class _PracticeCard extends StatelessWidget {
  final VoidCallback onOpen, onHide;
  const _PracticeCard({required this.onOpen, required this.onHide});

  @override
  Widget build(BuildContext context) => Material(
        color: Seventh.card,
        borderRadius: BorderRadius.circular(Seventh.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: onOpen,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 4, 14),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: Seventh.raised,
                            borderRadius: BorderRadius.circular(12)),
                        child: Text('5',
                            style: Seventh.mono.copyWith(
                                fontSize: 22, fontWeight: FontWeight.w600, color: Seventh.text)),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Practise your positions', style: Seventh.heading),
                            SizedBox(height: 2),
                            Text('Position Flash · no playing needed',
                                style: TextStyle(fontSize: 13, color: Seventh.muted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Hide this card',
              onPressed: onHide,
              icon: const Icon(Icons.close, size: 20, color: Seventh.muted),
            ),
            const SizedBox(width: 4),
          ],
        ),
      );
}

/// The notes the horn gives in this position, highest first; the one
/// you're playing lit.
class _Partials extends StatelessWidget {
  final Spot spot;
  final Horn horn;
  final ChartNote? active;
  const _Partials({required this.spot, required this.horn, required this.active});

  @override
  Widget build(BuildContext context) {
    final notes = TromboneChart.notesAtSpot(spot, horn: horn)
        .where((n) => n.partial >= 2)
        .toList()
        .reversed
        .take(7)
        .toList();
    return Column(
      key: const Key('tuner-partials'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < notes.length; i++) ...[
          if (i > 0) const SizedBox(height: 4),
          Expanded(child: _PartialChip(notes[i], active: active?.partial == notes[i].partial)),
        ],
      ],
    );
  }
}

class _PartialChip extends StatelessWidget {
  final ChartNote note;
  final bool active;
  const _PartialChip(this.note, {required this.active});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? Seventh.inTuneBg : Seventh.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
              color: active ? Seventh.inTune : Colors.transparent, width: 1.5),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            children: [
              Text(prettyNote(note.name),
                  style: TextStyle(
                      fontSize: 12,
                      height: 1.1,
                      fontWeight: FontWeight.w600,
                      color: active ? Seventh.inTune : Seventh.text)),
              Text('×${note.partial}',
                  style: Seventh.mono.copyWith(fontSize: 8, height: 1.1, color: Seventh.muted)),
            ],
          ),
        ),
      );
}

/// The last 4 seconds: the slide (solid) and where the pitch puts it
/// (dashed).
/// Scrolls with the display's frames, not the pod's packets: the pod sends
/// ~103 readings/s near and ~31/s far out (VL53L4CD), and a trace that only
/// moved on a packet stepped along visibly slower out at 6th-7th.
class _TraceCard extends StatefulWidget {
  final List<double> positions;
  final List<double?> pitches;
  final List<DateTime> times;
  final double speed;
  const _TraceCard(
      {required this.positions,
      required this.pitches,
      required this.times,
      required this.speed});

  static const _span = Duration(seconds: 4);

  @override
  State<_TraceCard> createState() => _TraceCardState();
}

class _TraceCardState extends State<_TraceCard>
    with SingleTickerProviderStateMixin {
  final _frame = ValueNotifier<int>(0);
  late final Ticker _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) => _frame.value++)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final speed = widget.speed;
    return _Card(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('LAST 4 SECONDS', style: Seventh.label)),
              Text('${speed.toStringAsFixed(1)} pos/s',
                  style: Seventh.mono.copyWith(fontSize: 11, color: Seventh.muted)),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 70,
            child: CustomPaint(
              painter: _TracePainter(
                  widget.positions, widget.pitches, widget.times,
                  repaint: _frame),
            ),
          ),
        ],
      ),
    );
  }
}

class _TracePainter extends CustomPainter {
  final List<double> positions;
  final List<double?> pitches;
  final List<DateTime> times;
  _TracePainter(this.positions, this.pitches, this.times,
      {super.repaint});

  /// Pitch dashes: on for this long, off for as long.
  static const _dashMs = 40;

  @override
  void paint(Canvas canvas, Size size) {
    // Faint guides at each position.
    final guide = Paint()
      ..color = Seventh.raised
      ..strokeWidth = 1;
    for (var p = 0; p <= 6; p++) {
      final y = size.height * (p / 6);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), guide);
    }
    final n = math.min(positions.length, times.length);
    if (n < 2) return;
    // The right edge is now; x is time before it. (Between packets the
    // newest sample drifts left from the edge, by up to a packet's gap.)
    final end = DateTime.now();
    final spanUs = _TraceCard._span.inMicroseconds;
    double ageUs(int i) => end.difference(times[i]).inMicroseconds.toDouble();
    double x(int i) => size.width * (1 - ageUs(i) / spanUs);
    double y(double v) => size.height * v.clamp(0.0, 1.0);
    if (ageUs(n - 1) > spanUs) return;
    var from = n - 1;
    while (from > 0 && ageUs(from - 1) <= spanUs) {
      from--;
    }
    // One sample older than the window, so the line runs off the left edge.
    if (from > 0) from--;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final slide = Path()..moveTo(x(from), y(positions[from]));
    for (var i = from + 1; i < n; i++) {
      slide.lineTo(x(i), y(positions[i]));
    }
    canvas.drawPath(
        slide,
        Paint()
          ..color = Seventh.text
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round);

    // Pitch as short dashes where there is one, the dashes fixed in time so
    // they scroll with the trace whatever the sample rate.
    final dash = Paint()
      ..color = Seventh.close
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    final m = math.min(n, pitches.length);
    for (var i = from + 1; i < m; i++) {
      final a = pitches[i - 1], b = pitches[i];
      if (a == null || b == null) continue;
      if ((times[i].millisecondsSinceEpoch ~/ _dashMs).isOdd) continue;
      canvas.drawLine(Offset(x(i - 1), y(a)), Offset(x(i), y(b)), dash);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TracePainter old) => true;
}

class _CalibrationLine extends StatelessWidget {
  final bool calibrated;
  final int upperLearned;
  final double? driftCents;
  final VoidCallback? onResetDrift;
  final double? podTempC;
  final bool fahrenheit;
  final VoidCallback? onToggleTempUnit;
  final String? instrument;
  final VoidCallback onCalibrate;
  const _CalibrationLine(
      {required this.calibrated,
      required this.upperLearned,
      this.driftCents,
      this.onResetDrift,
      this.podTempC,
      this.fahrenheit = false,
      this.onToggleTempUnit,
      this.instrument,
      required this.onCalibrate});

  @override
  Widget build(BuildContext context) {
    final before = [
      calibrated ? 'Calibrated · upper $upperLearned/4' : 'Not calibrated',
      if (calibrated && driftCents != null) driftLabel(driftCents!),
    ].join(' · ');
    final temp = podTempC;
    final tempText =
        temp == null ? null : formatTemp(temp, fahrenheit: fahrenheit);
    return Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: before),
                if (tempText != null) ...[
                  const TextSpan(text: ' · '),
                  // Tap to switch °C/°F.
                  WidgetSpan(
                    alignment: PlaceholderAlignment.baseline,
                    baseline: TextBaseline.alphabetic,
                    // Red past 150 °F, else green; a screen reader
                    // hears "hot" too. InkWell: focusable, Enter/Space.
                    child: Semantics(
                      container: true,
                      button: onToggleTempUnit != null,
                      value: isHot(temp!) ? 'Hot' : null,
                      hint: onToggleTempUnit == null
                          ? null
                          : 'Show in ${fahrenheit ? '°C' : '°F'}',
                      child: InkWell(
                        onTap: onToggleTempUnit,
                        borderRadius: BorderRadius.circular(4),
                        child: Text(tempText,
                            style: Seventh.small.copyWith(
                                color: isHot(temp)
                                    ? Seventh.off
                                    : Seventh.inTune)),
                      ),
                    ),
                  ),
                ],
                if (instrument != null) TextSpan(text: ' · $instrument'),
              ]),
              style: Seventh.small,
            ),
          ),
          if (calibrated && driftCents != null && onResetDrift != null)
            IconButton(
              tooltip: 'Reset drift',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.restart_alt, size: 18),
              onPressed: onResetDrift,
            ),
          TextButton(
            onPressed: onCalibrate,
            child: Text(calibrated ? 'Recalibrate' : 'Calibrate'),
          ),
        ],
      );
  }
}

class _MicRow extends StatelessWidget {
  final bool active, podHears, isMock, hearing;
  final VoidCallback onToggle;
  const _MicRow(
      {required this.active,
      required this.podHears,
      required this.isMock,
      required this.hearing,
      required this.onToggle});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Seventh.gutter, 4, Seventh.gutter, 12),
        child: Row(
          children: [
            if (!isMock && !podHears) ...[
              Material(
                color: Seventh.raised,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: onToggle,
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: Icon(active ? Icons.mic : Icons.mic_off,
                        semanticLabel: active ? 'Microphone on' : 'Microphone off',
                        color: active ? Seventh.accent : Seventh.muted),
                  ),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Text(
                isMock
                    ? 'Mock notes.'
                    : podHears
                        ? hearing
                            ? 'The pod hears you.'
                            : 'The pod is listening. Play a long note.'
                    : !active
                        ? 'Mic off. Tap it to hear your notes.'
                        : hearing
                            ? 'Listening.'
                            : 'Listening. Play a long note.',
                style: const TextStyle(fontSize: 13, color: Seventh.muted),
              ),
            ),
          ],
        ),
      );
}

class _Card extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const _Card({required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
            color: Seventh.card, borderRadius: BorderRadius.circular(Seventh.cardRadius)),
        child: child,
      );
}

/// "+12¢ drift": how far the horn has moved since calibrating.
String driftLabel(double cents) {
  final c = cents.round();
  return '${c > 0 ? '+' : c < 0 ? '\u2212' : '±'}${c.abs()}\u00A2 drift';
}
