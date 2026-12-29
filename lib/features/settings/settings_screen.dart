import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/strings.dart';
import 'settings_repository.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(settingsProvider).value ?? const AppSettings();
    final repo = ref.read(settingsRepositoryProvider);
    final titles = Theme.of(context).textTheme.titleMedium;
    const languageNames = {'en': 'English', 'si': 'සිංහල', 'ja': '日本語'};

    Widget choice(String label, bool selected, Future<void> Function() set) =>
        ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) async {
            final messenger = ScaffoldMessenger.of(context);
            final failed = context.tr('saveFailed');
            try {
              await set();
            } catch (_) {
              messenger.showSnackBar(SnackBar(content: Text(failed)));
            }
          },
        );

    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(context.tr('theme'), style: titles),
      Wrap(spacing: 8, children: [
        for (final mode in ThemeMode.values)
          choice(context.tr(mode.name), settings.themeMode == mode,
              () => repo.setTheme(mode)),
      ]),
      const SizedBox(height: 24),
      Text(context.tr('language'), style: titles),
      Wrap(spacing: 8, children: [
        choice(context.tr('system'), settings.languageCode == null,
            () => repo.setLanguage(null)),
        for (final e in languageNames.entries)
          choice(e.value, settings.languageCode == e.key,
              () => repo.setLanguage(e.key)),
      ]),
      const SizedBox(height: 24),
      Text(context.tr('slogan')),
    ]);
  }
}
