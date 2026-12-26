import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_iconography.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_surface_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/core/theme/app_typography.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
import 'package:fittrack/shared/widgets/app_loading_indicator.dart';
import 'package:fittrack/shared/widgets/app_progress_indicator.dart';
import 'package:fittrack/shared/widgets/destination_empty_state.dart';
import 'package:fittrack/shared/widgets/feature_surface.dart';
import 'package:fittrack/shared/widgets/metric_tile.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
import 'package:fittrack/shared/widgets/section_switcher.dart';
import 'package:fittrack/shared/widgets/timeline_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {ThemeData? theme, double textScale = 1}) =>
    MaterialApp(
      key: UniqueKey(),
      theme: theme ?? AppTheme.light,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );

void main() {
  group('shared visual patterns', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      testWidgets('feature and metric surfaces honor ${theme.brightness}', (
        tester,
      ) async {
        await tester.pumpWidget(
          _app(
            Column(
              children: [
                FeatureSurface(
                  accentColor: theme.colorScheme.primary,
                  child: const Text('Featured workout'),
                ),
                const MetricTile(
                  label: 'Calories',
                  value: '1,250',
                  unit: 'kcal',
                  supportingText: 'Consumed today',
                  emphasis: MetricEmphasis.prominent,
                  tone: MetricTone.success,
                  statusLabel: 'On target',
                ),
              ],
            ),
            theme: theme,
          ),
        );

        expect(find.text('Featured workout'), findsOneWidget);
        expect(find.text('Calories'), findsOneWidget);
        expect(find.text('1,250'), findsOneWidget);
        expect(find.text('kcal'), findsOneWidget);
        expect(find.text('Consumed today'), findsOneWidget);
        expect(find.text('On target'), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('1,250')).style!.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );
        expect(
          tester
              .widget<Container>(
                find.descendant(
                  of: find.byType(MetricTile),
                  matching: find.byType(Container).first,
                ),
              )
              .decoration,
          isA<BoxDecoration>(),
        );
      });
    }

    testWidgets('feature surface supports explicit gradient without accent', (
      tester,
    ) async {
      const gradient = LinearGradient(colors: [Colors.blue, Colors.purple]);
      await tester.pumpWidget(
        _app(
          const FeatureSurface(gradient: gradient, child: Text('Highlight')),
        ),
      );
      expect(find.text('Highlight'), findsOneWidget);
      expect(
        tester.widget<Ink>(find.byType(Ink)).decoration,
        isA<BoxDecoration>().having(
          (box) => box.gradient,
          'gradient',
          gradient,
        ),
      );
    });

    testWidgets('section header wraps title, metadata and action', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        _app(
          const SectionHeader(
            title: 'A long section title that wraps at a narrow viewport',
            subtitle: 'Supporting editorial description.',
            metadata: 'Today',
            leading: Icon(Icons.today_outlined),
            action: TextButton(onPressed: null, child: Text('See all')),
          ),
          textScale: 1.8,
        ),
      );
      expect(find.textContaining('A long section title'), findsOneWidget);
      expect(find.text('Supporting editorial description.'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('See all'), findsOneWidget);
      expect(find.byIcon(Icons.today_outlined), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'section header vertically centers leading widgets with single-line and wrapped titles',
      (tester) async {
        // Wide layout with action and 32x32 icon well.
        tester.view.physicalSize = const Size(640, 400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          _app(
            SectionHeader(
              title: 'Long-term progress',
              subtitle: 'Explore your fitness trends.',
              leading: SizedBox(
                key: const Key('header_leading_well'),
                width: 32,
                height: 32,
                child: const Icon(Icons.insights_outlined),
              ),
              action: const TextButton(onPressed: null, child: Text('Edit')),
            ),
          ),
        );
        var leadingRect = tester.getRect(
          find.byKey(const Key('header_leading_well')),
        );
        var titleRect = tester.getRect(find.text('Long-term progress'));
        expect(
          (leadingRect.center.dy - titleRect.center.dy).abs(),
          lessThanOrEqualTo(1.0),
        );

        // Narrow layout with bare icon (matching daily_nutrition_dashboard_page).
        tester.view.physicalSize = const Size(320, 400);
        await tester.pumpWidget(
          _app(
            const SectionHeader(
              title: 'Daily energy',
              subtitle: 'Logged intake compared with your daily goal.',
              leading: Icon(Icons.local_fire_department_outlined, size: 20),
            ),
          ),
        );
        leadingRect = tester.getRect(
          find.byIcon(Icons.local_fire_department_outlined),
        );
        titleRect = tester.getRect(find.text('Daily energy'));
        expect(
          (leadingRect.center.dy - titleRect.center.dy).abs(),
          lessThanOrEqualTo(1.0),
        );

        // Narrow wrapped multi-line title at 200% text scale.
        await tester.pumpWidget(
          _app(
            SectionHeader(
              title: 'Long-term progress across your full history',
              leading: SizedBox(
                key: const Key('header_leading_wrapped'),
                width: 32,
                height: 32,
                child: const Icon(Icons.insights_outlined),
              ),
            ),
            textScale: 2.0,
          ),
        );
        leadingRect = tester.getRect(
          find.byKey(const Key('header_leading_wrapped')),
        );
        titleRect = tester.getRect(
          find.text('Long-term progress across your full history'),
        );
        expect(
          (leadingRect.center.dy - titleRect.center.dy).abs(),
          lessThanOrEqualTo(1.0),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'section header exposes title as semantic heading by default and supports opt-out',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _app(
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    title: 'Daily energy',
                    subtitle:
                        'Your logged intake compared with your daily goal.',
                    metadata: 'Updated today',
                    leading: Icon(Icons.local_fire_department_outlined),
                    action: TextButton(onPressed: null, child: Text('Details')),
                  ),
                  SectionHeader(title: 'Prominent overview', prominent: true),
                  SectionHeader(
                    title: 'Plain title',
                    subtitle: 'Non-heading subtitle.',
                    semanticHeader: false,
                  ),
                ],
              ),
            ),
          );
          final dailyEnergySemantics = tester
              .getSemantics(find.text('Daily energy'))
              .getSemanticsData();
          expect(dailyEnergySemantics.flagsCollection.isHeader, isTrue);
          expect(dailyEnergySemantics.label, 'Daily energy');
          expect(find.bySemanticsLabel('Daily energy'), findsOneWidget);

          final prominentSemantics = tester
              .getSemantics(find.text('Prominent overview'))
              .getSemanticsData();
          expect(prominentSemantics.flagsCollection.isHeader, isTrue);
          expect(prominentSemantics.label, 'Prominent overview');
          expect(find.bySemanticsLabel('Prominent overview'), findsOneWidget);
          expect(
            tester.widget<Text>(find.text('Prominent overview')).style,
            Theme.of(tester.element(find.text('Prominent overview')))
                .textTheme
                .headlineSmall,
          );

          expect(
            tester
                .getSemantics(
                  find.text(
                    'Your logged intake compared with your daily goal.',
                  ),
                )
                .getSemanticsData()
                .flagsCollection
                .isHeader,
            isFalse,
          );
          expect(
            tester
                .getSemantics(find.text('Updated today'))
                .getSemanticsData()
                .flagsCollection
                .isHeader,
            isFalse,
          );
          expect(
            tester
                .getSemantics(find.text('Details'))
                .getSemanticsData()
                .flagsCollection
                .isHeader,
            isFalse,
          );
          expect(
            find.byIcon(Icons.local_fire_department_outlined),
            findsOneWidget,
          );

          final plainTitleSemantics = tester
              .getSemantics(find.text('Plain title'))
              .getSemanticsData();
          expect(plainTitleSemantics.flagsCollection.isHeader, isFalse);
          expect(plainTitleSemantics.label, 'Plain title');
          expect(find.bySemanticsLabel('Plain title'), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets('timeline row keeps metadata, action and tap semantics', (
      tester,
    ) async {
      var tapped = false;
      await tester.pumpWidget(
        _app(
          TimelineRow(
            title: 'Strength session',
            metadata: 'Monday · 45 minutes',
            trailing: const Text('12 sets'),
            onTap: () => tapped = true,
          ),
        ),
      );
      expect(find.text('Strength session'), findsOneWidget);
      expect(find.text('Monday · 45 minutes'), findsOneWidget);
      expect(find.text('12 sets'), findsOneWidget);
      await tester.tap(find.byType(InkWell));
      expect(tapped, isTrue);
      expect(
        tester
            .getSemantics(find.byType(InkWell))
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue,
      );
    });

    testWidgets('progress distinguishes zero, complete and unavailable', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          const Column(
            children: [
              AppProgressIndicator(
                semanticsLabel: 'Steps goal',
                progress: 0,
                valueLabel: '0 of 5,000',
              ),
              AppProgressIndicator(
                semanticsLabel: 'Water goal',
                progress: 1,
                style: ProgressIndicatorStyle.circular,
                valueLabel: 'Complete',
              ),
              AppProgressIndicator(
                semanticsLabel: 'Weight goal',
                progress: null,
              ),
            ],
          ),
        ),
      );
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Progress unavailable'), findsOneWidget);
      final semantics = tester.getSemantics(
        find.bySemanticsLabel('Steps goal'),
      );
      expect(semantics.label, 'Steps goal');
      expect(semantics.value, '0 of 5,000');
      expect(tester.takeException(), isNull);
    });

    testWidgets('loading variants announce context and respect theme', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _app(
            const Column(
              children: [
                AppLoadingIndicator(message: 'Saving changes'),
                AppLoadingIndicator(
                  message: 'Loading weekly activity',
                  presentation: LoadingPresentation.section,
                ),
                AppLoadingIndicator(presentation: LoadingPresentation.page),
              ],
            ),
            theme: AppTheme.dark,
          ),
        );
        expect(find.byType(CircularProgressIndicator), findsNWidgets(3));
        expect(find.bySemanticsLabel('Saving changes'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Loading weekly activity'),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Loading'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('empty state keeps its content and invokes its action', (
      tester,
    ) async {
      var actionCount = 0;
      await tester.pumpWidget(
        _app(
          DestinationEmptyState(
            icon: Icons.fitness_center,
            title: 'No workouts yet',
            message: 'Log an activity to see it here.',
            action: FilledButton(
              onPressed: () => actionCount++,
              child: const Text('Log activity'),
            ),
          ),
        ),
      );
      expect(find.text('No workouts yet'), findsOneWidget);
      expect(find.text('Log an activity to see it here.'), findsOneWidget);
      await tester.tap(find.text('Log activity'));
      expect(actionCount, 1);
    });

    testWidgets('action button variants preserve target size and busy state', (
      tester,
    ) async {
      var actions = 0;
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              AppActionButton(
                label: 'Save',
                onPressed: () => actions++,
                leadingIcon: Icons.save_outlined,
              ),
              AppActionButton(
                label: 'Cancel',
                onPressed: () => actions++,
                variant: AppButtonVariant.secondary,
              ),
              AppActionButton(
                label: 'More',
                onPressed: () => actions++,
                variant: AppButtonVariant.text,
              ),
              AppActionButton(
                label: 'Delete',
                onPressed: () => actions++,
                variant: AppButtonVariant.destructive,
              ),
              AppActionButton(
                label: 'Saving',
                onPressed: () => actions++,
                isLoading: true,
              ),
              const AppActionButton(label: 'Unavailable', onPressed: null),
            ],
          ),
        ),
      );
      expect(find.byType(FilledButton), findsNWidgets(3));
      expect(find.byType(OutlinedButton), findsNWidgets(2));
      expect(find.byType(TextButton), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.bySemanticsLabel('Saving'), findsOneWidget);
      final buttons = find
          .byWidgetPredicate((widget) => widget is ButtonStyleButton)
          .evaluate();
      for (final button in buttons) {
        expect(
          (button.renderObject! as RenderBox).size.height,
          greaterThanOrEqualTo(48),
        );
      }
      await tester.tap(find.text('Save'));
      await tester.tap(find.text('Saving'));
      await tester.tap(find.text('Unavailable'));
      expect(actions, 1);
    });

    testWidgets(
      'action button avoids duplicate busy labels and dims disabled destructive variant',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          for (final theme in [AppTheme.light, AppTheme.dark]) {
            await tester.pumpWidget(
              _app(
                Column(
                  children: [
                    AppActionButton(
                      key: const Key('save_idle'),
                      label: 'Save changes',
                      onPressed: () {},
                    ),
                    AppActionButton(
                      key: const Key('save_busy'),
                      label: 'Saving…',
                      isLoading: true,
                      onPressed: () {},
                    ),
                    AppActionButton(
                      key: const Key('reload_busy'),
                      label: 'Reloading…',
                      variant: AppButtonVariant.text,
                      isLoading: true,
                      onPressed: () {},
                    ),
                    AppActionButton(
                      key: const Key('destructive_enabled'),
                      label: 'Sign out',
                      variant: AppButtonVariant.destructive,
                      onPressed: () {},
                    ),
                    const AppActionButton(
                      key: Key('destructive_disabled'),
                      label: 'Sign out',
                      variant: AppButtonVariant.destructive,
                      onPressed: null,
                    ),
                    AppActionButton(
                      key: const Key('destructive_busy'),
                      label: 'Signing out…',
                      variant: AppButtonVariant.destructive,
                      isLoading: true,
                      onPressed: () {},
                    ),
                  ],
                ),
                theme: theme,
              ),
            );

            expect(
              tester
                  .getSemantics(find.byKey(const Key('save_idle')))
                  .getSemanticsData()
                  .label,
              'Save changes',
            );
            for (final entry in const [
              (Key('save_busy'), 'Saving…'),
              (Key('reload_busy'), 'Reloading…'),
              (Key('destructive_busy'), 'Signing out…'),
            ]) {
              final data = tester
                  .getSemantics(find.byKey(entry.$1))
                  .getSemanticsData();
              expect(data.label, entry.$2);
              expect(data.label, isNot(startsWith('Loading ')));
              expect(data.flagsCollection.isLiveRegion, isTrue);
            }

            final enabledButton = tester.widget<OutlinedButton>(
              find.descendant(
                of: find.byKey(const Key('destructive_enabled')),
                matching: find.byType(OutlinedButton),
              ),
            );
            expect(
              enabledButton.style?.foregroundColor?.resolve(
                const <WidgetState>{},
              ),
              theme.colorScheme.error,
            );
            expect(
              enabledButton.style?.side?.resolve(const <WidgetState>{})?.color,
              theme.colorScheme.error,
            );

            for (final key in const [
              Key('destructive_disabled'),
              Key('destructive_busy'),
            ]) {
              final disabledButton = tester.widget<OutlinedButton>(
                find.descendant(
                  of: find.byKey(key),
                  matching: find.byType(OutlinedButton),
                ),
              );
              expect(disabledButton.onPressed, isNull);
              expect(
                disabledButton.style?.foregroundColor?.resolve(
                  const <WidgetState>{WidgetState.disabled},
                ),
                theme.colorScheme.onSurface.withValues(alpha: 0.38),
              );
              expect(
                disabledButton.style?.side?.resolve(const <WidgetState>{
                  WidgetState.disabled,
                })?.color,
                theme.colorScheme.onSurface.withValues(alpha: 0.12),
              );
            }
          }
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'action button exposes button semantics and label for compact and expanded variants across idle, loading, and disabled states',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _app(
              SizedBox(
                width: 320,
                child: Column(
                  children: [
                    AppActionButton(
                      key: const Key('primary_expanded'),
                      label: 'Continue to FitTrack',
                      leadingIcon: Icons.arrow_forward,
                      expand: true,
                      onPressed: () {},
                    ),
                    AppActionButton(
                      key: const Key('secondary_expanded'),
                      label: 'Back to Sign in',
                      variant: AppButtonVariant.secondary,
                      expand: true,
                      onPressed: () {},
                    ),
                    AppActionButton(
                      key: const Key('text_compact'),
                      label: 'Skip for now',
                      variant: AppButtonVariant.text,
                      onPressed: () {},
                    ),
                    const AppActionButton(
                      key: Key('destructive_disabled_expanded'),
                      label: 'Delete account',
                      variant: AppButtonVariant.destructive,
                      expand: true,
                      onPressed: null,
                    ),
                    AppActionButton(
                      key: const Key('primary_loading_expanded'),
                      label: 'Creating account…',
                      expand: true,
                      isLoading: true,
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
            ),
          );

          expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
          expect(find.byType(CircularProgressIndicator), findsOneWidget);

          for (final entry in const [
            (
              Key('primary_expanded'),
              'Continue to FitTrack',
              true,
              false,
              true,
            ),
            (Key('secondary_expanded'), 'Back to Sign in', true, false, true),
            (Key('text_compact'), 'Skip for now', true, false, false),
            (
              Key('destructive_disabled_expanded'),
              'Delete account',
              false,
              false,
              true,
            ),
            (
              Key('primary_loading_expanded'),
              'Creating account…',
              false,
              true,
              true,
            ),
          ]) {
            final finder = find.byKey(entry.$1);
            final expectedLabel = entry.$2;
            final expectedEnabled = entry.$3;
            final expectedLiveRegion = entry.$4;
            final expectedExpanded = entry.$5;

            expect(find.text(expectedLabel), findsOneWidget);
            expect(find.bySemanticsLabel(expectedLabel), findsOneWidget);

            final size = tester.getSize(finder);
            expect(size.height, greaterThanOrEqualTo(48));
            if (expectedExpanded) {
              expect(size.width, 320);
            } else {
              expect(size.width, greaterThanOrEqualTo(48));
              expect(size.width, lessThan(320));
            }

            final data = tester.getSemantics(finder).getSemanticsData();
            expect(data.label, expectedLabel);
            expect(data.flagsCollection.isButton, isTrue);
            expect(
              data.flagsCollection.isEnabled.name,
              expectedEnabled ? 'isTrue' : 'isFalse',
            );
            expect(data.hasAction(SemanticsAction.tap), expectedEnabled);
            expect(data.flagsCollection.isLiveRegion, expectedLiveRegion);
          }
          expect(tester.takeException(), isNull);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'shared button, field, dialog and sheet themes render narrowly',
      (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          _app(
            Builder(
              builder: (context) => Column(
                children: [
                  const TextField(
                    decoration: InputDecoration(labelText: 'Search'),
                  ),
                  const FilledButton(onPressed: null, child: Text('Disabled')),
                  OutlinedButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Confirmation'),
                        content: const Text('Review this action.'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    ),
                    child: const Text('Open dialog'),
                  ),
                  OutlinedButton(
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      builder: (context) => const SafeArea(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('Sheet content'),
                        ),
                      ),
                    ),
                    child: const Text('Open sheet'),
                  ),
                ],
              ),
            ),
            textScale: 1.8,
          ),
        );
        expect(
          Theme.of(tester.element(find.byType(FilledButton)))
              .filledButtonTheme
              .style!
              .minimumSize,
          isNotNull,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.byType(TextField));
        await tester.pump();
        expect(FocusManager.instance.primaryFocus?.hasFocus, isTrue);
        expect(
          Theme.of(tester.element(find.byType(TextField)))
              .inputDecorationTheme
              .focusedBorder,
          isA<OutlineInputBorder>(),
        );
        await tester.tap(find.text('Open dialog'));
        await tester.pumpAndSettle();
        expect(find.text('Confirmation'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open sheet'));
        await tester.pumpAndSettle();
        expect(find.text('Sheet content'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tapAt(const Offset(8, 8));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'AppActionButton uses AppIconSizes tokens for leading icon and loading spinner',
      (tester) async {
        await tester.pumpWidget(
          _app(
            AppActionButton(
              label: 'Add workout',
              leadingIcon: Icons.add,
              onPressed: () {},
            ),
          ),
        );

        final leadingIcon = tester.widget<Icon>(find.byIcon(Icons.add));
        expect(leadingIcon.size, AppIconSizes.standard);

        await tester.pumpWidget(
          _app(
            AppActionButton(label: 'Saving', isLoading: true, onPressed: () {}),
          ),
        );

        expect(
          tester.getSize(find.byType(CircularProgressIndicator)),
          const Size.square(AppIconSizes.small),
        );
      },
    );

    testWidgets(
      'AppLoadingIndicator uses token spinner sizes and muted Inter message style',
      (tester) async {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _app(
              const Column(
                children: [
                  AppLoadingIndicator(
                    message: 'Loading section',
                    presentation: LoadingPresentation.section,
                  ),
                  AppLoadingIndicator(
                    message: 'Loading page',
                    presentation: LoadingPresentation.page,
                  ),
                ],
              ),
              theme: theme,
            ),
          );

          final spinners = find.byType(CircularProgressIndicator);
          expect(spinners, findsNWidgets(2));
          expect(
            tester.getSize(spinners.first),
            const Size.square(AppIconSizes.prominent),
          );
          expect(
            tester.getSize(spinners.last),
            const Size.square(AppIconSizes.large),
          );

          final sectionMessage = tester.widget<Text>(
            find.text('Loading section'),
          );
          expect(
            sectionMessage.style?.color,
            theme.colorScheme.onSurfaceVariant,
          );
          expect(sectionMessage.style?.fontFamily, AppTypography.bodyFamily);
        }
      },
    );

    testWidgets(
      'AppProgressIndicator uses tabular figures and muted unavailable styling',
      (tester) async {
        await tester.pumpWidget(
          _app(
            const Column(
              children: [
                AppProgressIndicator(
                  semanticsLabel: 'Weekly goal',
                  progress: 0.65,
                  valueLabel: '65%',
                ),
                AppProgressIndicator(
                  semanticsLabel: 'Streak progress',
                  progress: null,
                ),
              ],
            ),
          ),
        );

        final valueText = tester.widget<Text>(find.text('65%'));
        expect(
          valueText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        final unavailableText = tester.widget<Text>(
          find.text('Progress unavailable'),
        );
        expect(
          unavailableText.style?.color,
          AppTheme.light.colorScheme.onSurfaceVariant,
        );
      },
    );

    testWidgets(
      'MetricTile uses AppIconSizes.small status icon and semantic.warning tone',
      (tester) async {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _app(
              const MetricTile(
                label: 'Recovery',
                value: '54',
                unit: '%',
                tone: MetricTone.warning,
                statusLabel: 'Needs rest',
              ),
              theme: theme,
            ),
          );

          final semantic = theme.extension<AppSemanticColors>()!;
          final statusIcon = tester.widget<Icon>(
            find.byIcon(Icons.warning_amber_rounded),
          );
          expect(statusIcon.size, AppIconSizes.small);
          expect(statusIcon.color, semantic.warning);

          final valueText = tester.widget<Text>(find.text('54'));
          expect(valueText.style?.color, semantic.warning);
          expect(
            valueText.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
        }
      },
    );

    testWidgets(
      'DestinationEmptyState mutes supporting copy when a title is present',
      (tester) async {
        await tester.pumpWidget(
          _app(
            const Column(
              children: [
                DestinationEmptyState(
                  icon: Icons.flag_outlined,
                  title: 'No goals yet',
                  message: 'Create a goal to track progress.',
                ),
                DestinationEmptyState(
                  icon: Icons.flag_outlined,
                  message: 'Standalone guidance copy.',
                ),
              ],
            ),
          ),
        );

        final supportingCopy = tester.widget<Text>(
          find.text('Create a goal to track progress.'),
        );
        expect(
          supportingCopy.style?.color,
          AppTheme.light.colorScheme.onSurfaceVariant,
        );

        final standaloneCopy = tester.widget<Text>(
          find.text('Standalone guidance copy.'),
        );
        expect(
          standaloneCopy.style?.color,
          AppTheme.light.textTheme.bodyMedium?.color,
        );
        expect(
          standaloneCopy.style?.color,
          isNot(AppTheme.light.colorScheme.onSurfaceVariant),
        );
      },
    );

    testWidgets(
      'interactive TimelineRow keeps minimum tap target and shared widgets tolerate plain ThemeData',
      (tester) async {
        await tester.pumpWidget(
          _app(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TimelineRow(
                  title: 'Morning run',
                  leading: const Icon(
                    Icons.bolt_outlined,
                    size: AppIconSizes.small,
                  ),
                  onTap: () {},
                ),
                const MetricTile(
                  label: 'Steps',
                  value: '8,420',
                  tone: MetricTone.warning,
                  statusLabel: 'Below target',
                ),
                const DestinationEmptyState(
                  icon: Icons.fitness_center_outlined,
                  title: 'No workouts',
                  message: 'Log a workout to get started.',
                ),
                const FeatureSurface(child: Text('Fallback feature surface')),
                SectionSwitcher(
                  items: const [
                    SectionSwitcherItem(value: 0, label: 'Overview'),
                    SectionSwitcherItem(value: 1, label: 'History'),
                  ],
                  selectedValue: 0,
                  onSelected: (_) {},
                ),
              ],
            ),
            theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
          ),
        );

        expect(tester.takeException(), isNull);
        final timelineInkWell = find.descendant(
          of: find.byType(TimelineRow),
          matching: find.byType(InkWell),
        );
        expect(
          tester.getSize(timelineInkWell).height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );

        await tester.pumpWidget(
          _app(
            SectionSwitcher(
              items: const [
                SectionSwitcherItem(value: 0, label: 'Overview'),
                SectionSwitcherItem(value: 1, label: 'History'),
              ],
              selectedValue: 0,
              onSelected: (_) {},
            ),
            theme: AppTheme.light,
          ),
        );

        final selectedSegment = tester.widget<Text>(find.text('Overview'));
        final unselectedSegment = tester.widget<Text>(find.text('History'));
        expect(selectedSegment.style?.fontFamily, AppTypography.bodyFamily);
        expect(selectedSegment.style?.fontWeight, FontWeight.w700);
        expect(unselectedSegment.style?.fontFamily, AppTypography.bodyFamily);
        expect(unselectedSegment.style?.fontWeight, FontWeight.w500);
      },
    );

    testWidgets(
      'unified interactive controls render cleanly at 320px 2.0x across light and dark themes',
      (tester) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final surfaces = theme.extension<AppSurfaceColors>()!;
          var toggle = true;
          var checked = true;
          var radioValue = 0;
          var sliderValue = 0.5;
          var chipSelected = true;

          await tester.pumpWidget(
            _app(
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppActionButton(
                      key: const Key('unified_primary_loading'),
                      label: 'Saving…',
                      isLoading: true,
                      onPressed: () {},
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    AppActionButton(
                      key: const Key('unified_destructive_loading'),
                      label: 'Deleting…',
                      variant: AppButtonVariant.destructive,
                      isLoading: true,
                      onPressed: () {},
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    AppActionButton(
                      key: const Key('unified_destructive_active'),
                      label: 'Delete entry',
                      variant: AppButtonVariant.destructive,
                      onPressed: () {},
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Switch(value: toggle, onChanged: (v) => toggle = v),
                        Checkbox(
                          value: checked,
                          onChanged: (v) => checked = v ?? false,
                        ),
                        RadioGroup<int>(
                          groupValue: radioValue,
                          onChanged: (v) => radioValue = v ?? 0,
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Radio<int>(value: 0),
                              Radio<int>(value: 1),
                            ],
                          ),
                        ),
                        ChoiceChip(
                          materialTapTargetSize: MaterialTapTargetSize.padded,
                          label: const Text('7 days'),
                          selected: chipSelected,
                          onSelected: (v) => chipSelected = v,
                        ),
                      ],
                    ),
                    Slider(
                      value: sliderValue,
                      onChanged: (v) => sliderValue = v,
                    ),
                    const DefaultTabController(
                      length: 2,
                      child: TabBar(
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        tabs: [
                          Tab(text: 'Overview'),
                          Tab(text: 'History'),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    const AppProgressIndicator(
                      semanticsLabel: 'Goal completion',
                      progress: 0.7,
                      valueLabel: '70%',
                    ),
                  ],
                ),
              ),
              theme: theme,
              textScale: 2.0,
            ),
          );
          await tester.pump();

          final primarySpinner = tester.widget<CircularProgressIndicator>(
            find.descendant(
              of: find.byKey(const Key('unified_primary_loading')),
              matching: find.byType(CircularProgressIndicator),
            ),
          );
          expect(primarySpinner.color, surfaces.disabledContent);

          final destructiveSpinner = tester.widget<CircularProgressIndicator>(
            find.descendant(
              of: find.byKey(const Key('unified_destructive_loading')),
              matching: find.byType(CircularProgressIndicator),
            ),
          );
          expect(
            destructiveSpinner.color,
            theme.colorScheme.onSurface.withValues(alpha: 0.38),
          );

          final destructiveButton = tester.widget<OutlinedButton>(
            find.descendant(
              of: find.byKey(const Key('unified_destructive_active')),
              matching: find.byType(OutlinedButton),
            ),
          );
          expect(
            destructiveButton.style?.overlayColor?.resolve({
              WidgetState.pressed,
            }),
            theme.colorScheme.error.withValues(alpha: 0.16),
          );
          expect(
            destructiveButton.style?.iconColor?.resolve({}),
            theme.colorScheme.error,
          );
          expect(
            tester.getSize(find.byType(Switch)).height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(
            tester.getSize(find.byType(Checkbox)).height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(
            tester.getSize(find.byType(ChoiceChip)).height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'SectionSwitcher and filter chips stay aligned across 320px, 400px, and 720px at 1.0x and 2.0x in light and dark themes',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final scheme = theme.colorScheme;
          for (final width in [320.0, 400.0, 720.0]) {
            tester.view.physicalSize = Size(width, 840);
            for (final textScale in [1.0, 2.0]) {
              var section = 0;
              var selectedRange = 0;
              var filterEnabled = true;
              await tester.pumpWidget(
                MaterialApp(
                  key: ValueKey('${theme.brightness.name}_${width}_$textScale'),
                  theme: theme,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(textScale)),
                    child: child!,
                  ),
                  home: Scaffold(
                    body: SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: StatefulBuilder(
                        builder: (context, setState) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SectionSwitcher(
                              key: const Key('aligned_switcher'),
                              items: const [
                                SectionSwitcherItem(
                                  key: Key('aligned_seg_0'),
                                  value: 0,
                                  label: 'Overview',
                                ),
                                SectionSwitcherItem(
                                  key: Key('aligned_seg_1'),
                                  value: 1,
                                  label: 'Foods',
                                ),
                                SectionSwitcherItem(
                                  key: Key('aligned_seg_2'),
                                  value: 2,
                                  label: 'Meals',
                                ),
                              ],
                              selectedValue: section,
                              onSelected: (value) =>
                                  setState(() => section = value),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              children: [
                                ChoiceChip(
                                  key: const Key('aligned_range_7'),
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.padded,
                                  label: const Text('7 days'),
                                  selected: selectedRange == 0,
                                  onSelected: (_) =>
                                      setState(() => selectedRange = 0),
                                ),
                                ChoiceChip(
                                  key: const Key('aligned_range_30'),
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.padded,
                                  label: const Text('30 days'),
                                  selected: selectedRange == 1,
                                  onSelected: (_) =>
                                      setState(() => selectedRange = 1),
                                ),
                                FilterChip(
                                  key: const Key('aligned_filter_active'),
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.padded,
                                  label: const Text('Strength'),
                                  selected: filterEnabled,
                                  onSelected: (value) =>
                                      setState(() => filterEnabled = value),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();

              expect(
                tester.takeException(),
                isNull,
                reason: '${theme.brightness.name} ${width}px ${textScale}x',
              );

              for (final segKey in const [
                Key('aligned_seg_0'),
                Key('aligned_seg_1'),
                Key('aligned_seg_2'),
              ]) {
                final segSize = tester.getSize(find.byKey(segKey));
                expect(segSize.width, greaterThanOrEqualTo(48));
                expect(segSize.height, greaterThanOrEqualTo(48));
              }
              expect(
                tester.getSize(find.byKey(const Key('aligned_range_7'))).height,
                greaterThanOrEqualTo(AppSizes.minimumTapTarget),
              );
              expect(
                tester
                    .getSize(find.byKey(const Key('aligned_filter_active')))
                    .height,
                greaterThanOrEqualTo(AppSizes.minimumTapTarget),
              );

              final activePill = tester.widget<DecoratedBox>(
                find
                    .descendant(
                      of: find.byKey(const Key('aligned_seg_0')),
                      matching: find.byType(DecoratedBox),
                    )
                    .first,
              );
              final activeDeco = activePill.decoration as BoxDecoration;
              expect(activeDeco.color, scheme.primaryContainer);
              expect(
                (activeDeco.border! as Border).top.color,
                scheme.primary.withValues(alpha: 0.25),
              );

              for (final tapKey in const [
                Key('aligned_seg_1'),
                Key('aligned_range_30'),
                Key('aligned_filter_active'),
              ]) {
                await tester.ensureVisible(find.byKey(tapKey));
                await tester.tap(find.byKey(tapKey));
                await tester.pumpAndSettle();
              }

              expect(
                tester
                    .widget<ChoiceChip>(
                      find.byKey(const Key('aligned_range_30')),
                    )
                    .selected,
                isTrue,
              );
              expect(
                tester
                    .widget<FilterChip>(
                      find.byKey(const Key('aligned_filter_active')),
                    )
                    .selected,
                isFalse,
              );
              final newActiveText = tester.widget<Text>(
                find.descendant(
                  of: find.byKey(const Key('aligned_seg_1')),
                  matching: find.text('Foods'),
                ),
              );
              expect(newActiveText.style?.color, scheme.onPrimaryContainer);
              expect(newActiveText.style?.fontWeight, FontWeight.w700);
            }
          }
        }
      },
    );

    testWidgets(
      'TimelineRow stretches connector across wrapped multiline content at 320px 2.0x while preserving normal layout and leading/trailing consumers',
      (tester) async {
        // Normal height layout retains compact 44+px height and connector only on non-last rows.
        await tester.pumpWidget(
          _app(
            const SizedBox(
              width: 400,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TimelineRow(
                    key: Key('timeline_normal_first'),
                    title: '1. Bench Press',
                    metadata: '3 planned sets · 8 target reps',
                    isLast: false,
                  ),
                  TimelineRow(
                    key: Key('timeline_normal_last'),
                    title: '2. Barbell Curl',
                    metadata: '2 planned sets',
                    isLast: true,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final normalFirstRect = tester.getRect(
          find.byKey(const Key('timeline_normal_first')),
        );
        expect(normalFirstRect.height, greaterThanOrEqualTo(44));
        final normalConnector = find.descendant(
          of: find.byKey(const Key('timeline_normal_first')),
          matching: find.byWidgetPredicate((widget) {
            if (widget is! Container) return false;
            final deco = widget.decoration;
            return widget.color != null && deco == null;
          }),
        );
        expect(normalConnector, findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('timeline_normal_last')),
            matching: find.byWidgetPredicate((widget) {
              if (widget is! Container) return false;
              return widget.color != null && widget.decoration == null;
            }),
          ),
          findsNothing,
        );

        // Constrained 320px viewport with 2.0x text scaling and wrapped multiline content.
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _app(
            const Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TimelineRow(
                    key: Key('timeline_wrapped_first'),
                    title: '1. Incline Barbell Bench Press With Controlled Eccentric Tempo',
                    metadata:
                        '4 planned sets · 10 target reps · 42.5 kg total target across working sets',
                    trailing: Text('Completed'),
                    isLast: false,
                  ),
                  TimelineRow(
                    key: Key('timeline_leading_last'),
                    title: 'Running',
                    metadata: '2 activities · 35m 00s',
                    leading: Icon(Icons.directions_run_outlined),
                    trailing: Icon(Icons.chevron_right),
                    isLast: true,
                  ),
                ],
              ),
            ),
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final wrappedRow = find.byKey(const Key('timeline_wrapped_first'));
        final wrappedTitle = find.descendant(
          of: wrappedRow,
          matching: find.textContaining('Incline Barbell Bench Press'),
        );
        final wrappedMetadata = find.descendant(
          of: wrappedRow,
          matching: find.textContaining('4 planned sets'),
        );
        final wrappedTitleRect = tester.getRect(wrappedTitle);
        final wrappedMetadataRect = tester.getRect(wrappedMetadata);
        final wrappedConnector = find.descendant(
          of: wrappedRow,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.color != null &&
                widget.decoration == null,
          ),
        );
        final wrappedDot = find.descendant(
          of: wrappedRow,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).shape == BoxShape.circle,
          ),
        );
        expect(wrappedConnector, findsOneWidget);
        expect(wrappedDot, findsOneWidget);

        final connectorRect = tester.getRect(wrappedConnector);
        final dotRect = tester.getRect(wrappedDot);
        expect(connectorRect.width, closeTo(1.0, 0.01));
        expect(connectorRect.height, greaterThan(44));
        expect(
          connectorRect.bottom,
          closeTo(wrappedMetadataRect.bottom, 1.5),
        );
        expect(dotRect.top, greaterThanOrEqualTo(wrappedTitleRect.top));
        expect(dotRect.bottom, lessThanOrEqualTo(wrappedTitleRect.bottom));
      },
    );
  });
}
