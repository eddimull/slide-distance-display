import 'dart:ui' show CheckedState;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slidepod/account.dart';
import 'package:slidepod/profile_screen.dart';
import 'package:slidepod/slide_calibration.dart';
import 'package:slidepod/train_screen.dart';
import 'package:slidepod/training.dart';

import 'account_test.dart' show FakeServer, account, signedIn;

Future<(Account, FakeServer)> signedInAccount({String name = 'efm'}) async {
  final (a, server) = await account();
  server.routes['POST /api/auth/google'] = (
    200,
    {
      'token': 'tok-1',
      'user': {'id': 7, 'display_name': name},
      'needs_name': false,
    }
  );
  await a.signInWithGoogle('google-id-token');
  return (a, server);
}

TrainContext trainContext(Training t) => TrainContext(
      frames: const Stream.empty(),
      cal: SlideCalibration(),
      training: t,
      account: t.account,
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Training', () {
    test('signed out: no routine, no dot', () async {
      final (a, _) = await account();
      final t = Training(await SharedPreferences.getInstance(), a);
      expect(t.hasRoutine, isFalse);
      expect(t.routine, isEmpty);
      expect(t.dot, isFalse);
    });

    test('the routine starts with every drill and keeps what the player picks',
        () async {
      final (a, _) = await signedInAccount();
      final prefs = await SharedPreferences.getInstance();
      final t = Training(prefs, a);
      expect(t.routine, TrainDrill.defaultRoutine);
      // Every drill but the Multitracks, which the player can add.
      expect(TrainDrill.defaultRoutine, [
        for (final d in TrainDrill.values)
          if (d != TrainDrill.multitrack && d != TrainDrill.multitrackF) d
      ]);
      await t.setInRoutine(TrainDrill.multitrack, true);
      await t.setInRoutine(TrainDrill.multitrackF, true);
      expect(t.routine.toSet(), TrainDrill.values.toSet());
      await t.setInRoutine(TrainDrill.multitrack, false);
      await t.setInRoutine(TrainDrill.multitrackF, false);

      await t.setInRoutine(TrainDrill.longTones, false);
      expect(t.routine, isNot(contains(TrainDrill.longTones)));

      // Kept for the next time the app opens, in the drills' order.
      await t.setInRoutine(TrainDrill.longTones, true);
      await t.setInRoutine(TrainDrill.targetPractice, false);
      expect(Training(prefs, a).routine, [
        TrainDrill.longTones,
        TrainDrill.alternateUniverse,
        TrainDrill.rangeExpansion,
        TrainDrill.slideSpeed,
        TrainDrill.clefReading,
      ]);
    });

    test('done today is on the player\'s own day', () async {
      final (a, _) = await signedInAccount();
      final prefs = await SharedPreferences.getInstance();
      var now = DateTime(2026, 12, 13, 23, 50);
      final t = Training(prefs, a, now: () => now);
      expect(t.doneToday, isFalse);
      await t.markDoneToday();
      expect(t.doneToday, isTrue);
      now = DateTime(2026, 12, 14, 0, 5);
      expect(t.doneToday, isFalse);
    });

    test('nothing playable in the routine (an alto): no dot', () async {
      final (a, _) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a,
          horn: () => Horn.alto);
      expect(t.routine, isNotEmpty);
      expect(t.playableRoutine, isEmpty);
      expect(t.dot, isFalse);
    });
  });

  group('Training on the server', () {
    // Sunday 13 December 2026, evening.
    DateTime now() => DateTime(2026, 12, 13, 19, 30);

    test('drills are named as the server names them', () {
      expect(TrainDrill.alternateUniverse.wire, 'alternate_universe');
      expect(TrainDrill.targetPractice.wire, 'target_practice');
      for (final d in TrainDrill.values) {
        expect(TrainDrill.fromWire(d.wire), d);
      }
      expect(TrainDrill.fromWire('juggling'), isNull);
    });

    test('loading takes the routine and today\'s done from the server',
        () async {
      final (a, server) = await signedInAccount();
      server.routes['GET /api/me/training?today=2026-12-13'] = (
        200,
        {
          'routine': ['long_tones', 'alternate_universe'],
          'days': ['2026-12-12', '2026-12-13'],
          'streak': 2,
          'longest': 5,
          'sessions': [],
          'trends': [],
        }
      );
      final t = Training(await SharedPreferences.getInstance(), a, now: now);
      expect(t.doneToday, isFalse);
      await t.load();
      expect(t.routine, [TrainDrill.longTones, TrainDrill.alternateUniverse]);
      expect(t.doneToday, isTrue);
      expect(t.history!.streak, 2);
      expect(t.history!.longest, 5);
    });

    test('a routine with nothing picked on the server is every drill',
        () async {
      final (a, server) = await signedInAccount();
      server.routes['GET /api/me/training'] = (200, {'routine': null});
      final t = Training(await SharedPreferences.getInstance(), a, now: now);
      await t.load();
      expect(t.routine, TrainDrill.defaultRoutine);
    });

    test('changes are sent; made offline, they go with the next load',
        () async {
      final (a, server) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a, now: now);

      server.routes['PUT /api/me/training/routine'] = (200, {});
      await t.setInRoutine(TrainDrill.targetPractice, false);
      expect(server.bodyOf('PUT', '/me/training/routine'), {
        'routine': [
          'long_tones',
          'alternate_universe',
          'range_expansion',
          'slide_speed',
          'clef_reading',
        ],
      });

      // Offline: kept here, and today still counts as done.
      server.routes.clear();
      await t.setInRoutine(TrainDrill.longTones, false);
      await t.setInRoutine(TrainDrill.slideSpeed, false);
      await t.setInRoutine(TrainDrill.clefReading, false);
      await t.markDoneToday();
      expect(t.doneToday, isTrue);
      expect(t.routine, [TrainDrill.alternateUniverse, TrainDrill.rangeExpansion]);

      server.routes['PUT /api/me/training/routine'] = (200, {});
      server.routes['PUT /api/me/training/days/2026-12-13'] = (200, {});
      server.routes['GET /api/me/training'] = (
        200,
        {
          'routine': ['alternate_universe', 'range_expansion'],
          'days': ['2026-12-13'],
        }
      );
      await t.load();
      expect(server.bodyOf('PUT', '/me/training/routine'), {
        'routine': ['alternate_universe', 'range_expansion'],
      });
      expect(server.last('PUT', '/me/training/days/2026-12-13'), isNotNull);

      // Sent once.
      final sent = server.requests.length;
      await t.load();
      expect(server.requests.length, sent + 1);
    });

    test('every drill on the server replaces a subset kept here', () async {
      final (a, server) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a, now: now);
      server.routes['PUT /api/me/training/routine'] = (200, {});
      await t.setInRoutine(TrainDrill.longTones, false);
      server.routes['GET /api/me/training'] = (200, {'routine': null});
      await t.load();
      expect(t.routine, TrainDrill.defaultRoutine);
    });

    test('an edit made while loading isn\'t undone by the load', () async {
      final (a, server) = await signedInAccount();
      final prefs = await SharedPreferences.getInstance();
      final t = Training(prefs, a, now: now);
      server.routes['GET /api/me/training'] = (
        200,
        {'routine': ['target_practice', 'long_tones', 'alternate_universe', 'range_expansion']}
      );
      // The edit's PUT fails (offline for it): it waits to be sent.
      final loading = t.load();
      await t.setInRoutine(TrainDrill.longTones, false);
      await loading;
      expect(t.routine, isNot(contains(TrainDrill.longTones)));
      expect(prefs.getBool('training_routine_unsent_7'), isTrue);

      // Sent with the next load, then the server's copy is the edit.
      server.routes['PUT /api/me/training/routine'] = (200, {});
      await t.load();
      expect(server.bodyOf('PUT', '/me/training/routine'), {
        'routine': [
          'target_practice',
          'alternate_universe',
          'range_expansion',
          'slide_speed',
          'clef_reading',
        ],
      });
    });

    test('an edit sent clears an earlier one waiting', () async {
      final (a, server) = await signedInAccount();
      final prefs = await SharedPreferences.getInstance();
      final t = Training(prefs, a, now: now);
      await t.setInRoutine(TrainDrill.longTones, false); // offline
      expect(prefs.getBool('training_routine_unsent_7'), isTrue);
      server.routes['PUT /api/me/training/routine'] = (200, {});
      await t.setInRoutine(TrainDrill.targetPractice, false);
      expect(prefs.getBool('training_routine_unsent_7'), isNull);
    });

    test('signed out by the server mid-send: the retry stays the player\'s',
        () async {
      final (a, server) = await signedInAccount();
      final prefs = await SharedPreferences.getInstance();
      final t = Training(prefs, a, now: now);
      server.routes['PUT /api/me/training/routine'] = (401, {'message': 'Unauthenticated.'});
      server.routes['PUT /api/me/training/days/2026-12-13'] = (401, {'message': 'Unauthenticated.'});
      await t.setInRoutine(TrainDrill.longTones, false);
      expect(a.signedIn, isFalse);
      expect(prefs.getBool('training_routine_unsent_7'), isTrue);
      expect(prefs.getKeys().where((k) => k.endsWith('_null')), isEmpty);
    });

    test('the routine done today is sent as the player\'s day', () async {
      final (a, server) = await signedInAccount();
      server.routes['PUT /api/me/training/days/2026-12-13'] = (200, {});
      server.routes['GET /api/me/training'] = (200, {'days': ['2026-12-13'], 'streak': 1});
      final t = Training(await SharedPreferences.getInstance(), a, now: now);
      await t.markDoneToday();
      expect(server.last('PUT', '/me/training/days/2026-12-13'), isNotNull);
      expect(t.history!.streak, 1);
    });

    testWidgets('Profile › Training: streak, calendar, trend, sessions',
        (tester) async {
      final (a, server) = await signedInAccount();
      server.routes['GET /api/me/training'] = (
        200,
        {
          'routine': null,
          'days': ['2026-11-30', '2026-12-11', '2026-12-12'],
          'streak': 2,
          'longest': 14,
          'sessions': [
            {
              'day': '2026-12-12',
              'minutes': 2,
              'drills': [
                {'drill': 'alternate_universe', 'rounds': 3, 'best': 4860}
              ],
            },
          ],
          'trends': [
            {
              'drill': 'alternate_universe',
              'weeks': [null, 3900, null, null, null, 4100, null, 4860],
            },
          ],
        }
      );
      final t = Training(await SharedPreferences.getInstance(), a, now: now);
      // A phone's height of page: all of it laid out.
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: ProfileTrainingScreen(training: t)));
      await tester.pumpAndSettle();

      expect(find.text('2 days'), findsNWidgets(2)); // streak, this month
      expect(find.text('14 days'), findsOneWidget);
      expect(find.text('December 2026'), findsOneWidget);
      expect(find.byKey(const Key('cal-2026-12-12-done')), findsOneWidget);
      expect(find.byKey(const Key('cal-2026-12-13')), findsOneWidget);
      expect(find.bySemanticsLabel('December 12, routine done'), findsOneWidget);
      expect(find.bySemanticsLabel('December 13, today'), findsOneWidget);
      expect(find.byTooltip('Previous month'), findsOneWidget);

      expect(find.text('Best round · was 3,900'), findsOneWidget);
      expect(find.text('4,860'), findsOneWidget);
      expect(find.text('Sat, Dec 12'), findsOneWidget);
      expect(find.text('Alternate Universe 4,860'), findsOneWidget);
      expect(find.text('2 min'), findsOneWidget);

      // Back a month: the 30th of November was done; no further forward
      // than this month.
      expect(tester.widget<IconButton>(find.byKey(const Key('cal-next'))).onPressed, isNull);
      await tester.tap(find.byKey(const Key('cal-prev')));
      await tester.pump();
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.byKey(const Key('cal-2026-11-30-done')), findsOneWidget);
    });

    testWidgets('Profile › Training: Range Expansion reads as notes',
        (tester) async {
      final (a, server) = await signedInAccount();
      server.routes['GET /api/me/training'] = (
        200,
        {
          'sessions': [
            {
              'day': '2026-12-12',
              'minutes': 4,
              'drills': [
                {'drill': 'range_expansion', 'rounds': 3, 'best': 71, 'lowest': 28},
              ],
            },
          ],
          'trends': [
            {
              'drill': 'range_expansion',
              'weeks': [null, null, 69, null, null, null, null, 71],
            },
          ],
        }
      );
      final t = Training(await SharedPreferences.getInstance(), a, now: now);
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: ProfileTrainingScreen(training: t)));
      await tester.pumpAndSettle();
      expect(find.text('Highest · was A4'), findsOneWidget);
      expect(find.text('B4'), findsOneWidget);
      expect(find.text('Range Expansion up to B4 · down to E1'), findsOneWidget);
    });

    testWidgets('Profile › Training offline: says so, routine still there',
        (tester) async {
      final (a, _) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a, now: now);
      await tester.pumpWidget(MaterialApp(home: ProfileTrainingScreen(training: t)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('training-offline')), findsOneWidget);
      expect(find.byKey(const Key('profile-routine')), findsOneWidget);
    });
  });

  group('Account provider', () {
    test('kept from the sign-in, gone with sign-out', () async {
      final (a, server) = await account();
      server.routes['POST /api/auth/apple'] = (200, signedIn);
      await a.signInWithApple('apple-id-token');
      expect(a.provider, 'apple');
      server.routes['POST /api/auth/sign-out'] = (204, null);
      await a.signOut();
      expect(a.provider, isNull);
    });
  });

  group('Train tab', () {
    testWidgets('signed out: sign in for the routine; drills to try, not kept',
        (tester) async {
      final (a, _) = await account();
      final t = Training(await SharedPreferences.getInstance(), a);
      await tester.pumpWidget(MaterialApp(home: TrainScreen(train: trainContext(t))));

      expect(find.text('Sign in to practise daily'), findsOneWidget);
      expect(find.byKey(const Key('train-sign-in')), findsOneWidget);
      expect(find.text("TRY A DRILL · RESULTS AREN'T KEPT"), findsOneWidget);
      for (final d in TrainDrill.values) {
        expect(find.text(d.title), findsOneWidget);
      }
      expect(find.byKey(const Key('train-start')), findsNothing);
    });

    testWidgets('signed in: today\'s routine; Start plays it', (tester) async {
      final (a, _) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a);
      await t.setInRoutine(TrainDrill.longTones, false);
      var started = 0;
      await tester.pumpWidget(MaterialApp(
          home: TrainScreen(train: trainContext(t), onStart: () => started++)));

      expect(find.text('TODAY · DAILY ROUTINE'), findsOneWidget);
      expect(find.text('${TrainDrill.defaultRoutine.length - 1} drills'), findsOneWidget);
      expect(find.text('INDIVIDUAL DRILLS'), findsOneWidget);
      expect(find.byKey(const Key('drill-targetPractice-routine')), findsOneWidget);
      expect(find.byKey(const Key('drill-longTones-routine')), findsNothing);
      await tester.tap(find.byKey(const Key('train-start')));
      expect(started, 1);

      // Edit opens the routine.
      await tester.tap(find.byKey(const Key('routine-edit')));
      await tester.pumpAndSettle();
      expect(find.byType(RoutineScreen), findsOneWidget);
      await tester.scrollUntilVisible(
          find.byKey(const Key('routine-done')), 200,
          scrollable: find.byType(Scrollable).last);
      await tester.tap(find.byKey(const Key('routine-done')));
      await tester.pumpAndSettle();

      // Nothing left in it: pick drills instead of Start.
      for (final d in TrainDrill.values) {
        await t.setInRoutine(d, false);
      }
      await tester.pump();
      expect(find.byKey(const Key('train-start')), findsNothing);
      expect(find.byKey(const Key('train-pick')), findsOneWidget);
    });
  });

  group('Profile', () {
    testWidgets('signed out: only the account opens', (tester) async {
      final (a, _) = await account();
      final t = Training(await SharedPreferences.getInstance(), a);
      await tester.pumpWidget(
          MaterialApp(home: ProfileScreen(account: a, training: t, onScores: () {})));

      expect(find.text('Not signed in'), findsOneWidget);
      expect(find.text('Sign in to use'), findsNWidgets(3));
      expect(find.byKey(const Key('profile-scores')), findsOneWidget);
    });

    testWidgets('Training › Daily routine: a box per drill, kept', (tester) async {
      final (a, _) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a);
      await tester.pumpWidget(MaterialApp(home: ProfileScreen(account: a, training: t)));

      expect(find.text('efm'), findsOneWidget);
      expect(find.text('Signed in with Google'), findsOneWidget);

      await tester.tap(find.byKey(const Key('profile-training')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('profile-routine')));
      await tester.pumpAndSettle();

      expect(find.byType(Checkbox), findsNWidgets(TrainDrill.values.length));
      await tester.tap(find.descendant(
          of: find.byKey(const Key('routine-rangeExpansion')),
          matching: find.byType(Checkbox)));
      await tester.pumpAndSettle();
      expect(t.routine, isNot(contains(TrainDrill.rangeExpansion)));
    });

    testWidgets('Pods: fetched on opening, by name and serial; unlink asks first',
        (tester) async {
      final (a, server) = await signedInAccount();
      // The load at sign-in failed (offline): nothing yet.
      expect(a.pods, isEmpty);
      server.routes['GET /api/pods'] = (
        200,
        {
          'pods': [
            {'id': 3, 'serial': 'A1B2C3D4E5F6', 'name': 'Bass pod', 'firmware': '0.6.7'},
          ]
        }
      );
      await tester.pumpWidget(MaterialApp(home: PodsScreen(account: a)));
      await tester.pumpAndSettle();

      expect(find.text('Bass pod'), findsOneWidget);
      expect(find.text('A1B2C3D4E5F6 · firmware 0.6.7'), findsOneWidget);

      server.routes['DELETE /api/pods/3'] = (204, null);
      await tester.tap(find.byKey(const Key('unlink-3')));
      await tester.pumpAndSettle();
      expect(find.text('Unlink Bass pod?'), findsOneWidget);
      await tester.tap(find.text('Unlink'));
      await tester.pumpAndSettle();
      expect(server.last('DELETE', '/pods/3'), isNotNull);
      expect(find.text('Bass pod'), findsNothing);
    });

    testWidgets('each routine box is named by its drill', (tester) async {
      final handle = tester.ensureSemantics();
      final (a, _) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a);
      await tester.pumpWidget(MaterialApp(home: RoutineScreen(training: t)));
      for (final (i, d) in TrainDrill.defaultRoutine.indexed) {
        final node = tester.getSemantics(find.byKey(Key('routine-${d.name}')));
        expect(node.label, '${d.title}\n${d.blurb}\n${i + 1}');
        expect(node.getSemanticsData().flagsCollection.isChecked, CheckedState.isTrue);
      }
      // Not in it until the player adds it.
      for (final k in ['routine-multitrack', 'routine-multitrackF']) {
        final m = tester.getSemantics(find.byKey(Key(k)));
        expect(m.getSemanticsData().flagsCollection.isChecked, CheckedState.isFalse);
      }
      handle.dispose();
    });
  });
}
