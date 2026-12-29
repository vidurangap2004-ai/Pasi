import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mylife_os/core/database.dart';
import 'package:mylife_os/features/generic_module.dart' show parseAmount;
import 'package:mylife_os/core/app_state.dart';
import 'package:mylife_os/main.dart';

void main() {
  group('CRUD row sanitizing (save must not silently fail)', () {
    const txCols = {
      'id', 'type', 'category', 'title', 'amount', 'date', 'note',
      'recurring', 'account', 'subcategory', 'receipt_path',
      'created_at', 'updated_at',
    };
    test('unknown columns dropped, bools become 0/1', () {
      final row = AppDb.sanitizeRow({
        'type': 'expense',
        'title': 'Lunch',
        'amount': 800,
        'date': '2026-12-29',
        'recurring': true,
        'bogus_column': 'x',
      }, txCols);
      expect(row.containsKey('bogus_column'), isFalse);
      expect(row['recurring'], 1);
      expect(row['amount'], 800);
    });

    test('main-table rows keep their fields', () {
      final cases = <(Map<String, Object?>, Set<String>)>[
        (
          {'title': 'Plan', 'kind': 'task', 'due_at': '2026-12-30'},
          {'title', 'kind', 'due_at', 'status', 'created_at', 'updated_at'},
        ),
        (
          {'employer': 'Shop', 'start_at': '2026-12-30 09:00', 'overtime': 1},
          {'employer', 'start_at', 'end_at', 'overtime', 'night'},
        ),
        (
          {'title': 'Passport', 'expiry_date': '2030-01-01'},
          {'title', 'category', 'issue_date', 'expiry_date', 'tags', 'note'},
        ),
        (
          {'title': 'Milk', 'status': 'to buy', 'amount': 200},
          {'title', 'category', 'status', 'amount', 'date', 'extra'},
        ),
        (
          {'item_key': 'vocab:水', 'item_type': 'vocab', 'ease': 2.5},
          {'item_key', 'item_type', 'level', 'ease', 'next_review'},
        ),
      ];
      for (final (row, cols) in cases) {
        expect(AppDb.sanitizeRow(row, cols), row);
      }
    });

    test('amount parsing tolerates commas', () {
      expect(parseAmount('1,000'), 1000);
      expect(parseAmount(' 2500 '), 2500);
      expect(parseAmount('abc'), isNull);
      expect(parseAmount(''), isNull);
    });
  });

  testWidgets('system back returns to previous screen, not exit/trap', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final app = container.read(appStateProvider);
    app.settings = {
      'language': 'si',
      'currency': 'JPY',
      'theme': 'dark',
      'onboarding_done': 'true',
      'tour_done': 'true',
    };
    app.ready = true;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Shell()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(NavigationBar), findsOneWidget);
    // Go to Planner via bottom nav (label appears in nav + maybe appbar).
    await tester.tap(find.text('සැලසුම්කරු').last);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);
    // System back: returns to dashboard, app does not exit.
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
    // Language switch updates labels instantly.
    await tester.tap(find.text('EN'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Dashboard'), findsWidgets);
    await tester.tap(find.text('සිං'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('මුල් පිටුව'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
