/// Unit the user reads and types loads in.
///
/// Loads are always stored and computed in kilograms; a unit only applies at
/// the edges, on display and on input. Switching therefore never rewrites a
/// past session.
enum WeightUnit {
  kg(symbol: 'kg', inKg: 1, tick: 0.1, steps: (0.5, 5), max: 500),
  lb(symbol: 'lb', inKg: 0.45359237, tick: 0.5, steps: (2.5, 5), max: 1000);

  const WeightUnit({
    required this.symbol,
    required this.inKg,
    required this.tick,
    required this.steps,
    required this.max,
  });

  final String symbol;

  /// Kilograms in one unit.
  final double inKg;

  /// Smallest graduation of the load ruler, small enough for the lightest
  /// plates sold in that unit.
  final double tick;

  /// Fine and coarse adjustments offered under the ruler.
  final (double, double) steps;

  /// Heaviest load the ruler goes to.
  final double max;

  /// A stored load in this unit, to one decimal.
  double fromKg(double weightKg) => _round(weightKg / inKg, 1);

  /// [value] in kilograms, to the two decimals `session_sets.weight_kg` keeps.
  /// Rounding here rather than in the database keeps a load typed today equal
  /// to the same load read back from a past session. Two decimals are enough
  /// for [fromKg] to return exactly the tenth that was typed.
  double toKg(double value) => _round(value * inKg, 2);

  static double _round(double value, int digits) =>
      double.parse(value.toStringAsFixed(digits));
}

/// `user_metadata` key holding the name of the chosen [WeightUnit].
const String kWeightUnitMetaKey = 'weight_unit';

/// Countries whose gyms are plated in pounds.
const _poundCountries = {'US', 'CA', 'LR', 'MM'};

/// Unit suggested to a new account from the region set on the device.
WeightUnit suggestedWeightUnit(String? countryCode) =>
    _poundCountries.contains(countryCode?.toUpperCase())
    ? WeightUnit.lb
    : WeightUnit.kg;

/// Unit of an account, from its [metadata].
///
/// The device region only counts until onboarding is done, which is where the
/// choice gets saved. An onboarded account without one predates the setting
/// and has always trained in kilograms: it must not flip on its own because
/// the phone happens to be set to US English.
WeightUnit resolveWeightUnit(
  Map<String, dynamic>? metadata, {
  required String? countryCode,
}) {
  final saved = metadata?[kWeightUnitMetaKey];
  for (final unit in WeightUnit.values) {
    if (unit.name == saved) return unit;
  }
  final name = metadata?['full_name'];
  final onboarded = name is String && name.trim().isNotEmpty;
  return onboarded ? WeightUnit.kg : suggestedWeightUnit(countryCode);
}
