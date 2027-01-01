import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repster/core/theme/app_theme.dart';
import 'package:repster/features/auth/application/auth_controller.dart';
import 'package:repster/features/auth/domain/auth_user.dart';
import 'package:repster/features/dashboard/domain/workout_session_summary.dart';
import 'package:repster/features/history/application/history_controller.dart';
import 'package:repster/features/settings/presentation/settings_screen.dart';
import 'package:repster/features/templates/application/templates_controller.dart';
import 'package:repster/features/templates/domain/template.dart';
import 'package:repster/i18n/translations.g.dart';
import 'package:repster/shared/widgets/app_switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _OkAuth extends AuthController {
  @override
  Future<AuthUser?> build() async => AuthUser(
    id: 'u1',
    email: 'alex@example.com',
    joinedAt: DateTime(2026),
    fullName: 'Alex Martin',
  );
}

class _DeletableAuth extends _OkAuth {
  int deletions = 0;
  Exception? error;

  @override
  Future<void> deleteAccount() async {
    deletions++;
    if (error case final Exception e) throw e;
    state = const AsyncData<AuthUser?>(null);
  }
}

class _FailingAuth extends AuthController {
  @override
  Future<AuthUser?> build() async => throw Exception('auth down');
}

Future<void> _pump(WidgetTester tester, AuthController Function() auth) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(auth),
        // The two counts are decoration; leave them empty so the test speaks
        // only about the user.
        templatesControllerProvider.overrideWith(_EmptyTemplates.new),
        historyControllerProvider.overrideWith(_EmptyHistory.new),
      ],
      child: MaterialApp(theme: AppTheme.dark(), home: const SettingsScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

class _EmptyTemplates extends TemplatesController {
  @override
  Future<List<Template>> build() async => const [];
}

class _EmptyHistory extends HistoryController {
  @override
  Future<List<WorkoutSessionSummary>> build() async => const [];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the keep-screen-on choice is remembered', (tester) async {
    await _pump(tester, _OkAuth.new);
    AppSwitch toggle() => tester.widget(find.byType(AppSwitch));
    expect(toggle().on, isFalse);

    await tester.tap(find.byType(AppSwitch));
    await tester.pumpAndSettle();

    expect(toggle().on, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('keep_screen_on'), isTrue);
  });

  testWidgets('a loaded user gets the profile card', (tester) async {
    await _pump(tester, _OkAuth.new);

    expect(find.text('Alex Martin'), findsOneWidget);
    expect(find.text(t.settings.profileUnavailable), findsNothing);
  });

  testWidgets('a failing user says so instead of vanishing', (tester) async {
    await _pump(tester, _FailingAuth.new);

    // The bug this replaces: the card silently disappeared, which reads as
    // "you are signed out" rather than "we could not load you".
    expect(find.text(t.settings.profileUnavailable), findsOneWidget);
    expect(find.text(t.common.actions.retry), findsOneWidget);
  });

  testWidgets('deleting the account waits for the confirmation', (
    tester,
  ) async {
    final auth = _DeletableAuth();
    await _pump(tester, () => auth);

    await tester.tap(find.text(t.settings.rows.deleteAccount));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.common.actions.cancel));
    await tester.pumpAndSettle();
    expect(auth.deletions, 0);

    await tester.tap(find.text(t.settings.rows.deleteAccount));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.common.actions.delete));
    await tester.pumpAndSettle();
    expect(auth.deletions, 1);
  });

  testWidgets('a failed deletion can be tried again', (tester) async {
    final auth = _DeletableAuth()..error = Exception('offline');
    await _pump(tester, () => auth);

    for (var i = 1; i <= 2; i++) {
      await tester.tap(find.text(t.settings.rows.deleteAccount));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.common.actions.delete));
      await tester.pumpAndSettle();
      expect(auth.deletions, i);
    }
    expect(find.text(t.settings.rows.deleteAccount), findsOneWidget);
  });

  testWidgets('a failing user does not lock the rest of the screen', (
    tester,
  ) async {
    await _pump(tester, _FailingAuth.new);

    // Signing out is exactly what someone with a broken session needs, so it
    // must survive the failure — along with the legal pages and the language
    // picker.
    expect(find.text(t.settings.logout.action), findsOneWidget);
    expect(find.text(t.settings.rows.privacy), findsOneWidget);
    expect(find.text(t.settings.rows.language), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
