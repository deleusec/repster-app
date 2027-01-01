import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:repster/features/session/application/rest_live_activity.dart';
import 'package:repster/features/session/application/rest_notifier.dart';
import 'package:timezone/timezone.dart' as tz;

class _MockPlugin extends Mock implements FlutterLocalNotificationsPlugin {}

class _MockIos extends Mock implements IOSFlutterLocalNotificationsPlugin {}

class _MockLiveActivity extends Mock implements RestLiveActivity {}

void main() {
  late _MockPlugin plugin;
  late _MockIos ios;
  late _MockLiveActivity activity;

  setUpAll(() {
    registerFallbackValue(const InitializationSettings());
    registerFallbackValue(const NotificationDetails());
    registerFallbackValue(AndroidScheduleMode.exactAllowWhileIdle);
    registerFallbackValue(tz.TZDateTime.utc(2027));
    registerFallbackValue(DateTime(2027));
  });

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    plugin = _MockPlugin();
    ios = _MockIos();
    activity = _MockLiveActivity();
    when(
      () => activity.show(
        startedAt: any(named: 'startedAt'),
        endsAt: any(named: 'endsAt'),
      ),
    ).thenAnswer((_) async {});
    when(() => activity.end()).thenAnswer((_) async {});
    when(
      () => plugin.initialize(settings: any(named: 'settings')),
    ).thenAnswer((_) async => true);
    when(
      () => plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >(),
    ).thenReturn(ios);
    when(
      () => plugin.zonedSchedule(
        id: any(named: 'id'),
        title: any(named: 'title'),
        scheduledDate: any(named: 'scheduledDate'),
        notificationDetails: any(named: 'notificationDetails'),
        androidScheduleMode: any(named: 'androidScheduleMode'),
      ),
    ).thenAnswer((_) async {});
    when(() => plugin.cancel(id: any(named: 'id'))).thenAnswer((_) async {});
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  void grant({required bool granted}) => when(
    () => ios.requestPermissions(
      alert: any(named: 'alert'),
      sound: any(named: 'sound'),
    ),
  ).thenAnswer((_) async => granted);

  List<dynamic> scheduled() => verify(
    () => plugin.zonedSchedule(
      id: any(named: 'id'),
      title: any(named: 'title'),
      scheduledDate: captureAny(named: 'scheduledDate'),
      notificationDetails: captureAny(named: 'notificationDetails'),
      androidScheduleMode: any(named: 'androidScheduleMode'),
    ),
  ).captured;

  test('iOS: schedules the chime at the exact end of the rest', () async {
    grant(granted: true);
    final endsAt = DateTime.now().add(const Duration(seconds: 90));
    final notifier = RestNotifier(plugin: plugin, liveActivity: activity);

    await notifier.show(startedAt: DateTime.now(), endsAt: endsAt);
    await notifier.scheduleRestDone(endsAt: endsAt);

    final args = scheduled();
    expect((args[0] as tz.TZDateTime).isAtSameMomentAs(endsAt), isTrue);
    expect((args[1] as NotificationDetails).iOS?.sound, 'rest_chime.wav');

    await notifier.cancelRestDone();
    verify(() => plugin.cancel(id: 1002)).called(1);
  });

  test('iOS: schedules nothing when the permission is refused', () async {
    grant(granted: false);
    await RestNotifier(
      plugin: plugin,
    ).scheduleRestDone(endsAt: DateTime.now().add(const Duration(seconds: 90)));

    verifyNever(
      () => plugin.zonedSchedule(
        id: any(named: 'id'),
        title: any(named: 'title'),
        scheduledDate: any(named: 'scheduledDate'),
        notificationDetails: any(named: 'notificationDetails'),
        androidScheduleMode: any(named: 'androidScheduleMode'),
      ),
    );
  });

  test('iOS: the countdown shows even without notifications', () async {
    grant(granted: false);
    final startedAt = DateTime(2027, 1, 1, 18);
    final endsAt = startedAt.add(const Duration(seconds: 90));
    final notifier = RestNotifier(plugin: plugin, liveActivity: activity);

    await notifier.show(startedAt: startedAt, endsAt: endsAt);
    verify(() => activity.show(startedAt: startedAt, endsAt: endsAt)).called(1);

    await notifier.cancel();
    verify(() => activity.end()).called(1);
  });
}
