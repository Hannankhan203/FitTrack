import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/profile/presentation/profile_page.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_energy_pulse.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';

const _haloHostKey = Key('profile_avatar_halo_host');
const _haloBackdropKey = Key('profile_avatar_halo_backdrop');
const _headerHostKey = Key('profile_header_motion_host');
const _headerBackdropKey = Key('profile_header_motion_backdrop');

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

AmbientTickerController _controllerOf(WidgetTester tester, Key backdropKey) =>
    AmbientMotionScope.maybeControllerOf(
      tester.element(find.byKey(backdropKey)),
    )!;

Future<
  ({
    FakeAuthRepository auth,
    AuthSessionController session,
    FakeProfileRepositories data,
  })
>
_createFixtures({
  String fullName = 'Jordan Rivera',
  String email = 'jordan@example.com',
}) async {
  final auth = FakeAuthRepository(
    initialStatus: AuthSessionStatus.authenticated,
    accountProfile: AuthAccountProfile(email: email, fullName: fullName),
  );
  final session = AuthSessionController(auth);
  await session.start();
  addTearDown(session.dispose);
  final data = FakeProfileRepositories(
    existingProfile: existingPersonalProfile(fullName: fullName),
    existingFitnessProfile: existingFitnessProfile(),
  );
  return (auth: auth, session: session, data: data);
}

Widget _wrapProfile({
  required FakeAuthRepository auth,
  required AuthSessionController session,
  required FakeProfileRepositories data,
  Key? pageKey,
  bool visible = true,
  ThemeMode themeMode = ThemeMode.light,
  FitTrackMotionConfig? motionConfig,
  double textScale = 1.0,
}) {
  Widget page = Scaffold(
    body: ProfilePage(key: pageKey, visible: visible),
  );
  if (motionConfig != null) {
    page = FitTrackMotionScope(config: motionConfig, child: page);
  }
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: themeMode,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child ?? const SizedBox.shrink(),
    ),
    home: AuthRepositoryScope(
      repository: auth,
      sessionController: session,
      child: ProfileRepositoryScope(repositories: data.bundle, child: page),
    ),
  );
}

void main() {
  testWidgets(
    'ProfilePage configures Style E + Style A avatar halo and Style E + Style C header accent with shared controllers',
    (tester) async {
      final fixtures = await _createFixtures();
      await tester.pumpWidget(
        _wrapProfile(
          auth: fixtures.auth,
          session: fixtures.session,
          data: fixtures.data,
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsNWidgets(2));
      expect(find.byType(FitTrackAmbientBackdrop), findsNWidgets(2));
      expect(find.byKey(_haloHostKey), findsOneWidget);
      expect(find.byKey(_headerHostKey), findsOneWidget);

      final haloBackdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_haloBackdropKey),
      );
      expect(haloBackdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(haloBackdrop.secondaryStyle, FitTrackAmbientStyle.energyPulse);
      expect(haloBackdrop.borderRadius, BorderRadius.circular(AppRadii.pill));

      final headerBackdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_headerBackdropKey),
      );
      expect(
        headerBackdrop.primaryStyle,
        FitTrackAmbientStyle.animatedGradient,
      );
      expect(headerBackdrop.secondaryStyle, FitTrackAmbientStyle.flowingLines);

      final haloController = _controllerOf(tester, _haloBackdropKey);
      final haloGradient = tester.widget<FitTrackAnimatedGradient>(
        find.descendant(
          of: find.byKey(_haloBackdropKey),
          matching: find.byType(FitTrackAnimatedGradient),
        ),
      );
      final haloPulse = tester.widget<FitTrackEnergyPulse>(
        find.descendant(
          of: find.byKey(_haloBackdropKey),
          matching: find.byType(FitTrackEnergyPulse),
        ),
      );
      expect(identical(haloGradient.progress, haloController.progress), isTrue);
      expect(identical(haloPulse.progress, haloController.progress), isTrue);

      final headerController = _controllerOf(tester, _headerBackdropKey);
      final headerGradient = tester.widget<FitTrackAnimatedGradient>(
        find.descendant(
          of: find.byKey(_headerBackdropKey),
          matching: find.byType(FitTrackAnimatedGradient),
        ),
      );
      final headerLines = tester.widget<FitTrackFlowingLines>(
        find.descendant(
          of: find.byKey(_headerBackdropKey),
          matching: find.byType(FitTrackFlowingLines),
        ),
      );
      expect(
        identical(headerGradient.progress, headerController.progress),
        isTrue,
      );
      expect(
        identical(headerLines.progress, headerController.progress),
        isTrue,
      );

      for (final backdropKey in const [_haloBackdropKey, _headerBackdropKey]) {
        expect(
          find.descendant(
            of: find.byKey(backdropKey),
            matching: find.byType(IgnorePointer),
          ),
          findsWidgets,
        );
        expect(
          find.descendant(
            of: find.byKey(backdropKey),
            matching: find.byType(ExcludeSemantics),
          ),
          findsWidgets,
        );
      }
    },
  );

  testWidgets(
    'ProfilePage preserves avatar identity, geometry, semantics, and keeps form, links, and account sections static',
    (tester) async {
      final fixtures = await _createFixtures();
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _wrapProfile(
            auth: fixtures.auth,
            session: fixtures.session,
            data: fixtures.data,
          ),
        );
        await _pumpSettleSafe(tester);

        final avatarFinder = find.byKey(const Key('profile_header_avatar'));
        expect(
          find.descendant(
            of: find.byKey(_haloBackdropKey),
            matching: avatarFinder,
          ),
          findsOneWidget,
        );

        final avatarSemantics = tester.getSemantics(avatarFinder);
        expect(avatarSemantics.label, 'Profile avatar, JR');

        final circleAvatarFinder = find.descendant(
          of: avatarFinder,
          matching: find.byType(CircleAvatar),
        );
        expect(tester.getSize(circleAvatarFinder), const Size(56, 56));
        expect(
          find.descendant(
            of: avatarFinder,
            matching: find.ancestor(
              of: circleAvatarFinder,
              matching: find.byType(DecoratedBox),
            ),
          ),
          findsOneWidget,
        );

        // Account identity text and edit button stay outside decorative layers.
        for (final key in const [
          Key('profile_header_name'),
          Key('profile_header_email'),
          Key('profile_edit'),
          Key('profile_open_settings'),
          Key('profile_open_nutrition_goals'),
          Key('profile_open_weight_management'),
          Key('open_fitness_goals'),
        ]) {
          expect(find.byKey(key), findsOneWidget);
          expect(
            find.ancestor(
              of: find.byKey(key),
              matching: find.byType(FitTrackAmbientBackdrop),
            ),
            findsNothing,
          );
        }

        expect(find.text('Jordan Rivera'), findsWidgets);
        expect(find.text('jordan@example.com'), findsOneWidget);

        for (final heading in const [
          'Personal information',
          'Fitness details',
          'Goals and settings',
          'Account',
        ]) {
          expect(find.text(heading), findsOneWidget);
          expect(
            find.ancestor(
              of: find.text(heading),
              matching: find.byType(FitTrackAmbientBackdrop),
            ),
            findsNothing,
          );
        }
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'edit and cancel workflow remains static and responsive while ambient motion runs',
    (tester) async {
      final fixtures = await _createFixtures();
      await tester.pumpWidget(
        _wrapProfile(
          auth: fixtures.auth,
          session: fixtures.session,
          data: fixtures.data,
        ),
      );
      await _pumpSettleSafe(tester);

      final haloController = _controllerOf(tester, _haloBackdropKey);
      final headerController = _controllerOf(tester, _headerBackdropKey);
      expect(haloController.isAnimating, isTrue);
      expect(headerController.isAnimating, isTrue);

      await tester.tap(find.byKey(const Key('profile_edit')));
      await _pumpSettleSafe(tester);

      expect(find.byKey(const Key('profile_cancel_edit')), findsOneWidget);
      expect(find.byKey(const Key('profile_save_name')), findsOneWidget);
      expect(
        find.byKey(const Key('profile_navigation_locked_note')),
        findsOneWidget,
      );
      for (final key in const [
        Key('profile_cancel_edit'),
        Key('profile_save_name'),
        Key('profile_navigation_locked_note'),
      ]) {
        expect(
          find.ancestor(
            of: find.byKey(key),
            matching: find.byType(FitTrackAmbientBackdrop),
          ),
          findsNothing,
        );
      }

      final cancelButton = find.byKey(const Key('profile_cancel_edit'));
      await tester.ensureVisible(cancelButton);
      await tester.tap(cancelButton);
      await _pumpSettleSafe(tester);

      expect(find.byKey(const Key('profile_edit')), findsOneWidget);
      expect(haloController.isAnimating, isTrue);
      expect(headerController.isAnimating, isTrue);
    },
  );

  testWidgets(
    'reduced motion, visible gate, app lifecycle, opaque route, and disposal work on ProfilePage',
    (tester) async {
      final fixtures = await _createFixtures();

      await tester.pumpWidget(
        _wrapProfile(
          auth: fixtures.auth,
          session: fixtures.session,
          data: fixtures.data,
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await _pumpSettleSafe(tester);
      for (final key in const [_haloBackdropKey, _headerBackdropKey]) {
        final reduced = _controllerOf(tester, key);
        expect(reduced.isAnimating, isFalse);
        expect(reduced.value, FitTrackMotion.reducedMotionStaticProgress);
      }

      const pageKey = ValueKey('live_profile');
      await tester.pumpWidget(
        _wrapProfile(
          auth: fixtures.auth,
          session: fixtures.session,
          data: fixtures.data,
          pageKey: pageKey,
          visible: true,
        ),
      );
      await _pumpSettleSafe(tester);
      final haloController = _controllerOf(tester, _haloBackdropKey);
      final headerController = _controllerOf(tester, _headerBackdropKey);
      expect(haloController.isAnimating, isTrue);
      expect(headerController.isAnimating, isTrue);

      await tester.pumpWidget(
        _wrapProfile(
          auth: fixtures.auth,
          session: fixtures.session,
          data: fixtures.data,
          pageKey: pageKey,
          visible: false,
        ),
      );
      await _pumpSettleSafe(tester);
      expect(
        identical(_controllerOf(tester, _haloBackdropKey), haloController),
        isTrue,
      );
      expect(
        identical(_controllerOf(tester, _headerBackdropKey), headerController),
        isTrue,
      );
      expect(haloController.isAnimating, isFalse);
      expect(headerController.isAnimating, isFalse);

      await tester.pumpWidget(
        _wrapProfile(
          auth: fixtures.auth,
          session: fixtures.session,
          data: fixtures.data,
          pageKey: pageKey,
          visible: true,
        ),
      );
      await _pumpSettleSafe(tester);
      expect(haloController.isAnimating, isTrue);
      expect(headerController.isAnimating, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _pumpSettleSafe(tester);
      expect(haloController.isAnimating, isFalse);
      expect(headerController.isAnimating, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpSettleSafe(tester);
      expect(haloController.isAnimating, isTrue);
      expect(headerController.isAnimating, isTrue);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Overlay')),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(haloController.isAnimating, isFalse);
      expect(headerController.isAnimating, isFalse);

      navigator.pop();
      await _pumpSettleSafe(tester);
      expect(haloController.isAnimating, isTrue);
      expect(headerController.isAnimating, isTrue);

      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await _pumpSettleSafe(tester);
      expect(haloController.isDisposed, isTrue);
      expect(headerController.isDisposed, isTrue);
    },
  );

  testWidgets(
    'ProfilePage renders cleanly in light/dark themes across compact, Galaxy A55, and Chrome viewports',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixtures = await _createFixtures();
      const viewports = [
        (size: Size(320, 640), scale: 2.0),
        (size: Size(412, 915), scale: 1.0),
        (size: Size(720, 1600), scale: 1.0),
      ];
      for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
        for (final vp in viewports) {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = vp.size;
          await tester.pumpWidget(
            _wrapProfile(
              auth: fixtures.auth,
              session: fixtures.session,
              data: fixtures.data,
              pageKey: ValueKey('profile_${mode.name}_${vp.size.width}'),
              themeMode: mode,
              textScale: vp.scale,
            ),
          );
          await _pumpSettleSafe(tester);
          expect(tester.takeException(), isNull);
          expect(find.byType(AmbientMotionHost), findsNWidgets(2));
          expect(
            find.byKey(const Key('profile_header_avatar')),
            findsOneWidget,
          );
        }
      }
    },
  );
}
