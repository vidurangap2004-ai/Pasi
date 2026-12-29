import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';

class AppSettings {
  const AppSettings({this.themeMode = ThemeMode.system, this.languageCode});

  final ThemeMode themeMode;

  /// null follows the phone's language.
  final String? languageCode;
}

class SettingsRepository {
  SettingsRepository(this._db);

  final AppDatabase _db;

  Stream<AppSettings> watch() => _db.select(_db.settings).watch().map((rows) {
        final map = {for (final r in rows) r.name: r.content};
        return AppSettings(
          themeMode: ThemeMode.values.asNameMap()[map['theme']] ?? ThemeMode.system,
          languageCode: map['language'],
        );
      });

  Future<void> setTheme(ThemeMode mode) => _put('theme', mode.name);

  Future<void> setLanguage(String? code) async {
    if (code == null) {
      await (_db.delete(_db.settings)..where((s) => s.name.equals('language')))
          .go();
    } else {
      await _put('language', code);
    }
  }

  Future<void> _put(String name, String content) => _db
      .into(_db.settings)
      .insertOnConflictUpdate(
          SettingsCompanion.insert(name: name, content: content));
}

final settingsRepositoryProvider =
    Provider((ref) => SettingsRepository(ref.watch(databaseProvider)));

final settingsProvider = StreamProvider<AppSettings>(
    (ref) => ref.watch(settingsRepositoryProvider).watch());
