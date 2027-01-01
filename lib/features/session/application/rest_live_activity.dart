import 'package:flutter/services.dart';
import 'package:repster/core/logging/app_logger.dart';
import 'package:repster/i18n/translations.g.dart';

/// The iOS counterpart of the Android countdown notification: a Live Activity
/// on the lock screen and in the Dynamic Island, drawn by the `RestActivity`
/// extension and run by the system. Absent before iOS 16.2.
class RestLiveActivity {
  const RestLiveActivity();

  static const _channel = MethodChannel('repster/rest_activity');

  Future<void> show({required DateTime startedAt, required DateTime endsAt}) =>
      _invoke('show', {
        'startedAt': startedAt.millisecondsSinceEpoch,
        'endsAt': endsAt.millisecondsSinceEpoch,
        'title': t.session.notif.restTitle,
        'doneTitle': t.session.notif.doneTitle,
      });

  Future<void> end() => _invoke('end');

  Future<void> _invoke(String method, [Map<String, Object>? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // iOS older than 16.2.
    } on Object catch (e, st) {
      log.w('RestLiveActivity $method failed', error: e, stackTrace: st);
    }
  }
}
