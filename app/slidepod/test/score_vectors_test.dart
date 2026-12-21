import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:slidepod/flash_card_game.dart';
import 'package:slidepod/flash_card_screen.dart';
import 'package:slidepod/long_tones.dart';
import 'package:slidepod/range_expansion.dart';
import 'package:slidepod/slide_speed.dart';
import 'package:slidepod/target_practice.dart';

/// Rounds with known scores, shared with the server (slidepod-server's
/// tests/Fixtures/score_vectors.json): its PHP scorer must agree with this
/// one on every round. Regenerate after a rules change with
///   UPDATE_VECTORS=1 flutter test test/score_vectors_test.dart
/// and copy the file across.
const fixture = 'test/fixtures/score_vectors.json';

/// Long Tones sets (compact: each is thousands of readings), likewise
/// shared with the server's tests/Fixtures.
const longTonesFixture = 'test/fixtures/long_tones_vectors.json';

/// Target Practice rounds, likewise.
const targetFixture = 'test/fixtures/target_vectors.json';

/// One seeded Target Practice round: how far each shot lands, and how
/// tightly, come from the seed; some land in the X, some miss.
Map<String, Object?> playTarget(TargetRange range, int seed) {
  final rng = math.Random(seed);
  final spread = 2 + rng.nextDouble() * (seed.isEven ? 8 : 55);
  final notes = [
    for (final midi in pickNotes(range, rng))
      (
        midi,
        [
          for (var i = 0; i < TargetRules.shots; i++)
            (
              mm: (rng.nextDouble() - 0.4) * 2 * spread,
              cents: (rng.nextDouble() - 0.5) * 2 * spread,
            ),
        ],
      ),
  ];
  final log = TargetRound(range, notes).log;
  final r = TargetRound.fromLog(range, log);
  return {
    'name': '${range.game} seed $seed',
    'game': range.game,
    'rules_version': TargetRules.version,
    'cards': log,
    'expected': {
      'score': r.score,
      'found': r.xs,
      'answered': r.shots.length,
      'best_combo': 0,
      'in_tune': r.shots
          .where((x) => TargetRules.points(x.mm, x.cents) >= 10)
          .length,
      'group': r.group,
    },
  };
}

/// Slide Speed rounds, likewise.
const speedFixture = 'test/fixtures/speed_vectors.json';

/// One seeded Slide Speed round: how early the slide lands, how near, and
/// where (if anywhere) each figure stops being clean come from the seed.
Map<String, Object?> playSpeed(SpeedLevel level, int seed) {
  final rng = math.Random(seed);
  // Every 6th round clean all the way up; the next, always late.
  final perfect = seed % 6 == 4, late = seed % 6 == 5;
  final spread = perfect ? 1.5 : 2 + rng.nextDouble() * (seed.isEven ? 10 : 25);
  final figures = <SpeedFigure>[];
  for (final i in pickFigures(level, rng)) {
    final f = SpeedFigure(i, []);
    figures.add(f);
    while (f.goesOn) {
      final bpm = SpeedRules.ladder[f.passes.length];
      final beat = SpeedRules.msPerBeat(bpm);
      // Slower to land the faster it goes.
      final lag = perfect ? -0.2 : f.passes.length * 0.06 + (late ? 0.6 : 0);
      SpeedNote played() {
        if (!perfect && rng.nextDouble() < 0.04) return missedNote;
        // Within the note's window: a quarter beat before to three
        // quarters after.
        final arrive =
            (math.min(
                      0.74,
                      (late ? 0.3 : -0.25) + rng.nextDouble() * (0.4 + lag),
                    ) *
                    beat)
                .round();
        final end = (0.74 * beat).round();
        return (
          arriveMs: arrive,
          // Now and then out past where the slide is judged: none.
          mm: !perfect && rng.nextDouble() < 0.1
              ? null
              : (rng.nextDouble() - 0.4) * 2 * spread,
          cents: !perfect && rng.nextDouble() < 0.03
              ? null
              : (rng.nextDouble() - 0.5) * 2 * spread,
          // Now and then let go ahead of the next note: after landing,
          // before the window's end.
          leftMs: !perfect && rng.nextDouble() < 0.04
              ? arrive + rng.nextInt(math.max(1, end - arrive))
              : null,
        );
      }

      f.passes.add([for (final _ in level.pass(i)) played()]);
    }
  }
  final log = SpeedRound(level, figures).log;
  final r = SpeedRound.fromLog(level, log);
  return {
    'name': '${level.game} seed $seed',
    'game': level.game,
    'rules_version': SpeedRules.version,
    'cards': log,
    'expected': {
      'score': r.score,
      'found': r.cleared,
      'answered': r.notes,
      'best_combo': 0,
      'in_tune': r.inTune,
      'top': r.top,
    },
  };
}

/// Range Expansion rounds, likewise.
const rangeFixture = 'test/fixtures/range_vectors.json';

/// One seeded Range Expansion round: tuning, wobble, lipping and where
/// (if anywhere) the player runs out of range come from the seed.
Map<String, Object?> playRange(RangeLevel level, int seed) {
  final rng = math.Random(seed);
  final notes = level.notes;
  // Where the range runs out: a note not reached (held under half), or
  // never (cleared).
  final failAt = seed.isEven ? -1 : 1 + rng.nextInt(notes.length - 1);
  final tones = <(int, List<ToneReading>)>[];
  for (final (i, midi) in notes.indexed) {
    final off = (rng.nextDouble() - 0.5) * 2 * (seed % 3 == 0 ? 25 : 8);
    final wobble = 1 + rng.nextDouble() * 15;
    final lipBias = (rng.nextDouble() - 0.5) * 2 * 30;
    final stopAt = i == failAt
        ? rng.nextInt(RangeRules.noteMs ~/ 2)
        : rng.nextDouble() < 0.2
        ? RangeRules.noteMs ~/ 2 + rng.nextInt(RangeRules.noteMs ~/ 2)
        : RangeRules.noteMs;
    // The slide's reading never steady (out at 7th): no lipping readings.
    final noLip = rng.nextDouble() < 0.25;
    final rs = <ToneReading>[];
    for (
      var t = rng.nextInt(60);
      t < RangeRules.noteMs;
      t += 35 + rng.nextInt(15)
    ) {
      final gap = t >= stopAt;
      final crack = rng.nextDouble() < 0.03;
      rs.add((
        ms: t,
        cents: gap
            ? null
            : crack
            ? -1200.0
            : off +
                  (t < 200 ? 20 * (1 - t / 200) : 0) +
                  (rng.nextDouble() - 0.5) * 2 * wobble,
        lip: gap || noLip || rng.nextDouble() < 0.05
            ? null
            : lipBias + (rng.nextDouble() - 0.5) * 8,
        level: null,
      ));
    }
    // As a round does, through the first note not reached.
    final rounded = readLongTonesLog(longTonesLog([(midi, rs)])).single.$2;
    tones.add((midi, rs));
    if (!measureRangeNote(midi, rounded).reached) break;
  }
  final log = longTonesLog(tones);
  final r = scoreRangeLog(level, log);
  return {
    'name': '${level.game} seed $seed',
    'game': level.game,
    'rules_version': RangeRules.version,
    'cards': log,
    'expected': {
      'score': r.score,
      'found': r.found,
      'answered': r.notes.length,
      'best_combo': 0,
      'in_tune': r.inTune,
      'cleared': r.cleared,
      'notes': [for (final n in r.notes) n.points],
    },
  };
}

/// Plays one seeded round: how fast, how in tune and when it misses all
/// come from the seed, so the rounds cover slow cards, misses, combos to
/// ×4, alternate positions and (playing level) the in-tune bonus.
Map<String, Object?> playRound(
  FlashGameSpec spec,
  int seed, {
  bool fast = false,
}) {
  final rng = math.Random(seed);
  final rules = spec.rules;
  final round = FlashCardRound(
    rules: rules,
    deck: spec.deck(),
    rng: math.Random(seed + 1000),
  );
  var now = 0;
  double? semis = rng.nextInt(7).toDouble();
  void step(int ms, {double? freq}) {
    final end = now + ms;
    while (now < end) {
      now += 20;
      round.update(now, semis, freq: freq);
    }
  }

  round.start(0);
  step(rules.countdownMs + 20);
  while (round.phase != FlashPhase.done) {
    final card = round.card!;
    final roll = rng.nextDouble();
    if (!fast && roll < 0.08) {
      step(rules.timeoutMs + 40); // a miss: never gets there
    } else {
      // Fast or slow, to the nearest answer or (sometimes) another one.
      final ps = card.positions.toList()..sort();
      final p = ps[rng.nextInt(ps.length)];
      final travel = fast || roll < 0.6
          ? 200 + rng.nextInt(400)
          : 700 + rng.nextInt(1500);
      final cents = (rng.nextDouble() - 0.5) * 2 * (roll < 0.75 ? 9 : 22);
      final freq = rules.needsPitch
          ? card.freq * math.pow(2, cents / 1200)
          : null;
      step(travel, freq: freq);
      semis = Spot(p).semis;
      step(rules.holdMs + 40, freq: freq);
    }
    if (round.phase == FlashPhase.done) break;
    step(rules.feedbackMs + 20);
  }
  return {
    'name': '${spec.id} seed $seed${fast ? ' fast' : ''}',
    'game': spec.id,
    'rules_version': spec.rulesVersion,
    'cards': [for (final r in round.results) r.toLog()],
    'expected': {
      'score': round.score,
      'found': round.hits,
      'answered': round.results.length,
      'best_combo': round.bestCombo,
      'in_tune': rules.needsPitch
          ? round.results.where((r) => r.inTune).length
          : null,
    },
  };
}

/// What a Long Tones set posts as its result, besides the score.
Map<String, Object?> longTonesExpected(List<Object?> log, int bpm) {
  final r = scoreLongTonesLog(log, bpm);
  return {
    'score': r.score,
    'found': r.tones.where((t) => t.held > 0).length,
    'answered': r.tones.length,
    'best_combo': 0,
    'in_tune': r.tones
        .where((t) => t.inTune != null && t.inTune!.abs() <= 10)
        .length,
    'tones': [for (final t in r.tones) t.points],
  };
}

/// One seeded Long Tones set: a scoop in, a wobble, dropouts, the odd
/// cracked reading, lipping and a swelling level all come from the seed.
Map<String, Object?> playLongTones(
  LongTonesRegister reg,
  int seed, {
  int bpm = 60,
}) {
  final rng = math.Random(seed);
  final ms = toneMs(bpm);
  final tones = <(int, List<ToneReading>)>[];
  for (final midi in reg.notes) {
    final off = (rng.nextDouble() - 0.5) * 2 * (seed.isEven ? 6 : 20);
    final wobble = 1 + rng.nextDouble() * (seed.isEven ? 4 : 14);
    final lipBias = (rng.nextDouble() - 0.5) * 2 * (seed.isEven ? 4 : 25);
    final swell = rng.nextDouble() * (seed.isEven ? 1.5 : 9);
    final dropAt = rng.nextDouble() < 0.3 ? rng.nextInt(ms) : -1;
    final stopAt = rng.nextDouble() < 0.15
        ? ms ~/ 2 + rng.nextInt(ms ~/ 2)
        : ms;
    // The slide's reading never steady (out at 7th): no lipping readings.
    final noLip = rng.nextDouble() < 0.25;
    final rs = <ToneReading>[];
    for (var t = 20 + rng.nextInt(60); t < ms; t += 35 + rng.nextInt(15)) {
      final gap =
          (dropAt >= 0 && t >= dropAt && t < dropAt + 400) || t >= stopAt;
      final crack = rng.nextDouble() < 0.02;
      final scoop = t < 250 ? -30 * (1 - t / 250) : 0;
      final cents = gap
          ? null
          : crack
          ? 1200.0 + rng.nextDouble() * 20
          : off + scoop + (rng.nextDouble() - 0.5) * 2 * wobble;
      rs.add((
        ms: t,
        cents: cents,
        lip: gap || noLip || rng.nextDouble() < 0.05
            ? null
            : lipBias + (rng.nextDouble() - 0.5) * 6,
        level: gap
            ? null
            : 200 *
                  math
                      .pow(10, (swell * t / ms + (rng.nextDouble() - 0.5)) / 20)
                      .toDouble(),
      ));
    }
    tones.add((midi, rs));
  }
  final log = longTonesLog(tones);
  return {
    'name': '${reg.game} seed $seed at $bpm',
    'game': reg.game,
    'rules_version': LongTonesRules.version,
    'bpm': bpm,
    'cards': log,
    'expected': longTonesExpected(log, bpm),
  };
}

void main() {
  test('score vectors are current', () {
    final rounds = [
      for (final spec in allGameSpecs)
        for (
          var seed = 1;
          seed <=
              ([positionFlash, noteFlash, playTheNote].contains(spec) ? 4 : 2);
          seed++
        )
          playRound(spec, seed),
      for (final spec in [positionFlash, noteFlash, playTheNote])
        playRound(spec, 9, fast: true),
    ];
    final json =
        '${const JsonEncoder.withIndent('  ').convert({'about': 'Rounds and their scores from the app (test/score_vectors_test.dart).', 'rounds': rounds})}\n';
    final file = File(fixture);
    if (Platform.environment['UPDATE_VECTORS'] == '1' || !file.existsSync()) {
      file.writeAsStringSync(json);
    }
    expect(
      file.readAsStringSync(),
      json,
      reason:
          'The scoring changed: regenerate with UPDATE_VECTORS=1, '
          'bump the rules version, and update the server.',
    );
    final sets = [
      for (final reg in LongTonesRegister.values)
        for (var seed = 1; seed <= 2; seed++)
          playLongTones(reg, seed + 10 * reg.index),
      playLongTones(LongTonesRegister.high, 3, bpm: 72),
    ];
    final lt =
        '${jsonEncode({'about': 'Long Tones sets and their scores from the app (test/score_vectors_test.dart).', 'sets': sets})}\n';
    final ltFile = File(longTonesFixture);
    if (Platform.environment['UPDATE_VECTORS'] == '1' || !ltFile.existsSync()) {
      ltFile.writeAsStringSync(lt);
    }
    expect(
      ltFile.readAsStringSync(),
      lt,
      reason:
          'Long Tones scoring changed: regenerate with UPDATE_VECTORS=1, '
          'bump LongTonesRules.version, and update the server.',
    );
    // The sets cover tones that dropped out, sat off, and were spot on.
    final ex = sets.map((s) => s['expected'] as Map).toList();
    expect(ex.any((e) => (e['tones'] as List).contains(100)), isTrue);
    expect(
      ex.any((e) => (e['in_tune'] as int) < (e['answered'] as int)),
      isTrue,
    );
    expect(
      ex.any((e) => (e['tones'] as List).any((p) => (p as int) < 60)),
      isTrue,
    );

    final rangeRounds = [
      for (final level in RangeLevel.values)
        for (var seed = 1; seed <= 2; seed++)
          playRange(level, seed + 10 * level.index),
      playRange(RangeLevel.troposphere, 3),
    ];
    final rj =
        '${jsonEncode({'about': 'Range Expansion rounds and their scores from the app (test/score_vectors_test.dart).', 'rounds': rangeRounds})}\n';
    final rFile = File(rangeFixture);
    if (Platform.environment['UPDATE_VECTORS'] == '1' || !rFile.existsSync()) {
      rFile.writeAsStringSync(rj);
    }
    expect(
      rFile.readAsStringSync(),
      rj,
      reason:
          'Range Expansion scoring changed: regenerate with '
          'UPDATE_VECTORS=1, bump RangeRules.version, and update the server.',
    );
    final re = rangeRounds.map((r) => r['expected'] as Map).toList();
    expect(re.any((e) => e['cleared'] == true), isTrue);
    expect(re.any((e) => e['cleared'] == false), isTrue);

    final targetRounds = [
      for (final range in TargetRange.values)
        for (var seed = 1; seed <= 2; seed++)
          playTarget(range, seed + 10 * range.index),
    ];
    final tj =
        '${jsonEncode({'about': 'Target Practice rounds and their scores from the app (test/score_vectors_test.dart).', 'rounds': targetRounds})}\n';
    final tFile = File(targetFixture);
    if (Platform.environment['UPDATE_VECTORS'] == '1' || !tFile.existsSync()) {
      tFile.writeAsStringSync(tj);
    }
    expect(
      tFile.readAsStringSync(),
      tj,
      reason:
          'Target Practice scoring changed: regenerate with '
          'UPDATE_VECTORS=1, bump TargetRules.version, and update the server.',
    );
    final speedRounds = [
      for (final level in SpeedLevel.values)
        for (var seed = 0; seed < 6; seed++)
          playSpeed(level, seed + 10 * level.index),
    ];
    final sj =
        '${jsonEncode({'about': 'Slide Speed rounds and their scores from the app (test/score_vectors_test.dart).', 'rounds': speedRounds})}\n';
    final sFile = File(speedFixture);
    if (Platform.environment['UPDATE_VECTORS'] == '1' || !sFile.existsSync()) {
      sFile.writeAsStringSync(sj);
    }
    expect(
      sFile.readAsStringSync(),
      sj,
      reason:
          'Slide Speed scoring changed: regenerate with '
          'UPDATE_VECTORS=1, bump SpeedRules.version, and update the server.',
    );
    final se = speedRounds.map((r) => r['expected'] as Map).toList();
    expect(se.any((e) => e['top'] == null), isTrue); // nothing clean
    expect(se.any((e) => (e['top'] as int? ?? 0) >= 105), isTrue); // fast
    expect(se.any((e) => e['top'] == SpeedRules.ladder.last), isTrue);

    final te = targetRounds.map((r) => r['expected'] as Map).toList();
    expect(te.any((e) => (e['found'] as int) > 0), isTrue); // Xs
    expect(te.any((e) => (e['score'] as int) < 100), isTrue); // misses

    // The rounds exercise what they should.
    final all = rounds.map((r) => r['expected'] as Map).toList();
    expect(all.any((e) => e['found'] != e['answered']), isTrue); // misses
    expect(all.any((e) => (e['best_combo'] as int) >= 9), isTrue); // ×4
  });
}
