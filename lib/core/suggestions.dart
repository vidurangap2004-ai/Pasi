import 'logic.dart';
import 'report.dart';

/// AI suggestions: transparent local rules. Accepting a suggestion performs
/// an action only after user confirmation; dismissals are remembered.
/// Never auto-buys or auto-sends anything.
class Suggestion {
  const Suggestion(
    this.id,
    this.icon,
    this.title,
    this.body,
    this.action, {
    this.reason = '',
  });
  final String id;
  final String icon;
  final String title;
  final String body;

  /// Why this suggestion was shown (Control Center transparency).
  final String reason;

  /// 'add_shopping:<title>' | 'study' | 'finance' | 'planner' | 'transport'
  final String action;
}

List<Suggestion> buildSuggestions({
  required List<Map<String, Object?>> transactions,
  required List<Map<String, Object?>> budgets,
  required List<Map<String, Object?>> bills,
  required List<Map<String, Object?>> pantry,
  required List<Map<String, Object?>> shopping,
  required List<Map<String, Object?>> purchases,
  required List<Map<String, Object?>> studyProgress,
  required String currency,
  DateTime? nowOverride,
}) {
  final now = nowOverride ?? DateTime.now();
  final out = <Suggestion>[];

  // Pantry low stock -> shopping suggestion.
  for (final p in pantry) {
    final qty = double.tryParse('${p['amount'] ?? ''}') ?? 1;
    final status = '${p['status'] ?? ''}'.toLowerCase();
    if (qty <= 1 || status.contains('low') || status.contains('අඩු')) {
      out.add(
        Suggestion(
          'pantry:${p['title']}',
          '🛒',
          'Running low: ${p['title']}',
          '${p['title']} is low in your pantry. Add it to the shopping list?',
          'add_shopping:${p['title']}',
          reason: 'Shown because pantry stock is low.',
        ),
      );
    }
  }

  // Frequently bought items not currently on the list.
  final counts = <String, int>{};
  for (final t in transactions) {
    if (t['type'] == 'expense') {
      final title = '${t['title'] ?? ''}'.trim();
      if (title.isNotEmpty) counts[title] = (counts[title] ?? 0) + 1;
    }
  }
  final onList = shopping
      .where((s) => '${s['status']}' != 'bought')
      .map((s) => '${s['title']}'.toLowerCase())
      .toSet();
  final frequent = counts.entries.where((e) => e.value >= 3).toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  for (final e in frequent.take(3)) {
    if (!onList.contains(e.key.toLowerCase())) {
      out.add(
        Suggestion(
          'freq:${e.key}',
          '🔁',
          'You buy this often: ${e.key}',
          'Bought ${e.value} times. Add it to the shopping list?',
          'add_shopping:${e.key}',
          reason: 'Shown because you bought this often before.',
        ),
      );
    }
  }

  // Price history: cheapest store reminder from purchases.
  final prices = <String, List<(String, double)>>{};
  for (final p in purchases) {
    final amount = (p['amount'] as num?)?.toDouble();
    if (amount != null && amount > 0) {
      prices.putIfAbsent('${p['title']}', () => []).add((
        '${p['category'] ?? 'store'}',
        amount,
      ));
    }
  }
  for (final entry in prices.entries) {
    if (entry.value.length >= 2) {
      final sorted = [...entry.value]..sort((a, b) => a.$2.compareTo(b.$2));
      if (sorted.first.$2 < sorted.last.$2 * 0.9) {
        out.add(
          Suggestion(
            'price:${entry.key}',
            '🏷️',
            '${entry.key} is cheapest at ${sorted.first.$1}',
            '${formatMoney(sorted.first.$2, currency)} vs '
                '${formatMoney(sorted.last.$2, currency)}',
            'add_shopping:${entry.key}',
            reason: 'Shown from your saved price history.',
          ),
        );
      }
    }
  }

  // Budget overspend / savings opportunity.
  for (final r in remainingByCategory(
    transactions,
    budgets,
    from: monthStart(now),
    to: monthEnd(now),
  )) {
    if (r.state == 'over') {
      out.add(
        Suggestion(
          'over:${r.category}',
          '⚠️',
          '${r.category} budget exceeded',
          'Spent ${formatMoney(-(r.remaining ?? 0), currency)} over the limit.',
          'finance',
          reason: 'Shown because this category is over budget.',
        ),
      );
    }
  }
  final month = summarizeFinance(
    transactions,
    from: monthStart(now),
    to: monthEnd(now),
  );
  if (month.income > 0 && month.balance > month.income * 0.2) {
    out.add(
      Suggestion(
        'save:${now.year}-${now.month}',
        '💰',
        'Savings opportunity',
        'You have ${formatMoney(month.balance, currency)} left this month. '
            'Move some to a savings goal?',
        'finance',
        reason: 'Shown because this month has a healthy balance.',
      ),
    );
  }

  // Bills due soon.
  for (final b in bills) {
    final due = DateTime.tryParse('${b['date'] ?? ''}');
    if (due != null &&
        due.isAfter(now.subtract(const Duration(days: 1))) &&
        due.difference(now).inDays <= 3) {
      out.add(
        Suggestion(
          'bill:${b['title']}:${b['date']}',
          '🧾',
          'Bill due soon: ${b['title']}',
          '${b['date']} — ${formatMoney((b['amount'] as num?)?.toDouble() ?? 0, currency)}',
          'finance',
          reason: 'Shown because a bill is due within 3 days.',
        ),
      );
    }
  }

  // Study reviews due.
  final dueCount = studyProgress.where((p) {
    final d = DateTime.tryParse('${p['next_review'] ?? ''}');
    return d != null && !d.isAfter(now);
  }).length;
  if (dueCount > 0) {
    out.add(
      Suggestion(
        'study:${fmtDate(now)}',
        '📚',
        '$dueCount Japanese review(s) due',
        'Do today\'s flashcard reviews.',
        'study',
        reason: 'Shown because reviews are due today.',
      ),
    );
  }

  return out;
}
