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

  L10n get l => L10n(); // English-only interface
  /// Interface language: always English (user decision).
  /// AI chat reply language is detected from the user's message.
  String get language => 'en';
  String get currency => settings['currency'] ?? 'JPY';
  String get profileName => settings['profile_name'] ?? 'Viduranga';
  // Dark is the default look for new users; a saved choice (including
  // 'system') is always respected.
  ThemeMode get themeMode => switch (settings['theme']) {
    'light' => ThemeMode.light,
    'system' => ThemeMode.system,
    _ => ThemeMode.dark,
  };

  Future<void> init() async {
    try {
      // Never hang startup: if the DB cannot open within 5 seconds,
      // continue with defaults and surface the error instead of spinning.
      db = await AppDb.open().timeout(const Duration(seconds: 5));
      settings = await db!.allSettings().timeout(const Duration(seconds: 5));
      // English-only interface: normalise any older saved language.
      if (settings['language'] != 'en') {
        await db!.setSetting('language', 'en');
        settings['language'] = 'en';
      }
      // Auto error reports: ON by default (user permission 2026-12-29),
      // can be turned off in Settings. No personal data is included.
      if (!settings.containsKey('auto_error_report')) {
        await db!.setSetting('auto_error_report', 'true');
        settings['auto_error_report'] = 'true';
      }
      if (!settings.containsKey('currency')) {
        await db!.setSetting('currency', 'JPY');
        settings['currency'] = 'JPY';
      }
      if (!settings.containsKey('theme')) {
        // Persist the dark default so Settings shows the real choice.
        await db!.setSetting('theme', 'dark');
        settings['theme'] = 'dark';
      }
    } catch (e) {
      error = '$e';
      // Keep usable in-memory defaults even when the DB failed to open,
      // so screens never see a half-initialised state.
      settings['language'] = 'en';
      settings.putIfAbsent('auto_error_report', () => 'true');
      settings.putIfAbsent('currency', () => 'JPY');
      settings.putIfAbsent('theme', () => 'dark');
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
    try {
      await db?.setSetting(key, value);
    } catch (e) {
      // Persistence failure must not crash callers (often button handlers);
      // the in-memory value still applies for this session.
      error = '$e';
    }
  }

  // ---- Trash / recycle bin (30 days) ----
  List<Map<String, Object?>> get trashItems {
    try {
      final raw = settings['trash_items'];
      if (raw == null || raw.isEmpty) return [];
      final list = (jsonDecode(raw) as List)
          // One corrupt entry must not hide the whole trash.
          .whereType<Map>()
          .map((e) => e.cast<String, Object?>())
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
    final database = db;
    final id = row['id'] is num ? (row['id'] as num).toInt() : null;
    if (database == null || id == null) return; // DB failed: never crash
    final items = trashItems
      ..add({
        'table': table,
        'row': row,
        'deleted_at': DateTime.now().toIso8601String(),
      });
    await setSetting('trash_items', jsonEncode(items));
    try {
      await database.delete(table, id);
    } catch (_) {
      // Delete failed: roll the trash entry back, otherwise the row
      // exists both live and in trash and Undo would duplicate it.
      items.removeLast();
      await setSetting('trash_items', jsonEncode(items));
      rethrow;
    }
    bump();
  }

  Future<void> restoreFromTrash(int index) async {
    final database = db;
    if (database == null) return; // keep the item in trash, do not lose it
    final items = trashItems;
    if (index < 0 || index >= items.length) return;
    final item = items[index];
    final rawRow = item['row'];
    if (rawRow is! Map) return;
    final row = Map<String, Object?>.from(rawRow.cast<String, Object?>())
      ..remove('id');
    // Insert first; only drop from trash once the row is safely back, so a
    // failed insert (e.g. unknown table) never loses the deleted item.
    await database.insert('${item['table']}', row);
    items.removeAt(index);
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
