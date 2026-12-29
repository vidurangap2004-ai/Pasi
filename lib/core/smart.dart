import 'logic.dart';
import 'report.dart';

/// Local "Smart" layer: transparent rule-based insights computed on-device
/// from the user's own data. No fake AI, no data leaves the phone.
class SmartInsight {
  const SmartInsight(this.icon, this.title, this.body);
  final String icon;
  final String title;
  final String body;
}

List<SmartInsight> smartInsights({
  required List<Map<String, Object?>> transactions,
  required List<Map<String, Object?>> budgets,
  required List<Map<String, Object?>> bills,
  required List<Map<String, Object?>> documents,
  required List<Map<String, Object?>> studyProgress,
  required List<Map<String, Object?>> habits,
  required List<Map<String, Object?>> shifts,
  required List<Map<String, Object?>> routes,
  required String currency,
  int? rainChancePercent,
  DateTime? nowOverride,
}) {
  final now = nowOverride ?? DateTime.now();
  final out = <SmartInsight>[];
  final month = summarizeFinance(
    transactions,
    from: monthStart(now),
    to: monthEnd(now),
  );

  // Spending anomaly vs previous 3 months average.
  final prevMonths = <double>[];
  for (var i = 1; i <= 3; i++) {
    final m = DateTime(now.year, now.month - i);
    final s = summarizeFinance(
      transactions,
      from: monthStart(m),
      to: monthEnd(m),
    );
    if (s.expense > 0) prevMonths.add(s.expense);
  }
  if (prevMonths.isNotEmpty) {
    final avg = prevMonths.reduce((a, b) => a + b) / prevMonths.length;
    if (avg > 0 && month.expense > avg * 1.3) {
      out.add(
        SmartInsight(
          '📈',
          'වියදම් වැඩියි Spending anomaly',
          'මෙම මාසයේ වියදම ${formatMoney(month.expense, currency)} — '
              'පෙර මාස සාමාන්‍යයට (${formatMoney(avg, currency)}) වඩා '
              '${((month.expense / avg - 1) * 100).round()}% වැඩියි.',
        ),
      );
    }
  }

  // Projected month-end balance (linear pace).
  final daysInMonth = monthEnd(now).day;
  final dayOfMonth = now.day;
  if (dayOfMonth > 2 && month.expense > 0) {
    final projectedExpense = month.expense / dayOfMonth * daysInMonth;
    final projectedBalance = month.income - projectedExpense;
    out.add(
      SmartInsight(
        '🔮',
        'මාසය අවසාන ඇස්තමේන්තුව Projected month-end',
        'මෙම වේගයෙන් වියදම් කළහොත් මාසය අවසානයේ ශේෂය '
            '${formatMoney(projectedBalance, currency)} පමණ වේ '
            '(ඇස්තමේන්තුවක් පමණි).',
      ),
    );
  }

  // Budget pace warnings.
  final remaining = remainingByCategory(
    transactions,
    budgets,
    from: monthStart(now),
    to: monthEnd(now),
  );
  for (final c in remaining) {
    final pct = c.percentUsed;
    if (pct == null) continue;
    final monthProgress = dayOfMonth / daysInMonth * 100;
    if (pct >= 100) {
      out.add(
        SmartInsight(
          '⚠️',
          'අයවැය ඉක්මවා ඇත: ${c.category}',
          'ඉතිරිය ${formatMoney(c.remaining!, currency)} (${pct.round()}% භාවිතායි).',
        ),
      );
    } else if (pct > monthProgress + 25) {
      out.add(
        SmartInsight(
          '⏱️',
          'අයවැය වේගය වැඩියි: ${c.category}',
          'මාසයෙන් ${monthProgress.round()}% ක් ගතව ඇති අතර අයවැයෙන් ${pct.round()}% ක් භාවිතායි. ඉතිරිය ${formatMoney(c.remaining!, currency)}.',
        ),
      );
    }
  }

  // Upcoming bills (next 14 days, unpaid).
  var billsTotal = 0.0;
  var billsCount = 0;
  for (final b in bills) {
    if (b['status'] == 'paid') continue;
    final due = DateTime.tryParse('${b['date'] ?? ''}');
    if (due == null) continue;
    final days = daysUntil(due, now);
    if (days >= 0 && days <= 14) {
      billsTotal += finiteAmount(b['amount']);
      billsCount++;
    }
  }
  if (billsCount > 0) {
    out.add(
      SmartInsight(
        '🧾',
        'ඉදිරි බිල්පත් Upcoming bills',
        'දින 14ක් තුළ බිල්පත් $billsCount ක්, එකතුව ${formatMoney(billsTotal, currency)}.',
      ),
    );
  }

  // Salary vs spending.
  if (month.income > 0) {
    final ratio = month.expense / month.income * 100;
    out.add(
      SmartInsight(
        '💴',
        'ආදායමට සාපේක්ෂ වියදම',
        'මෙම මාසයේ ආදායමෙන් ${ratio.round()}% ක් වියදම් කර ඇත. '
            'ඉතිරිය ${formatMoney(month.balance, currency)}.',
      ),
    );
  }

  // Document expiry.
  final expiring = documents.where((d) {
    final e = DateTime.tryParse('${d['expiry_date'] ?? ''}');
    return e != null && daysUntil(e, now) <= 90 && daysUntil(e, now) >= -30;
  }).toList();
  if (expiring.isNotEmpty) {
    out.add(
      SmartInsight(
        '🪪',
        'ලේඛන කල් ඉකුත්වීම',
        expiring.map((d) => '${d['title']}: ${d['expiry_date']}').join(', '),
      ),
    );
  }

  // Study reviews + streak-ish (repetitions).
  final due = studyProgress.where((p) {
    final n = DateTime.tryParse('${p['next_review'] ?? ''}');
    return n == null || !n.isAfter(now);
  }).length;
  if (due > 0) {
    out.add(
      SmartInsight(
        '🎌',
        'ජපන් පුනරීක්ෂණ',
        'අද පුනරීක්ෂණ $due ක් ඇත. Flashcards වලින් ආරම්භ කරන්න.',
      ),
    );
  }

  // Habit consistency.
  if (habits.isNotEmpty) {
    final done = habits.where((h) => h['status'] == 'done').length;
    out.add(
      SmartInsight(
        '🌱',
        'පුරුදු Habits',
        '$done/${habits.length} සම්පූර්ණයි. කුඩා පියවර දිගටම තබන්න.',
      ),
    );
  }

  // Next shift + leave-by using saved route duration.
  final upcomingShifts = shifts.where((s) {
    final st = DateTime.tryParse('${s['start_at'] ?? ''}');
    return st != null && st.isAfter(now);
  }).toList()..sort((a, b) => '${a['start_at']}'.compareTo('${b['start_at']}'));
  if (upcomingShifts.isNotEmpty) {
    final next = upcomingShifts.first;
    final start = DateTime.tryParse('${next['start_at']}');
    if (start == null) return out;
    var leaveBy = '';
    for (final r in routes) {
      final extra = '${r['extra'] ?? ''}';
      final match = RegExp(r'"duration"\s*:\s*"?(\d+)').firstMatch(extra);
      if (match != null) {
        // tryParse: a huge digit run in stored route JSON overflows
        // int.parse and would crash the insight builder.
        final mins = (int.tryParse(match.group(1)!) ?? 0).clamp(0, 1440);
        final leave = start.subtract(Duration(minutes: mins + 10));
        leaveBy =
            ' සුරකින ලද මාර්ගය අනුව ${fmtTime(leave)} ට පිටත් වන්න (විනාඩි $mins + 10 buffer).';
        break;
      }
    }
    out.add(
      SmartInsight(
        '💼',
        'ඊළඟ වැඩ මුරය Next shift',
        '${next['employer'] ?? ''} ${next['start_at']}.$leaveBy',
      ),
    );
  }

  // Weather tip.
  if (rainChancePercent != null && rainChancePercent >= 50) {
    out.add(
      SmartInsight(
        '☂️',
        'වැසි සම්භාවිතාව $rainChancePercent%',
        'කුඩයක් ගන්න; දුම්රිය ප්‍රමාද විය හැකි බැවින් කලින් පිටත් වන්න.',
      ),
    );
  }

  return out;
}

/// Category suggestion from past transactions (keyword/title matching).
String? suggestCategory(String title, List<Map<String, Object?>> transactions) {
  final q = title.trim().toLowerCase();
  if (q.length < 2) return null;
  final counts = <String, int>{};
  for (final t in transactions) {
    final past = '${t['title'] ?? ''}'.toLowerCase();
    if (past.contains(q) || q.contains(past) && past.length >= 2) {
      final cat = '${t['category'] ?? ''}';
      if (cat.isNotEmpty) counts[cat] = (counts[cat] ?? 0) + 1;
    }
  }
  if (counts.isEmpty) {
    const keywords = {
      'food': 'Food',
      'grocery': 'Food',
      'supermarket': 'Food',
      'කෑම': 'Food',
      'train': 'Transport',
      'bus': 'Transport',
      'දුම්රිය': 'Transport',
      'rent': 'Rent',
      'කුලිය': 'Rent',
      'electric': 'Utilities',
      'water bill': 'Utilities',
      'phone': 'Utilities',
      'salary': 'Salary',
      'වැටුප': 'Salary',
      'book': 'Study',
      'school': 'Study',
      'පාසල': 'Study',
    };
    for (final e in keywords.entries) {
      if (q.contains(e.key)) return e.value;
    }
    return null;
  }
  return (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
      .first
      .key;
}

/// Duplicate warning: same title+amount within 3 days.
bool looksLikeDuplicate(
  String title,
  double amount,
  DateTime date,
  List<Map<String, Object?>> transactions,
) {
  for (final t in transactions) {
    if ('${t['title'] ?? ''}'.toLowerCase() != title.trim().toLowerCase()) {
      continue;
    }
    if (finiteAmount(t['amount']) != amount) continue;
    final d = DateTime.tryParse('${t['date'] ?? ''}');
    if (d != null && d.difference(date).inDays.abs() <= 3) return true;
  }
  return false;
}

/// Frequent amounts for quick-add chips.
List<double> frequentAmounts(
  List<Map<String, Object?>> transactions, {
  int limit = 5,
}) {
  final counts = <double, int>{};
  for (final t in transactions) {
    final amt = finiteAmount(t['amount']);
    if (amt > 0) counts[amt] = (counts[amt] ?? 0) + 1;
  }
  return (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
      .take(limit)
      .map((e) => e.key)
      .toList();
}
