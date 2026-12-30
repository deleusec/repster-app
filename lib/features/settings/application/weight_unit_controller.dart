import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:repster/core/units/weight_unit.dart';
import 'package:repster/core/units/weight_unit_provider.dart';
import 'package:repster/features/auth/application/auth_controller.dart';

/// Changes the unit from Settings: on screen at once, then on the account.
class WeightUnitController {
  const WeightUnitController(this._ref);

  final Ref _ref;

  /// Throws when the choice could not be saved, after putting the previous
  /// unit back.
  Future<void> setUnit(WeightUnit unit) async {
    final previous = _ref.read(weightUnitProvider);
    if (unit == previous) return;
    final shown = _ref.read(weightUnitProvider.notifier)..show(unit);
    try {
      await _ref
          .read(authControllerProvider.notifier)
          .updateProfile(weightUnit: unit);
    } on Object {
      shown.show(previous);
      rethrow;
    }
  }
}

final weightUnitControllerProvider = Provider<WeightUnitController>(
  WeightUnitController.new,
);
