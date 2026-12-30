import 'package:flutter/widgets.dart';
import 'package:repster/core/units/weight_unit.dart';

/// Hands the current [WeightUnit] to every screen and sheet, and rebuilds the
/// ones that show a load when it changes.
class WeightUnitScope extends InheritedWidget {
  const WeightUnitScope({required this.unit, required super.child, super.key});

  final WeightUnit unit;

  @override
  bool updateShouldNotify(WeightUnitScope old) => unit != old.unit;
}

extension WeightUnitContext on BuildContext {
  /// Unit to show loads in. Kilograms when no [WeightUnitScope] is above.
  WeightUnit get weightUnit =>
      dependOnInheritedWidgetOfExactType<WeightUnitScope>()?.unit ??
      WeightUnit.kg;
}
