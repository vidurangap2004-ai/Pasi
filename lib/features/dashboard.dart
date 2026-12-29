import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_state.dart';
import '../core/logic.dart';
import '../core/smart.dart';
import 'integrations_screen.dart' show WeatherCard;
import '../core/suggestions.dart';
import 'clock_alarm.dart' show WorldClockCard;
import 'generic_module.dart' show confirmDialog;

// Same lime accent as the app theme (kept local: dashboard must not
// import main.dart, which imports this file).
const _lime = Color(0xFFB6F09C);
const _onLime = Color(0xFF142B0E);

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

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key, required this.goTo});
  final void Function(int moduleIndex) goTo;

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardState();
}

class _DashboardState extends ConsumerState<DashboardScreen> {
  Future<Map<String, Object?>>? _future;
  int _loadedRevision = -1;

  Future<Map<String, Object?>> _load(AppState app) async {
    final db = app.db;
    if (db == null) return <String, Object?>{};
    // All tables in parallel with sane caps. The old version awaited
    // 14 full-table queries one after another on every revision bump,
    // which froze tab switches once real data accumulated.
    final results = await Future.wait([
      db.list('tasks', limit: 300),
      db.list('transactions', limit: 1000),
      db.list('work_shifts', orderBy: 'start_at ASC', limit: 100),
      db.list('documents', orderBy: 'expiry_date ASC', limit: 100),
      db.list('study_progress', limit: 500),
      db.list('habits', limit: 100),
      db.list('wellness_records', limit: 100),
      db.list('budgets', limit: 100),
      db.list('bills', limit: 100),
      db.list('transport_routes', limit: 50),
      db.list('pantry_items', limit: 200),
      db.list('shopping_items', limit: 200),
      db.list('purchases', limit: 100),
      db.list('alarms', limit: 50),
    ]);
    const keys = [
      'tasks',
      'tx',
      'shifts',
      'docs',
      'progress',
      'habits',
      'wellness',
      'budgets',
      'bills',
      'routes',
      'pantry',
      'shopping',
      'purchases',
      'alarms',
    ];
    return {for (var i = 0; i < keys.length; i++) keys[i]: results[i]};
  }

  @override
  Widget build(BuildContext context) {
    void goTo(int i) => widget.goTo(i);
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

    // Cache the future and refresh only when data revision changes.
    // Creating the future (or keying by revision) in build refetched all
    // tables and reset the subtree on every rebuild/setting write.
    if (_future == null || _loadedRevision != app.revision) {
      _loadedRevision = app.revision;
      _future = _load(app).timeout(
        const Duration(seconds: 5),
        onTimeout: () => <String, Object?>{},
      );
    }
    return Scaffold(
      body: FutureBuilder<Map<String, Object?>>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      app.l.tr(
                        'දත්ත පූරණය කළ නොහැකි විය.',
                        'Could not load your data.',
                        'データを読み込めませんでした。',
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => setState(() {
                        _future = null;
                        _loadedRevision = -1;
                      }),
                      child: Text(
                        app.l.tr('නැවත උත්සාහ කරන්න', 'Retry', '再試行'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          if (!snap.hasData) {
            // Static skeleton (no shimmer animation burning frames).
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                Container(
                  height: 210,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(28),
                  ),
                ),
                const SizedBox(height: 14),
                for (var i = 0; i < 3; i++)
                  Container(
                    height: 92,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(28),
                    ),
                  ),
              ],
            );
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
                  margin: const EdgeInsets.only(bottom: 12),
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: ListTile(
                    leading: const Icon(Icons.backup),
                    title: Text(
                      app.l.tr(
                        '⚠️ Backup එකක් ගන්න — දත්ත ආරක්ෂාව #1',
                        '⚠️ Take a backup — data safety first',
                        '⚠️ バックアップを作成してください',
                      ),
                    ),
                    subtitle: Text(
                      last == null
                          ? app.l.tr(
                              'තවම backup එකක් නැත. සැකසුම් → Backup',
                              'No backup yet. Settings → Backup',
                              'まだバックアップがありません。設定 → バックアップ',
                            )
                          : '${app.l.tr('අන්තිම backup', 'Last backup', '前回のバックアップ')}: ${last.toIso8601String().substring(0, 10)}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => goTo(15),
                  ),
                );
              case 'worldclock':
                final nextAlarms = rows('alarms')
                    .cast<Map<String, Object?>>()
                    .where((a) => a['status'] == 'enabled')
                    .toList();
                return Column(
                  children: [
                    const RepaintBoundary(child: WorldClockCard()),
                    if (nextAlarms.isNotEmpty)
                      Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: ListTile(
                          leading: const Icon(Icons.alarm),
                          title: Text(
                            '${app.l.tr('ඊළඟ එලාමය', 'Next alarm', '次のアラーム')}: '
                            '${nextAlarms.first['date']} ${nextAlarms.first['title'] ?? ''}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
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
                  shopping: rows('shopping').cast<Map<String, Object?>>(),
                  purchases: rows('purchases').cast<Map<String, Object?>>(),
                  studyProgress: progress,
                  currency: app.currency,
                ).where((x) => !dismissed.contains(x.id)).toList();
                if (suggestions.isEmpty) return const SizedBox.shrink();
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          app.l.tr('💡 යෝජනා', '💡 Suggestions', '💡 提案'),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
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
                                  tooltip: app.l.tr('පිළිගන්න', 'Accept', '承認'),
                                  onPressed: () async {
                                    final ok = await confirmDialog(
                                      context,
                                      sug.title,
                                      sug.body,
                                    );
                                    if (!ok || !context.mounted) return;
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
                                  tooltip: app.l.tr(
                                    'ඉවත් කරන්න',
                                    'Dismiss',
                                    '閉じる',
                                  ),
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
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          app.l.tr(
                            '🧠 Smart අවබෝධය (උපාංගය තුළම)',
                            '🧠 Smart insights (on-device)',
                            '🧠 スマート分析（端末内）',
                          ),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (insights.isEmpty)
                          Text(
                            app.l.tr(
                              'දත්ත එකතු වන විට අවබෝධය මෙහි පෙන්වයි.',
                              'Insights will appear here as you add data.',
                              'データを追加すると分析がここに表示されます。',
                            ),
                          ),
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
                  '${app.l.tr('පුනරීක්ෂණ', 'Reviews due', '復習')}: $dueReviews · '
                  '${app.l.tr('ඉගෙනගත්', 'Items studied', '学習済み')}: ${progress.length}',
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
                  '$habitsDone / ${habits.length} ${app.l.tr('සම්පූර්ණයි', 'done', '完了')}',
                  () => goTo(8),
                );
              default:
                return const SizedBox.shrink();
            }
          }

          final visible = order
              .where((w) => !hidden.contains(w))
              .toList(growable: false);
          // Lazy slivers: header paints first, widget cards (some run
          // suggestion/insight logic) build only as they scroll in.
          return CustomScrollView(
            scrollCacheExtent: const ScrollCacheExtent.pixels(600),
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      RepaintBoundary(
                        child: _heroCard(
                          context,
                          app,
                          greeting,
                          now,
                          month,
                          () => goTo(2),
                        ),
                      ),
                      const SizedBox(height: 14),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _statCard(
                                context,
                                Icons.today,
                                '${todayTasks.length}',
                                app.l.tr(
                                  'අද කාර්යයන්',
                                  'Tasks today',
                                  '今日のタスク',
                                ),
                                () => goTo(1),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _statCard(
                                context,
                                Icons.school,
                                '$dueReviews',
                                app.l.tr('පුනරීක්ෂණ', 'Reviews due', '復習'),
                                () => goTo(3),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _statCard(
                                context,
                                Icons.favorite,
                                '$habitsDone/${habits.length}',
                                app.l.t('habits'),
                                () => goTo(8),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 60,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                    children: [
                      _actionChip(
                        context,
                        Icons.event_note,
                        app.l.t('planner'),
                        () => goTo(1),
                      ),
                      _actionChip(
                        context,
                        Icons.account_balance_wallet,
                        app.l.t('finance'),
                        () => goTo(2),
                        accent: true,
                      ),
                      _actionChip(
                        context,
                        Icons.school,
                        app.l.t('study'),
                        () => goTo(3),
                      ),
                      _actionChip(
                        context,
                        Icons.grid_view,
                        app.l.t('more'),
                        () => goTo(-1),
                      ),
                      _actionChip(
                        context,
                        Icons.tune,
                        app.l.t('customize'),
                        () => _customize(context, app, order, hidden),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
                sliver: SliverList.builder(
                  itemCount: visible.length,
                  itemBuilder: (_, i) => card(visible[i]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Gradient hero: greeting, date pill, this month's balance with
  /// income/expense pills. Tapping opens Finance.
  Widget _heroCard(
    BuildContext context,
    AppState app,
    String greeting,
    DateTime now,
    FinanceSummary month,
    VoidCallback onTap,
  ) {
    Widget moneyPill(IconData icon, Color iconColor, String text) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.20),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: iconColor),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(28),
        child: Ink(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF16301A), Color(0xFF2F6B26), Color(0xFF4E9A3D)],
            ),
            borderRadius: BorderRadius.circular(28),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Stack(
              children: [
                // Photo-like scenic backdrop (mountains, sun, mist)
                // painted once — static, cheap, no image download.
                const Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _ScenicPainter()),
                  ),
                ),
                // Glass shading so text stays readable over the scene.
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0x66000000), Color(0x00000000)],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: _lime.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.calendar_today,
                                  size: 13,
                                  color: _lime,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${fmtDate(now)} · ${fmtTime(now)}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          const Icon(
                            Icons.account_balance_wallet,
                            color: _lime,
                            size: 22,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '$greeting, ${app.profileName}!',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '${app.l.t('finance')} · ${app.l.t('thisMonth')} · '
                        '${app.l.t('balance')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.75),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          formatMoney(month.balance, app.currency),
                          maxLines: 1,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 34,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Flexible(
                            child: moneyPill(
                              Icons.trending_up,
                              _lime,
                              '${app.l.t('income')} '
                              '${formatMoney(month.income, app.currency)}',
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: moneyPill(
                              Icons.trending_down,
                              const Color(0xFFF0C987),
                              '${app.l.t('expense')} '
                              '${formatMoney(month.expense, app.currency)}',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statCard(
    BuildContext context,
    IconData icon,
    String value,
    String label,
    VoidCallback onTap,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, size: 21, color: scheme.onPrimaryContainer),
              ),
              const SizedBox(height: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionChip(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool accent = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Material(
        color: accent ? _lime : Theme.of(context).cardColor,
        shape: StadiumBorder(
          side: BorderSide(
            color: accent ? Colors.transparent : scheme.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: accent ? _onLime : scheme.primary),
                const SizedBox(width: 8),
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: accent ? _onLime : scheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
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
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(icon, size: 24, color: scheme.onPrimaryContainer),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      body,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 14,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Icon(
                  Icons.chevron_right,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _widgetLabel(AppState app, String key) => switch (key) {
    'backup' => app.l.t('backup'),
    'worldclock' => app.l.tr('ලෝක ඔරලෝසුව', 'World clock', '世界時計'),
    'suggestions' => app.l.tr('යෝජනා', 'Suggestions', '提案'),
    'smart' => app.l.tr('Smart අවබෝධය', 'Smart insights', 'スマート分析'),
    'weather' => app.l.tr('කාලගුණය', 'Weather', '天気'),
    'summary' => app.l.t('dailySummary'),
    'today' => app.l.t('today'),
    'finance' => app.l.t('finance'),
    'shift' => app.l.t('nextShift'),
    'study' => app.l.t('studyProgress'),
    'documents' => app.l.t('expiringDocs'),
    'habits' => app.l.t('habits'),
    _ => key,
  };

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
          insetPadding: EdgeInsets.fromLTRB(
            16,
            24,
            16,
            24 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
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
                      Expanded(child: Text(_widgetLabel(app, localOrder[i]))),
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

/// Static scenic backdrop for the dashboard hero — layered mountain
/// ridges, sun glow and mist, in the spirit of premium travel apps.
/// Painted once (shouldRepaint false), zero per-frame cost.
class _ScenicPainter extends CustomPainter {
  const _ScenicPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    // Sky.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1D3B2A), Color(0xFF2F6B26), Color(0xFF7FB069)],
        ).createShader(Offset.zero & size),
    );
    // Sun glow, top right.
    final sun = Offset(w * 0.84, h * 0.20);
    canvas.drawCircle(
      sun,
      h * 0.42,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFFF3B0).withValues(alpha: 0.85),
            const Color(0xFFFFF3B0).withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: sun, radius: h * 0.42)),
    );
    canvas.drawCircle(sun, h * 0.075, Paint()..color = const Color(0xFFFFEC9E));
    // Mountain ridges, far to near.
    void ridge(double base, double amp, Color color, double seed) {
      final path = Path()..moveTo(0, h);
      for (var x = 0.0; x <= w; x += w / 24) {
        final y =
            base -
            (math.sin(x / w * math.pi * 2.2 + seed) * 0.5 + 0.5) * amp -
            (math.sin(x / w * math.pi * 5.1 + seed * 2) * 0.5 + 0.5) *
                amp *
                0.35;
        path.lineTo(x, y);
      }
      path
        ..lineTo(w, h)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    ridge(
      h * 0.78,
      h * 0.34,
      const Color(0xFF9DBE9C).withValues(alpha: 0.55),
      1.2,
    );
    // Snow caps hint on the far ridge.
    ridge(
      h * 0.86,
      h * 0.30,
      const Color(0xFF4E7A45).withValues(alpha: 0.75),
      3.4,
    );
    ridge(h * 1.02, h * 0.30, const Color(0xFF24401F), 5.6);
    // Mist band.
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.58, w, h * 0.16),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.20),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromLTWH(0, h * 0.58, w, h * 0.16)),
    );
    // Pine silhouettes along the bottom edge.
    final pine = Paint()..color = const Color(0xFF16280F);
    for (var i = 0; i < 9; i++) {
      final x = w * (0.04 + i * 0.115);
      final th = h * (0.16 + (i % 3) * 0.045);
      final tree = Path()
        ..moveTo(x, h)
        ..lineTo(x + th * 0.20, h - th * 0.45)
        ..lineTo(x + th * 0.08, h - th * 0.45)
        ..lineTo(x + th * 0.26, h - th * 0.78)
        ..lineTo(x + th * 0.12, h - th * 0.78)
        ..lineTo(x + th * 0.30, h - th)
        ..lineTo(x + th * 0.48, h - th * 0.78)
        ..lineTo(x + th * 0.34, h - th * 0.78)
        ..lineTo(x + th * 0.52, h - th * 0.45)
        ..lineTo(x + th * 0.40, h - th * 0.45)
        ..lineTo(x + th * 0.60, h)
        ..close();
      canvas.drawPath(tree, pine);
    }
  }

  @override
  bool shouldRepaint(_ScenicPainter old) => false;
}
