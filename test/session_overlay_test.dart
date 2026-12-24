import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:repster/features/session/application/session_audio.dart';
import 'package:repster/features/session/presentation/widgets/exercise_timer_overlay.dart';
import 'package:repster/features/session/presentation/widgets/rest_timer_overlay.dart';
import 'package:repster/i18n/translations.g.dart';

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(body: Stack(children: [const SizedBox.expand(), child])),
);

void main() {
  testWidgets('rest overlay full lays out', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(
        RestTimerOverlay(
          seconds: 45,
          total: 90,
          startedAt: DateTime.now(),
          minimized: false,
          onSkip: () {},
          onExtend: (_) {},
          onMinimize: () {},
          onExpand: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
  });

  testWidgets('rest overlay minimized pill lays out', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final s in [90, 45, 0, -12, -1250]) {
      await tester.pumpWidget(
        _host(
          RestTimerOverlay(
            seconds: s,
            total: 90,
            startedAt: DateTime.now(),
            minimized: true,
            onSkip: () {},
            onExtend: (_) {},
            onMinimize: () {},
            onExpand: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull, reason: 'seconds=$s');
    }
  });

  testWidgets('rest overlay counts the overrun once time is up', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final minimized in [false, true]) {
      await tester.pumpWidget(
        _host(
          RestTimerOverlay(
            seconds: -12,
            total: 90,
            startedAt: DateTime.now().subtract(const Duration(seconds: 102)),
            minimized: minimized,
            onSkip: () {},
            onExtend: (_) {},
            onMinimize: () {},
            onExpand: () {},
          ),
        ),
      );
      // Past the full ↔ pill cross-fade, when both views are built.
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: 'minimized=$minimized');
      expect(find.text('\u221212'), findsOneWidget);
      expect(find.text(t.session.rest.overtime), findsOneWidget);
      expect(find.text(t.session.rest.resume), findsOneWidget);
      expect(find.text(t.session.rest.skip), findsNothing);
    }
  });

  testWidgets('the rest pill lets taps through to the session', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                ),
              ),
              RestTimerOverlay(
                seconds: 45,
                total: 90,
                startedAt: DateTime.now(),
                minimized: true,
                onSkip: () {},
                onExtend: (_) {},
                onMinimize: () {},
                onExpand: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(195, 200));
    expect(taps, 1);
  });

  testWidgets('exercise timer overlay lays out', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(
        ExerciseTimerOverlay(
          targetSeconds: 30,
          audio: SessionAudio(),
          onCancel: () {},
          onComplete: (_) {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
  });
}
