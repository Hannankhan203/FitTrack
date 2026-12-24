import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/presentation/cardio_activity_details_page.dart';
import 'package:fittrack/features/cardio/presentation/cardio_activity_form_page.dart';
import 'package:fittrack/features/cardio/presentation/cardio_activity_icons.dart';
import 'package:fittrack/features/cardio/presentation/cardio_section_page.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/section_header.dart';

import '../support/fake_cardio_activity_repository.dart';

final _sampleTime = DateTime.utc(2026, 12, 8, 7, 30);

CardioActivity _sampleActivity({
  String id = '123e4567-e89b-42d3-a456-426614174201',
  CardioActivityType type = CardioActivityType.running,
  String? title = 'Morning tempo run',
  double? distanceKm = 5.5,
  int? calories = 420,
  String? notes = 'Felt strong on the final kilometer.',
}) => CardioActivity(
  id: id,
  ownerUserId: cardioTestOwner,
  activityType: type,
  activityAt: _sampleTime,
  durationSeconds: 1800,
  distanceKm: distanceKm,
  caloriesBurnedKcal: calories,
  title: title,
  notes: notes,
  createdAt: _sampleTime,
  updatedAt: _sampleTime,
);

Widget _wrapApp({
  required ThemeData theme,
  required Widget home,
  double textScale = 1.0,
}) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: MaterialApp(
    theme: theme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: home,
  ),
);

Future<void> _scrollToFormKey(WidgetTester tester, Key key) async {
  final target = find.byKey(key);
  if (target.evaluate().isEmpty) {
    await tester.dragUntilVisible(
      target,
      find.byKey(const Key('cardio_activity_form_scroll')),
      const Offset(0, -360),
    );
  } else {
    await tester.ensureVisible(target);
  }
  await tester.pumpAndSettle();
}

void main() {
  group('CardioSectionPage design-system consistency', () {
    for (final entry in <String, ThemeData>{
      'light': AppTheme.light,
      'dark': AppTheme.dark,
    }.entries) {
      testWidgets(
        'uses pageContentWide, SectionHeader, AppCard, and activity-specific icon in ${entry.key} mode',
        (tester) async {
          final activity = _sampleActivity(
            type: CardioActivityType.outdoorCycling,
          );
          final repo = FakeCardioActivityRepository(initial: [activity]);

          await tester.pumpWidget(
            _wrapApp(
              theme: entry.value,
              home: CardioSectionPage(repository: repo),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(SectionHeader), findsAtLeastNWidgets(2));
          expect(find.byType(AppCard), findsOneWidget);
          expect(
            find.ancestor(
              of: find.byKey(Key('cardio_history_item_${activity.id}')),
              matching: find.byType(Card),
            ),
            findsOneWidget,
          );
          expect(
            find.byIcon(
              cardioActivityTypeIcon(CardioActivityType.outdoorCycling),
            ),
            findsOneWidget,
          );

          final constrained = tester
              .widgetList<ConstrainedBox>(find.byType(ConstrainedBox))
              .where(
                (box) => box.constraints.maxWidth == AppSizes.pageContentWide,
              );
          expect(constrained, isNotEmpty);
        },
      );
    }

    testWidgets(
      'uses errorContainer surface on load failure and survives 320px @ 2.0x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = FakeCardioActivityRepository()
          ..listFailure = CardioFailureKind.unavailable;

        await tester.pumpWidget(
          _wrapApp(
            theme: AppTheme.dark,
            textScale: 2.0,
            home: CardioSectionPage(repository: repo),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final errorMessage = find.byKey(const Key('cardio_history_error'));
        await tester.dragUntilVisible(
          errorMessage,
          find.byKey(const Key('cardio_history_scroll')),
          const Offset(0, -240),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(errorMessage, findsOneWidget);
        expect(find.text('Could not load cardio history'), findsOneWidget);
        expect(
          find.text(
            'Cardio activities are temporarily unavailable. Please retry.',
          ),
          findsOneWidget,
        );
        final errorAppCard = tester.widget<AppCard>(
          find.ancestor(of: errorMessage, matching: find.byType(AppCard)).first,
        );
        expect(errorAppCard.color, AppTheme.dark.colorScheme.errorContainer);
        final errorCard = tester.widget<Card>(
          find.ancestor(of: errorMessage, matching: find.byType(Card)).first,
        );
        expect(errorCard.color, AppTheme.dark.colorScheme.errorContainer);
        final errorMaterial = tester.widget<Material>(
          find
              .descendant(
                of: find
                    .ancestor(of: errorMessage, matching: find.byType(Card))
                    .first,
                matching: find.byType(Material),
              )
              .first,
        );
        expect(errorMaterial.color, AppTheme.dark.colorScheme.errorContainer);
      },
    );
  });

  group('CardioActivityDetailsPage design-system consistency', () {
    for (final entry in <String, ThemeData>{
      'light': AppTheme.light,
      'dark': AppTheme.dark,
    }.entries) {
      testWidgets(
        'renders Midnight Navy hero with Electric Lime accent, single metric readouts, and error-styled delete action in ${entry.key} mode',
        (tester) async {
          final activity = _sampleActivity();
          final repo = FakeCardioActivityRepository(initial: [activity]);

          await tester.pumpWidget(
            _wrapApp(
              theme: entry.value,
              home: CardioActivityDetailsPage(
                repository: repo,
                activityId: activity.id,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final brand = entry.value.extension<AppBrandColors>()!;
          final hero = tester.widget<Container>(
            find.byKey(const Key('cardio_details_hero')),
          );
          final heroDecoration = hero.decoration as BoxDecoration;
          expect(heroDecoration.color, brand.surface);

          final titleText = tester.widget<Text>(
            find.byKey(const Key('cardio_details_title')),
          );
          expect(titleText.style?.color, brand.onSurface);

          final subtitleText = tester.widget<Text>(
            find.byKey(const Key('cardio_details_subtitle')),
          );
          expect(subtitleText.style?.color, brand.electricLime);

          expect(find.text('30m 0s'), findsOneWidget);
          expect(find.text('5.5 km'), findsOneWidget);
          expect(find.text('420 kcal'), findsOneWidget);

          final deleteButton = tester.widget<FilledButton>(
            find.byKey(const Key('delete_cardio_detail')),
          );
          expect(
            deleteButton.style?.backgroundColor?.resolve(<WidgetState>{}),
            entry.value.colorScheme.error,
          );
          expect(
            deleteButton.style?.foregroundColor?.resolve(<WidgetState>{}),
            entry.value.colorScheme.onError,
          );

          final constrained = tester
              .widgetList<ConstrainedBox>(find.byType(ConstrainedBox))
              .where(
                (box) =>
                    box.constraints.maxWidth == AppSizes.pageContentReading,
              );
          expect(constrained, isNotEmpty);
        },
      );
    }

    testWidgets(
      'renders cleanly on narrow 320px viewport at 2.0x text scale without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final activity = _sampleActivity(distanceKm: null, calories: null);
        final repo = FakeCardioActivityRepository(initial: [activity]);

        await tester.pumpWidget(
          _wrapApp(
            theme: AppTheme.light,
            textScale: 2.0,
            home: CardioActivityDetailsPage(
              repository: repo,
              activityId: activity.id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Not recorded'), findsNWidgets(2));
      },
    );
  });

  group('CardioActivityFormPage design-system consistency', () {
    for (final entry in <String, ThemeData>{
      'light': AppTheme.light,
      'dark': AppTheme.dark,
    }.entries) {
      testWidgets(
        'uses pageContentReading, SectionHeader, and theme-inherited inputs in ${entry.key} mode',
        (tester) async {
          final repo = FakeCardioActivityRepository();

          await tester.pumpWidget(
            _wrapApp(
              theme: entry.value,
              home: CardioActivityFormPage(
                repository: repo,
                clock: () => _sampleTime,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(SectionHeader), findsOneWidget);
          await _scrollToFormKey(tester, const Key('save_cardio_activity'));
          expect(find.byKey(const Key('save_cardio_activity')), findsOneWidget);
          expect(
            tester.widget<FilledButton>(
              find.byKey(const Key('save_cardio_activity')),
            ),
            isA<FilledButton>(),
          );

          final constrained = tester
              .widgetList<ConstrainedBox>(find.byType(ConstrainedBox))
              .where(
                (box) =>
                    box.constraints.maxWidth == AppSizes.pageContentReading,
              );
          expect(constrained, isNotEmpty);
        },
      );
    }

    testWidgets(
      'stacks date and time controls cleanly on narrow 320px @ 2.0x text scale without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = FakeCardioActivityRepository();
        await tester.pumpWidget(
          _wrapApp(
            theme: AppTheme.dark,
            textScale: 2.0,
            home: CardioActivityFormPage(
              repository: repo,
              clock: () => _sampleTime,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final dateRect = tester.getRect(
          find.byKey(const Key('cardio_choose_date')),
        );
        final timeRect = tester.getRect(
          find.byKey(const Key('cardio_choose_time')),
        );
        expect(timeRect.top, greaterThanOrEqualTo(dateRect.bottom));
      },
    );

    testWidgets('uses AppCard for unavailable state when repository is null', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapApp(
          theme: AppTheme.light,
          home: const CardioActivityFormPage(repository: null),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AppCard), findsOneWidget);
      expect(
        find.text(
          'An available account service is needed to save cardio activities.',
        ),
        findsOneWidget,
      );
    });
  });
}
