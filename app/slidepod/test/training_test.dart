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
      expect(t.routine, TrainDrill.values);

      await t.setInRoutine(TrainDrill.longTones, false);
      expect(t.routine, isNot(contains(TrainDrill.longTones)));

      // Kept for the next time the app opens, in the drills' order.
      await t.setInRoutine(TrainDrill.longTones, true);
      await t.setInRoutine(TrainDrill.targetPractice, false);
      expect(Training(prefs, a).routine, [
        TrainDrill.longTones,
        TrainDrill.alternateUniverse,
        TrainDrill.rangeExpansion,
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

    test('nothing playable in the routine: no dot', () async {
      final (a, _) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a);
      for (final d in TrainDrill.values.where((d) => d.built)) {
        await t.setInRoutine(d, false);
      }
      expect(t.routine, isNotEmpty);
      expect(t.playableRoutine, isEmpty);
      expect(t.dot, isFalse);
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

      expect(find.text('Sign in to train daily'), findsOneWidget);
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

      expect(find.text('Daily routine'), findsOneWidget);
      expect(find.text('DRILLS'), findsOneWidget);
      expect(find.byKey(const Key('drill-targetPractice-routine')), findsOneWidget);
      expect(find.byKey(const Key('drill-longTones-routine')), findsNothing);
      await tester.tap(find.byKey(const Key('train-start')));
      expect(started, 1);

      // Nothing built left in it: Start is off.
      await t.setInRoutine(TrainDrill.alternateUniverse, false);
      await tester.pump();
      final start = tester.widget<FilledButton>(find.byKey(const Key('train-start')));
      expect(start.onPressed, isNull);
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

    testWidgets('Training › Daily routine: a switch per drill, kept', (tester) async {
      final (a, _) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a);
      await tester.pumpWidget(MaterialApp(home: ProfileScreen(account: a, training: t)));

      expect(find.text('efm'), findsOneWidget);
      expect(find.text('Signed in with Google'), findsOneWidget);

      await tester.tap(find.byKey(const Key('profile-training')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('profile-routine')));
      await tester.pumpAndSettle();

      expect(find.byType(Switch), findsNWidgets(TrainDrill.values.length));
      await tester.tap(find.descendant(
          of: find.byKey(const Key('routine-rangeExpansion')),
          matching: find.byType(Switch)));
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

    testWidgets('each routine switch is named by its drill', (tester) async {
      final handle = tester.ensureSemantics();
      final (a, _) = await signedInAccount();
      final t = Training(await SharedPreferences.getInstance(), a);
      await tester.pumpWidget(MaterialApp(home: RoutineSettingsScreen(training: t)));
      for (final d in TrainDrill.values) {
        expect(
            tester.getSemantics(find.byKey(Key('routine-${d.name}'))),
            matchesSemantics(
                label: '${d.title}\n${d.blurb}',
                hasToggledState: true,
                isToggled: true,
                hasEnabledState: true,
                isEnabled: true,
                isFocusable: true,
                hasTapAction: true,
                hasFocusAction: true));
      }
      handle.dispose();
    });
  });
}
