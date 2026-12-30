import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:repster/core/supabase/supabase_providers.dart';
import 'package:repster/core/units/weight_unit.dart';

/// Unit of the signed-in account. Read it in widgets with
/// `context.weightUnit`; this provider feeds the scope.
final weightUnitProvider = NotifierProvider<WeightUnitNotifier, WeightUnit>(
  WeightUnitNotifier.new,
);

class WeightUnitNotifier extends Notifier<WeightUnit> {
  @override
  WeightUnit build() => ref.watch(
    currentUserProvider.select(
      (user) => resolveWeightUnit(
        user?.userMetadata,
        countryCode: PlatformDispatcher.instance.locale.countryCode,
      ),
    ),
  );

  /// Shows loads in [unit] right away, without saving the choice.
  // ignore: use_setters_to_change_properties
  void show(WeightUnit unit) => state = unit;
}
