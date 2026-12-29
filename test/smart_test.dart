import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/smart.dart';

void main() {
  final now = DateTime(2026, 12, 29);

  Map<String, Object?> tx(
    String title,
    double amount,
    String date, {
    String category = 'Food',
    String type = 'expense',
  }) => {
    'title': title,
    'amount': amount,
    'date': date,
    'category': category,
    'type': type,
  };

  test('smart insights: budget pace + anomaly + bills + projection', () {
    final insights = smartInsights(
      nowOverride: now,
      currency: "JPY",
      transactions: [
        tx('Salary', 200000, '2026-12-01', type: 'income', category: 'Salary'),
        tx('Groceries', 60000, '2026-12-10'),
        tx('Groceries', 10000, '2026-11-10'),
        tx('Groceries', 12000, '2026-10-10'),
      ],
      budgets: [
        {'category': 'Food', 'amount': 50000},
      ],
      bills: [
        {'title': 'Rent', 'amount': 70000, 'date': '2027-01-05'},
      ],
      documents: [
        {'title': 'Residence card', 'expiry_date': '2027-01-20'},
      ],
      studyProgress: [
        {'next_review': '2026-12-28'},
      ],
      habits: [
        {'title': 'Exercise'},
      ],
      shifts: [
        {'start_at': '2026-12-30T09:00', 'employer': 'Factory'},
      ],
      routes: [
        {'duration_minutes': 40},
      ],
      rainChancePercent: 80,
    );
    final titles = insights.map((i) => i.title).join(' ');
    expect(titles, contains('අයවැය'));
    expect(titles, contains('Spending anomaly'));
    expect(titles, contains('Upcoming bills'));
    expect(titles, contains('ලේඛන'));
    expect(titles, contains('පුනරීක්ෂණ'));
    expect(titles, contains('Next shift'));
    expect(titles, contains('වැසි'));
  });

  test('category suggestion from history and keywords', () {
    final history = [tx('Lawson', 500, '2026-12-01')];
    expect(suggestCategory('Lawson', history), 'Food');
    expect(suggestCategory('train ticket', const []), 'Transport');
    expect(suggestCategory('unknown thing', const []), isNull);
  });

  test('duplicate detection within 3 days', () {
    final history = [tx('Lawson', 500, '2026-12-28')];
    expect(looksLikeDuplicate('Lawson', 500, now, history), isTrue);
    expect(looksLikeDuplicate('Lawson', 600, now, history), isFalse);
    expect(
      looksLikeDuplicate('Lawson', 500, DateTime(2027, 1, 10), history),
      isFalse,
    );
  });

  test('frequent amounts', () {
    final history = [
      tx('A', 500, '2026-12-01'),
      tx('B', 500, '2026-12-02'),
      tx('C', 1000, '2026-12-03'),
    ];
    expect(frequentAmounts(history).first, 500);
  });
}
