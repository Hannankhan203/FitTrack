import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fittrack/app/fit_track_app.dart';

import 'fakes/fake_profile_repositories.dart';

import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_surface_colors.dart';
import 'package:fittrack/core/theme/app_typography.dart';
import 'package:fittrack/core/theme/app_gradients.dart';
import 'package:fittrack/core/theme/app_colors.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/shared/widgets/destination_page.dart';
import 'package:fittrack/core/config/supabase_environment_loader.dart';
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
      await fittrack_entry.startFitTrack(
        environmentLoader: SupabaseEnvironmentLoader(
          bundle: _EmptyEnvironmentBundle(),
        ),
      );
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
        } else if (index == 3) {
          // Progress is a complete analytics destination. Its workout-service
          // fallback is asserted in Progress-specific coverage rather than
          // coupled to this shell-navigation smoke test.
          expect(find.text('Long-term progress'), findsOneWidget);
        } else if (index == 1) {
          expect(find.text('Exercise Library'), findsOneWidget);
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

  test('shared themes expose semantic colors and component dimensions', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final status = theme.extension<AppSemanticColors>();
      expect(status, isNotNull);
      expect(status!.success, isNot(status.onSuccess));
      expect(status.warningContainer, isNot(status.onWarningContainer));
      expect(status.infoContainer, isNot(status.onInfoContainer));
      expect(theme.useMaterial3, isTrue);
      final filledButtonStyle = theme.filledButtonTheme.style!;
      expect(filledButtonStyle.shape, isNotNull);
      expect(
        filledButtonStyle.minimumSize!.resolve({}),
        const Size(AppSizes.minimumTapTarget, AppSizes.buttonHeight),
      );
      expect(
        theme.iconButtonTheme.style!.minimumSize!.resolve({})!.width,
        AppSizes.iconButton,
      );
      expect(theme.textTheme.bodySmall, isNotNull);
      expect(theme.textTheme.labelSmall, isNotNull);
    }
  });

  test(
    'visual identity tokens cover both themes and accessible brand pairs',
    () {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        expect(theme.useMaterial3, isTrue);
        expect(
          theme.textTheme.headlineMedium?.fontFamily,
          AppTypography.headingFamily,
        );
        expect(
          theme.textTheme.bodyMedium?.fontFamily,
          AppTypography.bodyFamily,
        );
        expect(theme.extension<AppSurfaceColors>(), isNotNull);
        expect(theme.extension<AppSemanticColors>(), isNotNull);
      }

      expect(AppGradients.brand.colors, [
        AppColors.electricBlue,
        AppColors.violet,
      ]);
      expect(
        AppTypography.metricLarge(Brightness.light).fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      expect(
        _contrast(
          AppTheme.light.colorScheme.primary,
          AppTheme.light.colorScheme.onPrimary,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(
          AppTheme.light.colorScheme.secondary,
          AppTheme.light.colorScheme.onSecondary,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(
          AppTheme.light.colorScheme.tertiary,
          AppTheme.light.colorScheme.onTertiary,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(
          AppTheme.dark.colorScheme.primary,
          AppTheme.dark.colorScheme.onPrimary,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(
          AppTheme.dark.colorScheme.secondary,
          AppTheme.dark.colorScheme.onSecondary,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(
          AppTheme.dark.colorScheme.tertiary,
          AppTheme.dark.colorScheme.onTertiary,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(ThemeData.lerp(AppTheme.light, AppTheme.dark, 0.5), isNotNull);
    },
  );

  testWidgets('shared destination layout supports narrow 200 percent text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final theme in [AppTheme.light, AppTheme.dark]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: DestinationPage(
              title: 'A longer responsive screen title',
              description: 'Supporting information remains readable at larger text sizes.',
              icon: Icons.info_outline,
              emptyMessage: 'This empty state explains the next useful action without clipping.',
              action: FilledButton(
                onPressed: () {},
                child: const Text('Continue to the next step'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('A longer responsive screen title'), findsOneWidget);
      expect(find.text('Continue to the next step'), findsOneWidget);
      expect(
        tester.getSize(find.byType(FilledButton)).height,
        greaterThanOrEqualTo(AppSizes.minimumTapTarget),
      );
    }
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

    final homeScrollView = find.byKey(const Key('home_dashboard_scroll_view'));
    expect(homeScrollView, findsOneWidget);
    final homeScrollable = find.descendant(
      of: homeScrollView,
      matching: find.byType(Scrollable),
    );
    expect(homeScrollable, findsOneWidget);
    await tester.drag(homeScrollable, const Offset(0, -160));
    await tester.pumpAndSettle();
    final initialScrollOffset = tester
        .state<ScrollableState>(homeScrollable)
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
        .state<ScrollableState>(homeScrollable)
        .position
        .pixels;

    expect(restoredScrollOffset, initialScrollOffset);
    expect(tester.takeException(), isNull);
  });
}

double _contrast(Color first, Color second) {
  final firstLuminance = first.computeLuminance();
  final secondLuminance = second.computeLuminance();
  final brighter = firstLuminance > secondLuminance
      ? firstLuminance
      : secondLuminance;
  final darker = firstLuminance > secondLuminance
      ? secondLuminance
      : firstLuminance;
  return (brighter + 0.05) / (darker + 0.05);
}

class _EmptyEnvironmentBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData(0);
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
