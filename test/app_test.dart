import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/app.dart';
import 'package:mylife_os/core/database/app_database.dart';
import 'package:mylife_os/core/l10n/strings.dart';
import 'package:mylife_os/features/dashboard/dashboard_screen.dart';
import 'package:mylife_os/features/planner/task_repository.dart';
import 'package:mylife_os/features/settings/settings_repository.dart';

void main() {
  test('every language has the same keys', () {
    for (final code in supportedLanguages) {
      expect(translations[code]!.keys.toSet(),
          translations['en']!.keys.toSet(),
          reason: code);
    }
  });

  for (final code in supportedLanguages) {
    testWidgets('dashboard opens in $code', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
              (ref) => Stream.value(AppSettings(languageCode: code))),
          tasksProvider.overrideWith((ref) => Stream.value(<Task>[])),
          clockProvider
              .overrideWith((ref) => Stream.value(DateTime(2026, 12, 29, 9))),
        ],
        child: const MyLifeApp(),
      ));
      await tester.pumpAndSettle();
      expect(find.text(translations[code]!['morning']!), findsOneWidget);
      expect(find.byType(NavigationRail), findsOneWidget); // 800px test screen
      expect(tester.takeException(), isNull);
    });
  }
}
