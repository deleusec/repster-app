import 'package:flutter/material.dart';
import 'package:repster/core/theme/app_colors.dart';

/// A pill switch in the brand's light. Display only — the card or
/// row around it is the control, so all of it answers the tap.
class AppSwitch extends StatelessWidget {
  const AppSwitch({required this.on, super.key});

  final bool on;

  static const _duration = Duration(milliseconds: 180);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      toggled: on,
      child: AnimatedContainer(
        duration: _duration,
        curve: Curves.easeOut,
        width: 48,
        height: 28,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: on ? scheme.glow : scheme.onSurface.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: AnimatedAlign(
          duration: _duration,
          curve: Curves.easeOut,
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 22,
            height: 22,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}
