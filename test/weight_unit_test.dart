import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:repster/core/supabase/supabase_providers.dart';
import 'package:repster/core/theme/app_theme.dart';
import 'package:repster/core/units/weight_unit.dart';
import 'package:repster/core/units/weight_unit_provider.dart';
import 'package:repster/core/units/weight_unit_scope.dart';
import 'package:repster/features/auth/application/auth_controller.dart';
import 'package:repster/features/auth/domain/auth_user.dart';
import 'package:repster/features/auth/domain/auth_user_goal.dart';
import 'package:repster/features/auth/presentation/goal_l10n.dart';
import 'package:repster/features/auth/presentation/onboarding_screen.dart';
import 'package:repster/features/profile/presentation/widgets/profile_edit_form.dart';
import 'package:repster/features/session/presentation/widgets/weight_ruler_picker.dart';
import 'package:repster/features/settings/application/weight_unit_controller.dart';
import 'package:repster/i18n/translations.g.dart';
import 'package:repster/shared/util/format.dart';

class _FakeAuth extends AuthController {
  _FakeAuth({this.fails = false});

  final bool fails;
  double? savedWeightKg;
  WeightUnit? savedUnit;
  int saves = 0;

  @override
  Future<AuthUser?> build() async => null;

  @override
  Future<void> updateProfile({
    String? fullName,
    String? bio,
    String? avatarUrl,
    double? heightCm,
    double? weightKg,
    WeightUnit? weightUnit,
    DateTime? birthdate,
    AuthUserGoal? goal,
    bool clearAvatar = false,
  }) async {
    if (fails) throw Exception('offline');
    saves++;
    savedWeightKg = weightKg;
    savedUnit = weightUnit;
  }
}

void main() {
  group('conversion', () {
    test('every tenth of a pound survives storage in kilograms', () {
      for (var tenths = 0; tenths <= 10000; tenths++) {
        final lb = tenths / 10;
        expect(WeightUnit.lb.fromKg(WeightUnit.lb.toKg(lb)), lb);
      }
    });

    test('kilograms are left alone', () {
      expect(WeightUnit.kg.toKg(82.5), 82.5);
      expect(WeightUnit.kg.fromKg(82.5), 82.5);
    });

    test('formats', () {
      expect(formatLoad(61.23, WeightUnit.lb), '135 lb');
      expect(formatLoad(82.5, WeightUnit.kg), '82.5 kg');
      expect(formatRoundLoad(104.4, WeightUnit.kg), '104 kg');
      expect(formatTonnage(12500, WeightUnit.kg), '12.5 t');
      expect(formatTonnage(2000, WeightUnit.lb), '4409 lb');
      expect(formatTonnage(12500, WeightUnit.lb), '27.6k lb');
      expect(formatTonnage(1000000, WeightUnit.lb), '2.2M lb');
      expect(formatTonnage(0, WeightUnit.lb), '–');
    });
  });

  group('default unit', () {
    WeightUnit resolve(Map<String, dynamic>? meta, String? country) =>
        resolveWeightUnit(meta, countryCode: country);

    test('a new account follows the region of the phone', () {
      expect(resolve(null, 'US'), WeightUnit.lb);
      expect(resolve({}, 'CA'), WeightUnit.lb);
      expect(resolve({}, 'GB'), WeightUnit.kg);
      expect(resolve({}, 'AU'), WeightUnit.kg);
      expect(resolve({}, null), WeightUnit.kg);
    });

    test('an account from before the setting stays in kilograms', () {
      expect(resolve({'full_name': 'Alex'}, 'US'), WeightUnit.kg);
    });

    test('the saved choice wins', () {
      expect(
        resolve({'full_name': 'Alex', 'weight_unit': 'lb'}, 'FR'),
        WeightUnit.lb,
      );
      expect(resolve({'weight_unit': 'kg'}, 'US'), WeightUnit.kg);
    });
  });

  group('settings', () {
    ProviderContainer container(_FakeAuth auth) {
      final c = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWithValue(null),
          authControllerProvider.overrideWith(() => auth),
        ],
      );
      addTearDown(c.dispose);
      c.read(weightUnitProvider.notifier).show(WeightUnit.kg);
      return c;
    }

    test('shows and saves the choice', () async {
      final auth = _FakeAuth();
      final c = container(auth);
      await c.read(weightUnitControllerProvider).setUnit(WeightUnit.lb);
      expect(c.read(weightUnitProvider), WeightUnit.lb);
      expect(auth.savedUnit, WeightUnit.lb);
    });

    test('goes back when the save fails', () async {
      final c = container(_FakeAuth(fails: true));
      await expectLater(
        c.read(weightUnitControllerProvider).setUnit(WeightUnit.lb),
        throwsException,
      );
      expect(c.read(weightUnitProvider), WeightUnit.kg);
    });
  });

  group('load ruler', () {
    late double? result;

    Future<void> open(WidgetTester tester, double kg, WeightUnit unit) async {
      result = null;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          builder: (_, child) => WeightUnitScope(unit: unit, child: child!),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await showWeightRulerPicker(context, value: kg),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Future<void> confirm(WidgetTester tester) async {
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
    }

    testWidgets('an untouched load comes back unchanged', (tester) async {
      await open(tester, 60, WeightUnit.lb);
      expect(find.text('132.3'), findsOneWidget);
      await confirm(tester);
      expect(result, 60);
    });

    testWidgets('steps from a converted load reach a real plate load', (
      tester,
    ) async {
      await open(tester, 60, WeightUnit.lb);
      await tester.tap(find.text('+5 lb'));
      await tester.pumpAndSettle();
      expect(find.text('135.0'), findsOneWidget);
      await confirm(tester);
      expect(result, 61.23);
    });

    testWidgets('quick taps all count', (tester) async {
      for (final unit in WeightUnit.values) {
        await open(tester, 0, unit);
        for (var i = 0; i < 4; i++) {
          await tester.tap(find.text('+5 ${unit.symbol}'));
          await tester.pump(const Duration(milliseconds: 60));
        }
        await tester.pumpAndSettle();
        expect(find.text('20.0'), findsOneWidget);
        await confirm(tester);
        expect(result, unit.toKg(20));
      }
    });

    testWidgets('a typed load is not rounded to the ruler', (tester) async {
      await open(tester, 0, WeightUnit.lb);
      await tester.tap(find.text(t.session.bw).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '45.3');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('45.3'), findsOneWidget);
      await confirm(tester);
      expect(result, WeightUnit.lb.toKg(45.3));
    });

    testWidgets('dragging moves by half pounds', (tester) async {
      await open(tester, WeightUnit.lb.toKg(100), WeightUnit.lb);
      await tester.timedDrag(
        find.byType(ListView),
        const Offset(-80, 0),
        const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
      await confirm(tester);
      final lb = WeightUnit.lb.fromKg(result!);
      expect(lb, greaterThan(100));
      expect(lb * 2, (lb * 2).roundToDouble());
    });
  });

  group('body weight', () {
    testWidgets('sign-up saves pounds as kilograms, with the unit', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final auth = _FakeAuth();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(null),
            authControllerProvider.overrideWith(() => auth),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const OnboardingScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Alex');
      await tester.tap(find.text(t.auth.onboarding.continueLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AuthUserGoal.maintenance.localizedLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.auth.onboarding.continueLabel));
      await tester.pumpAndSettle();

      await tester.tap(find.text('lb'));
      await tester.pumpAndSettle();
      expect(find.text('Weight (lb)'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '180');
      await tester.tap(find.text(t.auth.onboarding.submit));
      await tester.pumpAndSettle();
      expect(auth.savedWeightKg, 81.65);
      expect(auth.savedUnit, WeightUnit.lb);
    });

    Future<_FakeAuth> openProfile(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final auth = _FakeAuth();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authControllerProvider.overrideWith(() => auth)],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: ProfileEditForm(
                unit: WeightUnit.lb,
                user: AuthUser(
                  id: 'u1',
                  email: 'alex@example.com',
                  joinedAt: DateTime(2026),
                  fullName: 'Alex',
                  weightKg: 80,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return auth;
    }

    testWidgets('the profile leaves an untouched weight alone', (tester) async {
      final auth = await openProfile(tester);
      expect(find.text('176.4'), findsOneWidget);
      await tester.tap(find.text(t.common.actions.save));
      await tester.pumpAndSettle();
      expect(auth.saves, 1);
      expect(auth.savedWeightKg, isNull);
    });

    testWidgets('the profile checks the range in pounds', (tester) async {
      final auth = await openProfile(tester);
      final field = find.byType(TextFormField).at(2);
      await tester.enterText(field, '900');
      await tester.pumpAndSettle();
      expect(find.text('Between 67 and 771 lb'), findsOneWidget);
      await tester.enterText(field, '180');
      await tester.tap(find.text(t.common.actions.save));
      await tester.pumpAndSettle();
      expect(auth.savedWeightKg, 81.65);
    });
  });
}
