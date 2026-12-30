import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:repster/core/error/humanize_error.dart';
import 'package:repster/core/theme/app_colors.dart';
import 'package:repster/core/theme/app_surfaces.dart';
import 'package:repster/core/units/weight_unit.dart';
import 'package:repster/core/units/weight_unit_scope.dart';
import 'package:repster/features/settings/application/weight_unit_controller.dart';
import 'package:repster/features/settings/presentation/widgets/choice_row.dart';
import 'package:repster/i18n/translations.g.dart';
import 'package:repster/shared/widgets/app_drawer_sheet.dart';
import 'package:repster/shared/widgets/app_toast.dart';

/// Opens the kilograms / pounds picker.
Future<void> showWeightUnitPicker(BuildContext context) => AppDrawerSheet.show(
  context,
  title: t.settings.weightUnit.title,
  child: const _WeightUnitPickerBody(),
);

class _WeightUnitPickerBody extends ConsumerWidget {
  const _WeightUnitPickerBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final current = context.weightUnit;

    Future<void> choose(WeightUnit unit) async {
      try {
        await ref.read(weightUnitControllerProvider).setUnit(unit);
        if (context.mounted) await Navigator.of(context).maybePop();
      } on Object catch (e) {
        if (context.mounted) AppToast.showError(context, humanizeAppError(e));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: scheme.translucentCard,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.card),
            // Inside the clip, so the ink stops at the rounded corners.
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ChoiceRow(
                    label: t.settings.weightUnit.kg,
                    selected: current == WeightUnit.kg,
                    onTap: () => choose(WeightUnit.kg),
                  ),
                  Divider(height: 1, color: scheme.hairline),
                  ChoiceRow(
                    label: t.settings.weightUnit.lb,
                    selected: current == WeightUnit.lb,
                    onTap: () => choose(WeightUnit.lb),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          t.settings.weightUnit.note,
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: scheme.textSecondary,
          ),
        ),
      ],
    );
  }
}
