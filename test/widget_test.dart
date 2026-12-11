import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fittrack/app/fit_track_app.dart';

import 'fakes/fake_profile_repositories.dart';

import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/main.dart' as fittrack_entry;

import 'fakes/fake_auth_repository.dart';
import 'fakes/fake_appearance_preference_repository.dart';

void main() {
  const destinations = ['Home', 'Workouts', 'Nutrition', 'Progress', 'Profile'];

  testWidgets(
    'startup keeps FitTrack available when Supabase config is absent',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await fittrack_entry.main();
      await tester.pumpAndSettle();

      expect(find.text('FitTrack'), findsOneWidget);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('shows all five navigation destinations in order', (
    tester,
  ) async {
    await _pumpAuthenticated(tester);

    final navigationDestinations = tester.widgetList<NavigationDestination>(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byType(NavigationDestination),
      ),
    );
    expect(
      navigationDestinations.map((destination) => destination.label),
      destinations,
    );
    final navigationBar = tester.widget<NavigationBar>(
      find.byType(NavigationBar),
    );
    expect(navigationBar.selectedIndex, 0);
  });

  testWidgets(
    'selecting each destination shows its screen and updates selection',
    (tester) async {
      await _pumpAuthenticated(tester);

      expect(find.byKey(const Key('home_welcome_heading')), findsOneWidget);

      const screenTitles = ['Workouts', 'Nutrition', 'Progress', 'Profile'];
      const emptyStates = [
        'Exercise Library',
        'Food Library',
        'Workout analytics require an available signed-in workout service.',
        'Your personal space is ready to be shaped.',
      ];

      for (var index = 1; index < destinations.length; index++) {
        await tester.tap(find.text(destinations[index]).last);
        await tester.pumpAndSettle();

        expect(find.text(screenTitles[index - 1]).first, findsOneWidget);
        if (index == 4) {
          expect(find.text('Personal information'), findsOneWidget);
          expect(find.text('Fitness details'), findsOneWidget);
        } else if (index == 2) {
          expect(find.text('Overview'), findsOneWidget);
          expect(find.text('Meal data is unavailable'), findsOneWidget);
        } else {
          expect(find.text(emptyStates[index - 1]), findsOneWidget);
        }
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          index,
        );
      }

      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home_welcome_heading')), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
    },
  );

  testWidgets('system light and dark appearances remain supported', (
    tester,
  ) async {
    tester.binding.platformDispatcher.platformBrightnessTestValue =
        Brightness.light;
    addTearDown(
      tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
    );

    await _pumpAuthenticated(tester);
    expect(
      Theme.of(tester.element(find.byType(NavigationBar))).brightness,
      Brightness.light,
    );

    tester.binding.platformDispatcher.platformBrightnessTestValue =
        Brightness.dark;
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(NavigationBar))).brightness,
      Brightness.dark,
    );

    expect(AppTheme.light.useMaterial3, isTrue);
    expect(AppTheme.dark.useMaterial3, isTrue);
  });

  testWidgets('app resume refreshes the active destination once', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final auth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
    );
    final profiles = FakeProfileRepositories(
      existingProfile: existingPersonalProfile(),
      existingFitnessProfile: existingFitnessProfile(),
    );
    await tester.pumpWidget(
      FitTrackApp(
        authRepository: auth,
        profileRepositories: profiles.bundle,
        sessionController: AuthSessionController(auth),
        appearancePreferenceRepository: FakeAppearancePreferenceRepository(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    final callsAfterFirstVisit = profiles.profile.loadCalls;
    await tester.tap(find.text('Workouts').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    expect(profiles.profile.loadCalls, greaterThan(callsAfterFirstVisit));
    final callsBeforeResume = profiles.profile.loadCalls;

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(profiles.profile.loadCalls, greaterThan(callsBeforeResume));

    final callsAfterResume = profiles.profile.loadCalls;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(profiles.profile.loadCalls, callsAfterResume);
  });

  testWidgets('narrow layout has no overflow and retains scroll position', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpAuthenticated(tester);
    expect(find.byKey(const Key('home_welcome_heading')), findsOneWidget);
    expect(tester.takeException(), isNull);

    final homeScrollable = find.byType(ListView).first;
    await tester.drag(homeScrollable, const Offset(0, -160));
    await tester.pumpAndSettle();
    final initialScrollOffset = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    expect(initialScrollOffset, greaterThan(0));

    for (final destination in destinations.skip(1)) {
      await tester.tap(find.text(destination).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    final restoredScrollOffset = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;

    expect(restoredScrollOffset, initialScrollOffset);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpAuthenticated(WidgetTester tester) async {
  final repository = FakeAuthRepository(
    initialStatus: AuthSessionStatus.authenticated,
  );
  final profiles = FakeProfileRepositories(
    existingProfile: existingPersonalProfile(),
    existingFitnessProfile: existingFitnessProfile(),
  );
  await tester.pumpWidget(
    FitTrackApp(
      authRepository: repository,
      profileRepositories: profiles.bundle,
      sessionController: AuthSessionController(repository),
      appearancePreferenceRepository: FakeAppearancePreferenceRepository(),
    ),
  );
  await tester.pumpAndSettle();
}
