import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:repster/core/i18n/locale_sync.dart';
import 'package:repster/core/supabase/supabase_providers.dart';
import 'package:repster/core/theme/app_colors.dart';
import 'package:repster/core/theme/app_surfaces.dart';
import 'package:repster/features/settings/application/language_controller.dart';
import 'package:repster/features/settings/presentation/widgets/choice_row.dart';
import 'package:repster/i18n/translations.g.dart';
import 'package:repster/shared/widgets/app_drawer_sheet.dart';

/// Opens the app's language picker.
Future<void> showLanguagePicker(BuildContext context) => AppDrawerSheet.show(
  context,
  title: t.settings.language.title,
  child: const _LanguagePickerBody(),
);

/// Language name translated into the current language (exonym): e.g. in French,
/// German shows as "Allemand".
String _languageLabel(AppLocale locale) => switch (locale) {
  AppLocale.en => t.common.language.en,
  AppLocale.fr => t.common.language.fr,
  AppLocale.es => t.common.language.es,
  AppLocale.de => t.common.language.de,
  AppLocale.it => t.common.language.it,
};

class _LanguagePickerBody extends ConsumerWidget {
  const _LanguagePickerBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    // No stored preference => "system" option is checked.
    final storedCode = ref
        .watch(currentUserProvider)
        ?.userMetadata?[kLanguageMetaKey];
    final isSystem = storedCode is! String;
    final current = LocaleSettings.currentLocale;
    final controller = ref.read(languageControllerProvider);

    Future<void> pop() async {
      if (context.mounted) await Navigator.of(context).maybePop();
    }

    return DecoratedBox(
      decoration: scheme.translucentCard,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.card),
        // Material inside the clip so the rows' InkWell ink is clipped to the
        // rounded corners instead of bleeding onto the sheet's ancestor
        // Material.
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ChoiceRow(
                label: t.settings.language.system,
                selected: isSystem,
                onTap: () async {
                  await controller.useSystemLanguage();
                  await pop();
                },
              ),
              for (final locale in AppLocale.values) ...[
                Divider(height: 1, color: scheme.hairline),
                ChoiceRow(
                  label: _languageLabel(locale),
                  selected: !isSystem && locale == current,
                  onTap: () async {
                    await controller.setLanguage(locale);
                    await pop();
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
