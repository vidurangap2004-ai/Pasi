import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/logic.dart';
import 'package:mylife_os/core/l10n.dart';

void main() {
  group('finance', () {
    final rows = <Map<String, Object?>>[
      {
        'type': 'income',
        'amount': 200000,
        'date': '2026-12-25',
        'category': 'Salary',
      },
      {
        'type': 'expense',
        'amount': 5000,
        'date': '2026-12-26',
        'category': 'Food',
      },
      {
        'type': 'expense',
        'amount': 3000,
        'date': '2026-12-27',
        'category': 'Food',
      },
      {
        'type': 'expense',
        'amount': 9999,
        'date': '2026-11-01',
        'category': 'Rent',
      },
    ];
    test('month summary excludes other months', () {
      final s = summarizeFinance(
        rows,
        from: DateTime(2026, 12),
        to: monthEnd(DateTime(2026, 12, 15)),
      );
      expect(s.income, 200000);
      expect(s.expense, 8000);
      expect(s.balance, 192000);
    });
    test('expense by category', () {
      expect(expenseByCategory(rows)['Food'], 8000);
    });
    test('csv escaping', () {
      expect(csvEscape('a,b'), '"a,b"');
      expect(transactionsToCsv(rows), contains('Salary'));
    });
  });

  group('salary estimate', () {
    test('overtime, night and deductions', () {
      final e = estimateSalary(
        hourlyWage: 1000,
        regularHours: 80,
        overtimeHours: 10,
        nightHours: 10,
        deductionRatePercent: 10,
      );
      expect(e.basePay, 80000);
      expect(e.overtimePay, 12500);
      expect(e.nightPay, 12500);
      expect(e.gross, 105000);
      expect(e.netEstimate, 94500);
    });
  });

  group('SRS', () {
    test('again resets to 1 day', () {
      expect(nextReviewIntervalDays(30, 2.5, 0), 1);
    });
    test('good grows interval, easy grows faster', () {
      expect(nextReviewIntervalDays(4, 2.5, 1), 10);
      expect(nextReviewIntervalDays(4, 2.5, 2), greaterThan(10));
    });
    test('ease is clamped', () {
      expect(updatedEase(1.35, 0), 1.3);
      expect(updatedEase(2.95, 2), 3.0);
    });
  });

  group('analytics and dates', () {
    test('completion rate', () {
      expect(completionRate(3, 4), 0.75);
      expect(completionRate(0, 0), 0);
    });
    test('days until expiry', () {
      expect(daysUntil(DateTime(2027, 1, 10), DateTime(2026, 12, 29)), 12);
    });
    test('money formatting JPY', () {
      expect(formatMoney(123456, 'JPY'), '¥123,456');
      expect(formatMoney(-5000, 'JPY'), '-¥5,000');
    });
  });

  group('backup validation', () {
    test('rejects foreign payload', () {
      expect(validateBackup({'app': 'Other'}), isNotNull);
      expect(validateBackup('nope'), isNotNull);
    });
    test('accepts valid payload', () {
      expect(
        validateBackup({
          'app': 'MyLife OS',
          'schemaVersion': 1,
          'tables': {'tasks': []},
        }),
        isNull,
      );
    });
  });

  group('localization', () {
    test('interface is always English (user decision)', () {
      for (final lang in ['si', 'en', 'ja', 'xx']) {
        expect(L10n(lang).t('dashboard'), 'Dashboard');
        expect(L10n(lang).t('settings'), 'Settings');
        expect(L10n(lang).t('saved'), 'Saved');
        expect(L10n(lang).tr('සුරකින ලදී ✓', 'Saved ✓', '保存しました ✓'), 'Saved ✓');
      }
    });
  });
}
