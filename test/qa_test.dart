import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/l10n.dart';
import 'package:mylife_os/core/logic.dart';
import 'package:mylife_os/core/report.dart';
import 'package:mylife_os/core/suggestions.dart';
import 'package:mylife_os/features/call_manager.dart' show spamSuspicion;

void main() {
  group('i18n completeness', () {
    const keys = [
      'dashboard',
      'planner',
      'finance',
      'study',
      'documents',
      'work',
      'transport',
      'food',
      'wellness',
      'phone',
      'communication',
      'library',
      'travel',
      'analytics',
      'ai',
      'settings',
      'more',
      'today',
      'income',
      'expense',
      'balance',
      'add',
      'save',
      'delete',
      'search',
      'slogan',
    ];
    for (final lang in ['si', 'en', 'ja']) {
      test('$lang has all module keys', () {
        final l = L10n(lang);
        for (final k in keys) {
          expect(l.t(k), isNot(k), reason: '$lang missing $k');
          expect(l.t(k).trim(), isNotEmpty);
        }
      });
    }
    test('any saved language still shows English UI', () {
      expect(L10n('xx').t('finance'), 'Finance');
      expect(L10n('si').t('finance'), 'Finance');
      expect(L10n('ja').t('finance'), 'Finance');
    });
  });

  group('backup validation roundtrip', () {
    test('valid backup passes, corrupt backups rejected', () {
      final backup = {
        'app': 'MyLife OS',
        'schemaVersion': 5,
        'tables': {
          'tasks': [
            {'id': 1, 'title': 'Test'},
          ],
          'transactions': <Object?>[],
        },
      };
      final decoded = jsonDecode(jsonEncode(backup));
      expect(validateBackup(decoded), isNull);
      expect(validateBackup('not a map'), isNotNull);
      expect(validateBackup({'app': 'Other'}), isNotNull);
      expect(
        validateBackup({
          'app': 'MyLife OS',
          'schemaVersion': 5,
          'tables': {'tasks': 'oops'},
        }),
        isNotNull,
      );
      expect(validateBackup(null), isNotNull);
    });
  });

  group('remaining budget edge cases', () {
    final month = DateTime(2026, 12, 15);
    test('over-budget remaining is negative, state over', () {
      final r = remainingByCategory(
        [
          {
            'type': 'expense',
            'category': 'Food',
            'amount': 60000,
            'date': '2026-12-10',
          },
        ],
        [
          {'category': 'Food', 'amount': 50000},
        ],
        from: monthStart(month),
        to: monthEnd(month),
      ).single;
      expect(r.remaining, -10000);
      expect(r.percentUsed, 120);
      expect(r.state, 'over');
    });
    test('no budget shows spent only', () {
      final r = remainingByCategory(
        [
          {
            'type': 'expense',
            'category': 'Fun',
            'amount': 3000,
            'date': '2026-12-10',
          },
        ],
        const [],
        from: monthStart(month),
        to: monthEnd(month),
      ).single;
      expect(r.remaining, isNull);
      expect(r.state, 'no-budget');
      expect(r.spent, 3000);
    });
    test('income does not count as spending', () {
      final r = remainingByCategory(
        [
          {
            'type': 'income',
            'category': 'Food',
            'amount': 99999,
            'date': '2026-12-10',
          },
        ],
        [
          {'category': 'Food', 'amount': 50000},
        ],
        from: monthStart(month),
        to: monthEnd(month),
      ).single;
      expect(r.spent, 0);
      expect(r.remaining, 50000);
    });
  });

  group('suggestions engine', () {
    test('pantry low + frequent + bill suggestions', () {
      final s = buildSuggestions(
        nowOverride: DateTime(2026, 12, 29),
        currency: 'JPY',
        transactions: [
          for (var i = 0; i < 3; i++)
            {
              'type': 'expense',
              'title': 'Milk',
              'amount': 200,
              'date': '2026-12-0${i + 1}',
              'category': 'Food',
            },
        ],
        budgets: const [],
        bills: [
          {'title': 'Rent', 'amount': 70000, 'date': '2026-12-31'},
        ],
        pantry: [
          {'title': 'Rice', 'amount': 0, 'status': 'low'},
        ],
        shopping: const [],
        purchases: const [],
        studyProgress: [
          {'next_review': '2026-12-28'},
        ],
      );
      final actions = s.map((e) => e.action).toList();
      expect(actions, contains('add_shopping:Rice'));
      expect(actions, contains('add_shopping:Milk'));
      expect(actions, contains('finance'));
      expect(actions, contains('study'));
    });
  });

  group('spam heuristics', () {
    test('unknown international repeated missed is suspected', () {
      final call = {
        'name': null,
        'number': '+1234567890',
        'type': 3,
        'duration': 0,
      };
      final all = [call, call, call];
      expect(spamSuspicion(call, all), contains('Suspected'));
    });
    test('known Japanese contact is not suspected', () {
      final call = {
        'name': 'Tanaka',
        'number': '+819012345678',
        'type': 1,
        'duration': 120,
      };
      expect(spamSuspicion(call, [call]), isNull);
    });
  });

  group('money/date formatting', () {
    test('formatMoney groups thousands and sign', () {
      expect(formatMoney(1234567, 'JPY'), '¥1,234,567');
      expect(formatMoney(-5000, 'JPY'), '-¥5,000');
      expect(formatMoney(0, 'LKR'), 'Rs 0');
    });
    test('month boundaries', () {
      expect(monthStart(DateTime(2026, 12, 29)), DateTime(2026, 12, 1));
      expect(monthEnd(DateTime(2026, 12, 29)).day, 31);
      expect(monthEnd(DateTime(2027, 2, 10)).day, 28);
    });
  });
}
