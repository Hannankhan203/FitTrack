import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_iconography.dart';
import 'package:fittrack/core/theme/app_surface_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/account_data/presentation/personal_data_page.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/settings/domain/appearance_preference.dart';
import 'package:fittrack/features/settings/presentation/appearance_controller.dart';
import 'package:fittrack/features/settings/presentation/appearance_controller_scope.dart';
import 'package:fittrack/features/settings/presentation/appearance_preference_panel.dart';
import 'package:fittrack/features/settings/presentation/notification_preferences_controller.dart';
import 'package:fittrack/features/settings/presentation/notification_preferences_controller_scope.dart';
import 'package:fittrack/features/settings/presentation/notification_preferences_panel.dart';
import 'package:fittrack/features/settings/presentation/privacy_information_page.dart';
import 'package:fittrack/features/settings/presentation/settings_page.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';
import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_notification_preferences_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';

void main() {
  group('AppTheme shell, navigation, and chip theme consistency', () {
    test('AppBar, NavigationBar, NavigationRail, and Chip themes stay aligned in light and dark modes', () {
      for (final theme in [AppTheme.light, AppTheme.dark]) {
        final scheme = theme.colorScheme;
        final surfaces = theme.extension<AppSurfaceColors>()!;

        // AppBar remains flat with no M3 blue tint on scroll.
        expect(theme.appBarTheme.elevation, AppElevation.flat);
        expect(theme.appBarTheme.scrolledUnderElevation, AppElevation.flat);
        expect(theme.appBarTheme.surfaceTintColor, Colors.transparent);

        // NavigationBar and NavigationRail share active indicator, icon, and
        // label tokens.
        final barIndicator =
            theme.navigationBarTheme.indicatorShape! as RoundedRectangleBorder;
        final railIndicator =
            theme.navigationRailTheme.indicatorShape! as RoundedRectangleBorder;
        expect(
          barIndicator.borderRadius,
          BorderRadius.circular(AppRadii.control),
        );
        expect(barIndicator.side.color, scheme.primary.withValues(alpha: 0.25));
        expect(railIndicator.borderRadius, barIndicator.borderRadius);
        expect(railIndicator.side.color, barIndicator.side.color);

        final navBarSelectedIcon = theme.navigationBarTheme.iconTheme!.resolve({
          WidgetState.selected,
        })!;
        final navBarUnselectedIcon = theme.navigationBarTheme.iconTheme!
            .resolve({})!;
        expect(
          navBarSelectedIcon.color,
          theme.navigationRailTheme.selectedIconTheme!.color,
        );
        expect(
          navBarUnselectedIcon.color,
          theme.navigationRailTheme.unselectedIconTheme!.color,
        );
        expect(navBarSelectedIcon.size, AppIconSizes.navigation);
        expect(navBarUnselectedIcon.size, AppIconSizes.navigation);

        final navBarSelectedLabel = theme.navigationBarTheme.labelTextStyle!
            .resolve({WidgetState.selected})!;
        final navBarUnselectedLabel = theme.navigationBarTheme.labelTextStyle!
            .resolve({})!;
        expect(navBarSelectedLabel.color, scheme.primary);
        expect(navBarSelectedLabel.fontWeight, FontWeight.w700);
        expect(navBarUnselectedLabel.color, scheme.onSurfaceVariant);
        expect(navBarUnselectedLabel.fontWeight, FontWeight.w500);
        expect(
          theme.navigationRailTheme.selectedLabelTextStyle!.color,
          navBarSelectedLabel.color,
        );
        expect(
          theme.navigationRailTheme.selectedLabelTextStyle!.fontWeight,
          navBarSelectedLabel.fontWeight,
        );
        expect(
          theme.navigationRailTheme.unselectedLabelTextStyle!.color,
          navBarUnselectedLabel.color,
        );
        expect(
          theme.navigationRailTheme.unselectedLabelTextStyle!.fontWeight,
          navBarUnselectedLabel.fontWeight,
        );

        expect(
          theme.navigationBarTheme.overlayColor!.resolve({
            WidgetState.pressed,
          }),
          scheme.primary.withValues(alpha: 0.16),
        );
        expect(
          theme.navigationBarTheme.overlayColor!.resolve({
            WidgetState.focused,
          }),
          scheme.primary.withValues(alpha: 0.12),
        );
        expect(
          theme.navigationBarTheme.overlayColor!.resolve({
            WidgetState.hovered,
          }),
          scheme.primary.withValues(alpha: 0.08),
        );
        expect(
          theme.navigationBarTheme.overlayColor!.resolve({
            WidgetState.disabled,
          }),
          isNull,
        );

        // ChipTheme enforces distinct resting, selected, and disabled states.
        expect(theme.chipTheme.backgroundColor, surfaces.base);
        expect(theme.chipTheme.selectedColor, scheme.primaryContainer);
        expect(theme.chipTheme.disabledColor, surfaces.disabled);
        expect(theme.chipTheme.checkmarkColor, scheme.onPrimaryContainer);
        expect(theme.chipTheme.labelStyle?.fontWeight, FontWeight.w500);
        expect(
          theme.chipTheme.secondaryLabelStyle?.fontWeight,
          FontWeight.w700,
        );
        final restingSide = WidgetStateProperty.resolveAs<BorderSide?>(
          theme.chipTheme.side,
          const <WidgetState>{},
        );
        final selectedSide = WidgetStateProperty.resolveAs<BorderSide?>(
          theme.chipTheme.side,
          const <WidgetState>{WidgetState.selected},
        );
        final disabledSide = WidgetStateProperty.resolveAs<BorderSide?>(
          theme.chipTheme.side,
          const <WidgetState>{WidgetState.disabled},
        );
        expect(restingSide?.color, scheme.outline);
        expect(selectedSide?.color, scheme.primary);
        expect(disabledSide?.color, surfaces.disabled);
      }

      expect(
        () => ThemeData.lerp(AppTheme.light, AppTheme.dark, 0.5),
        returnsNormally,
      );
    });
  });

  group('AppShell navigation parity, semantics, and breakpoints', () {
    testWidgets(
      'NavigationBar and NavigationRail share icon roles, tooltips, and preserve destination across breakpoint resize',
      (tester) async {
        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
        );
        final session = AuthSessionController(auth);
        final profiles = FakeProfileRepositories(
          existingProfile: existingPersonalProfile(),
          existingFitnessProfile: existingFitnessProfile(),
        );
        addTearDown(() {
          session.dispose();
          auth.changes.close();
        });
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(390, 800);

        await tester.pumpWidget(
          FitTrackApp(
            authRepository: auth,
            profileRepositories: profiles.bundle,
            sessionController: session,
            appearancePreferenceRepository:
                FakeAppearancePreferenceRepository(),
            notificationPreferencesRepository:
                FakeNotificationPreferencesRepository(),
          ),
        );
        await _pumpSettleSafe(tester);

        // Mobile shows NavigationBar with matching icon roles and tooltips.
        final barFinder = find.byKey(const Key('app_navigation_bar'));
        expect(barFinder, findsOneWidget);
        expect(find.byKey(const Key('app_navigation_rail')), findsNothing);
        final barDestinations = tester
            .widgetList<NavigationDestination>(
              find.descendant(
                of: barFinder,
                matching: find.byType(NavigationDestination),
              ),
            )
            .toList();
        expect(barDestinations, hasLength(5));
        for (final destination in barDestinations) {
          expect(destination.tooltip, destination.label);
          expect((destination.icon as FitTrackIcon).role, AppIconRole.muted);
          expect(
            (destination.selectedIcon! as FitTrackIcon).role,
            AppIconRole.brand,
          );
        }

        // Select Workouts tab and resize across desktop breakpoint.
        await tester.tap(find.text('Workouts').last);
        await _pumpSettleSafe(tester);
        expect(tester.widget<NavigationBar>(barFinder).selectedIndex, 1);

        tester.view.physicalSize = const Size(1024, 800);
        await _pumpSettleSafe(tester);

        final railFinder = find.byKey(const Key('app_navigation_rail'));
        expect(railFinder, findsOneWidget);
        expect(barFinder, findsNothing);
        expect(
          find.ancestor(of: railFinder, matching: find.byType(SafeArea)),
          findsWidgets,
        );
        final rail = tester.widget<NavigationRail>(railFinder);
        expect(rail.selectedIndex, 1);
        for (final destination in rail.destinations) {
          expect((destination.icon as FitTrackIcon).role, AppIconRole.muted);
          expect(
            (destination.selectedIcon as FitTrackIcon).role,
            AppIconRole.brand,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AppShell renders cleanly at 320x640 with 2.0x text scale in light and dark themes',
      (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 640);

        for (final preference in [
          AppearancePreference.light,
          AppearancePreference.dark,
        ]) {
          final auth = FakeAuthRepository(
            initialStatus: AuthSessionStatus.authenticated,
          );
          final session = AuthSessionController(auth);
          final profiles = FakeProfileRepositories(
            existingProfile: existingPersonalProfile(),
            existingFitnessProfile: existingFitnessProfile(),
          );
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(2.0),
              ),
              child: FitTrackApp(
                authRepository: auth,
                profileRepositories: profiles.bundle,
                sessionController: session,
                appearancePreferenceRepository:
                    FakeAppearancePreferenceRepository(stored: preference),
                notificationPreferencesRepository:
                    FakeNotificationPreferencesRepository(),
              ),
            ),
          );
          await _pumpSettleSafe(tester);
          expect(
            tester.takeException(),
            isNull,
            reason: 'AppShell narrow 2.0x ($preference)',
          );
          await tester.pumpWidget(const SizedBox.shrink());
          session.dispose();
          await auth.changes.close();
        }
      },
    );
  });

  group('SettingsNavigationTile and Settings consistency', () {
    testWidgets(
      'SettingsNavigationTile distinguishes enabled and disabled states, meets 48px target, and falls back on plain ThemeData',
      (tester) async {
        for (final theme in [
          AppTheme.light,
          AppTheme.dark,
          ThemeData.light(),
          ThemeData.dark(),
        ]) {
          final isDark = theme.brightness == Brightness.dark;
          final expectedSurfaces = isDark
              ? AppSurfaceColors.dark
              : AppSurfaceColors.light;

          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Column(
                  children: [
                    SettingsNavigationTile(
                      key: const Key('tile_enabled'),
                      icon: Icons.shield_outlined,
                      title: 'Enabled tile',
                      subtitle: 'Tap to open',
                      onTap: () {},
                    ),
                    const SettingsNavigationTile(
                      key: Key('tile_disabled'),
                      icon: Icons.lock_outline,
                      title: 'Disabled tile',
                      subtitle: 'Currently unavailable',
                      onTap: null,
                    ),
                  ],
                ),
              ),
            ),
          );
          await _pumpSettleSafe(tester);
          expect(tester.takeException(), isNull);

          final enabledTile = tester.widget<ListTile>(
            find.descendant(
              of: find.byKey(const Key('tile_enabled')),
              matching: find.byType(ListTile),
            ),
          );
          final disabledTile = tester.widget<ListTile>(
            find.descendant(
              of: find.byKey(const Key('tile_disabled')),
              matching: find.byType(ListTile),
            ),
          );
          expect(enabledTile.enabled, isTrue);
          expect(disabledTile.enabled, isFalse);
          expect(enabledTile.minTileHeight, AppSizes.minimumTapTarget);
          expect(
            tester.getSize(find.byKey(const Key('tile_enabled'))).height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );

          final enabledWell = tester.widget<DecoratedBox>(
            find.descendant(
              of: find.byKey(const Key('tile_enabled')),
              matching: find.byType(DecoratedBox),
            ),
          );
          final disabledWell = tester.widget<DecoratedBox>(
            find.descendant(
              of: find.byKey(const Key('tile_disabled')),
              matching: find.byType(DecoratedBox),
            ),
          );
          expect(
            (enabledWell.decoration as BoxDecoration).color,
            expectedSurfaces.interactive,
          );
          expect(
            (disabledWell.decoration as BoxDecoration).color,
            expectedSurfaces.disabled,
          );
        }
      },
    );

    testWidgets(
      'SettingsPage signed-out state disables personal tiles, hides account-only sections, and styles signed-out notice',
      (tester) async {
        final appearance = AppearanceController(
          FakeAppearancePreferenceRepository(),
        );
        final notifications = NotificationPreferencesController(
          FakeNotificationPreferencesRepository(),
        );
        await appearance.load();
        await notifications.load();
        addTearDown(() {
          appearance.dispose();
          notifications.dispose();
        });

        await tester.pumpWidget(
          AppearanceControllerScope(
            controller: appearance,
            child: NotificationPreferencesControllerScope(
              controller: notifications,
              child: MaterialApp(
                theme: AppTheme.light,
                home: SettingsPage(onEditProfile: () {}),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(find.byKey(const Key('settings_change_password')), findsNothing);
        expect(find.byKey(const Key('settings_personal_data')), findsNothing);
        expect(
          find.byKey(const Key('settings_signed_out_message')),
          findsOneWidget,
        );

        final notice = tester.widget<Text>(
          find.byKey(const Key('settings_signed_out_message')),
        );
        expect(
          notice.style?.fontSize,
          AppTheme.light.textTheme.bodySmall?.fontSize,
        );

        for (final key in const [
          Key('settings_edit_profile'),
          Key('settings_fitness_targets'),
          Key('settings_nutrition_goals'),
          Key('settings_weight_management'),
        ]) {
          final tile = tester.widget<ListTile>(
            find.descendant(
              of: find.byKey(key),
              matching: find.byType(ListTile),
            ),
          );
          expect(tile.enabled, isFalse);
        }

        // Exact 3 dividers remain in Personal settings with indent 56.
        final dividers = tester
            .widgetList<Divider>(
              find.descendant(
                of: find.byType(SettingsPage),
                matching: find.byType(Divider),
              ),
            )
            .toList();
        expect(dividers, hasLength(3));
        for (final divider in dividers) {
          expect(divider.indent, 56);
        }

        // In-card panel headers use titleMedium beneath SectionHeader's titleLarge.
        final appearanceHeading = tester.widget<Text>(
          find.descendant(
            of: find.byType(AppearancePreferencePanel),
            matching: find.text('Appearance'),
          ),
        );
        final notificationHeading = tester.widget<Text>(
          find.descendant(
            of: find.byType(NotificationPreferencesPanel),
            matching: find.text('Notification preferences'),
          ),
        );
        expect(
          appearanceHeading.style?.fontSize,
          AppTheme.light.textTheme.titleMedium?.fontSize,
        );
        expect(
          notificationHeading.style?.fontSize,
          AppTheme.light.textTheme.titleMedium?.fontSize,
        );
      },
    );

    testWidgets(
      'Settings child pages render cleanly at 320x640 with 2.0x text scale and DeleteAccountPage toggles password visibility',
      (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 640);

        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
        );
        final session = AuthSessionController(auth);
        await session.start();
        final appearance = AppearanceController(
          FakeAppearancePreferenceRepository(),
        );
        final notifications = NotificationPreferencesController(
          FakeNotificationPreferencesRepository(),
        );
        await appearance.load();
        await notifications.load();
        addTearDown(() {
          session.dispose();
          appearance.dispose();
          notifications.dispose();
          auth.changes.close();
        });

        final pages = <String, Widget>{
          'SettingsPage': SettingsPage(onEditProfile: () {}),
          'PrivacyInformationPage': PrivacyInformationPage(
            onEditProfile: () {},
          ),
          'PersonalDataPage': const PersonalDataPage(),
          'DeleteAccountPage': const DeleteAccountPage(),
        };

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          for (final entry in pages.entries) {
            await tester.pumpWidget(
              AuthRepositoryScope(
                repository: auth,
                sessionController: session,
                child: AppearanceControllerScope(
                  controller: appearance,
                  child: NotificationPreferencesControllerScope(
                    controller: notifications,
                    child: MaterialApp(
                      theme: theme,
                      builder: (context, child) => MediaQuery(
                        data: MediaQuery.of(context)
                            .copyWith(textScaler: const TextScaler.linear(2.0)),
                        child: child!,
                      ),
                      home: entry.value,
                    ),
                  ),
                ),
              ),
            );
            await _pumpSettleSafe(tester);
            expect(
              tester.takeException(),
              isNull,
              reason: '${entry.key} narrow 2.0x (${theme.brightness})',
            );
          }
        }

        // DeleteAccountPage keeps destructive button disabled until valid inputs
        // and toggles password visibility cleanly.
        expect(
          tester
              .widget<AppActionButton>(
                find.byKey(const Key('account_deletion_submit')),
              )
              .onPressed,
          isNull,
        );
        expect(find.byTooltip('Show current password'), findsOneWidget);
        await tester.ensureVisible(find.byTooltip('Show current password'));
        await tester.tap(find.byTooltip('Show current password'));
        await tester.pump();
        expect(find.byTooltip('Hide current password'), findsOneWidget);
      },
    );

    testWidgets(
      'SettingsPage section headers use onPrimaryContainer icon wells and AppearancePreferencePanel anchors brand colors in light and dark themes',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(400, 900);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final appearance = AppearanceController(
          FakeAppearancePreferenceRepository(stored: AppearancePreference.dark),
        );
        final notifications = NotificationPreferencesController(
          FakeNotificationPreferencesRepository(),
        );
        await appearance.load();
        await notifications.load();
        addTearDown(() {
          appearance.dispose();
          notifications.dispose();
        });

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final brand = theme.extension<AppBrandColors>()!;
          await tester.pumpWidget(
            AppearanceControllerScope(
              controller: appearance,
              child: NotificationPreferencesControllerScope(
                controller: notifications,
                child: MaterialApp(
                  theme: theme,
                  home: SettingsPage(
                    key: ValueKey('settings_brand_${theme.brightness}'),
                    onEditProfile: () {},
                  ),
                ),
              ),
            ),
          );
          await _pumpSettleSafe(tester);

          final appearanceWell = find.byKey(
            const Key('appearance_header_brand_well'),
          );
          expect(appearanceWell, findsOneWidget);
          final wellBox = tester.widget<DecoratedBox>(
            find.descendant(
              of: appearanceWell,
              matching: find.byType(DecoratedBox),
            ),
          );
          expect((wellBox.decoration as BoxDecoration).color, brand.surface);
          final wellIcon = tester.widget<Icon>(
            find.descendant(
              of: appearanceWell,
              matching: find.byIcon(Icons.palette_outlined),
            ),
          );
          expect(wellIcon.color, brand.electricLime);

          final darkChip = tester.widget<ChoiceChip>(
            find.byKey(const Key('appearance_dark')),
          );
          expect(darkChip.selected, isTrue);

          final notificationIcon = tester.widget<Icon>(
            find.byIcon(Icons.notifications_outlined).first,
          );
          expect(
            notificationIcon.color,
            theme.colorScheme.onPrimaryContainer,
          );
          expect(
            tester
                .widget<Icon>(find.byIcon(Icons.tune_rounded).first)
                .color,
            theme.colorScheme.onPrimaryContainer,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}
