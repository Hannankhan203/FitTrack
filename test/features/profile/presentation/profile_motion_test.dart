import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/core/motion/fit_track_entrance.dart';
import 'package:fittrack/features/profile/presentation/fitness_goals_page.dart';
import 'package:fittrack/features/profile/presentation/profile_page.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_energy_pulse.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';
import 'package:fittrack/shared/widgets/app_card.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';

const _haloHostKey = Key('profile_avatar_halo_host');
const _haloBackdropKey = Key('profile_avatar_halo_backdrop');
const _headerHostKey = Key('profile_header_motion_host');
const _headerBackdropKey = Key('profile_header_motion_backdrop');

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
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
  int refreshVersion = 0,
  ThemeMode themeMode = ThemeMode.light,
  FitTrackMotionConfig? motionConfig,
  double textScale = 1.0,
}) {
  Widget page = Scaffold(
    body: ProfilePage(
      key: pageKey,
      visible: visible,
      refreshVersion: refreshVersion,
    ),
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

  testWidgets(
    'five primary Profile cards match Home Daily Goals fade and 10px upward translation across a coordinated 480ms stagger',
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
        // Pump once so initial async profile load resolves and FitTrackEntranceHost mounts at t=0.
        await tester.pump();

        final host = tester.widget<FitTrackEntranceHost>(
          find.byType(FitTrackEntranceHost),
        );
        expect(host.duration, const Duration(milliseconds: 480));
        expect(find.byType(FitTrackEntranceItem), findsNWidgets(5));
        expect(find.byType(AmbientMotionHost), findsNWidgets(2));
        expect(find.byType(FitTrackAmbientBackdrop), findsNWidgets(2));

        const targetCardKeys = [
          Key('profile_header_card'),
          Key('profile_personal_card'),
          Key('profile_fitness_card'),
          Key('profile_goals_settings_card'),
          Key('profile_account_card'),
        ];

        final begins = <double>[];
        final ends = <double>[];
        final initialCards = <Key, AppCard>{};
        for (final key in targetCardKeys) {
          expect(find.byKey(key), findsOneWidget);
          initialCards[key] = tester.widget<AppCard>(find.byKey(key));

          final wrappers = find.ancestor(
            of: find.byKey(key),
            matching: find.byType(FitTrackEntranceItem),
          );
          expect(wrappers, findsOneWidget, reason: 'One wrapper for $key');
          final item = tester.widget<FitTrackEntranceItem>(wrappers);
          expect(item.offsetY, 10.0);
          expect(item.curve, FitTrackMotion.entrance);
          begins.add(item.begin);
          ends.add(item.end);

          expect(
            find.descendant(
              of: find.byKey(key),
              matching: find.byType(FitTrackEntranceItem),
            ),
            findsNothing,
            reason: 'No nested entrance wrappers inside $key',
          );
        }

        // Consecutive cards start ~53ms apart with ~260ms duration per card.
        for (var i = 1; i < begins.length; i++) {
          final startSpacingMs = (begins[i] - begins[i - 1]) * 480;
          expect(startSpacingMs, inInclusiveRange(45, 65));
          expect(ends[i], greaterThan(ends[i - 1]));
        }
        for (var i = 0; i < begins.length; i++) {
          final itemDurationMs = (ends[i] - begins[i]) * 480;
          expect(itemDurationMs, inInclusiveRange(240, 285));
        }

        // Section backdrop and Sign out stay outside FitTrackEntranceItem.
        expect(
          find.ancestor(
            of: find.byKey(_headerHostKey),
            matching: find.byType(FitTrackEntranceItem),
          ),
          findsNothing,
        );
        expect(
          find.ancestor(
            of: find.byKey(const Key('profile_sign_out')),
            matching: find.byType(FitTrackEntranceItem),
          ),
          findsNothing,
        );

        // Goals & Settings card wraps all four tiles together without per-row stagger.
        final goalsCardFinder = find.byKey(
          const Key('profile_goals_settings_card'),
        );
        for (final tileKey in const [
          Key('profile_open_settings'),
          Key('profile_open_nutrition_goals'),
          Key('profile_open_weight_management'),
          Key('open_fitness_goals'),
        ]) {
          expect(
            find.descendant(of: goalsCardFinder, matching: find.byKey(tileKey)),
            findsOneWidget,
          );
        }

        // Accessibility semantics remain exposed from frame 0 via alwaysIncludeSemantics.
        for (final key in const [
          Key('profile_header_name'),
          Key('profile_header_email'),
          Key('profile_edit'),
          Key('profile_open_settings'),
          Key('open_fitness_goals'),
          Key('profile_account_name_note'),
        ]) {
          expect(tester.getSemantics(find.byKey(key)).label, isNotEmpty);
        }

        Finder entranceFor(Key key) => find.ancestor(
          of: find.byKey(key),
          matching: find.byType(FitTrackEntranceItem),
        );

        double opacityOf(Key key) {
          final fade = tester.widget<FadeTransition>(
            find
                .descendant(
                  of: entranceFor(key),
                  matching: find.byType(FadeTransition),
                )
                .first,
          );
          expect(fade.alwaysIncludeSemantics, isTrue);
          return fade.opacity.value;
        }

        double translateYOf(Key key) {
          final transforms = find.descendant(
            of: entranceFor(key),
            matching: find.byType(Transform),
          );
          final translateTransform = tester.widget<Transform>(transforms.first);
          expect(
            translateTransform.transform.storage[0],
            closeTo(1.0, 0.0001),
            reason: 'Home-style entrance must not apply scaling to $key',
          );
          return translateTransform.transform.getTranslation().y;
        }

        // Frame 0 (0 ms): every card starts at 0 opacity and 10px vertical offset without scaling.
        for (final key in targetCardKeys) {
          expect(opacityOf(key), 0.0, reason: 'Frame-0 opacity for $key');
          expect(translateYOf(key), 10.0, reason: 'Frame-0 offset for $key');
        }

        // 50 ms: Card 1 is visibly entering while Cards 2..5 have not started yet.
        await tester.pump(const Duration(milliseconds: 50));
        expect(opacityOf(targetCardKeys[0]), greaterThan(0.0));
        expect(translateYOf(targetCardKeys[0]), lessThan(10.0));
        for (var i = 1; i < targetCardKeys.length; i++) {
          expect(opacityOf(targetCardKeys[i]), 0.0);
          expect(translateYOf(targetCardKeys[i]), 10.0);
        }

        // 100 ms: Cards 1 & 2 are animating while Cards 3..5 remain at initial state.
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          opacityOf(targetCardKeys[0]),
          greaterThan(opacityOf(targetCardKeys[1])),
        );
        expect(opacityOf(targetCardKeys[1]), greaterThan(0.0));
        for (var i = 2; i < targetCardKeys.length; i++) {
          expect(opacityOf(targetCardKeys[i]), 0.0);
        }

        // 240 ms (midpoint): all 5 cards are visibly progressive without rebuilding AppCards.
        await tester.pump(const Duration(milliseconds: 140));
        for (final key in targetCardKeys) {
          expect(
            identical(
              tester.widget<AppCard>(find.byKey(key)),
              initialCards[key],
            ),
            isTrue,
            reason: 'Entrance frame must not rebuild $key',
          );
        }
        final opacities = [for (final k in targetCardKeys) opacityOf(k)];
        final offsets = [for (final k in targetCardKeys) translateYOf(k)];
        expect(opacities.last, greaterThan(0.0));
        expect(opacities.first, lessThan(1.0));
        for (var i = 1; i < targetCardKeys.length; i++) {
          expect(opacities[i - 1], greaterThan(opacities[i]));
          expect(offsets[i - 1], lessThan(offsets[i]));
        }

        // 300 ms: Card 1 is settled while Card 5 is still entering.
        await tester.pump(const Duration(milliseconds: 60));
        expect(opacityOf(targetCardKeys[0]), 1.0);
        expect(translateYOf(targetCardKeys[0]), 0.0);
        expect(opacityOf(targetCardKeys[4]), lessThan(0.95));
        expect(translateYOf(targetCardKeys[4]), greaterThan(0.5));

        // 480 ms total: every card settles cleanly to full opacity and zero offset.
        await tester.pump(const Duration(milliseconds: 180));
        for (final key in targetCardKeys) {
          expect(opacityOf(key), 1.0, reason: 'Settled opacity for $key');
          expect(translateYOf(key), 0.0, reason: 'Settled offset for $key');
        }

        await tester.ensureVisible(find.byKey(const Key('open_fitness_goals')));
        await tester.tap(find.byKey(const Key('open_fitness_goals')));
        await _pumpSettleSafe(tester);
        expect(find.byType(FitnessGoalsPage), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }

      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await _pumpSettleSafe(tester);
    },
  );

  testWidgets(
    'Profile card entrance respects reduced motion, MediaQuery disableAnimations, offscreen TickerMode/visible gating, and never replays on tab switch, edit, or refresh',
    (tester) async {
      final fixtures = await _createFixtures();

      // FitTrackMotionScope reducedMotion renders final cards immediately with zero FadeTransition wrappers.
      await tester.pumpWidget(
        _wrapProfile(
          auth: fixtures.auth,
          session: fixtures.session,
          data: fixtures.data,
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(FitTrackEntranceHost),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      expect(find.byKey(const Key('profile_header_card')), findsOneWidget);
      expect(find.byKey(const Key('profile_account_card')), findsOneWidget);

      // MediaQuery.disableAnimations also bypasses entrance transitions on frame 0.
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: AppTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: AuthRepositoryScope(
              repository: fixtures.auth,
              sessionController: fixtures.session,
              child: ProfileRepositoryScope(
                repositories: fixtures.data.bundle,
                child: const Scaffold(body: ProfilePage()),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(FitTrackEntranceHost),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );

      double opacityOf(Key key) {
        final entranceItem = find.ancestor(
          of: find.byKey(key),
          matching: find.byType(FitTrackEntranceItem),
        );
        return tester
            .widget<FadeTransition>(
              find
                  .descendant(
                    of: entranceItem,
                    matching: find.byType(FadeTransition),
                  )
                  .first,
            )
            .opacity
            .value;
      }

      // TickerMode(enabled: false) on initial mount defers playback until ticker is enabled.
      const tickerPageKey = ValueKey('ticker_deferred_profile');
      await tester.pumpWidget(
        TickerMode(
          enabled: false,
          child: _wrapProfile(
            auth: fixtures.auth,
            session: fixtures.session,
            data: fixtures.data,
            pageKey: tickerPageKey,
            visible: true,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(opacityOf(const Key('profile_header_card')), 0.0);
      expect(opacityOf(const Key('profile_account_card')), 0.0);

      await tester.pumpWidget(
        TickerMode(
          enabled: true,
          child: _wrapProfile(
            auth: fixtures.auth,
            session: fixtures.session,
            data: fixtures.data,
            pageKey: tickerPageKey,
            visible: true,
          ),
        ),
      );
      await tester.pump();
      expect(opacityOf(const Key('profile_header_card')), 0.0);
      await tester.pump(const Duration(milliseconds: 50));
      expect(opacityOf(const Key('profile_header_card')), greaterThan(0.0));
      expect(opacityOf(const Key('profile_account_card')), 0.0);
      await tester.pump(const Duration(milliseconds: 450));
      expect(opacityOf(const Key('profile_account_card')), 1.0);

      // Offscreen tab startup (visible: false + TickerMode disabled) defers entrance until first reveal, and never replays.
      const pageKey = ValueKey('deferred_profile');
      await tester.pumpWidget(
        TickerMode(
          enabled: false,
          child: _wrapProfile(
            auth: fixtures.auth,
            session: fixtures.session,
            data: fixtures.data,
            pageKey: pageKey,
            visible: false,
            refreshVersion: 0,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(opacityOf(const Key('profile_header_card')), 0.0);
      expect(opacityOf(const Key('profile_account_card')), 0.0);

      await tester.pumpWidget(
        TickerMode(
          enabled: true,
          child: _wrapProfile(
            auth: fixtures.auth,
            session: fixtures.session,
            data: fixtures.data,
            pageKey: pageKey,
            visible: true,
            refreshVersion: 0,
          ),
        ),
      );
      await tester.pump();
      expect(opacityOf(const Key('profile_header_card')), 0.0);
      await tester.pump(const Duration(milliseconds: 50));
      expect(opacityOf(const Key('profile_header_card')), greaterThan(0.0));
      expect(opacityOf(const Key('profile_account_card')), 0.0);

      await tester.pump(const Duration(milliseconds: 450));
      expect(opacityOf(const Key('profile_header_card')), 1.0);
      expect(opacityOf(const Key('profile_account_card')), 1.0);

      // Switching away and back, refreshing, or editing/canceling must not replay entrance.
      await tester.pumpWidget(
        TickerMode(
          enabled: false,
          child: _wrapProfile(
            auth: fixtures.auth,
            session: fixtures.session,
            data: fixtures.data,
            pageKey: pageKey,
            visible: false,
            refreshVersion: 0,
          ),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(
        TickerMode(
          enabled: true,
          child: _wrapProfile(
            auth: fixtures.auth,
            session: fixtures.session,
            data: fixtures.data,
            pageKey: pageKey,
            visible: true,
            refreshVersion: 0,
          ),
        ),
      );
      await tester.pump();
      expect(opacityOf(const Key('profile_header_card')), 1.0);
      expect(opacityOf(const Key('profile_account_card')), 1.0);

      // Refreshing preserves settled cards without replaying entrance.
      await tester.pumpWidget(
        TickerMode(
          enabled: true,
          child: _wrapProfile(
            auth: fixtures.auth,
            session: fixtures.session,
            data: fixtures.data,
            pageKey: pageKey,
            visible: true,
            refreshVersion: 1,
          ),
        ),
      );
      await tester.pump();
      expect(opacityOf(const Key('profile_header_card')), 1.0);
      expect(opacityOf(const Key('profile_account_card')), 1.0);

      await tester.tap(find.byKey(const Key('profile_edit')));
      await tester.pump();
      expect(opacityOf(const Key('profile_personal_card')), 1.0);

      await tester.ensureVisible(find.byKey(const Key('profile_cancel_edit')));
      await tester.tap(find.byKey(const Key('profile_cancel_edit')));
      await tester.pump();
      expect(opacityOf(const Key('profile_personal_card')), 1.0);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await _pumpSettleSafe(tester);
    },
  );

  testWidgets(
    'Profile five-card entrance stays overflow-free during and after animation at 320px width and 2.0x text scale across light and dark themes',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(320, 640);

      final fixtures = await _createFixtures();
      for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
        await tester.pumpWidget(
          _wrapProfile(
            auth: fixtures.auth,
            session: fixtures.session,
            data: fixtures.data,
            pageKey: ValueKey('entrance_compact_${mode.name}'),
            themeMode: mode,
            textScale: 2.0,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(milliseconds: 240));
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(milliseconds: 260));
        expect(tester.takeException(), isNull);

        expect(find.byKey(const Key('profile_header_card')), findsOneWidget);
        expect(find.byKey(const Key('profile_account_card')), findsOneWidget);
      }

      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await _pumpSettleSafe(tester);
    },
  );
}
