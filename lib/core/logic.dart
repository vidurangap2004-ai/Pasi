/// Pure Dart business logic (unit-tested, no Flutter dependencies).
library;

class FinanceSummary {
  const FinanceSummary(this.income, this.expense);
  final double income;
  final double expense;
  double get balance => income - expense;
}

/// [rows] are transaction maps with keys: type ('income'|'expense'), amount,
/// date (ISO-8601 string). Inclusive range filter when provided.
FinanceSummary summarizeFinance(
  List<Map<String, Object?>> rows, {
  DateTime? from,
  DateTime? to,
}) {
  var income = 0.0, expense = 0.0;
  for (final r in rows) {
    final d = DateTime.tryParse('${r['date'] ?? ''}');
    if (from != null && (d == null || d.isBefore(from))) continue;
    if (to != null && (d == null || d.isAfter(to))) continue;
    final amt = (r['amount'] as num?)?.toDouble() ?? 0;
    if (r['type'] == 'income') {
      income += amt;
    } else if (r['type'] == 'expense') {
      expense += amt;
    }
  }
  return FinanceSummary(income, expense);
}

Map<String, double> expenseByCategory(List<Map<String, Object?>> rows) {
  final out = <String, double>{};
  for (final r in rows) {
    if (r['type'] != 'expense') continue;
    final cat = '${r['category'] ?? 'Other'}';
    out[cat] = (out[cat] ?? 0) + ((r['amount'] as num?)?.toDouble() ?? 0);
  }
  return out;
}

class SalaryEstimate {
  const SalaryEstimate({
    required this.basePay,
    required this.overtimePay,
    required this.nightPay,
    required this.gross,
    required this.deductions,
    required this.netEstimate,
  });
  final double basePay, overtimePay, nightPay, gross, deductions, netEstimate;
}

/// Estimate only — never actual payroll. Multipliers and deduction rate are
/// user-configured assumptions.
SalaryEstimate estimateSalary({
  required double hourlyWage,
  required double regularHours,
  double overtimeHours = 0,
  double nightHours = 0,
  double overtimeMultiplier = 1.25,
  double nightMultiplier = 1.25,
  double deductionRatePercent = 0,
  double fixedDeductions = 0,
}) {
  final base = hourlyWage * regularHours;
  final ot = hourlyWage * overtimeMultiplier * overtimeHours;
  final night = hourlyWage * nightMultiplier * nightHours;
  final gross = base + ot + night;
  final ded = gross * deductionRatePercent / 100 + fixedDeductions;
  return SalaryEstimate(
    basePay: base,
    overtimePay: ot,
    nightPay: night,
    gross: gross,
    deductions: ded,
    netEstimate: gross - ded,
  );
}

/// Simple SRS (SM-2-lite): returns next interval in days.
/// quality: 0 = again, 1 = good, 2 = easy.
int nextReviewIntervalDays(int currentInterval, double ease, int quality) {
  if (quality == 0) return 1;
  if (currentInterval <= 0) return quality == 2 ? 4 : 1;
  final factor = quality == 2 ? ease * 1.3 : ease;
  final next = (currentInterval * factor).round();
  return next < 1 ? 1 : next;
}

double updatedEase(double ease, int quality) {
  final delta = switch (quality) {
    0 => -0.2,
    2 => 0.15,
    _ => 0.0,
  };
  final e = ease + delta;
  return e < 1.3 ? 1.3 : (e > 3.0 ? 3.0 : e);
}

double completionRate(int done, int total) => total <= 0 ? 0 : done / total;

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

DateTime monthStart(DateTime d) => DateTime(d.year, d.month, 1);
DateTime monthEnd(DateTime d) =>
    DateTime(d.year, d.month + 1, 1).subtract(const Duration(seconds: 1));

int daysUntil(DateTime target, DateTime now) => DateTime(
  target.year,
  target.month,
  target.day,
).difference(DateTime(now.year, now.month, now.day)).inDays;

String csvEscape(Object? v) {
  final s = '${v ?? ''}';
  if (s.contains(',') || s.contains('"') || s.contains('\n')) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

String transactionsToCsv(List<Map<String, Object?>> rows) {
  final b = StringBuffer('date,type,category,title,amount,note\n');
  for (final r in rows) {
    b.writeln(
      [
        r['date'],
        r['type'],
        r['category'],
        r['title'],
        r['amount'],
        r['note'],
      ].map(csvEscape).join(','),
    );
  }
  return b.toString();
}

/// Validates a backup payload before any restore overwrites data.
String? validateBackup(Object? decoded) {
  if (decoded is! Map) return 'Backup is not a JSON object.';
  if (decoded['app'] != 'MyLife OS') return 'Not a MyLife OS backup.';
  if (decoded['schemaVersion'] is! int) return 'Missing schemaVersion.';
  final tables = decoded['tables'];
  if (tables is! Map) return 'Missing tables.';
  for (final e in tables.entries) {
    if (e.value is! List) return 'Table ${e.key} is not a list.';
  }
  return null;
}

String formatMoney(double v, String currency) {
  final sign = v < 0 ? '-' : '';
  final abs = v.abs();
  final whole = abs.truncate();
  final s = whole.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  final symbol = switch (currency) {
    'JPY' => '¥',
    'LKR' => 'Rs ',
    'USD' => '\$',
    _ => '$currency ',
  };
  return '$sign$symbol$buf';
}

String fmtDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String fmtTime(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
