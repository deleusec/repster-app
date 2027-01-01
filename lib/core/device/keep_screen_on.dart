import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:repster/core/logging/app_logger.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Whether the screen stays on during a session. Off by default: it costs
/// battery. Kept on the device, not on the account — it is about this phone.
final keepScreenOnProvider = NotifierProvider<KeepScreenOnNotifier, bool>(
  KeepScreenOnNotifier.new,
);

class KeepScreenOnNotifier extends Notifier<bool> {
  static const _key = 'keep_screen_on';

  bool _changed = false;

  @override
  bool build() {
    _load();
    return false;
  }

  Future<void> _load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getBool(_key);
      if (saved != null && !_changed) state = saved;
    } on Object catch (e, st) {
      log.w('keepScreenOn load failed', error: e, stackTrace: st);
    }
  }

  Future<void> toggle() async {
    _changed = true;
    state = !state;
    try {
      await (await SharedPreferences.getInstance()).setBool(_key, state);
    } on Object catch (e, st) {
      log.w('keepScreenOn save failed', error: e, stackTrace: st);
    }
  }
}

/// Holds the screen on, or hands it back to the system's auto-lock.
Future<void> holdScreenOn({required bool on}) async {
  try {
    await WakelockPlus.toggle(enable: on);
  } on Object catch (e, st) {
    log.w('holdScreenOn($on) failed', error: e, stackTrace: st);
  }
}
