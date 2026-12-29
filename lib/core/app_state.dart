import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/legacy.dart' show ChangeNotifierProvider;

import 'database.dart';
import 'l10n.dart';

class AppState extends ChangeNotifier {
  AppDb? db;
  Map<String, String> settings = {};
  bool ready = false;
  String? error;
  int revision = 0;

  L10n get l => L10n(settings['language'] ?? 'si'); // Sinhala default
  String get language => settings['language'] ?? 'si';
  String get currency => settings['currency'] ?? 'JPY';
  String get profileName => settings['profile_name'] ?? 'Viduranga';
  ThemeMode get themeMode => switch (settings['theme']) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  Future<void> init() async {
    try {
      // Never hang startup: if the DB cannot open within 5 seconds,
      // continue with defaults and surface the error instead of spinning.
      db = await AppDb.open().timeout(const Duration(seconds: 5));
      settings = await db!.allSettings().timeout(const Duration(seconds: 5));
      if (!settings.containsKey('language')) {
        await db!.setSetting('language', 'si');
        settings['language'] = 'si';
      }
      if (!settings.containsKey('currency')) {
        await db!.setSetting('currency', 'JPY');
        settings['currency'] = 'JPY';
      }
    } catch (e) {
      error = '$e';
    }
    ready = true;
    notifyListeners();
  }

  Future<void> setSetting(
    String key,
    String value, {
    bool notify = true,
  }) async {
    final changed = settings[key] != value;
    settings[key] = value;
    if (notify && changed) bump(); // update UI instantly, persist after
    await db?.setSetting(key, value);
  }

  // ---- Trash / recycle bin (30 days) ----
  List<Map<String, Object?>> get trashItems {
    try {
      final raw = settings['trash_items'];
      if (raw == null || raw.isEmpty) return [];
      final list = (jsonDecode(raw) as List)
          .map((e) => (e as Map).cast<String, Object?>())
          .where((e) {
            final at = DateTime.tryParse('${e['deleted_at']}');
            return at != null && DateTime.now().difference(at).inDays <= 30;
          })
          .toList();
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<void> deleteWithTrash(String table, Map<String, Object?> row) async {
    final items = trashItems
      ..add({
        'table': table,
        'row': row,
        'deleted_at': DateTime.now().toIso8601String(),
      });
    await setSetting('trash_items', jsonEncode(items));
    await db!.delete(table, row['id'] as int);
    bump();
  }

  Future<void> restoreFromTrash(int index) async {
    final items = trashItems;
    if (index < 0 || index >= items.length) return;
    final item = items.removeAt(index);
    final row = Map<String, Object?>.from(
      (item['row'] as Map).cast<String, Object?>(),
    )..remove('id');
    await db!.insert('${item['table']}', row);
    await setSetting('trash_items', jsonEncode(items));
    bump();
  }

  Future<void> emptyTrash() async {
    await setSetting('trash_items', '[]');
    bump();
  }

  void bump() {
    revision++;
    notifyListeners();
  }
}

final appStateProvider = ChangeNotifierProvider<AppState>((ref) => AppState());
