import 'app_state.dart';
import 'logic.dart';
import 'notifications.dart';
import 'report.dart';

/// Finance reminders: bill due dates, budget thresholds, monthly report
/// day, salary day. A reminder counts as scheduled only when the
/// notification plugin confirms; permission is requested just-in-time.
class FinanceReminders {
  static const _billBase = 700000;
  static const _monthlyId = 710001;
  static const _salaryId = 710002;
  static const _budgetBase = 720000;

  static bool _enabled(AppState app, String key) =>
      app.settings[key] != 'false';

  /// Schedules enabled reminders. Returns (scheduled, attempted).
  static Future<(int, int)> scheduleAll(AppState app) async {
    var scheduled = 0;
    var attempted = 0;
    final granted = await NotificationService.requestPermission();
    if (!granted) return (0, 0);
    final now = DateTime.now();

    if (_enabled(app, 'remind_bills')) {
      final bills = await app.db!.list('bills');
      for (final b in bills) {
        if (b['status'] == 'paid') continue;
        final due = DateTime.tryParse('${b['date'] ?? ''}');
        if (due == null) continue;
        for (final daysBefore in [2, 0]) {
          final when = DateTime(
            due.year,
            due.month,
            due.day,
            9,
          ).subtract(Duration(days: daysBefore));
          if (when.isBefore(now)) continue;
          attempted++;
          final ok = await NotificationService.schedule(
            id: _billBase + (b['id'] as int) * 10 + daysBefore,
            title: 'බිල්පත ගෙවන්න Bill due: ${b['title']}',
            body:
                '${formatMoney((b['amount'] as num?)?.toDouble() ?? 0, app.currency)} · ${fmtDate(due)}',
            when: when,
          );
          if (ok) scheduled++;
        }
      }
    }

    if (_enabled(app, 'remind_monthly_report')) {
      final day = int.tryParse(app.settings['report_day'] ?? '1') ?? 1;
      var when = DateTime(now.year, now.month, day.clamp(1, 28), 9);
      if (when.isBefore(now)) {
        when = DateTime(now.year, now.month + 1, day.clamp(1, 28), 9);
      }
      attempted++;
      if (await NotificationService.schedule(
        id: _monthlyId,
        title: 'මාසික වාර්තාව Monthly report',
        body: 'Finance → Report tab එකෙන් PDF වාර්තාව සාදන්න.',
        when: when,
      )) {
        scheduled++;
      }
    }

    if (_enabled(app, 'remind_salary')) {
      final day = int.tryParse(app.settings['salary_day'] ?? '25') ?? 25;
      var when = DateTime(now.year, now.month, day.clamp(1, 28), 9);
      if (when.isBefore(now)) {
        when = DateTime(now.year, now.month + 1, day.clamp(1, 28), 9);
      }
      attempted++;
      if (await NotificationService.schedule(
        id: _salaryId,
        title: 'වැටුප් දිනය Salary day',
        body: 'වැටුප ලැබුණාදැයි පරීක්ෂා කර Finance හි සටහන් කරන්න.',
        when: when,
      )) {
        scheduled++;
      }
    }
    return (scheduled, attempted);
  }

  /// Budget threshold alert after an expense is saved (80% / 100%).
  static Future<void> checkBudgetAlert(AppState app, String category) async {
    if (!_enabled(app, 'remind_budget')) return;
    final now = DateTime.now();
    final budgets = await app.db!.list('budgets');
    final tx = await app.db!.list('transactions');
    final remaining = remainingByCategory(
      tx,
      budgets,
      from: monthStart(now),
      to: monthEnd(now),
    );
    for (final c in remaining) {
      if (c.category != category) continue;
      final pct = c.percentUsed;
      if (pct == null || pct < 80) return;
      final granted = await NotificationService.requestPermission();
      if (!granted) return;
      await NotificationService.showNow(
        id: _budgetBase + category.hashCode.abs() % 10000,
        title: pct >= 100
            ? '⚠️ අයවැය ඉක්මවා ඇත Over budget: $category'
            : '⚠️ අයවැයෙන් ${pct.round()}% ක් භාවිතායි: $category',
        body:
            'වියදම ${formatMoney(c.spent, app.currency)} / ${formatMoney(c.limit!, app.currency)} · '
            'ඉතිරිය ${formatMoney(c.remaining!, app.currency)}',
      );
    }
  }

  /// Snooze helper: reschedule a reminder one hour later.
  static Future<bool> snooze({
    required int id,
    required String title,
    required String body,
  }) => NotificationService.schedule(
    id: id,
    title: title,
    body: body,
    when: DateTime.now().add(const Duration(hours: 1)),
  );
}
