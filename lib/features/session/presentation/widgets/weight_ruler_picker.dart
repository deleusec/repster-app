import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:repster/core/theme/app_colors.dart';
import 'package:repster/core/units/weight_unit.dart';
import 'package:repster/core/units/weight_unit_scope.dart';
import 'package:repster/i18n/translations.g.dart';
import 'package:repster/shared/util/format.dart';
import 'package:repster/shared/widgets/app_drawer_sheet.dart';

/// "Ruler" weight picker, graduated in the user's unit: a scrollable horizontal
/// ruler with a center needle, manual entry to the tenth, fine adjustment
/// buttons and bodyweight ("PC") at 0. Takes [value] and returns the confirmed
/// weight in kilograms, or `null`.
Future<double?> showWeightRulerPicker(
  BuildContext context, {
  required double value,
}) {
  final unit = context.weightUnit;
  return showGlassSheet<double>(
    context,
    builder: (_) => _WeightRulerSheet(initialKg: value, unit: unit),
  );
}

const double _tickW = 8;

class _WeightRulerSheet extends StatefulWidget {
  const _WeightRulerSheet({required this.initialKg, required this.unit});

  final double initialKg;
  final WeightUnit unit;

  @override
  State<_WeightRulerSheet> createState() => _WeightRulerSheetState();
}

class _WeightRulerSheetState extends State<_WeightRulerSheet> {
  late final ScrollController _scroll;
  late double _value;
  bool _editing = false;
  late final TextEditingController _input;

  /// Scroll animations started from code and still running. A counter, not a
  /// flag: tapping a button twice cuts the first animation short, and the end
  /// of that one must not let the second overwrite the value on its way.
  int _animations = 0;

  WeightUnit get _unit => widget.unit;
  int get _lastTick => (_unit.max / _unit.tick).round();
  int _tickOf(double v) => (v / _unit.tick).round();
  double _valueAt(int tick) => _clamp(tick * _unit.tick);

  @override
  void initState() {
    super.initState();
    _value = _clamp(_unit.fromKg(widget.initialKg));
    _scroll = ScrollController(initialScrollOffset: _tickOf(_value) * _tickW);
    _input = TextEditingController();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _input.dispose();
    super.dispose();
  }

  double _clamp(double v) =>
      double.parse(v.clamp(0, _unit.max).toStringAsFixed(1));

  void _onScroll() {
    if (_animations > 0) return;
    final idx = (_scroll.offset / _tickW).round().clamp(0, _lastTick);
    final v = _valueAt(idx);
    if (v != _value) {
      // Tick on whole units only, not on every subdivision.
      if (idx % _tickOf(1) == 0) HapticFeedback.selectionClick();
      setState(() => _value = v);
    }
  }

  Future<void> _snap() async {
    // A typed or converted load can sit between two graduations: only a drag
    // rounds it to the ruler.
    if (_animations > 0) return;
    final idx = (_scroll.offset / _tickW).round().clamp(0, _lastTick);
    final target = idx * _tickW;
    if ((_scroll.offset - target).abs() > 0.5) {
      await _animateTo(target, 220, Curves.easeOutCubic);
      if (!mounted) return;
      // Only when the snap actually pulled, so it never doubles the per-tick
      // clicks from `_onScroll`.
      await HapticFeedback.lightImpact();
      if (!mounted) return;
    }
    if (_animations > 0) return;
    setState(() => _value = _valueAt(idx));
  }

  Future<void> _jumpTo(double v) =>
      _animateTo(_tickOf(v) * _tickW, 200, Curves.easeOut);

  Future<void> _animateTo(double offset, int ms, Curve curve) async {
    _animations++;
    try {
      await _scroll.animateTo(
        offset,
        duration: Duration(milliseconds: ms),
        curve: curve,
      );
    } finally {
      _animations--;
    }
  }

  /// The load in kilograms. Untouched, it comes back exactly as it was given:
  /// 60 kg reads 132.3 lb, which would convert back to 60.01.
  double get _resultKg => _value == _unit.fromKg(widget.initialKg)
      ? widget.initialKg
      : _unit.toKg(_value);

  void _adjust(double delta) {
    final onRuler = (_tickOf(_value) * _unit.tick - _value).abs() < 0.01;
    // From a converted load (132.3 lb), go to the next one a bar can take.
    final next = onRuler
        ? _clamp(_value + delta)
        : _clamp((_value / delta).ceil() * delta);
    if (next != _value) HapticFeedback.selectionClick();
    setState(() => _value = next);
    _jumpTo(next);
  }

  void _commitInput() {
    final parsed = double.tryParse(_input.text.replaceAll(',', '.'));
    if (parsed != null) {
      final v = _clamp(parsed);
      setState(() {
        _value = v;
        _editing = false;
      });
      _jumpTo(v);
    } else {
      setState(() => _editing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onSurface = scheme.onSurface;
    final isPC = _value == 0;
    final (fine, coarse) = _unit.steps;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 8, bottom: 4),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: onSurface.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  t.session.set.load,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: onSurface,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),

            // Value (tap to edit)
            SizedBox(
              height: 76,
              child: Center(
                child: _editing
                    ? _buildInput(scheme)
                    : _buildValueButton(scheme, isPC),
              ),
            ),
            const SizedBox(height: 12),

            // Ruler
            SizedBox(
              height: 76,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final half = (constraints.maxWidth / 2) - (_tickW / 2);
                  return Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      // Ticks, with a soft fade on both edges.
                      ShaderMask(
                        shaderCallback: (rect) => const LinearGradient(
                          colors: [
                            Color(0x00000000),
                            Color(0xFF000000),
                            Color(0xFF000000),
                            Color(0x00000000),
                          ],
                          stops: [0, 0.16, 0.84, 1],
                        ).createShader(rect),
                        blendMode: BlendMode.dstIn,
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (n) {
                            if (n is ScrollUpdateNotification) {
                              _onScroll();
                            } else if (n is ScrollEndNotification) {
                              _snap();
                            }
                            return false;
                          },
                          child: ListView.builder(
                            controller: _scroll,
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(
                              decelerationRate: ScrollDecelerationRate.fast,
                            ),
                            padding: EdgeInsets.symmetric(horizontal: half),
                            itemExtent: _tickW,
                            itemCount: _lastTick + 1,
                            itemBuilder: (_, i) =>
                                _Tick(index: i, perUnit: _tickOf(1)),
                          ),
                        ),
                      ),
                      // Soft halo behind the needle.
                      IgnorePointer(
                        child: Container(
                          width: 72,
                          height: 76,
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: Alignment.topCenter,
                              radius: 1,
                              colors: [
                                scheme.primary.withValues(alpha: 0.12),
                                scheme.primary.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // Needle
                      IgnorePointer(
                        child: Column(
                          children: [
                            CustomPaint(
                              size: const Size(10, 7),
                              painter: _CaretPainter(scheme.primary),
                            ),
                            Container(
                              width: 1.5,
                              height: 52,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    scheme.primary.withValues(alpha: 0.85),
                                    scheme.primary.withValues(alpha: 0.12),
                                    scheme.primary.withValues(alpha: 0),
                                  ],
                                  stops: const [0, 0.75, 1],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 16),

            // Fine adjustments
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final (i, step) in [
                    (-coarse, '−${formatDecimal(coarse)} ${_unit.symbol}'),
                    (-fine, '−${formatDecimal(fine)}'),
                    (fine, '+${formatDecimal(fine)}'),
                    (coarse, '+${formatDecimal(coarse)} ${_unit.symbol}'),
                  ].indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _StepButton(
                        label: step.$2,
                        onTap: () => _adjust(step.$1),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(_resultKg),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.xl),
                    ),
                  ),
                  child: Text(
                    isPC
                        ? t.session.weight.confirmBodyweight
                        : t.session.weight.confirm(
                            value: '$_value ${_unit.symbol}',
                          ),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildValueButton(ColorScheme scheme, bool isPC) {
    return GestureDetector(
      onTap: () {
        _input.text = isPC ? '' : '$_value';
        setState(() => _editing = true);
      },
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            isPC ? t.session.bw : '$_value',
            style: TextStyle(
              fontSize: 52,
              fontWeight: FontWeight.w800,
              letterSpacing: -2,
              height: 1,
              color: scheme.onSurface,
            ),
          ),
          if (!isPC) ...[
            const SizedBox(width: 8),
            Text(
              _unit.symbol,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface.withValues(alpha: 0.5),
              ),
            ),
          ] else ...[
            const SizedBox(width: 10),
            Text(
              t.session.weight.bodyweight,
              style: TextStyle(
                fontSize: 16,
                color: scheme.onSurface.withValues(alpha: 0.5),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInput(ColorScheme scheme) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        SizedBox(
          width: 150,
          child: TextField(
            controller: _input,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textAlign: TextAlign.center,
            onSubmitted: (_) => _commitInput(),
            onTapOutside: (_) => _commitInput(),
            style: TextStyle(
              fontSize: 52,
              fontWeight: FontWeight.w800,
              letterSpacing: -2,
              height: 1,
              color: scheme.onSurface,
            ),
            decoration: InputDecoration(
              isDense: true,
              hintText: '0',
              border: UnderlineInputBorder(
                borderSide: BorderSide(color: scheme.primary, width: 2),
              ),
              focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: scheme.primary, width: 2),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          _unit.symbol,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface.withValues(alpha: 0.5),
          ),
        ),
      ],
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick({required this.index, required this.perUnit});

  final int index;

  /// Graduations in one kilogram or pound.
  final int perUnit;

  @override
  Widget build(BuildContext context) {
    final isMaj10 = index % (perUnit * 10) == 0;
    final isMaj5 = !isMaj10 && index % (perUnit * 5) == 0;
    final isUnit = !isMaj5 && !isMaj10 && index % perUnit == 0;
    final isHalf =
        !isUnit && !isMaj5 && !isMaj10 && index % (perUnit ~/ 2) == 0;
    final h = isMaj10
        ? 46.0
        : isMaj5
        ? 36.0
        : isUnit
        ? 24.0
        : isHalf
        ? 16.0
        : 9.0;
    final color = isMaj10
        ? const Color(0xFFE4E4E7)
        : isMaj5
        ? const Color(0xFFA1A1AA)
        : isUnit
        ? const Color(0xFF71717A)
        : isHalf
        ? const Color(0xFF52525B)
        : const Color(0xFF3F3F46);
    final w = isMaj10 || isMaj5 ? 2.0 : 1.5;
    final label = isMaj10
        ? (index == 0 ? t.session.bw : '${index ~/ perUnit}')
        : null;

    return Column(
      children: [
        Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(1),
          ),
        ),
        if (label != null)
          // Wider than a graduation, or "130" would wrap digit by digit.
          SizedBox(
            height: 18,
            child: OverflowBox(
              maxWidth: _tickW * 6,
              child: Text(
                label,
                maxLines: 1,
                style: const TextStyle(fontSize: 9, color: Color(0xFF52525B)),
              ),
            ),
          ),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onSurface = scheme.onSurface;
    return Material(
      color: onSurface.withValues(alpha: 0.05),
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onTap: onTap,
        child: Container(
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: onSurface.withValues(alpha: 0.08)),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: onSurface.withValues(alpha: 0.85),
            ),
          ),
        ),
      ),
    );
  }
}

class _CaretPainter extends CustomPainter {
  _CaretPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_CaretPainter oldDelegate) => oldDelegate.color != color;
}
