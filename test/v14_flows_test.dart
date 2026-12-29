// v1.4 deep audit part B: flows / data / navigation.
//
// Tap-through add/edit/delete/save/back/cancel for generic modules,
// Planner and Finance against an in-memory fake DB, plus invalid
// input (empty title, NaN/Infinity/huge/negative/comma amounts,
// overflow dates), empty/null states, double-tap guards, DB failure
// paths and Shell back-history.
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mylife_os/core/app_state.dart';
import 'package:mylife_os/core/database.dart';
import 'package:mylife_os/core/logic.dart';
import 'package:mylife_os/core/report.dart' show remainingByCategory;
import 'package:mylife_os/features/extras.dart' show GlobalSearchScreen;
import 'package:mylife_os/features/finance.dart';
import 'package:mylife_os/features/generic_module.dart';
import 'package:mylife_os/features/planner.dart';
import 'package:mylife_os/main.dart';
import 'package:sqflite/sqflite.dart' show Database;

class _UnusedSqflite implements Database {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnimplementedError('fake db: sqflite must not be touched');
}

/// In-memory AppDb: same list/insert/update/delete contract, including
/// update returning the affected-row count.
class FakeDb extends AppDb {
  FakeDb() : super.forTesting(_UnusedSqflite());

  final tables = <String, List<Map<String, Object?>>>{};
  final settingsMap = <String, String>{};
  int _nextId = 1;
  bool failList = false;
  bool failNextDelete = false;

  /// Simulates real SQLite latency so double-tap guards are observable
  /// (an instant fake insert completes between the two taps).
  Duration insertDelay = Duration.zero;

  List<Map<String, Object?>> rows(String table) =>
      tables.putIfAbsent(table, () => []);

  Map<String, Object?> seed(String table, Map<String, Object?> row) {
    final r = {...row, 'id': row['id'] ?? _nextId++};
    if (r['id'] is int && (r['id'] as int) >= _nextId) {
      _nextId = (r['id'] as int) + 1;
    }
    rows(table).add(r);
    return r;
  }

  @override
  Future<List<Map<String, Object?>>> list(
    String table, {
    String? where,
    List<Object?>? args,
    String orderBy = 'id DESC',
    int? limit,
  }) async {
    if (failList) throw StateError('fake list failure');
    var out = rows(table).map((r) => {...r}).toList();
    final m = RegExp(r'^(\w+) = \?$').firstMatch(where ?? '');
    if (m != null && args != null && args.isNotEmpty) {
      out = out.where((r) => '${r[m.group(1)]}' == '${args.first}').toList();
    }
    if (orderBy.contains('date DESC')) {
      out.sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
    } else if (orderBy.contains('due_at ASC')) {
      out.sort((a, b) => '${a['due_at']}'.compareTo('${b['due_at']}'));
    } else {
      out.sort(
        (a, b) => ((b['id'] as num?) ?? 0).compareTo((a['id'] as num?) ?? 0),
      );
    }
    return limit == null ? out : out.take(limit).toList();
  }

  @override
  Future<int> insert(String table, Map<String, Object?> row) async {
    if (insertDelay > Duration.zero) {
      await Future<void>.delayed(insertDelay);
    }
    if (!AppDb.allTables.contains(table)) {
      throw ArgumentError('Unknown table $table');
    }
    final id = _nextId++;
    rows(table).add({...row, 'id': id});
    return id;
  }

  @override
  Future<int> update(String table, int id, Map<String, Object?> row) async {
    final list = rows(table);
    final i = list.indexWhere((r) => r['id'] == id);
    if (i < 0) return 0;
    list[i] = {...list[i], ...row, 'id': id};
    return 1;
  }

  @override
  Future<void> delete(String table, int id) async {
    if (failNextDelete) {
      failNextDelete = false;
      throw StateError('fake delete failure');
    }
    rows(table).removeWhere((r) => r['id'] == id);
  }

  @override
  Future<void> clearTable(String table) async => rows(table).clear();

  @override
  Future<void> audit(String action, String detail) async {}

  @override
  Future<String?> getSetting(String key) async => settingsMap[key];

  @override
  Future<void> setSetting(String key, String value) async =>
      settingsMap[key] = value;

  @override
  Future<Map<String, String>> allSettings() async => {...settingsMap};
}

Future<(ProviderContainer, AppState, FakeDb)> _setup(
  WidgetTester tester, {
  bool withDb = true,
}) async {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  final app = container.read(appStateProvider);
  final db = FakeDb();
  app.settings = {
    'language': 'en',
    'currency': 'JPY',
    'theme': 'dark',
    'onboarding_done': 'true',
    'tour_done': 'true',
  };
  if (withDb) app.db = db;
  app.ready = true;
  return (container, app, db);
}

Future<void> _pump(
  WidgetTester tester,
  ProviderContainer container,
  Widget home,
) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: home),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  // ensureVisible scrolls every Scrollable ancestor, including a
  // TabBarView's PageView, which changed the selected tab. Only
  // scroll when the target is actually off-screen.
  final rect = tester.getRect(f.first);
  const screen = Rect.fromLTWH(0, 0, 412, 915);
  if (!screen.contains(rect.center)) {
    await tester.ensureVisible(f);
    await _pumpSteps(tester, 3);
  }
  await tester.tap(f);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

/// Stepped pumps: one big pump does not advance route animations
/// far enough for the dialog to leave the tree.
Future<void> _pumpSteps(WidgetTester tester, [int steps = 6]) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// Flush snack-bar timers so no timer is pending at test end.
/// Stepped: one big pump leaves route snapshots overlaying the screen.
Future<void> _flush(WidgetTester tester) => _pumpSteps(tester, 30);

Finder _dialogField(int i) => find
    .descendant(of: find.byType(AlertDialog), matching: find.byType(TextField))
    .at(i);

const _bills = ModuleConfig(
  table: 'bills',
  title: 'Bills',
  icon: Icons.receipt_long,
  categories: ['Rent', 'Other'],
  statuses: ['unpaid', 'paid'],
  showAmount: true,
  extraFields: ['recurring'],
);

void main() {
  group('invalid input parsing (unit)', () {
    test('parseAmount: commas ok, NaN/Infinity/huge rejected', () {
      expect(parseAmount('1,000'), 1000);
      expect(parseAmount('1,000,000'), 1000000);
      expect(parseAmount(' 2 500 '), 2500);
      expect(parseAmount('-500'), -500);
      expect(parseAmount('0'), 0);
      expect(parseAmount(''), isNull);
      expect(parseAmount('abc'), isNull);
      // double.tryParse accepts these; they must never be saved.
      expect(parseAmount('NaN'), isNull);
      expect(parseAmount('Infinity'), isNull);
      expect(parseAmount('-Infinity'), isNull);
      expect(parseAmount('1e999'), isNull);
      expect(parseAmount('9' * 30), isNull);
    });

    test('parseStrictDate rejects overflow dates tryParse normalises', () {
      expect(parseStrictDate('2026-02-28'), DateTime(2026, 2, 28));
      expect(parseStrictDate('2028-02-29'), DateTime(2028, 2, 29));
      expect(
        parseStrictDate('2026-12-30 09:30'),
        DateTime(2026, 12, 30, 9, 30),
      );
      expect(parseStrictDate('2026-02-30'), isNull); // -> Mar 2 in tryParse
      expect(parseStrictDate('2026-02-29'), isNull); // 2026 not a leap year
      expect(parseStrictDate('2026-13-01'), isNull);
      expect(parseStrictDate('2026-00-10'), isNull);
      expect(parseStrictDate('2026-01-01 25:00'), isNull);
      expect(parseStrictDate('2026-1-1'), isNull);
      expect(parseStrictDate('garbage'), isNull);
      expect(parseStrictDate(''), isNull);
    });

    test('sanitizeRow converts values sqflite cannot store', () {
      final row = AppDb.sanitizeRow(
        {
          'title': 'Rent',
          'amount': double.nan,
          'status': true,
          'extra': {'saved_so_far': '100'},
          'note': ['a', 'b'],
          'bogus': 'x',
        },
        {'title', 'amount', 'status', 'extra', 'note'},
      );
      expect(row['title'], 'Rent');
      expect(row['amount'], isNull);
      expect(row['status'], 1);
      expect(jsonDecode(row['extra'] as String), {'saved_so_far': '100'});
      expect(jsonDecode(row['note'] as String), ['a', 'b']);
      expect(row.containsKey('bogus'), isFalse);
      expect(AppDb.sanitizeValue(double.infinity), isNull);
      expect(AppDb.sanitizeValue(false), 0);
    });

    test('decodeExtra tolerates map/null/garbage', () {
      expect(AppDb.decodeExtra({'a': 1}), {'a': 1});
      expect(AppDb.decodeExtra('{"a":1}'), {'a': 1});
      expect(AppDb.decodeExtra(null), isEmpty);
      expect(AppDb.decodeExtra('not json'), isEmpty);
      expect(AppDb.decodeExtra('[1,2]'), isEmpty);
      expect(AppDb.decodeExtra(42), isEmpty);
    });

    test('money math tolerates string/NaN amounts from imports', () {
      final rows = <Map<String, Object?>>[
        {
          'type': 'expense',
          'category': 'Food',
          'amount': '1,200',
          'date': '2026-12-01',
        },
        {
          'type': 'expense',
          'category': 'Food',
          'amount': double.nan,
          'date': '2026-12-02',
        },
        {
          'type': 'income',
          'category': 'Salary',
          'amount': '5000',
          'date': '2026-12-03',
        },
        {
          'type': 'expense',
          'category': 'Rent',
          'amount': null,
          'date': '2026-12-04',
        },
      ];
      // finiteAmount does not strip commas: string "1,200" counts 0,
      // but nothing throws and totals stay finite.
      final s = summarizeFinance(rows);
      expect(s.income, 5000);
      expect(s.expense.isFinite, isTrue);
      expect(expenseByCategory(rows)['Food']!.isFinite, isTrue);
      expect(formatMoney(double.nan, 'JPY'), '¥0');
      expect(formatMoney(double.infinity, 'JPY'), '¥0');
      expect(formatMoney(-5000, 'JPY'), '-¥5,000');
    });

    test('accountBalances sums duplicate titles, reads string amounts', () {
      final balances = accountBalances(
        [
          {'title': 'Bank', 'amount': 1000},
          {'title': 'Bank', 'amount': '500'},
          {'title': '', 'amount': 200},
        ],
        [
          {'type': 'expense', 'account': 'Bank', 'amount': 300},
          {'type': 'income', 'account': null, 'amount': 100},
          {
            'type': 'transfer',
            'account': 'Bank',
            'subcategory': 'Cash',
            'amount': 200,
          },
        ],
      );
      expect(balances['Bank'], 1000); // 1000+500-300-200
      expect(balances['Cash'], 200 + 100 + 200);
    });

    test('zero-amount budget has no percent (report must not crash)', () {
      final cats = remainingByCategory(
        [
          {
            'type': 'expense',
            'category': 'Food',
            'amount': 800,
            'date': '2026-12-05',
          },
        ],
        [
          {'category': 'Food', 'amount': 0},
          {'category': 'Rent', 'amount': null},
        ],
        from: DateTime(2026, 12),
        to: DateTime(2026, 12, 31),
      );
      for (final c in cats) {
        expect(c.percentUsed, isNull);
        expect(c.state, 'no-budget');
      }
    });

    test('buildTaskRow defaults empty category, nulls empty dates', () {
      final row = buildTaskRow(title: '  Gym  ', category: '  ', dueAt: ' ');
      expect(row['title'], 'Gym');
      expect(row['category'], 'Personal');
      expect(row['due_at'], isNull);
    });
  });

  group('generic module flows', () {
    testWidgets('empty state, add with validation, save refreshes list', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      await _pump(
        tester,
        container,
        const Scaffold(body: GenericModuleScreen(config: _bills)),
      );
      expect(find.text('No data yet. Tap + to add.'), findsOneWidget);

      await _tap(tester, find.byType(FloatingActionButton));
      expect(find.byType(AlertDialog), findsOneWidget);
      // Empty title: error shown, dialog stays, nothing saved.
      await _tap(tester, find.text('Save'));
      expect(find.text('Please enter a title.'), findsOneWidget);
      expect(db.rows('bills'), isEmpty);

      await tester.enterText(_dialogField(0), 'Rent');
      await tester.enterText(_dialogField(2), '1,500');
      await _tap(tester, find.text('Save'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(db.rows('bills'), hasLength(1));
      expect(db.rows('bills').single['title'], 'Rent');
      expect(db.rows('bills').single['amount'], 1500);
      // List refreshed without reopening the screen.
      expect(find.text('Rent'), findsWidgets);
      expect(find.textContaining('¥1,500'), findsWidgets);
      expect(tester.takeException(), isNull);
      await _flush(tester);
    });

    testWidgets('cancel and system back save nothing', (tester) async {
      final (container, app, db) = await _setup(tester);
      await _pump(
        tester,
        container,
        const Scaffold(body: GenericModuleScreen(config: _bills)),
      );
      await _tap(tester, find.byType(FloatingActionButton));
      await tester.enterText(_dialogField(0), 'Discarded');
      await _tap(tester, find.text('Cancel'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(db.rows('bills'), isEmpty);

      await _tap(tester, find.byType(FloatingActionButton));
      await tester.enterText(_dialogField(0), 'Also discarded');
      await tester.binding.handlePopRoute();
      await _pumpSteps(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(db.rows('bills'), isEmpty);
      await _flush(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('invalid amounts and overflow date are rejected', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      await _pump(
        tester,
        container,
        const Scaffold(body: GenericModuleScreen(config: _bills)),
      );
      await _tap(tester, find.byType(FloatingActionButton));
      await tester.enterText(_dialogField(0), 'Bill');
      for (final bad in ['-100', 'NaN', 'Infinity', '9' * 30, 'abc']) {
        await tester.enterText(_dialogField(2), bad);
        await _tap(tester, find.text('Save'));
        expect(
          find.text('Enter a valid amount.'),
          findsOneWidget,
          reason: 'amount "$bad" must be rejected',
        );
        expect(db.rows('bills'), isEmpty);
      }
      await tester.enterText(_dialogField(2), '2,000');
      await tester.enterText(_dialogField(1), '2026-02-30');
      await _tap(tester, find.text('Save'));
      expect(find.text('Enter the date as YYYY-MM-DD.'), findsOneWidget);
      expect(db.rows('bills'), isEmpty);
      await tester.enterText(_dialogField(1), '2026-02-28');
      await _tap(tester, find.text('Save'));
      expect(db.rows('bills').single['amount'], 2000);
      expect(db.rows('bills').single['date'], '2026-02-28');
      await _flush(tester);
    });

    testWidgets('edit preserves unknown extra keys and file_path', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      db.seed('bills', {
        'title': 'House rent',
        'category': 'Rent',
        'status': 'unpaid',
        'amount': 80000,
        'date': null,
        'note': '',
        'extra': jsonEncode({
          'recurring': 'monthly',
          'written_by_other_screen': 'keep-me',
          'file_path': '/tmp/lease.pdf',
        }),
      });
      await _pump(
        tester,
        container,
        const Scaffold(body: GenericModuleScreen(config: _bills)),
      );
      await _tap(tester, find.text('House rent').first);
      expect(find.byType(AlertDialog), findsOneWidget);
      // Null date stays empty in the form (not stamped with today).
      final dateField = tester.widget<TextField>(_dialogField(1));
      expect(dateField.controller!.text, isEmpty);
      await tester.enterText(_dialogField(0), 'House rent (updated)');
      await _tap(tester, find.text('Save'));
      expect(db.rows('bills'), hasLength(1));
      final row = db.rows('bills').single;
      expect(row['title'], 'House rent (updated)');
      expect(row['date'], isNull);
      final extra = AppDb.decodeExtra(row['extra']);
      expect(extra['recurring'], 'monthly');
      expect(extra['written_by_other_screen'], 'keep-me');
      expect(extra['file_path'], '/tmp/lease.pdf');
      await _flush(tester);
    });

    testWidgets('edit tolerates numeric category/status from import', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      db.seed('bills', {
        'title': 'Imported',
        'category': 123,
        'status': 7,
        'amount': '3,000',
        'date': '2026-12-01',
        'extra': {'file_path': 42},
      });
      await _pump(
        tester,
        container,
        const Scaffold(body: GenericModuleScreen(config: _bills)),
      );
      await _tap(tester, find.text('Imported').first);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _tap(tester, find.text('Save'));
      expect(db.rows('bills'), hasLength(1));
      expect(db.rows('bills').single['category'], '123');
      await _flush(tester);
    });

    testWidgets('delete: cancel keeps, confirm deletes, undo restores', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      db.seed('bills', {
        'title': 'House rent',
        'category': 'Rent',
        'status': 'unpaid',
        'amount': 100,
        'extra': '{}',
      });
      await _pump(
        tester,
        container,
        const Scaffold(body: GenericModuleScreen(config: _bills)),
      );
      Future<void> openDelete() async {
        await _tap(tester, find.byType(PopupMenuButton<String>));
        await _tap(tester, find.text('Delete'));
        expect(find.byType(AlertDialog), findsOneWidget);
      }

      await openDelete();
      await _tap(tester, find.text('Cancel'));
      expect(db.rows('bills'), hasLength(1));

      await openDelete();
      await _tap(tester, find.text('Confirm'));
      expect(db.rows('bills'), isEmpty);
      expect(app.trashItems, hasLength(1));
      await _tap(tester, find.text('Undo'));
      expect(db.rows('bills'), hasLength(1));
      expect(db.rows('bills').single['title'], 'House rent');
      expect(app.trashItems, isEmpty);
      await _flush(tester);
    });

    testWidgets('delete DB failure: error shown, row and trash intact', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      db.seed('bills', {
        'title': 'House rent',
        'category': 'Rent',
        'status': 'unpaid',
        'extra': '{}',
      });
      db.failNextDelete = true;
      await _pump(
        tester,
        container,
        const Scaffold(body: GenericModuleScreen(config: _bills)),
      );
      await _tap(tester, find.byType(PopupMenuButton<String>));
      await _tap(tester, find.text('Delete'));
      await _tap(tester, find.text('Confirm'));
      expect(find.textContaining('Could not save'), findsOneWidget);
      expect(db.rows('bills'), hasLength(1));
      // Trash entry rolled back: no duplicate on a later undo.
      expect(app.trashItems, isEmpty);
      expect(tester.takeException(), isNull);
      await _flush(tester);
    });

    testWidgets('double-tap add opens one dialog, saves one row', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      await _pump(
        tester,
        container,
        const Scaffold(body: GenericModuleScreen(config: _bills)),
      );
      final fab = find.byType(FloatingActionButton);
      await tester.tap(fab);
      await tester.tap(fab);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(_dialogField(0), 'Once');
      await _tap(tester, find.text('Save'));
      expect(db.rows('bills'), hasLength(1));
      await _flush(tester);
    });

    testWidgets('search and category filter, no-match empty state', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      db.seed('bills', {
        'title': 'House rent',
        'category': 'Rent',
        'status': 'unpaid',
        'extra': '{}',
      });
      db.seed('bills', {
        'title': 'Groceries',
        'category': 'Other',
        'status': 'paid',
        'extra': '{}',
      });
      await _pump(
        tester,
        container,
        const Scaffold(body: GenericModuleScreen(config: _bills)),
      );
      expect(find.text('House rent'), findsWidgets);
      expect(find.text('Groceries'), findsWidgets);
      await tester.enterText(find.byType(TextField).first, 'groc');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Groceries'), findsWidgets);
      expect(find.text('House rent'), findsNothing);
      await tester.enterText(find.byType(TextField).first, 'zzzz');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('No data yet. Tap + to add.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '');
      await tester.pump(const Duration(milliseconds: 300));
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Other'));
      expect(find.text('Groceries'), findsWidgets);
      expect(find.text('House rent'), findsNothing);
    });

    testWidgets('switching module table does not show previous rows', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      db.seed('bills', {'title': 'BillRow', 'extra': '{}'});
      db.seed('debts', {'title': 'DebtRow', 'extra': '{}'});
      await _pump(
        tester,
        container,
        const Scaffold(body: GenericModuleScreen(config: _bills)),
      );
      expect(find.text('BillRow'), findsWidgets);
      await _pump(
        tester,
        container,
        const Scaffold(
          body: GenericModuleScreen(
            config: ModuleConfig(
              table: 'debts',
              title: 'Debts',
              icon: Icons.handshake,
            ),
          ),
        ),
      );
      expect(find.text('DebtRow'), findsWidgets);
      expect(find.text('BillRow'), findsNothing);
    });

    testWidgets('db not open and list-error retry states', (tester) async {
      final (container, app, db) = await _setup(tester, withDb: false);
      await _pump(
        tester,
        container,
        const Scaffold(body: GenericModuleScreen(config: _bills)),
      );
      expect(find.text('Database is not open.'), findsOneWidget);

      final (c2, app2, db2) = await _setup(tester);
      db2.seed('bills', {'title': 'House rent', 'extra': '{}'});
      db2.failList = true;
      await _pump(
        tester,
        c2,
        const Scaffold(body: GenericModuleScreen(config: _bills)),
      );
      expect(find.text('Retry'), findsOneWidget);
      db2.failList = false;
      await _tap(tester, find.text('Retry'));
      expect(find.text('House rent'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('saving an edit after row deleted elsewhere errors', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      final seeded = db.seed('bills', {
        'title': 'House rent',
        'category': 'Rent',
        'status': 'unpaid',
        'extra': '{}',
      });
      await _pump(
        tester,
        container,
        const Scaffold(body: GenericModuleScreen(config: _bills)),
      );
      await _tap(tester, find.text('House rent').first);
      await db.delete('bills', seeded['id'] as int);
      await tester.enterText(_dialogField(0), 'Ghost');
      await _tap(tester, find.text('Save'));
      expect(find.textContaining('Could not save'), findsOneWidget);
      expect(db.rows('bills'), isEmpty);
      await _flush(tester);
    });
  });

  group('planner flows', () {
    testWidgets('empty state, add plan, cancel saves nothing', (tester) async {
      final (container, app, db) = await _setup(tester);
      await _pump(tester, container, const Scaffold(body: PlannerScreen()));
      expect(find.text('No plans yet'), findsOneWidget);

      await _tap(tester, find.byType(FloatingActionButton));
      expect(find.byType(AlertDialog), findsOneWidget);
      await _tap(tester, find.text('Save'));
      expect(find.text('Please enter a title.'), findsOneWidget);
      expect(db.rows('tasks'), isEmpty);
      await _tap(tester, find.text('Cancel'));
      expect(db.rows('tasks'), isEmpty);

      await _tap(tester, find.byType(FloatingActionButton));
      await tester.enterText(_dialogField(0), 'Study kanji');
      await _tap(tester, find.text('Save'));
      expect(db.rows('tasks'), hasLength(1));
      expect(db.rows('tasks').single['title'], 'Study kanji');
      expect(find.text('Study kanji'), findsWidgets);
      await _flush(tester);
    });

    testWidgets('edit, checkbox toggle, delete cancel/confirm', (tester) async {
      final (container, app, db) = await _setup(tester);
      db.seed('tasks', {
        'kind': 'task',
        'title': 'Gym',
        'category': 'Health',
        'priority': 'medium',
        'status': 'pending',
        'due_at': null,
        'recurrence': 'none',
        'reminder_offsets': '[]',
        'note': '',
      });
      await _pump(tester, container, const Scaffold(body: PlannerScreen()));
      // Toggle done persists.
      await _tap(tester, find.byType(Checkbox).first);
      expect(db.rows('tasks').single['status'], 'done');
      await _tap(tester, find.byType(Checkbox).first);
      expect(db.rows('tasks').single['status'], 'pending');

      // Edit: null due date is not stamped with tomorrow on save.
      await _tap(tester, find.text('Gym').first);
      await tester.enterText(_dialogField(0), 'Gym + swim');
      await _tap(tester, find.text('Save'));
      expect(db.rows('tasks').single['title'], 'Gym + swim');
      expect(db.rows('tasks').single['due_at'], isNull);
      await _flush(tester);

      // Delete cancel keeps, confirm deletes.
      await _tap(tester, find.byType(PopupMenuButton<String>));
      await _tap(tester, find.text('Delete'));
      await _tap(tester, find.text('Cancel'));
      expect(db.rows('tasks'), hasLength(1));
      await _tap(tester, find.byType(PopupMenuButton<String>));
      await _tap(tester, find.text('Delete'));
      await _tap(tester, find.text('Confirm'));
      expect(db.rows('tasks'), isEmpty);
      await _flush(tester);
    });

    testWidgets('double-tap add opens one dialog', (tester) async {
      final (container, app, db) = await _setup(tester);
      await _pump(tester, container, const Scaffold(body: PlannerScreen()));
      final fab = find.byType(FloatingActionButton);
      await tester.tap(fab);
      await tester.tap(fab);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _pumpSteps(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(db.rows('tasks'), isEmpty);
      await _flush(tester);
    });

    testWidgets('date picker tolerates stored date outside 2020-2100', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      db.seed('tasks', {
        'kind': 'task',
        'title': 'Old plan',
        'category': 'Personal',
        'priority': 'low',
        'status': 'pending',
        'due_at': '2015-01-01',
        'recurrence': 'none',
        'reminder_offsets': '[]',
      });
      await _pump(tester, container, const Scaffold(body: PlannerScreen()));
      await _tap(tester, find.text('Old plan').first);
      // Due field is the read-only field showing the stored date.
      await _tap(tester, _dialogField(2));
      expect(tester.takeException(), isNull);
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await _tap(
        tester,
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.text('Cancel'),
        ),
      );
      await _tap(tester, find.text('Cancel'));
      expect(db.rows('tasks').single['due_at'], '2015-01-01');
    });

    testWidgets('db not open state', (tester) async {
      final (container, app, db) = await _setup(tester, withDb: false);
      await _pump(tester, container, const Scaffold(body: PlannerScreen()));
      expect(find.text('Database is not open.'), findsOneWidget);
    });
  });

  group('finance flows', () {
    Future<void> goTab(WidgetTester tester, String label) async {
      // Scrollable tab bar: let the scroll settle before tapping, or
      // the tap lands on the neighbouring tab.
      final tab = find.text(label).first;
      await tester.ensureVisible(tab);
      await _pumpSteps(tester, 4);
      await tester.tap(tab);
      await _pumpSteps(tester, 8);
    }

    // Records FAB is lime; generic-module FABs in neighbouring
    // TabBarView pages have no background colour.
    Finder txFab() => find.byWidgetPredicate(
      (w) => w is FloatingActionButton && w.backgroundColor != null,
    );

    testWidgets('records: invalid amounts rejected, comma amount saves, '
        'duplicate cancel saves nothing', (tester) async {
      final (container, app, db) = await _setup(tester);
      await _pump(tester, container, const Scaffold(body: FinanceScreen()));
      await goTab(tester, 'Records');
      expect(find.text('No data yet. Tap + to add.'), findsWidgets);

      await _tap(tester, txFab());
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(_dialogField(0), 'Lunch');
      for (final bad in ['', '-5', 'NaN', 'Infinity', '0']) {
        await tester.enterText(_dialogField(2), bad);
        await _tap(tester, find.text('Save'));
        expect(
          find.text('Enter a valid amount greater than 0.'),
          findsOneWidget,
          reason: 'amount "$bad" must be rejected',
        );
        expect(db.rows('transactions'), isEmpty);
      }
      await tester.enterText(_dialogField(2), '1,200');
      await tester.enterText(_dialogField(3), '2026-02-30');
      await _tap(tester, find.text('Save'));
      expect(find.text('Enter the date as YYYY-MM-DD.'), findsOneWidget);
      expect(db.rows('transactions'), isEmpty);
      await tester.enterText(_dialogField(3), fmtDate(DateTime.now()));
      await _tap(tester, find.text('Save'));
      expect(db.rows('transactions'), hasLength(1));
      expect(db.rows('transactions').single['amount'], 1200);
      expect(find.text('Lunch'), findsWidgets);
      await _flush(tester);

      // Same title/amount/date again: duplicate warning, cancel = no save.
      await _tap(tester, txFab());
      await tester.enterText(_dialogField(0), 'Lunch');
      await tester.enterText(_dialogField(2), '1200');
      await _tap(tester, find.text('Save'));
      expect(find.text('Possible duplicate?'), findsOneWidget);
      await _tap(tester, find.text('Cancel'));
      expect(db.rows('transactions'), hasLength(1));
      await _flush(tester);
    });

    testWidgets('records: cancel/back save nothing, edit and delete', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      db.seed('transactions', {
        'type': 'expense',
        'category': 'Food',
        'title': 'Ramen',
        'amount': 900,
        'date': fmtDate(DateTime.now()),
        'account': 'Cash',
        'note': '',
      });
      await _pump(tester, container, const Scaffold(body: FinanceScreen()));
      await goTab(tester, 'Records');
      expect(find.text('Ramen'), findsWidgets);

      // Cancel an add.
      await _tap(tester, txFab());
      await tester.enterText(_dialogField(0), 'Discarded');
      await tester.enterText(_dialogField(2), '500');
      await tester.binding.handlePopRoute();
      await _pumpSteps(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(db.rows('transactions'), hasLength(1));
      await _flush(tester);

      // Edit amount.
      await _tap(tester, find.text('Ramen').first);
      await tester.enterText(_dialogField(2), '2,500');
      await _tap(tester, find.text('Save'));
      expect(db.rows('transactions').single['amount'], 2500);
      await _flush(tester);

      // Long-press delete: cancel keeps, confirm deletes.
      await tester.longPress(find.text('Ramen').first);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(AlertDialog), findsOneWidget);
      await _tap(tester, find.text('Cancel'));
      expect(db.rows('transactions'), hasLength(1));
      await tester.longPress(find.text('Ramen').first);
      await tester.pump(const Duration(milliseconds: 500));
      await _tap(tester, find.text('Confirm'));
      expect(db.rows('transactions'), isEmpty);
      await _flush(tester);
    });

    testWidgets('double-tap add opens one transaction dialog', (tester) async {
      final (container, app, db) = await _setup(tester);
      await _pump(tester, container, const Scaffold(body: FinanceScreen()));
      await goTab(tester, 'Records');
      final fab = txFab();
      await tester.tap(fab);
      await tester.tap(fab);
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.byType(AlertDialog), findsOneWidget);
      await _tap(tester, find.text('Cancel'));
      expect(db.rows('transactions'), isEmpty);
    });

    testWidgets('report tab survives a zero-amount budget', (tester) async {
      final (container, app, db) = await _setup(tester);
      db.seed('budgets', {
        'title': 'Food budget',
        'category': 'Food',
        'amount': 0,
        'extra': '{}',
      });
      db.seed('transactions', {
        'type': 'expense',
        'category': 'Food',
        'title': 'Lunch',
        'amount': 800,
        'date': fmtDate(DateTime.now()),
        'account': 'Cash',
      });
      await _pump(tester, container, const Scaffold(body: FinanceScreen()));
      await goTab(tester, 'Report PDF');
      expect(tester.takeException(), isNull);
      expect(find.textContaining('¥800'), findsWidgets);
    });

    testWidgets('savings goal progress reads saved_so_far from extra', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      db.seed('savings_goals', {
        'title': 'Trip',
        'status': 'active',
        'amount': 10000,
        'extra': jsonEncode({'saved_so_far': '2,500'}),
      });
      await _pump(tester, container, const Scaffold(body: FinanceScreen()));
      await goTab(tester, 'Budget & Goals');
      expect(find.textContaining('¥2,500 / ¥10,000'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('estimator: comma wage, save once, negative net blocked', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      await _pump(tester, container, const Scaffold(body: FinanceScreen()));
      await goTab(tester, 'Estimator');
      Finder field(String label) => find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.labelText?.contains(label) ?? false),
      );
      await tester.scrollUntilVisible(
        field('Hourly wage'),
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.enterText(field('Hourly wage'), '1,100');
      await tester.enterText(field('Regular hours'), '80');
      await _tap(tester, find.textContaining('Calculate estimate'));
      expect(find.textContaining('¥88,000'), findsWidgets);

      final saveBtn = find.textContaining('Save as estimated record');
      await tester.scrollUntilVisible(
        saveBtn,
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
      db.insertDelay = const Duration(milliseconds: 300);
      await tester.tap(saveBtn);
      await tester.tap(saveBtn);
      await _pumpSteps(tester, 6);
      db.insertDelay = Duration.zero;
      expect(db.rows('salary_records'), hasLength(1));
      expect(db.rows('salary_records').single['amount'], 88000);
      // extra is valid JSON even though it round-trips user text.
      final extra = AppDb.decodeExtra(
        db.rows('salary_records').single['extra'],
      );
      expect(extra['hourly_wage'], '1,100');
      await _flush(tester);

      // Deductions larger than gross: negative net must not be saved.
      await tester.scrollUntilVisible(
        field('Fixed deductions'),
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.enterText(field('Fixed deductions'), '999999');
      await _tap(tester, find.textContaining('Calculate estimate'));
      await tester.scrollUntilVisible(
        saveBtn,
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await _tap(tester, saveBtn);
      expect(db.rows('salary_records'), hasLength(1));
      expect(
        find.text('Net estimate must be greater than 0 to save.'),
        findsOneWidget,
      );
      await _flush(tester);
    });

    testWidgets('db not open state', (tester) async {
      final (container, app, db) = await _setup(tester, withDb: false);
      await _pump(tester, container, const Scaffold(body: FinanceScreen()));
      expect(find.text('Could not load data. Please try again.'), findsWidgets);
    });
  });

  group('shell navigation', () {
    Future<void> back(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('back walks history then asks before exit', (tester) async {
      final (container, app, db) = await _setup(tester);
      await _pump(tester, container, const Shell());
      expect(find.text('Quick add'), findsWidgets);

      await _tap(tester, find.text('Planner').last);
      expect(find.text('Add plan'), findsWidgets);
      await _tap(tester, find.text('Finance').last);
      expect(find.text('Overview'), findsWidgets);

      await back(tester);
      expect(find.text('Add plan'), findsWidgets);
      await back(tester);
      expect(find.text('Quick add'), findsWidgets);
      expect(find.byIcon(Icons.arrow_back), findsNothing);

      await back(tester);
      expect(find.text('Press back again to exit'), findsOneWidget);
      expect(find.text('Quick add'), findsWidgets);
      expect(tester.takeException(), isNull);
      await _flush(tester);
    });

    testWidgets('drawer: back closes it, item navigates, back returns', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      await _pump(tester, container, const Shell());
      await _tap(tester, find.byIcon(Icons.menu));
      expect(find.byType(Drawer), findsOneWidget);
      await back(tester);
      // Drawer closed, still on dashboard (did not exit / navigate).
      expect(find.text('Quick add'), findsWidgets);

      await _tap(tester, find.byIcon(Icons.menu));
      await _tap(
        tester,
        find.descendant(
          of: find.byType(Drawer),
          matching: find.text('Planner'),
        ),
      );
      expect(find.text('Add plan'), findsWidgets);
      await back(tester);
      expect(find.text('Quick add'), findsWidgets);
      expect(tester.takeException(), isNull);
      await _flush(tester);
    });

    testWidgets('quick add: double-tap one sheet, NaN rejected, '
        'comma expense saves and navigates', (tester) async {
      final (container, app, db) = await _setup(tester);
      await _pump(tester, container, const Shell());
      final fab = find.text('Quick add').first;
      await tester.tap(fab);
      await tester.tap(fab);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(BottomSheet), findsOneWidget);

      await _tap(
        tester,
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Expense'),
        ),
      );
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(_dialogField(0), 'Train');
      await tester.enterText(_dialogField(1), 'NaN');
      await _tap(tester, find.text('Save'));
      expect(find.text('Enter a valid amount greater than 0.'), findsOneWidget);
      expect(db.rows('transactions'), isEmpty);
      await tester.enterText(_dialogField(1), '1,000');
      await _tap(tester, find.text('Save'));
      expect(db.rows('transactions'), hasLength(1));
      expect(db.rows('transactions').single['amount'], 1000);
      // Navigated to Finance; back returns to dashboard.
      expect(find.text('Overview'), findsWidgets);
      await _flush(tester);
      await back(tester);
      expect(find.text('Quick add'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('double-tap search pushes one route, back returns', (
      tester,
    ) async {
      final (container, app, db) = await _setup(tester);
      await _pump(tester, container, const Shell());
      final search = find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.search),
      );
      await tester.tap(search);
      await tester.tap(search);
      await _pumpSteps(tester, 8);
      expect(find.byType(GlobalSearchScreen), findsOneWidget);
      await back(tester);
      expect(find.byType(GlobalSearchScreen), findsNothing);
      expect(find.text('Quick add'), findsWidgets);
      expect(tester.takeException(), isNull);
      await _flush(tester);
    });
  });
}
