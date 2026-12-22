import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/login_page.dart';
import 'package:fittrack/features/settings/domain/appearance_preference.dart';
import 'package:fittrack/features/settings/presentation/appearance_preference_panel.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';
import '../../../fakes/fake_auth_repository.dart';

void main() {
  testWidgets('signed-out users can choose and immediately apply themes', (
    tester,
  ) async {
    tester.binding.platformDispatcher.platformBrightnessTestValue =
        Brightness.light;
    addTearDown(
      tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
    );
    final auth = FakeAuthRepository();
    final session = AuthSessionController(auth);
    final appearance = FakeAppearancePreferenceRepository();
    addTearDown(() {
      session.dispose();
      auth.changes.close();
    });

    await tester.pumpWidget(
      FitTrackApp(
        authRepository: auth,
        sessionController: session,
        appearancePreferenceRepository: appearance,
      ),
    );
    await _pumpSettleSafe(tester);

    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    for (final preference in AppearancePreference.values) {
      expect(
        find.byKey(Key('appearance_${preference.storageValue}')),
        findsOneWidget,
      );
    }
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('appearance_system')))
          .selected,
      isTrue,
    );

    await tester.ensureVisible(find.byKey(const Key('appearance_dark')));
    await tester.tap(find.byKey(const Key('appearance_dark')));
    await _pumpSettleSafe(tester);
    expect(
      Theme.of(tester.element(find.byType(LoginPage))).brightness,
      Brightness.dark,
    );
    expect(appearance.stored, AppearancePreference.dark);

    await tester.ensureVisible(find.byKey(const Key('appearance_system')));
    await tester.tap(find.byKey(const Key('appearance_system')));
    await _pumpSettleSafe(tester);
    expect(
      Theme.of(tester.element(find.byType(LoginPage))).brightness,
      Brightness.light,
    );
    expect(appearance.stored, AppearancePreference.system);
  });

  testWidgets('restored choice and persistence failures are visible', (
    tester,
  ) async {
    final auth = FakeAuthRepository();
    final session = AuthSessionController(auth);
    final appearance = FakeAppearancePreferenceRepository(
      stored: AppearancePreference.light,
      saveError: StateError('private storage details'),
    );
    addTearDown(() {
      session.dispose();
      auth.changes.close();
    });

    await tester.pumpWidget(
      FitTrackApp(
        authRepository: auth,
        sessionController: session,
        appearancePreferenceRepository: appearance,
      ),
    );
    await _pumpSettleSafe(tester);

    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('appearance_light')))
          .selected,
      isTrue,
    );
    await tester.ensureVisible(find.byKey(const Key('appearance_dark')));
    await tester.tap(find.byKey(const Key('appearance_dark')));
    await _pumpSettleSafe(tester);
    expect(
      find.descendant(
        of: find.byType(AppearancePreferencePanel),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.header == true &&
              w.properties.label == 'Appearance',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('appearance_persistence_error')),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.byKey(const Key('appearance_persistence_error')),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('private storage details'), findsNothing);
    expect(
      Theme.of(tester.element(find.byType(LoginPage))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('selector fits a narrow signed-out layout in both themes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = FakeAuthRepository();
    final session = AuthSessionController(auth);
    addTearDown(() {
      session.dispose();
      auth.changes.close();
    });

    await tester.pumpWidget(
      FitTrackApp(
        authRepository: auth,
        sessionController: session,
        appearancePreferenceRepository: FakeAppearancePreferenceRepository(),
      ),
    );
    await _pumpSettleSafe(tester);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.byKey(const Key('appearance_dark')));
    await tester.tap(find.byKey(const Key('appearance_dark')));
    await _pumpSettleSafe(tester);
    expect(tester.takeException(), isNull);
    expect(
      Theme.of(tester.element(find.byType(AppearancePreferencePanel)))
          .brightness,
      Brightness.dark,
    );
  });
}

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}
