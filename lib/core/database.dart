import 'dart:io';
import 'dart:convert';
import 'dart:typed_data' show Uint8List;

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Offline-first SQLite database (sqflite) with explicit versioned schema and
/// migrations. See docs/DATABASE.md for the schema and the Drift migration
/// path. Generic record tables share a common shape so secondary modules get
/// real persisted CRUD; core entities (tasks, transactions, shifts,
/// documents, study progress) have dedicated columns.
class AppDb {
  AppDb._(this.db);

  /// Test seam: widget tests subclass AppDb with an in-memory fake
  /// instead of opening real SQLite (unavailable in flutter test).
  AppDb.forTesting(this.db);
  final Database db;
  static const schemaVersion = 5;

  static const genericTables = [
    'budgets',
    'savings_goals',
    'bills',
    'salary_records',
    'job_applications',
    'contacts',
    'call_records',
    'shopping_items',
    'recipes',
    'meal_plans',
    'pantry_items',
    'habits',
    'wellness_records',
    'travel_plans',
    'library_items',
    'communication_items',
    'transport_routes',
    'travel_history',
    'purchases',
    'phone_integrations',
    'accounts',
    'debts',
    'alarms',
    'chat_messages',
  ];

  static const allTables = [
    'profile',
    'tasks',
    'reminders',
    'transactions',
    'work_shifts',
    'documents',
    'study_progress',
    'notifications',
    'ai_conversations',
    'settings',
    'audit_logs',
    ...genericTables,
  ];

  static Future<AppDb> open() async {
    final dir = await getDatabasesPath();
    // Safety: copy existing DB before any migration so a corrupt/failed
    // migration never loses the only copy.
    // Copying the whole DB on EVERY launch was a startup freeze on
    // low-end phones. Only back up when a migration is actually due:
    // SQLite stores user_version as a big-endian int32 at offset 60.
    try {
      final existing = File(p.join(dir, 'mylife_os.db'));
      if (await existing.exists()) {
        final raf = await existing.open();
        try {
          await raf.setPosition(60);
          final b = await raf.read(4);
          final version = b.length == 4
              ? (b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3]
              : 0;
          if (version > 0 && version < schemaVersion) {
            await existing.copy(p.join(dir, 'mylife_os_backup.db'));
          }
        } finally {
          await raf.close();
        }
      }
    } catch (_) {}
    final db = await openDatabase(
      p.join(dir, 'mylife_os.db'),
      version: schemaVersion,
      onCreate: (db, v) async {
        final b = db.batch();
        b.execute('''CREATE TABLE profile(id INTEGER PRIMARY KEY, name TEXT,
          email TEXT, created_at TEXT, updated_at TEXT)''');
        b.execute('''CREATE TABLE tasks(id INTEGER PRIMARY KEY AUTOINCREMENT,
          kind TEXT NOT NULL DEFAULT 'task', title TEXT NOT NULL,
          category TEXT, priority TEXT DEFAULT 'medium', status TEXT DEFAULT 'pending',
          start_at TEXT, end_at TEXT, due_at TEXT, recurrence TEXT DEFAULT 'none',
          reminder_offsets TEXT DEFAULT '[]', note TEXT,
          created_at TEXT, updated_at TEXT)''');
        b.execute('CREATE INDEX idx_tasks_due ON tasks(due_at)');
        b.execute('CREATE INDEX idx_tasks_status ON tasks(status)');
        b.execute(
          '''CREATE TABLE reminders(id INTEGER PRIMARY KEY AUTOINCREMENT,
          task_id INTEGER, remind_at TEXT, offset_label TEXT,
          scheduled INTEGER DEFAULT 0, created_at TEXT)''',
        );
        b.execute(
          '''CREATE TABLE transactions(id INTEGER PRIMARY KEY AUTOINCREMENT,
          type TEXT NOT NULL, category TEXT, title TEXT, amount REAL NOT NULL,
          date TEXT NOT NULL, note TEXT, recurring INTEGER DEFAULT 0,
          account TEXT DEFAULT 'Cash', subcategory TEXT, receipt_path TEXT,
          created_at TEXT, updated_at TEXT)''',
        );
        b.execute('CREATE INDEX idx_tx_date ON transactions(date)');
        b.execute(
          '''CREATE TABLE work_shifts(id INTEGER PRIMARY KEY AUTOINCREMENT,
          employer TEXT, start_at TEXT, end_at TEXT, hourly_wage REAL DEFAULT 0,
          break_minutes INTEGER DEFAULT 0, overtime INTEGER DEFAULT 0,
          night INTEGER DEFAULT 0, note TEXT, created_at TEXT, updated_at TEXT)''',
        );
        b.execute(
          '''CREATE TABLE documents(id INTEGER PRIMARY KEY AUTOINCREMENT,
          title TEXT NOT NULL, category TEXT, issue_date TEXT, expiry_date TEXT,
          tags TEXT, note TEXT, file_path TEXT, created_at TEXT, updated_at TEXT)''',
        );
        b.execute('CREATE INDEX idx_docs_expiry ON documents(expiry_date)');
        b.execute(
          '''CREATE TABLE study_progress(id INTEGER PRIMARY KEY AUTOINCREMENT,
          item_key TEXT UNIQUE NOT NULL, item_type TEXT, level TEXT,
          interval_days INTEGER DEFAULT 0, ease REAL DEFAULT 2.5,
          repetitions INTEGER DEFAULT 0, correct INTEGER DEFAULT 0,
          wrong INTEGER DEFAULT 0, next_review TEXT, updated_at TEXT)''',
        );
        b.execute(
          '''CREATE TABLE notifications(id INTEGER PRIMARY KEY AUTOINCREMENT,
          title TEXT, body TEXT, scheduled_at TEXT, delivered INTEGER DEFAULT 0,
          created_at TEXT)''',
        );
        b.execute(
          '''CREATE TABLE ai_conversations(id INTEGER PRIMARY KEY AUTOINCREMENT,
          role TEXT, message TEXT, created_at TEXT)''',
        );
        b.execute(
          '''CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT)''',
        );
        b.execute(
          '''CREATE TABLE audit_logs(id INTEGER PRIMARY KEY AUTOINCREMENT,
          action TEXT, detail TEXT, created_at TEXT)''',
        );
        for (final t in genericTables) {
          b.execute('''CREATE TABLE $t(id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL, category TEXT, status TEXT, amount REAL,
            date TEXT, note TEXT, extra TEXT DEFAULT '{}',
            created_at TEXT, updated_at TEXT)''');
          b.execute('CREATE INDEX idx_${t}_date ON $t(date)');
        }
        b.execute('CREATE INDEX idx_chat_title ON chat_messages(title)');
        b.execute('CREATE INDEX idx_tx_category ON transactions(category)');
        await b.commit(noResult: true);
      },
      onUpgrade: (db, oldV, newV) async {
        // v1 -> v2: money-manager accounts/debts + transaction account,
        // subcategory and receipt attachment. Never drops user data.
        // Table-creating steps run before the v5 index step: creating an
        // index on chat_messages before it exists would fail migration.
        if (oldV < 4) {
          await db.execute('''CREATE TABLE IF NOT EXISTS chat_messages(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL, category TEXT, status TEXT, amount REAL,
            date TEXT, note TEXT, extra TEXT DEFAULT '{}',
            created_at TEXT, updated_at TEXT)''');
        }
        if (oldV < 3) {
          await db.execute('''CREATE TABLE IF NOT EXISTS alarms(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL, category TEXT, status TEXT, amount REAL,
            date TEXT, note TEXT, extra TEXT DEFAULT '{}',
            created_at TEXT, updated_at TEXT)''');
        }
        if (oldV < 5) {
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_chat_title ON chat_messages(title)',
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_tx_category ON transactions(category)',
          );
        }
        if (oldV < 2) {
          for (final t in ['accounts', 'debts']) {
            await db.execute('''CREATE TABLE IF NOT EXISTS $t(
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              title TEXT NOT NULL, category TEXT, status TEXT, amount REAL,
              date TEXT, note TEXT, extra TEXT DEFAULT '{}',
              created_at TEXT, updated_at TEXT)''');
          }
          for (final col in [
            "account TEXT DEFAULT 'Cash'",
            'subcategory TEXT',
            'receipt_path TEXT',
          ]) {
            try {
              await db.execute('ALTER TABLE transactions ADD COLUMN $col');
            } catch (_) {
              // Column already exists.
            }
          }
        }
      },
    );
    return AppDb._(db);
  }

  String get _now => DateTime.now().toIso8601String();

  Future<List<Map<String, Object?>>> list(
    String table, {
    String? where,
    List<Object?>? args,
    String orderBy = 'id DESC',
    int? limit,
  }) async {
    _check(table);
    return db.query(
      table,
      where: where,
      whereArgs: args,
      orderBy: orderBy,
      limit: limit,
    );
  }

  final Map<String, Set<String>> _columns = {};

  Future<Set<String>> _tableColumns(String table) async {
    final cached = _columns[table];
    if (cached != null) return cached;
    final cols = await db.rawQuery('PRAGMA table_info($table)');
    return _columns[table] = {for (final c in cols) '${c['name']}'};
  }

  /// Keep only real columns and convert values to types sqflite can
  /// store: bools to 0/1, maps/lists to JSON text, non-finite doubles
  /// (NaN/Infinity, e.g. typed into an amount field) to null, anything
  /// else to its string form. An unknown key or unsupported value used
  /// to abort the whole insert — the user tapped Save and nothing was
  /// stored, with no visible error.
  static Map<String, Object?> sanitizeRow(
    Map<String, Object?> row,
    Set<String> allowed,
  ) => {
    for (final e in row.entries)
      if (allowed.contains(e.key)) e.key: sanitizeValue(e.value),
  };

  static Object? sanitizeValue(Object? v) => switch (v) {
    null || int() || String() || Uint8List() => v,
    bool b => b ? 1 : 0,
    double d => d.isFinite ? d : null,
    Map() || List() => jsonEncode(v),
    _ => '$v',
  };

  Future<int> insert(String table, Map<String, Object?> row) async {
    _check(table);
    final r = {
      ...row,
      if (table != 'settings') 'created_at': row['created_at'] ?? _now,
      if (allTables.contains(table) &&
          table != 'settings' &&
          table != 'reminders' &&
          table != 'notifications' &&
          table != 'ai_conversations' &&
          table != 'audit_logs')
        'updated_at': _now,
    };
    return db.insert(table, sanitizeRow(r, await _tableColumns(table)));
  }

  /// Returns affected row count: 0 means the row was deleted while it
  /// was being edited, so callers must not claim "Saved".
  Future<int> update(String table, int id, Map<String, Object?> row) async {
    _check(table);
    // reminders/notifications/ai_conversations/audit_logs/settings have no
    // updated_at column; stamping it would make the UPDATE fail.
    final hasUpdatedAt =
        table != 'settings' &&
        table != 'reminders' &&
        table != 'notifications' &&
        table != 'ai_conversations' &&
        table != 'audit_logs';
    return db.update(
      table,
      sanitizeRow({
        ...row,
        if (hasUpdatedAt) 'updated_at': _now,
      }, await _tableColumns(table)),
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> delete(String table, int id) async {
    _check(table);
    await db.delete(table, where: 'id = ?', whereArgs: [id]);
    await audit('delete', '$table#$id');
  }

  /// Deletes every row in [table] (e.g. clear AI chat history).
  Future<void> clearTable(String table) async {
    _check(table);
    await db.delete(table);
    await audit('clear', table);
  }

  void _check(String table) {
    if (!allTables.contains(table)) throw ArgumentError('Unknown table $table');
  }

  Future<String?> getSetting(String key) async {
    final r = await db.query('settings', where: 'key = ?', whereArgs: [key]);
    if (r.isEmpty || r.first['value'] == null) return null;
    // An imported backup can carry a numeric setting; a cast here used
    // to crash startup.
    return '${r.first['value']}';
  }

  Future<void> setSetting(String key, String value) async {
    await db.insert('settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Map<String, String>> allSettings() async {
    final r = await db.query('settings');
    return {for (final row in r) '${row['key']}': '${row['value'] ?? ''}'};
  }

  Future<void> audit(String action, String detail) async {
    try {
      await db.insert('audit_logs', {
        'action': action,
        'detail': detail,
        'created_at': _now,
      });
    } catch (_) {
      /* audit must never break user flow */
    }
  }

  Future<Map<String, Object?>> exportAll() async {
    final tables = <String, Object?>{};
    for (final t in allTables) {
      tables[t] = await db.query(t);
    }
    return {
      'app': 'MyLife OS',
      'schemaVersion': schemaVersion,
      'exportedAt': _now,
      'tables': tables,
    };
  }

  /// Replaces all data. Caller must validate + get explicit user confirmation.
  Future<void> importAll(Map<String, Object?> backup) async {
    final rawTables = backup['tables'];
    if (rawTables is! Map) {
      throw const FormatException('Backup has no tables object');
    }
    final tables = rawTables.cast<String, Object?>();
    await db.transaction((txn) async {
      for (final t in allTables) {
        // Only replace tables the backup actually contains: a partial
        // backup must not wipe every table it omits.
        if (!tables.containsKey(t)) continue;
        // Only keep columns this schema actually has, so a backup from a
        // newer app version (extra columns) cannot abort the whole import.
        // Values are sanitised too: a bool or nested map/list in the JSON
        // (e.g. extra as an object) made sqflite throw and the whole
        // restore fail.
        final cols = await txn.rawQuery('PRAGMA table_info($t)');
        final allowed = {for (final c in cols) '${c['name']}'};
        await txn.delete(t);
        final rows = tables[t];
        if (rows is List) {
          for (final row in rows) {
            if (row is Map) {
              final filtered = sanitizeRow({
                for (final e in row.entries) '${e.key}': e.value,
              }, allowed);
              if (filtered.isNotEmpty) {
                await txn.insert(
                  t,
                  filtered,
                  conflictAlgorithm: ConflictAlgorithm.replace,
                );
              }
            }
          }
        }
      }
    });
    await audit('restore', 'backup imported');
  }

  Future<void> deleteAllData() async {
    await db.transaction((txn) async {
      for (final t in allTables) {
        await txn.delete(t);
      }
    });
  }

  static Map<String, Object?> decodeExtra(Object? extra) {
    // Already a map (imported row / in-memory row): use it as-is
    // instead of stringifying it into unparseable "{a: 1}" text.
    if (extra is Map) return extra.cast<String, Object?>();
    try {
      final d = jsonDecode('${extra ?? '{}'}');
      return d is Map ? d.cast<String, Object?>() : {};
    } catch (_) {
      return {};
    }
  }
}
