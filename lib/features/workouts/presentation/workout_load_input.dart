import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../domain/workout_models.dart';
import 'workout_load_formatting.dart';

/// Shared Material 3 controls for workout load type, value, unit, and basis.
/// Never converts plate counts or resistance levels to kilograms and never
/// infers a mass load basis from an exercise name.
class WorkoutLoadFields extends StatelessWidget {
  const WorkoutLoadFields({
    required this.loadType,
    required this.loadUnit,
    required this.loadBasis,
    required this.valueController,
    required this.onLoadTypeChanged,
    required this.onLoadUnitChanged,
    required this.onLoadBasisChanged,
    this.onValueChanged,
    this.allowNone = false,
    this.enabled = true,
    this.isLegacyUnspecified = false,
    this.valueLabel,
    this.errorText,
    this.keyPrefix = 'workout_load',
    super.key,
  });

  final WorkoutLoadType? loadType;
  final WorkoutLoadUnit loadUnit;
  final WorkoutLoadBasis? loadBasis;
  final TextEditingController valueController;
  final ValueChanged<WorkoutLoadType?> onLoadTypeChanged;
  final ValueChanged<WorkoutLoadUnit> onLoadUnitChanged;
  final ValueChanged<WorkoutLoadBasis?> onLoadBasisChanged;
  final ValueChanged<String>? onValueChanged;
  final bool allowNone;
  final bool enabled;
  final bool isLegacyUnspecified;
  final String? valueLabel;
  final String? errorText;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canonicalKg = previewCanonicalTotalMassKg(
      rawValue: valueController.text,
      loadType: loadType,
      loadUnit: loadUnit,
      loadBasis: loadBasis,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isLegacyUnspecified && loadBasis == null) ...[
          Container(
            key: Key('${keyPrefix}_legacy_notice'),
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Historical load basis is unspecified. Select Total or Per hand (or clear the target) before saving.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        KeyedSubtree(
          key: ValueKey(
            '${keyPrefix}_type_state_${loadType?.storageValue ?? 'none'}',
          ),
          child: DropdownButtonFormField<String>(
            key: Key('${keyPrefix}_type'),
            isExpanded: true,
            initialValue: loadType?.storageValue ?? 'none',
            decoration: const InputDecoration(labelText: 'Load type'),
            items: [
              if (allowNone)
                const DropdownMenuItem<String>(
                  value: 'none',
                  child: Text('None (optional)'),
                ),
              for (final type in WorkoutLoadType.values)
                DropdownMenuItem<String>(
                  value: type.storageValue,
                  child: Text(formatWorkoutLoadType(type)),
                ),
            ],
            onChanged: !enabled
                ? null
                : (raw) {
                    if (raw == null || raw == 'none') {
                      onLoadTypeChanged(null);
                      return;
                    }
                    onLoadTypeChanged(WorkoutLoadType.fromStorage(raw));
                  },
          ),
        ),
        if (loadType == WorkoutLoadType.mass) ...[
          const SizedBox(height: AppSpacing.sm),
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked = constraints.maxWidth < 340;
              final unitField = KeyedSubtree(
                key: ValueKey(
                  '${keyPrefix}_unit_state_${loadUnit.storageValue}',
                ),
                child: DropdownButtonFormField<WorkoutLoadUnit>(
                  key: Key('${keyPrefix}_unit'),
                  isExpanded: true,
                  initialValue:
                      (loadUnit == WorkoutLoadUnit.kg ||
                              loadUnit == WorkoutLoadUnit.lb)
                          ? loadUnit
                          : WorkoutLoadUnit.kg,
                  decoration: const InputDecoration(labelText: 'Unit'),
                  items: const [
                    DropdownMenuItem(
                      value: WorkoutLoadUnit.kg,
                      child: Text('kg'),
                    ),
                    DropdownMenuItem(
                      value: WorkoutLoadUnit.lb,
                      child: Text('lb'),
                    ),
                  ],
                  onChanged: !enabled
                      ? null
                      : (unit) {
                          if (unit != null) onLoadUnitChanged(unit);
                        },
                ),
              );
              final basisField = KeyedSubtree(
                key: ValueKey(
                  '${keyPrefix}_basis_state_${loadBasis?.storageValue ?? 'unset'}',
                ),
                child: DropdownButtonFormField<WorkoutLoadBasis>(
                  key: Key('${keyPrefix}_basis'),
                  isExpanded: true,
                  initialValue:
                      (loadBasis == WorkoutLoadBasis.total ||
                              loadBasis == WorkoutLoadBasis.perHand)
                          ? loadBasis
                          : null,
                  decoration: const InputDecoration(labelText: 'Basis'),
                  hint: const Text('Select basis'),
                  items: const [
                    DropdownMenuItem(
                      value: WorkoutLoadBasis.total,
                      child: Text('Total'),
                    ),
                    DropdownMenuItem(
                      value: WorkoutLoadBasis.perHand,
                      child: Text('Per hand'),
                    ),
                  ],
                  onChanged: !enabled ? null : onLoadBasisChanged,
                ),
              );
              if (stacked) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    unitField,
                    const SizedBox(height: AppSpacing.sm),
                    basisField,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: unitField),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: basisField),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: Key('${keyPrefix}_value'),
            controller: valueController,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: onValueChanged,
            decoration: InputDecoration(
              labelText:
                  valueLabel ??
                  'Weight (${formatWorkoutLoadUnit(loadUnit == WorkoutLoadUnit.lb ? WorkoutLoadUnit.lb : WorkoutLoadUnit.kg)})',
              suffixText: formatWorkoutLoadUnit(
                loadUnit == WorkoutLoadUnit.lb
                    ? WorkoutLoadUnit.lb
                    : WorkoutLoadUnit.kg,
              ),
              helperText: loadBasis == WorkoutLoadBasis.perHand
                  ? 'Entered per hand; canonical total external mass is 2× this value.'
                  : loadBasis == null
                  ? 'Choose Total or Per hand so mass is stored unambiguously.'
                  : null,
              errorText: errorText,
            ),
          ),
          if (canonicalKg != null &&
              loadType == WorkoutLoadType.mass &&
              (loadUnit == WorkoutLoadUnit.lb ||
                  loadBasis == WorkoutLoadBasis.perHand)) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Canonical total external mass: ${formatCompactWorkoutNumber(canonicalKg)} kg',
              key: Key('${keyPrefix}_canonical_preview'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ] else if (loadType == WorkoutLoadType.plateCount) ...[
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: Key('${keyPrefix}_value'),
            controller: valueController,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: onValueChanged,
            decoration: InputDecoration(
              labelText: valueLabel ?? 'Plates',
              suffixText: 'plates',
              helperText:
                  'Stored as plate count only (not converted to kg).',
              errorText: errorText,
            ),
          ),
        ] else if (loadType == WorkoutLoadType.resistanceLevel) ...[
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: Key('${keyPrefix}_value'),
            controller: valueController,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: onValueChanged,
            decoration: InputDecoration(
              labelText: valueLabel ?? 'Resistance level',
              suffixText: 'level',
              helperText:
                  'Stored as resistance level only (not converted to kg).',
              errorText: errorText,
            ),
          ),
        ] else if (loadType == WorkoutLoadType.bodyweight) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Bodyweight only — no external mass recorded.',
            key: Key('${keyPrefix}_bodyweight_note'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
        if (errorText != null &&
            (loadType == null || loadType == WorkoutLoadType.bodyweight)) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            errorText!,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
          ),
        ],
      ],
    );
  }
}
