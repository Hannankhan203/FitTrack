import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_iconography.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/presentation/fitness_goals_page.dart';
import 'package:fittrack/features/profile/presentation/profile_completion_gate.dart';
import 'package:fittrack/features/profile/presentation/profile_onboarding_page.dart';
import 'package:fittrack/features/profile/presentation/profile_page.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/app_progress_indicator.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Profile, Onboarding, and Fitness Goals design consistency', () {
    testWidgets(
      'ProfileCompletionGate error uses AppCard, live-region errorContainer, AppActionButtons, and fits 320px at 2.0x in light and dark',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
        );
        final session = AuthSessionController(auth);
        await session.start();
        addTearDown(session.dispose);

        final data = FakeProfileRepositories()
          ..profile.loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          );

        final semantics = tester.ensureSemantics();
        try {
          for (final theme in [AppTheme.light, AppTheme.dark]) {
            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: ProfileCompletionGate(
                  repositories: data.bundle,
                  sessionController: session,
                ),
              ),
            );
            await _pumpSettleSafe(tester);

            expect(find.byType(AppCard), findsOneWidget);
            expect(
              tester.widget<Icon>(find.byIcon(Icons.cloud_off_outlined)).size,
              AppIconSizes.emptyState,
            );
            final errorSemantics = tester.getSemantics(
              find.byKey(const Key('profile_gate_error')),
            );
            expect(errorSemantics.flagsCollection.isLiveRegion, isTrue);

            final retry = tester.widget<AppActionButton>(
              find.byKey(const Key('profile_gate_retry')),
            );
            final signOut = tester.widget<AppActionButton>(
              find.byKey(const Key('profile_gate_sign_out')),
            );
            expect(retry.expand, isTrue);
            expect(signOut.expand, isTrue);
            expect(tester.takeException(), isNull);
          }
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'ProfileOnboardingPage uses AppProgressIndicator, SectionHeader, responsive Imperial height stacking, and semantic Saved card',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        Future<void> pumpOnboarding({
          required Size size,
          required double textScale,
          required ThemeData theme,
          required FakeProfileRepositories data,
        }) async {
          tester.view.physicalSize = size;
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
              home: ProfileOnboardingPage(
                key: UniqueKey(),
                repositories: data.bundle,
                onCompleted: () {},
              ),
            ),
          );
          await _pumpSettleSafe(tester);
        }

        // Wide layout keeps Imperial feet & inches side by side.
        final wideData = FakeProfileRepositories();
        await pumpOnboarding(
          size: const Size(520, 900),
          textScale: 1.0,
          theme: AppTheme.light,
          data: wideData,
        );
        expect(find.byType(AppProgressIndicator), findsOneWidget);
        expect(find.byType(SectionHeader), findsOneWidget);
        expect(find.byType(AppCard), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('full-name')),
          'Morgan Blake',
        );
        await tester.tap(find.text('Continue'));
        await _pumpSettleSafe(tester);

        await tester.tap(find.byKey(const ValueKey('height-unit')));
        await _pumpSettleSafe(tester);
        await tester.tap(find.text('Feet and inches').last);
        await _pumpSettleSafe(tester);

        final wideFeet = tester.getTopLeft(
          find.byKey(const ValueKey('height-feet')),
        );
        final wideInches = tester.getTopLeft(
          find.byKey(const ValueKey('height-inches')),
        );
        expect(wideFeet.dy, wideInches.dy);
        expect(wideInches.dx, greaterThan(wideFeet.dx));

        // Narrow dark layout with 2.0x text scale stacks Imperial fields vertically without overflow.
        final narrowData = FakeProfileRepositories();
        await pumpOnboarding(
          size: const Size(320, 640),
          textScale: 2.0,
          theme: AppTheme.dark,
          data: narrowData,
        );
        await tester.enterText(
          find.byKey(const ValueKey('full-name')),
          'Morgan Blake',
        );
        await tester.ensureVisible(find.text('Continue'));
        await tester.tap(find.text('Continue'));
        await _pumpSettleSafe(tester);

        await tester.ensureVisible(find.byKey(const ValueKey('height-unit')));
        await tester.tap(find.byKey(const ValueKey('height-unit')));
        await _pumpSettleSafe(tester);
        await tester.tap(find.text('Feet and inches').last);
        await _pumpSettleSafe(tester);

        final narrowFeet = tester.getRect(
          find.byKey(const ValueKey('height-feet')),
        );
        final narrowInches = tester.getRect(
          find.byKey(const ValueKey('height-inches')),
        );
        expect(narrowInches.top, greaterThan(narrowFeet.bottom));
        expect(tester.takeException(), isNull);

        await tester.ensureVisible(find.byKey(const ValueKey('weight-unit')));
        await tester.tap(find.byKey(const ValueKey('weight-unit')));
        await _pumpSettleSafe(tester);
        await tester.tap(find.text('Kilograms (kg)').last);
        await _pumpSettleSafe(tester);

        await tester.ensureVisible(find.text('Continue'));
        await tester.tap(find.text('Continue'));
        await _pumpSettleSafe(tester);
        await tester.ensureVisible(find.text('Continue'));
        await tester.tap(find.text('Continue'));
        await _pumpSettleSafe(tester);

        expect(find.byType(Divider), findsWidgets);
        await tester.ensureVisible(find.text('Save profile'));
        await tester.tap(find.text('Save profile'));
        await _pumpSettleSafe(tester);

        expect(find.text('Profile saved'), findsOneWidget);
        final semanticColors = AppTheme.dark.extension<AppSemanticColors>()!;
        final checkIcon = tester.widget<Icon>(
          find.byIcon(Icons.check_circle_outline),
        );
        expect(checkIcon.size, AppIconSizes.illustration);
        expect(checkIcon.color, semanticColors.onSuccessContainer);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ProfilePage handles long account identity, dark 2.0x scale, and FitnessGoalsPage preserves button types & tokens',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          accountProfile: const AuthAccountProfile(
            email: 'alexandria.featherstonehaugh@example.com',
            fullName: 'Alexandria Featherstonehaugh-Montgomery',
          ),
        );
        final session = AuthSessionController(auth);
        await session.start();
        addTearDown(session.dispose);

        final data = FakeProfileRepositories(
          existingProfile: existingPersonalProfile(
            fullName: 'Alexandria Featherstonehaugh-Montgomery',
          ),
          existingFitnessProfile: existingFitnessProfile(),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: AuthRepositoryScope(
              repository: auth,
              sessionController: session,
              child: ProfileRepositoryScope(
                repositories: data.bundle,
                child: const Scaffold(body: ProfilePage()),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        expect(find.byType(AppCard), findsWidgets);
        expect(find.byType(SectionHeader), findsWidgets);
        expect(tester.takeException(), isNull);

        // FitnessGoalsPage failure state + edit state in light & dark themes.
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final failData = FakeProfileRepositories()
            ..targets.loadOverride = const ProfileDataFailure(
              ProfileFailureKind.unavailable,
            );
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: AuthRepositoryScope(
                repository: auth,
                sessionController: session,
                child: ProfileRepositoryScope(
                  repositories: failData.bundle,
                  child: FitnessGoalsPage(
                    key: ValueKey('goals_fail_${theme.brightness}'),
                  ),
                ),
              ),
            ),
          );
          await _pumpSettleSafe(tester);

          expect(find.byKey(const Key('goals_error')), findsOneWidget);
          expect(find.byKey(const Key('goals_retry_load')), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Healthy load state preserves OutlinedButton nutrition link and tabular targets.
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: AuthRepositoryScope(
                repository: auth,
                sessionController: session,
                child: ProfileRepositoryScope(
                  repositories: data.bundle,
                  child: FitnessGoalsPage(
                    key: ValueKey('goals_healthy_${theme.brightness}'),
                  ),
                ),
              ),
            ),
          );
          await _pumpSettleSafe(tester);

          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is OutlinedButton &&
                  w.key ==
                      const Key('fitness_targets_manage_home_nutrition_goals'),
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'ProfilePage header avatar uses Midnight Navy and Electric Lime and section headings use onPrimaryContainer icon wells in light and dark themes',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(400, 900);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          accountProfile: const AuthAccountProfile(
            email: 'jordan@example.com',
            fullName: 'Jordan Rivera',
          ),
        );
        final session = AuthSessionController(auth);
        await session.start();
        addTearDown(session.dispose);

        final data = FakeProfileRepositories(
          existingProfile: existingPersonalProfile(fullName: 'Jordan Rivera'),
          existingFitnessProfile: existingFitnessProfile(),
        );

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final brand = theme.extension<AppBrandColors>()!;
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: AuthRepositoryScope(
                repository: auth,
                sessionController: session,
                child: ProfileRepositoryScope(
                  repositories: data.bundle,
                  child: Scaffold(
                    body: ProfilePage(
                      key: ValueKey('profile_brand_${theme.brightness}'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await _pumpSettleSafe(tester);

          final avatarFinder = find.byKey(const Key('profile_header_avatar'));
          final circleAvatarFinder = find.descendant(
            of: avatarFinder,
            matching: find.byType(CircleAvatar),
          );
          final avatar = tester.widget<CircleAvatar>(circleAvatarFinder);
          expect(avatar.backgroundColor, brand.surface);
          expect(avatar.foregroundColor, brand.electricLime);

          final avatarDecor = tester.widget<DecoratedBox>(
            find.descendant(
              of: avatarFinder,
              matching: find.ancestor(
                of: circleAvatarFinder,
                matching: find.byType(DecoratedBox),
              ),
            ),
          );
          expect(avatarDecor.position, DecorationPosition.foreground);

          for (final iconData in const [
            Icons.badge_outlined,
            Icons.person_outline_rounded,
            Icons.fitness_center_outlined,
            Icons.tune_rounded,
            Icons.manage_accounts_outlined,
          ]) {
            final icon = tester.widget<Icon>(find.byIcon(iconData).first);
            expect(icon.color, theme.colorScheme.onPrimaryContainer);
          }
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
