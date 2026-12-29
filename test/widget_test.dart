import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fittrack/app/fit_track_app.dart';

import 'fakes/fake_profile_repositories.dart';

import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_surface_colors.dart';
import 'package:fittrack/core/theme/app_typography.dart';
import 'package:fittrack/core/theme/app_colors.dart';
import 'package:fittrack/core/theme/app_iconography.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/shared/widgets/destination_page.dart';
import 'package:fittrack/shared/widgets/fit_track_logo_mark.dart';
import 'package:fittrack/core/config/supabase_environment_loader.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_page.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/progress/presentation/progress_page.dart';
import 'package:fittrack/features/workouts/presentation/workouts_page.dart';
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
        environmentLoader: SupabaseEnvironmentLoader(environment: const {}),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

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
        of: find.byKey(const Key('app_navigation_bar')),
        matching: find.byType(NavigationDestination),
      ),
    );
    expect(
      navigationDestinations.map((destination) => destination.label),
      destinations,
    );
    final navigationIcons = tester.widgetList<FitTrackIcon>(
      find.descendant(
        of: find.byKey(const Key('app_navigation_bar')),
        matching: find.byType(FitTrackIcon),
      ),
    );
    expect(navigationIcons, hasLength(destinations.length));
    expect(
      navigationIcons.every((icon) => icon.size == AppIconSizes.navigation),
      isTrue,
    );
    final navigationBar = tester.widget<NavigationBar>(
      find.byKey(const Key('app_navigation_bar')),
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
        await _pumpSettleSafe(tester);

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
              .widget<NavigationBar>(
                find.byKey(const Key('app_navigation_bar')),
              )
              .selectedIndex,
          index,
        );
      }

      await tester.tap(find.text('Home').last);
      await _pumpSettleSafe(tester);
      expect(find.byKey(const Key('home_welcome_heading')), findsOneWidget);
      expect(
        tester
            .widget<NavigationBar>(find.byKey(const Key('app_navigation_bar')))
            .selectedIndex,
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
      Theme.of(tester.element(find.byKey(const Key('app_navigation_bar'))))
          .brightness,
      Brightness.light,
    );

    tester.binding.platformDispatcher.platformBrightnessTestValue =
        Brightness.dark;
    await _pumpSettleSafe(tester);
    expect(
      Theme.of(tester.element(find.byKey(const Key('app_navigation_bar'))))
          .brightness,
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
        expect(theme.extension<AppBrandColors>(), isNotNull);
      }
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

  testWidgets('bundled variable fonts and weight roles are available', (
    tester,
  ) async {
    final plusJakarta = await rootBundle.load(
      'assets/fonts/PlusJakartaSans-Variable.ttf',
    );
    final inter = await rootBundle.load('assets/fonts/Inter-Variable.ttf');
    expect(plusJakarta.lengthInBytes, greaterThan(100000));
    expect(inter.lengthInBytes, greaterThan(500000));

    final textTheme = AppTypography.textTheme(Brightness.light);
    expect(textTheme.displayLarge?.fontWeight, FontWeight.w700);
    expect(textTheme.headlineMedium?.fontWeight, FontWeight.w700);
    expect(textTheme.titleMedium?.fontWeight, FontWeight.w600);
    expect(textTheme.bodyLarge?.fontWeight, FontWeight.w400);
    expect(textTheme.labelMedium?.fontWeight, FontWeight.w600);
    expect(textTheme.bodyLarge?.fontVariations, const [
      FontVariation('opsz', 16),
    ]);
    expect(AppTypography.metricLarge(Brightness.light).fontSize, 32);
    expect(
      AppTypography.metricLarge(Brightness.light).fontWeight,
      FontWeight.w700,
    );
    expect(AppTypography.metricMedium(Brightness.light).fontSize, 20);
    expect(
      AppTypography.metricCompact(Brightness.light).fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
    expect(AppTypography.metricSmall(Brightness.light).fontSize, 14);
  });

  testWidgets(
    'icon roles, sizes, contrast, and semantic labels are centralized',
    (tester) async {
      expect(AppIconSizes.small, 16);
      expect(AppIconSizes.standard, 20);
      expect(AppIconSizes.navigation, 24);
      expect(AppIconSizes.feature, 28);
      expect(AppIconSizes.emptyState, 40);
      expect(AppIconSizes.illustration, 48);

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: Center(
                child: FitTrackIcon(
                  icon: Icons.restaurant_outlined,
                  size: AppIconSizes.navigation,
                  role: AppIconRole.nutrition,
                  semanticLabel: 'Nutrition icon',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(Scaffold));
        final icon = tester.widget<Icon>(find.byType(Icon));
        expect(icon.size, AppIconSizes.navigation);
        expect(icon.semanticLabel, 'Nutrition icon');
        expect(
          icon.color,
          theme.brightness == Brightness.light
              ? AppColors.deepCoral
              : theme.colorScheme.tertiary,
        );

        final surfaces = theme.extension<AppSurfaceColors>()!;
        for (final role in AppIconRole.values) {
          final color = AppIconStyle.colorFor(context, role);
          final background = role == AppIconRole.disabled
              ? surfaces.disabled
              : surfaces.base;
          expect(
            _contrast(color, background),
            greaterThanOrEqualTo(3),
            reason: '$role must remain distinguishable from its surface',
          );
        }
      }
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
    await _pumpSettleSafe(tester);
    await tester.tap(find.text('Profile').last);
    await _pumpSettleSafe(tester);
    final callsAfterFirstVisit = profiles.profile.loadCalls;
    await tester.tap(find.text('Workouts').last);
    await _pumpSettleSafe(tester);
    await tester.tap(find.text('Profile').last);
    await _pumpSettleSafe(tester);
    expect(profiles.profile.loadCalls, greaterThan(callsAfterFirstVisit));
    final callsBeforeResume = profiles.profile.loadCalls;

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _pumpSettleSafe(tester);
    expect(profiles.profile.loadCalls, greaterThan(callsBeforeResume));

    final callsAfterResume = profiles.profile.loadCalls;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _pumpSettleSafe(tester);
    expect(profiles.profile.loadCalls, callsAfterResume);
  });

  testWidgets(
    'active Home destination refreshes once on genuine resume and ignores duplicate resumed',
    (tester) async {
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
      await _pumpSettleSafe(tester);
      final profileBeforeResume = profiles.profile.loadCalls;
      final fitnessBeforeResume = profiles.fitness.loadCalls;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpSettleSafe(tester);

      expect(profiles.profile.loadCalls, profileBeforeResume + 1);
      expect(profiles.fitness.loadCalls, fitnessBeforeResume + 1);

      // A repeated resumed event without backgrounding must not trigger reads.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpSettleSafe(tester);
      expect(profiles.profile.loadCalls, profileBeforeResume + 1);
      expect(profiles.fitness.loadCalls, fitnessBeforeResume + 1);
    },
  );

  testWidgets(
    'hidden Home destination does not refresh profile metrics on resume',
    (tester) async {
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
      await _pumpSettleSafe(tester);
      await tester.tap(find.text('Workouts').last);
      await _pumpSettleSafe(tester);

      final profileBeforeResume = profiles.profile.loadCalls;
      final fitnessBeforeResume = profiles.fitness.loadCalls;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpSettleSafe(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpSettleSafe(tester);

      expect(profiles.profile.loadCalls, profileBeforeResume);
      expect(profiles.fitness.loadCalls, fitnessBeforeResume);
    },
  );

  testWidgets(
    'standalone HomePage refreshes profile metrics once after genuine background resume',
    (tester) async {
      final profiles = FakeProfileRepositories(
        existingProfile: existingPersonalProfile(),
        existingFitnessProfile: existingFitnessProfile(),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: ProfileRepositoryScope(
            repositories: profiles.bundle,
            child: const Scaffold(body: HomePage(visible: true)),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(profiles.profile.loadCalls, 1);
      expect(profiles.fitness.loadCalls, 1);

      // Spurious resumed without a prior background transition is ignored.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpSettleSafe(tester);
      expect(profiles.profile.loadCalls, 1);
      expect(profiles.fitness.loadCalls, 1);

      // Genuine pause -> resume refreshes exactly once.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpSettleSafe(tester);
      expect(profiles.profile.loadCalls, 2);
      expect(profiles.fitness.loadCalls, 2);
    },
  );

  testWidgets('wide shell uses a labeled rail for the same five destinations', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.platformDispatcher.platformBrightnessTestValue =
        Brightness.dark;
    addTearDown(
      tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
    );

    await _pumpAuthenticated(tester);

    expect(find.byKey(const Key('app_navigation_rail')), findsOneWidget);
    expect(find.byKey(const Key('app_navigation_bar')), findsNothing);
    final rail = tester.widget<NavigationRail>(
      find.byKey(const Key('app_navigation_rail')),
    );
    expect(rail.labelType, NavigationRailLabelType.all);
    expect(rail.selectedIndex, 0);
    expect(rail.destinations, hasLength(5));
    expect(
      Theme.of(tester.element(find.byKey(const Key('app_navigation_rail'))))
          .brightness,
      Brightness.dark,
    );

    await tester.tap(find.text('Progress').last);
    await _pumpSettleSafe(tester);
    expect(
      tester
          .widget<NavigationRail>(find.byKey(const Key('app_navigation_rail')))
          .selectedIndex,
      3,
    );
    expect(find.text('Long-term progress'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'resizing shell preserves selected destination and swaps navigation',
    (tester) async {
      tester.view.physicalSize = const Size(600, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _pumpAuthenticated(tester);

      expect(find.byKey(const Key('app_navigation_bar')), findsOneWidget);
      expect(find.byKey(const Key('app_navigation_rail')), findsNothing);
      await tester.tap(find.text('Nutrition').last);
      await _pumpSettleSafe(tester);
      expect(
        tester
            .widget<NavigationBar>(find.byKey(const Key('app_navigation_bar')))
            .selectedIndex,
        2,
      );

      tester.view.physicalSize = const Size(1100, 800);
      await _pumpSettleSafe(tester);
      expect(find.byKey(const Key('app_navigation_bar')), findsNothing);
      expect(find.byKey(const Key('app_navigation_rail')), findsOneWidget);
      expect(
        tester
            .widget<NavigationRail>(
              find.byKey(const Key('app_navigation_rail')),
            )
            .selectedIndex,
        2,
      );

      tester.view.physicalSize = const Size(390, 800);
      await _pumpSettleSafe(tester);
      expect(find.byKey(const Key('app_navigation_rail')), findsNothing);
      expect(find.byKey(const Key('app_navigation_bar')), findsOneWidget);
      expect(
        tester
            .widget<NavigationBar>(find.byKey(const Key('app_navigation_bar')))
            .selectedIndex,
        2,
      );
      expect(tester.takeException(), isNull);
    },
  );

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
    await _pumpSettleSafe(tester);
    final initialScrollOffset = tester
        .state<ScrollableState>(homeScrollable)
        .position
        .pixels;
    expect(initialScrollOffset, greaterThan(0));

    for (final destination in destinations.skip(1)) {
      await tester.tap(find.text(destination).last);
      await _pumpSettleSafe(tester);
      expect(tester.takeException(), isNull);
    }

    await tester.tap(find.text('Home').last);
    await _pumpSettleSafe(tester);
    final restoredScrollOffset = tester
        .state<ScrollableState>(homeScrollable)
        .position
        .pixels;

    expect(restoredScrollOffset, initialScrollOffset);
    expect(tester.takeException(), isNull);
  });

  test('harmonized light and dark palettes align surfaces, typography, and contrast', () {
    expect(AppColors.electricLime, const Color(0xFFA3FF12));

    final light = AppTheme.light;
    final lightSurfaces = light.extension<AppSurfaceColors>()!;
    expect(light.scaffoldBackgroundColor, const Color(0xFFF3F6FA));
    expect(lightSurfaces.canvas, const Color(0xFFF3F6FA));
    expect(lightSurfaces.base, const Color(0xFFFFFFFF));
    expect(lightSurfaces.raised, const Color(0xFFEAEFF6));
    expect(lightSurfaces.interactive, const Color(0xFFE8EEF7));
    expect(lightSurfaces.selected, const Color(0xFFE9F7CE));
    expect(lightSurfaces.disabled, const Color(0xFFE4E9F1));
    expect(lightSurfaces.disabledContent, const Color(0xFF5C697D));
    expect(light.colorScheme.surface, const Color(0xFFFFFFFF));
    expect(light.colorScheme.surfaceContainerLowest, const Color(0xFFFFFFFF));
    expect(light.colorScheme.surfaceContainerLow, const Color(0xFFF8FAFD));
    expect(light.colorScheme.surfaceContainer, const Color(0xFFEAEFF6));
    expect(light.colorScheme.surfaceContainerHigh, const Color(0xFFE3E9F2));
    expect(light.colorScheme.surfaceContainerHighest, const Color(0xFFDCE3EE));
    expect(light.colorScheme.primaryContainer, const Color(0xFFE9F7CE));
    expect(light.colorScheme.onPrimaryContainer, const Color(0xFF264000));
    expect(light.colorScheme.onSurface, const Color(0xFF101A2C));
    expect(light.colorScheme.onSurfaceVariant, const Color(0xFF4D5B70));
    expect(light.colorScheme.outline, const Color(0xFF68758A));
    expect(light.colorScheme.outlineVariant, const Color(0xFFCFD8E6));
    expect(light.colorScheme.primary, const Color(0xFF101A2C));
    expect(light.colorScheme.onPrimary, const Color(0xFFFFFFFF));
    expect(
      AppTypography.textTheme(Brightness.light).bodyMedium?.color,
      const Color(0xFF101A2C),
    );
    expect(
      AppTypography.metricLarge(Brightness.light).color,
      const Color(0xFF101A2C),
    );

    final dark = AppTheme.dark;
    final darkSurfaces = dark.extension<AppSurfaceColors>()!;
    expect(dark.scaffoldBackgroundColor, const Color(0xFF0B1220));
    expect(dark.appBarTheme.backgroundColor, const Color(0xFF0B1220));
    expect(darkSurfaces.canvas, const Color(0xFF0B1220));
    expect(darkSurfaces.base, const Color(0xFF162238));
    expect(darkSurfaces.raised, const Color(0xFF1E2E4A));
    expect(darkSurfaces.interactive, const Color(0xFF243554));
    expect(darkSurfaces.selected, const Color(0xFF1D331B));
    expect(darkSurfaces.disabled, const Color(0xFF233047));
    expect(darkSurfaces.disabledContent, const Color(0xFF8C99AF));
    expect(dark.colorScheme.surface, const Color(0xFF162238));
    expect(dark.colorScheme.surfaceContainerLowest, const Color(0xFF0B1220));
    expect(dark.colorScheme.surfaceContainerLow, const Color(0xFF162238));
    expect(dark.colorScheme.surfaceContainer, const Color(0xFF1E2E4A));
    expect(dark.colorScheme.surfaceContainerHigh, const Color(0xFF243554));
    expect(dark.colorScheme.surfaceContainerHighest, const Color(0xFF2B3D5E));
    expect(dark.colorScheme.primaryContainer, const Color(0xFF1D331B));
    expect(dark.colorScheme.onPrimaryContainer, const Color(0xFFD9FF8C));
    expect(dark.colorScheme.onSurface, const Color(0xFFF3F6FA));
    expect(dark.colorScheme.onSurfaceVariant, const Color(0xFF9BA9BF));
    expect(dark.colorScheme.outline, const Color(0xFF7E8CA4));
    expect(dark.colorScheme.outlineVariant, const Color(0xFF2C3C59));
    expect(dark.colorScheme.primary, const Color(0xFFA3FF12));
    expect(dark.colorScheme.onPrimary, const Color(0xFF101A2C));
    expect(
      AppTypography.textTheme(Brightness.dark).bodyMedium?.color,
      const Color(0xFFF3F6FA),
    );
    expect(
      AppTypography.metricLarge(Brightness.dark).color,
      const Color(0xFFF3F6FA),
    );

    for (final theme in [light, dark]) {
      final surfaces = theme.extension<AppSurfaceColors>()!;
      expect(
        _contrast(theme.colorScheme.onSurface, surfaces.canvas),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(theme.colorScheme.onSurface, surfaces.base),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(theme.colorScheme.onSurfaceVariant, surfaces.canvas),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(theme.colorScheme.onSurfaceVariant, surfaces.base),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(theme.colorScheme.onPrimary, theme.colorScheme.primary),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(
          theme.colorScheme.onPrimaryContainer,
          theme.colorScheme.primaryContainer,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(surfaces.disabledContent, surfaces.disabled),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  testWidgets(
    'nutrition inherits shell canvas and preserves Material interaction',
    (tester) async {
      await _pumpAuthenticated(tester);

      final scaffoldFinder = find.byType(Scaffold).first;
      final scaffold = tester.widget<Scaffold>(scaffoldFinder);
      final effectiveBackground =
          scaffold.backgroundColor ??
          Theme.of(tester.element(scaffoldFinder)).scaffoldBackgroundColor;
      expect(effectiveBackground, AppSurfaceColors.light.canvas);

      await tester.tap(find.text('Nutrition').last);
      await _pumpSettleSafe(tester);

      final nutritionMaterial = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(NutritionPage),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(nutritionMaterial.type, MaterialType.transparency);
      expect(nutritionMaterial.color, isNull);

      final foodsSegment = find.byKey(const Key('nutrition_section_foods'));
      final overviewSegment = find.byKey(
        const Key('nutrition_section_overview'),
      );
      await tester.tap(foodsSegment);
      await _pumpSettleSafe(tester);
      expect(find.text('Food Library'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(
        tester
            .widget<Semantics>(
              find
                  .ancestor(of: foodsSegment, matching: find.byType(Semantics))
                  .first,
            )
            .properties
            .selected,
        isTrue,
      );
      final searchField = find.widgetWithText(TextField, 'Search foods');
      expect(searchField, findsOneWidget);
      await tester.enterText(searchField, 'banana');
      await _pumpSettleSafe(tester);
      expect(tester.widget<TextField>(searchField).controller?.text, 'banana');

      await tester.tap(overviewSegment);
      await _pumpSettleSafe(tester);
      expect(
        tester
            .widget<Semantics>(
              find
                  .ancestor(
                    of: overviewSegment,
                    matching: find.byType(Semantics),
                  )
                  .first,
            )
            .properties
            .selected,
        isTrue,
      );
      expect(find.text('Meal data is unavailable'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'app shell header displays custom FT monogram mark beside FitTrack title',
    (tester) async {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        tester.binding.platformDispatcher.platformBrightnessTestValue =
            brightness;
        addTearDown(
          tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
        );

        await _pumpAuthenticated(tester);

        final appBarFinder = find.byType(AppBar);
        expect(appBarFinder, findsOneWidget);
        expect(
          find.descendant(
            of: appBarFinder,
            matching: find.byIcon(Icons.bolt_rounded),
          ),
          findsNothing,
        );

        final logoFinder = find.descendant(
          of: appBarFinder,
          matching: find.byType(FitTrackLogoMark),
        );
        expect(logoFinder, findsOneWidget);
        final logo = tester.widget<FitTrackLogoMark>(logoFinder);
        expect(logo.size, 28);
        expect(tester.getSize(logoFinder), const Size(28, 28));

        final logoExclude = find.descendant(
          of: appBarFinder,
          matching: find.ancestor(
            of: logoFinder,
            matching: find.byType(ExcludeSemantics),
          ),
        );
        expect(logoExclude, findsOneWidget);

        final titleFinder = find.descendant(
          of: appBarFinder,
          matching: find.text('FitTrack'),
        );
        expect(titleFinder, findsOneWidget);

        final logoRect = tester.getRect(logoFinder);
        final titleRect = tester.getRect(titleFinder);
        expect(titleRect.left - logoRect.right, closeTo(10, 0.5));
        expect(logoRect.center.dy, closeTo(titleRect.center.dy, 2));
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('FitTrackLogoMark exposes optional semantic label standalone', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: Center(
            child: FitTrackLogoMark(size: 36, semanticLabel: 'FitTrack logo'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final logoFinder = find.byType(FitTrackLogoMark);
    expect(tester.getSize(logoFinder), const Size(36, 36));
    expect(find.bySemanticsLabel('FitTrack logo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'cross-tab polish keeps input theme inheritance, wide constraints, card surfaces, and coral contrast',
    (tester) async {
      expect(
        _contrast(AppColors.deepCoral, AppSurfaceColors.light.base),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(AppColors.deepCoral, AppColors.lightSurfaceLow),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(
          AppTheme.light.colorScheme.tertiary,
          AppSurfaceColors.light.canvas,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(AppColors.darkTertiary, AppSurfaceColors.dark.base),
        greaterThanOrEqualTo(4.5),
      );

      await _pumpAuthenticated(tester);

      // Workouts: library search inherits AppTheme.inputDecorationTheme and rows use Card.
      await tester.tap(find.text('Workouts').last);
      await _pumpSettleSafe(tester);
      final searchField = tester.widget<TextField>(
        find.byKey(const Key('exercise_search_field')),
      );
      expect(searchField.decoration?.fillColor, isNull);
      expect(searchField.decoration?.border, isNull);
      final firstExerciseRow = find.byKey(
        const Key('exercise_item_barbell_bench_press'),
      );
      await tester.scrollUntilVisible(
        firstExerciseRow,
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('exercise_library_scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await _pumpSettleSafe(tester);
      expect(firstExerciseRow, findsOneWidget);
      expect(
        find.ancestor(of: firstExerciseRow, matching: find.byType(Card)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(WorkoutsPage),
          matching: find.byType(Card),
        ),
        findsAtLeastNWidgets(1),
      );

      // Nutrition: header bar and tabs are constrained to AppSizes.pageContentWide.
      await tester.tap(find.text('Nutrition').last);
      await _pumpSettleSafe(tester);
      final nutritionConstrained = tester.widgetList<ConstrainedBox>(
        find.descendant(
          of: find.byType(NutritionPage),
          matching: find.byType(ConstrainedBox),
        ),
      );
      expect(
        nutritionConstrained.any(
          (box) => box.constraints.maxWidth == AppSizes.pageContentWide,
        ),
        isTrue,
      );

      // Progress: analytics list content is constrained to AppSizes.pageContentWide.
      await tester.tap(find.text('Progress').last);
      await _pumpSettleSafe(tester);
      final progressConstrained = tester.widgetList<ConstrainedBox>(
        find.descendant(
          of: find.byType(ProgressPage),
          matching: find.byType(ConstrainedBox),
        ),
      );
      expect(
        progressConstrained.any(
          (box) => box.constraints.maxWidth == AppSizes.pageContentWide,
        ),
        isTrue,
      );

      // Profile: edit fields inherit AppTheme.inputDecorationTheme (14 px radius, not raw OutlineInputBorder).
      await tester.tap(find.text('Profile').last);
      await _pumpSettleSafe(tester);
      await tester.ensureVisible(find.byKey(const Key('profile_edit')));
      await tester.tap(find.byKey(const Key('profile_edit')));
      await _pumpSettleSafe(tester);
      await tester.ensureVisible(find.byKey(const Key('profile_display_name')));
      final profileDecoratorFinder = find
          .descendant(
            of: find.byKey(const Key('profile_display_name')),
            matching: find.byType(InputDecorator),
          )
          .first;
      final profileDecorator = tester.widget<InputDecorator>(
        profileDecoratorFinder,
      );
      final inputTheme = Theme.of(tester.element(profileDecoratorFinder))
          .inputDecorationTheme;
      expect(profileDecorator.decoration.filled, isTrue);
      expect(profileDecorator.decoration.fillColor, inputTheme.fillColor);
      expect(profileDecorator.decoration.border, inputTheme.border);
      expect(
        profileDecorator.decoration.enabledBorder,
        inputTheme.enabledBorder,
      );
      expect(
        profileDecorator.decoration.focusedBorder,
        inputTheme.focusedBorder,
      );
      expect(profileDecorator.decoration.border, isA<OutlineInputBorder>());
      expect(
        (profileDecorator.decoration.border! as OutlineInputBorder)
            .borderRadius,
        BorderRadius.circular(AppRadii.control),
      );
      expect(tester.takeException(), isNull);
    },
  );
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
  await _pumpSettleSafe(tester);
}

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}
