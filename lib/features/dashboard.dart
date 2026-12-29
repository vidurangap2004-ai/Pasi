import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_state.dart';
import '../core/logic.dart';
import '../core/smart.dart';
import 'integrations_screen.dart' show WeatherCard;
import '../core/suggestions.dart';
import 'clock_alarm.dart' show WorldClockCard;
import 'generic_module.dart' show confirmDialog;

const dashboardWidgets = [
  'backup',
  'worldclock',
  'suggestions',
  'smart',
  'weather',
  'summary',
  'today',
  'finance',
  'shift',
  'study',
  'documents',
  'habits',
];

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key, required this.goTo});
  final void Function(int moduleIndex) goTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    final db = app.db;
    final now = DateTime.now();
    final greeting = now.hour < 12
        ? app.l.t('greetingMorning')
        : now.hour < 18
        ? app.l.t('greetingAfternoon')
        : app.l.t('greetingEvening');
    List<String> order = dashboardWidgets;
    var hidden = <String>{};
    try {
      final cfg = jsonDecode(app.settings['dashboard_widgets'] ?? '{}');
      if (cfg is Map) {
        if (cfg['order'] is List) {
          order = (cfg['order'] as List).map((e) => '$e').toList();
        }
        if (cfg['hidden'] is List) {
          hidden = (cfg['hidden'] as List).map((e) => '$e').toSet();
        }
      }
    } catch (_) {}
    order = [
      ...order.where(dashboardWidgets.contains),
      ...dashboardWidgets.where((w) => !order.contains(w)),
    ];

    return Scaffold(
      body: FutureBuilder<Map<String, Object?>>(
        // No revision key: keying by revision recreated the whole subtree
        // (incl. WeatherCard) on every setting change, causing an endless
        // reload/spinner loop. Data refreshes on navigation instead.
        future: () async {
          if (db == null) return <String, Object?>{};
          final tasks = await db.list('tasks');
          final tx = await db.list('transactions');
          final shifts = await db.list('work_shifts', orderBy: 'start_at ASC');
          final docs = await db.list('documents', orderBy: 'expiry_date ASC');
          final progress = await db.list('study_progress');
          final habits = await db.list('habits');
          final wellness = await db.list('wellness_records');
          final budgets = await db.list('budgets');
          final bills = await db.list('bills');
          final routes = await db.list('transport_routes');
          final pantry = await db.list('pantry_items');
          final shopping = await db.list('shopping_items');
          final purchases = await db.list('purchases');
          final alarms = await db.list('alarms');
          return {
            'tasks': tasks,
            'tx': tx,
            'shifts': shifts,
            'docs': docs,
            'progress': progress,
            'habits': habits,
            'wellness': wellness,
            'budgets': budgets,
            'bills': bills,
            'routes': routes,
            'pantry': pantry,
            'shopping': shopping,
            'purchases': purchases,
            'alarms': alarms,
          };
        }().timeout(const Duration(seconds: 5), onTimeout: () => <String, Object?>{}),
        builder: (context, snap) {
          if (!snap.hasData && !snap.hasError) {
            return const Center(child: CircularProgressIndicator());
          }
          final d = snap.data ?? <String, Object?>{};
          List<Map<String, Object?>> rows(String k) =>
              ((d[k] as List?) ?? const []).cast<Map<String, Object?>>();
          final tasks = rows('tasks');
          final pending = tasks.where((t) => t['status'] != 'done').toList();
          final todayTasks = pending.where((t) {
            final due = DateTime.tryParse(
              '${t['due_at'] ?? t['start_at'] ?? ''}',
            );
            return due != null && isSameDay(due, now);
          }).toList();
          final tx = rows('tx');
          final month = summarizeFinance(
            tx,
            from: monthStart(now),
            to: monthEnd(now),
          );
          final shifts = rows('shifts');
          final nextShift = shifts.where((s) {
            final st = DateTime.tryParse('${s['start_at'] ?? ''}');
            return st != null && st.isAfter(now);
          }).firstOrNull;
          final docs = rows('docs');
          final expiring = docs.where((doc) {
            final e = DateTime.tryParse('${doc['expiry_date'] ?? ''}');
            return e != null && daysUntil(e, now) <= 90;
          }).toList();
          final progress = rows('progress');
          final dueReviews = progress.where((p) {
            final n = DateTime.tryParse('${p['next_review'] ?? ''}');
            return n == null || !n.isAfter(now);
          }).length;
          final habits = rows('habits');
          final habitsDone = habits.where((h) => h['status'] == 'done').length;
          final summary = _dailySummary(
            app,
            pending.length,
            todayTasks.length,
            month,
            dueReviews,
            expiring.length,
            nextShift,
          );

          Widget card(String key) {
            switch (key) {
              case 'backup':
                final last = DateTime.tryParse(
                  app.settings['last_backup'] ?? '',
                );
                final overdue =
                    last == null || DateTime.now().difference(last).inDays >= 7;
                if (!overdue) return const SizedBox.shrink();
                return Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: ListTile(
                    leading: const Icon(Icons.backup),
                    title: const Text('⚠️ Backup එකක් ගන්න — දත්ත ආරක්ෂාව #1'),
                    subtitle: Text(
                      last == null
                          ? 'තවම backup එකක් නැත. Settings → Backup'
                          : 'අන්තිම backup: ${last.toIso8601String().substring(0, 10)}',
                    ),
                    trailing: FilledButton(
                      onPressed: () => goTo(15),
                      child: const Text('Backup'),
                    ),
                  ),
                );
              case 'worldclock':
                final nextAlarms = rows('alarms')
                    .cast<Map<String, Object?>>()
                    .where((a) => a['status'] == 'enabled')
                    .toList();
                return Column(
                  children: [
                    const WorldClockCard(),
                    if (nextAlarms.isNotEmpty)
                      ListTile(
                        leading: const Icon(Icons.alarm),
                        title: Text(
                          'ඊළඟ එලාමය: ${nextAlarms.first['date']} '
                          '${nextAlarms.first['title']}',
                        ),
                      ),
                  ],
                );
              case 'suggestions':
                final dismissed = (app.settings['dismissed_suggestions'] ?? '')
                    .split(',')
                    .toSet();
                final suggestions = buildSuggestions(
                  transactions: tx,
                  budgets: rows('budgets'),
                  bills: rows('bills'),
                  pantry: rows('pantry'),
                  shopping: rows('shopping')
                      .cast<Map<String, Object?>>(),
                  purchases: rows('purchases')
                      .cast<Map<String, Object?>>(),
                  studyProgress: progress,
                  currency: app.currency,
                ).where((x) => !dismissed.contains(x.id)).toList();
                if (suggestions.isEmpty) return const SizedBox.shrink();
                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '💡 යෝජනා Suggestions',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        for (final sug in suggestions.take(4))
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Text(
                              sug.icon,
                              style: const TextStyle(fontSize: 20),
                            ),
                            title: Text(sug.title),
                            subtitle: Text(sug.body),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.check),
                                  tooltip: 'පිළිගන්න Accept',
                                  onPressed: () async {
                                    final ok = await confirmDialog(
                                      context,
                                      sug.title,
                                      sug.body,
                                    );
                                    if (!ok) return;
                                    if (sug.action.startsWith(
                                      'add_shopping:',
                                    )) {
                                      await db?.insert('shopping_items', {
                                        'title': sug.action.substring(13),
                                        'category': 'Food',
                                        'status': 'to buy',
                                        'amount': 0,
                                        'extra': '{}',
                                      });
                                    } else {
                                      final idx = switch (sug.action) {
                                        'study' => 3,
                                        'finance' => 2,
                                        'transport' => 6,
                                        _ => 1,
                                      };
                                      goTo(idx);
                                    }
                                    app.bump();
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.close),
                                  tooltip: 'ඉවත් කරන්න Dismiss',
                                  onPressed: () async {
                                    final next = {...dismissed, sug.id};
                                    await app.setSetting(
                                      'dismissed_suggestions',
                                      next.join(','),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              case 'smart':
                final rainParts = (app.settings['weather_cache'] ?? '').split(
                  '|',
                );
                final insights = smartInsights(
                  transactions: tx,
                  budgets: rows('budgets'),
                  bills: rows('bills'),
                  documents: docs,
                  studyProgress: progress,
                  habits: habits,
                  shifts: shifts,
                  routes: rows('routes'),
                  currency: app.currency,
                  rainChancePercent: rainParts.length == 5
                      ? int.tryParse(rainParts[3])
                      : null,
                );
                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '🧠 Smart අවබෝධය Smart insights (උපාංගය තුළම)',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        if (insights.isEmpty)
                          const Text('දත්ත එකතු වන විට අවබෝධය මෙහි පෙන්වයි.'),
                        for (final i in insights.take(6))
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('${i.icon} ${i.title}\n${i.body}'),
                          ),
                      ],
                    ),
                  ),
                );
              case 'weather':
                return const WeatherCard();
              case 'summary':
                return _card(
                  context,
                  Icons.auto_awesome,
                  app.l.t('dailySummary'),
                  summary,
                  () => goTo(14),
                );
              case 'today':
                return _card(
                  context,
                  Icons.today,
                  '${app.l.t('today')} · ${app.l.t('pendingTasks')}: ${pending.length}',
                  todayTasks.isEmpty
                      ? app.l.t('noData')
                      : todayTasks.map((t) => '• ${t['title']}').join('\n'),
                  () => goTo(1),
                );
              case 'finance':
                return _card(
                  context,
                  Icons.account_balance_wallet,
                  '${app.l.t('finance')} · ${app.l.t('thisMonth')}',
                  '${app.l.t('income')}: ${formatMoney(month.income, app.currency)}\n'
                      '${app.l.t('expense')}: ${formatMoney(month.expense, app.currency)}\n'
                      '${app.l.t('balance')}: ${formatMoney(month.balance, app.currency)}',
                  () => goTo(2),
                );
              case 'shift':
                return _card(
                  context,
                  Icons.work,
                  app.l.t('nextShift'),
                  nextShift == null
                      ? app.l.t('noData')
                      : '${nextShift['employer'] ?? ''}\n${nextShift['start_at']} → ${nextShift['end_at']}',
                  () => goTo(5),
                );
              case 'study':
                return _card(
                  context,
                  Icons.school,
                  app.l.t('studyProgress'),
                  'Reviews due / පුනරීක්ෂණ: $dueReviews · '
                  'Items studied / ඉගෙනගත්: ${progress.length}',
                  () => goTo(3),
                );
              case 'documents':
                return _card(
                  context,
                  Icons.folder,
                  app.l.t('expiringDocs'),
                  expiring.isEmpty
                      ? '—'
                      : expiring
                            .map(
                              (doc) =>
                                  '• ${doc['title']}: ${doc['expiry_date']}',
                            )
                            .join('\n'),
                  () => goTo(4),
                );
              case 'habits':
                return _card(
                  context,
                  Icons.favorite,
                  app.l.t('habits'),
                  '$habitsDone / ${habits.length} done / සම්පූර්ණයි',
                  () => goTo(8),
                );
              default:
                return const SizedBox.shrink();
            }
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              Text(
                '$greeting, ${app.profileName}!',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${fmtDate(now)} · ${fmtTime(now)}',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  for (final (icon, label, idx) in [
                    (Icons.event_note, app.l.t('planner'), 1),
                    (Icons.account_balance_wallet, app.l.t('finance'), 2),
                    (Icons.school, app.l.t('study'), 3),
                    (Icons.grid_view, app.l.t('more'), -1),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 64),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          onPressed: () => goTo(idx),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(icon),
                              const SizedBox(height: 4),
                              Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  icon: const Icon(Icons.tune),
                  label: Text(app.l.t('customize')),
                  onPressed: () => _customize(context, app, order, hidden),
                ),
              ),
              for (final w in order)
                if (!hidden.contains(w)) card(w),
            ],
          );
        },
      ),
    );
  }

  String _dailySummary(
    AppState app,
    int pending,
    int today,
    FinanceSummary month,
    int reviews,
    int expiring,
    Map<String, Object?>? nextShift,
  ) {
    // Locally generated from real data only — no cloud AI, no fabrication.
    if (app.language == 'en') {
      return 'You have $today task(s) today and $pending pending in total. '
          'This month: income ${formatMoney(month.income, app.currency)}, '
          'expenses ${formatMoney(month.expense, app.currency)}. '
          '$reviews Japanese review(s) due. $expiring document(s) expire within 90 days.'
          '${nextShift == null ? '' : ' Next shift: ${nextShift['start_at']}.'}';
    }
    if (app.language == 'ja') {
      return '今日のタスクは$today件、未完了は合計$pending件です。'
          '今月の収入は${formatMoney(month.income, app.currency)}、支出は${formatMoney(month.expense, app.currency)}です。'
          '日本語の復習が$reviews件あります。90日以内に期限が来る書類は$expiring件です。';
    }
    return 'අද කාර්යයන් $today ක් සහ මුළු ඉතිරි කාර්යයන් $pending ක් ඇත. '
        'මෙම මාසයේ ආදායම ${formatMoney(month.income, app.currency)}, '
        'වියදම ${formatMoney(month.expense, app.currency)}. '
        'ජපන් පුනරීක්ෂණ $reviews ක් ඇත. දින 90ක් ඇතුළත කල් ඉකුත්වන ලේඛන $expiring ක් ඇත.'
        '${nextShift == null ? '' : ' ඊළඟ වැඩ මුරය: ${nextShift['start_at']}.'}';
  }

  Widget _card(
    BuildContext context,
    IconData icon,
    String title,
    String body,
    VoidCallback onTap,
  ) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: ListTile(
        leading: Icon(icon),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(body),
        onTap: onTap,
      ),
    );
  }

  Future<void> _customize(
    BuildContext context,
    AppState app,
    List<String> order,
    Set<String> hidden,
  ) async {
    var localOrder = [...order];
    var localHidden = {...hidden};
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(app.l.t('customize')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < localOrder.length; i++)
                  Row(
                    children: [
                      Checkbox(
                        value: !localHidden.contains(localOrder[i]),
                        onChanged: (v) => setS(
                          () => v == true
                              ? localHidden.remove(localOrder[i])
                              : localHidden.add(localOrder[i]),
                        ),
                      ),
                      Expanded(child: Text(localOrder[i])),
                      IconButton(
                        icon: const Icon(Icons.arrow_upward),
                        onPressed: i == 0
                            ? null
                            : () => setS(() {
                                final t = localOrder[i - 1];
                                localOrder[i - 1] = localOrder[i];
                                localOrder[i] = t;
                              }),
                      ),
                      IconButton(
                        icon: const Icon(Icons.arrow_downward),
                        onPressed: i == localOrder.length - 1
                            ? null
                            : () => setS(() {
                                final t = localOrder[i + 1];
                                localOrder[i + 1] = localOrder[i];
                                localOrder[i] = t;
                              }),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(app.l.t('cancel')),
            ),
            FilledButton(
              onPressed: () async {
                await app.setSetting(
                  'dashboard_widgets',
                  jsonEncode({
                    'order': localOrder,
                    'hidden': localHidden.toList(),
                  }),
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(app.l.t('save')),
            ),
          ],
        ),
      ),
    );
  }
}
