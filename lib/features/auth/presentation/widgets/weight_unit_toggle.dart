import 'package:flutter/material.dart';

import 'package:repster/core/theme/app_colors.dart';
import 'package:repster/core/units/weight_unit.dart';
import 'package:repster/shared/widgets/pressable.dart';

/// Side-by-side kg / lb choice. The unit is guessed from the phone's region,
/// so it has to be correctable where a weight is first asked for.
class WeightUnitToggle extends StatelessWidget {
  const WeightUnitToggle({
    required this.unit,
    required this.onChanged,
    super.key,
  });

  final WeightUnit unit;
  final ValueChanged<WeightUnit> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onSurface = scheme.onSurface;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: onSurface.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: onSurface.withValues(alpha: 0.08)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in WeightUnit.values)
            Semantics(
              button: true,
              selected: option == unit,
              child: Pressable(
                onTap: () => onChanged(option),
                child: Container(
                  width: 44,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: onSurface.withValues(
                      alpha: option == unit ? 0.12 : 0,
                    ),
                    borderRadius: BorderRadius.circular(AppRadius.control - 4),
                  ),
                  child: Text(
                    option.symbol,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: onSurface.withValues(
                        alpha: option == unit ? 0.95 : 0.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
