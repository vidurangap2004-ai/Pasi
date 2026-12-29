import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../core/app_state.dart';
import '../core/database.dart' show AppDb;
import '../core/logic.dart';
import '../core/reminders.dart';
import '../core/report.dart';
import '../core/smart.dart';
import 'generic_module.dart';
import 'integrations_screen.dart' show CurrencyConverter;

/// finiteAmount also reads a string amount from an imported backup
/// and maps NaN/Infinity to 0 instead of poisoning every total.
double _amountOf(Map<String, Object?> r) => finiteAmount(r['amount']);
int? _idOf(Map<String, Object?> r) => r['id'] is num
    ? (r['id'] as num).toInt()
    : int.tryParse('${r['id'] ?? ''}');

Widget _dbError(AppState app, Object? error) => Center(
  child: Padding(
    padding: const EdgeInsets.all(24),
    child: Text(
      app.l.tr(
        'දත්ත පටවන්න බැරි වුණා. නැවත උත්සාහ කරන්න.',
        'Could not load data. Please try again.',
        'データを読み込めませんでした。もう一度お試しください。',
      ),
      textAlign: TextAlign.center,
    ),
  ),
);

// ---------------------------------------------------------------------------
// Premium finance design tokens: dark-first surfaces, lime accent, 24px
// cards. Every color resolves per-brightness so the light theme stays
// readable (deep lime / deep rose on white, bright lime / rose on dark).
// ---------------------------------------------------------------------------
const _lime = Color(0xFFB8F135);
const _limeDeep = Color(0xFF4D7C0F);
const _onLime = Color(0xFF1E2B06);
const _rose = Color(0xFFFF6B81);
const _roseDeep = Color(0xFFD92D20);
const _amber = Color(0xFFFFB020);
const _sky = Color(0xFF38BDF8);
const _cardRadius = 24.0;

bool _dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
Color _cardBg(BuildContext c) =>
    _dark(c) ? const Color(0xFF1B1E1B) : Colors.white;
Color _incomeColor(BuildContext c) => _dark(c) ? _lime : _limeDeep;
Color _expenseColor(BuildContext c) => _dark(c) ? _rose : _roseDeep;
Color _muted(BuildContext c) => Theme.of(c).colorScheme.onSurfaceVariant;

ButtonStyle _limeButtonStyle() => FilledButton.styleFrom(
  backgroundColor: _lime,
  foregroundColor: _onLime,
  minimumSize: const Size(64, 52),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
);

/// The one finance card: 24px radius, hairline border, optional tap.
class _FinCard extends StatelessWidget {
  const _FinCard({
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: padding, child: child);
    return Material(
      color: _cardBg(context),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_cardRadius),
        side: BorderSide(
          color: Theme.of(context).colorScheme.outlineVariant
              .withValues(alpha: _dark(context) ? 0.35 : 0.55),
        ),
      ),
      child: content,
    );
  }
}

Widget _sectionTitle(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.only(top: 24, bottom: 10),
  child: Text(
    text,
    style: Theme.of(context).textTheme.titleMedium
        ?.copyWith(fontWeight: FontWeight.w700),
  ),
);

/// Category icon + color, shared by rows, donut legend and budgets.
(IconData, Color) _catMeta(String category) => switch (category.toLowerCase()) {
  'food' => (Icons.restaurant, const Color(0xFFF59E0B)),
  'transport' => (Icons.directions_transit, _sky),
  'rent' => (Icons.home, const Color(0xFFA78BFA)),
  'utilities' => (Icons.bolt, _amber),
  'study' => (Icons.school, const Color(0xFF2DD4BF)),
  'shopping' => (Icons.shopping_bag, const Color(0xFFF472B6)),
  'health' => (Icons.favorite, _rose),
  'entertainment' => (Icons.movie, const Color(0xFFC084FC)),
  'salary' => (Icons.payments, _limeDeep),
  _ => (Icons.category, const Color(0xFF94A3B8)),
};

const _donutColors = <Color>[
  Color(0xFFB8F135),
  Color(0xFF38BDF8),
  Color(0xFFFFB020),
  Color(0xFFF472B6),
  Color(0xFFA78BFA),
  Color(0xFF2DD4BF),
  Color(0xFFFB923C),
  Color(0xFFFF6B81),
];

/// Thick rounded progress bar (budget / category usage).
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.ratio, required this.color});
  final double ratio;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final value = ratio.isFinite ? ratio.clamp(0.0, 1.0) : 0.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 10,
        color: Theme.of(context).colorScheme.outlineVariant
            .withValues(alpha: 0.35),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: value,
            child: Container(
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One transaction row: category avatar, title, meta, signed amount.
class _TxRow extends StatelessWidget {
  const _TxRow({
    required this.app,
    required this.row,
    this.onTap,
    this.onLongPress,
  });
  final AppState app;
  final Map<String, Object?> row;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  @override
  Widget build(BuildContext context) {
    final income = row['type'] == 'income';
    final transfer = row['type'] == 'transfer';
    final (icon, color) = transfer
        ? (Icons.swap_horiz, _sky)
        : _catMeta('${row['category'] ?? 'Other'}');
    final amountColor = transfer
        ? Theme.of(context).colorScheme.onSurface
        : income
        ? _incomeColor(context)
        : _expenseColor(context);
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, size: 22, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${row['title'] ?? row['category'] ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${row['date'] ?? ''} • ${row['category'] ?? ''}'
                    '${transfer ? ' → ${row['subcategory'] ?? ''}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: _muted(context)),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 118),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${transfer
                      ? ''
                      : income
                      ? '+'
                      : '-'}${formatMoney(_amountOf(row), app.currency)}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: amountColor,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Category donut (pure CustomPainter, no chart dependency).
class _DonutPainter extends CustomPainter {
  const _DonutPainter(this.values, this.colors, this.track);
  final List<double> values;
  final List<Color> colors;
  final Color track;
  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<double>(0, (a, b) => a + b);
    final stroke = size.width * 0.17;
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawArc(rect, 0, pi * 2, false, base);
    if (total <= 0) return;
    var start = -pi / 2;
    final gap = values.length > 1 ? 0.035 : 0.0;
    for (var i = 0; i < values.length; i++) {
      final sweep = values[i] / total * pi * 2;
      if (sweep > gap) {
        canvas.drawArc(
          rect,
          start + gap / 2,
          sweep - gap,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..strokeCap = StrokeCap.butt
            ..color = colors[i % colors.length],
        );
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) {
    if (old.track != track || old.values.length != values.length) return true;
    for (var i = 0; i < values.length; i++) {
      if (old.values[i] != values[i]) return true;
    }
    return false;
  }
}

/// Income/expense pill inside the hero card.
class _HeroPill extends StatelessWidget {
  const _HeroPill({
    required this.label,
    required this.amount,
    required this.icon,
    required this.color,
  });
  final String label;
  final String amount;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: Colors.white70),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    amount,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Small quick-add shortcut (income / expense / transfer).
class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.tileColor,
  });
  final IconData icon;
  final String label;
  final Color color;
  final Color? tileColor;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    // Reference style: clean white tile, near-black icon disc.
    final bg = _cardBg(context);
    final fg = Theme.of(context).colorScheme.onSurface;
    return Material(
      color: bg,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(
          color: (tileColor ?? Theme.of(context).colorScheme.outlineVariant)
              .withValues(alpha: 0.55),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 16),
          child: Column(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: _dark(context)
                      ? color.withValues(alpha: 0.22)
                      : const Color(0xFF14181A),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  size: 22,
                  color: _dark(context) ? color : _lime,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Monthly trend bars (pure CustomPainter).
class _TrendPainter extends CustomPainter {
  const _TrendPainter(this.values, this.color, this.labelColor);
  final List<double> values;
  final Color color;
  final Color labelColor;
  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxV = values.fold<double>(0, (a, b) => b > a ? b : a);
    final slot = size.width / values.length;
    final barW = slot * 0.52;
    for (var i = 0; i < values.length; i++) {
      final h = maxV <= 0
          ? 4.0
          : max(4.0, values[i] / maxV * (size.height - 8));
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(i * slot + (slot - barW) / 2, size.height - h, barW, h),
        const Radius.circular(6),
      );
      canvas.drawRRect(
        rect,
        Paint()
          ..color = i == values.length - 1
              ? color
              : color.withValues(alpha: 0.55),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) =>
      old.values.toString() != values.toString() || old.color != color;
}

/// Section header with optional See All action.
Widget _sectionHeader(
  BuildContext context,
  String text, {
  String? actionLabel,
  VoidCallback? onAction,
}) => Padding(
  padding: const EdgeInsets.only(top: 24, bottom: 10),
  child: Row(
    children: [
      Expanded(
        child: Text(
          text,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ),
      if (actionLabel != null && onAction != null)
        TextButton(onPressed: onAction, child: Text('$actionLabel →')),
    ],
  ),
);

/// Budget card with progress bar and remaining-by-category amount.
/// Shared by the Overview preview and the Budgets tab.
Widget _budgetCard(
  BuildContext context,
  AppState app,
  Map<String, Object?> b,
  Map<String, double> spent,
) {
  final limit = _amountOf(b);
  final used = spent['${b['category']}'] ?? 0;
  final ratio = limit <= 0 ? 0.0 : used / limit;
  final remaining = limit - used;
  final over = ratio >= 1;
  final warn = ratio >= 0.8 && !over;
  final barColor = over
      ? _expenseColor(context)
      : warn
      ? _amber
      : _incomeColor(context);
  final alert = over
      ? ' ⚠️ අයවැය ඉක්මවා ඇත Over budget!'
      : warn
      ? ' ⚠️ 80% ඉක්මවා ඇත'
      : '';
  final (icon, color) = _catMeta('${b['category'] ?? 'Other'}');
  return _FinCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: _dark(context) ? 0.2 : 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 20, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${b['title'] ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${b['category'] ?? ''}$alert',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: _muted(context)),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: barColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${(ratio * 100).round()}%',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: barColor,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _ProgressBar(ratio: ratio, color: barColor),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                '${formatMoney(used, app.currency)} / '
                '${formatMoney(limit, app.currency)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: _muted(context)),
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 170),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  remaining >= 0
                      ? '${app.l.tr('ඉතිරිය', 'Remaining', '残り')} '
                            '${formatMoney(remaining, app.currency)}'
                      : '${app.l.tr('ඉක්මවා ඇත', 'Over by', '超過')} '
                            '${formatMoney(-remaining, app.currency)}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: remaining >= 0
                        ? _incomeColor(context)
                        : _expenseColor(context),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class FinanceScreen extends ConsumerStatefulWidget {
  const FinanceScreen({super.key});
  @override
  ConsumerState<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends ConsumerState<FinanceScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  // Tab indexes: 0 Overview, 1 Statistics, 2 Budget & Goals, 3 Records,
  // 4 Report PDF, then the remaining modules.
  static const _tabCount = 13;
  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: _tabCount, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _go(int i) => _tabs.animateTo(i);

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    String tr(String si, String en, String ja) => app.l.tr(si, en, ja);
    final labels = [
      tr('සාරාංශය', 'Overview', '概要'),
      tr('සංඛ්‍යාලේඛන', 'Statistics', '統計'),
      tr('අයවැය සහ ඉලක්ක', 'Budget & Goals', '予算と目標'),
      tr('වාර්තා', 'Records', '記録'),
      tr('වාර්තාව PDF', 'Report PDF', 'レポートPDF'),
      tr('ගිණුම්', 'Accounts', '口座'),
      tr('අයවැය වාර්තා', 'Budget records', '予算記録'),
      tr('ඉලක්ක', 'Goals', '目標'),
      tr('බිල්පත්', 'Bills', '請求'),
      tr('වැටුප', 'Salary', '給料'),
      tr('ඇස්තමේන්තුව', 'Estimator', '見積もり'),
      tr('ණය', 'Debts', '借金'),
      tr('පරිවර්තනය', 'Converter', '換算'),
    ];
    return Column(
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant
                  .withValues(alpha: 0.6),
            ),
          ),
          child: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            dividerColor: Colors.transparent,
            indicator: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              borderRadius: BorderRadius.circular(999),
            ),
            indicatorSize: TabBarIndicatorSize.tab,
            labelColor: Theme.of(context).colorScheme.onPrimary,
            unselectedLabelColor: Theme.of(context)
                .colorScheme
                .onSurfaceVariant,
            labelStyle: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
            splashBorderRadius: BorderRadius.circular(999),
            tabs: [for (final l in labels) Tab(text: l, height: 42)],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              _Overview(
                onSeeAll: () => _go(3),
                onViewReport: () => _go(1),
                onSetBudget: () => _go(2),
              ),
              const _Statistics(),
              const _Budgets(),
              const _Transactions(),
              const _Report(),
              const GenericModuleScreen(
                config: ModuleConfig(
                  table: 'accounts',
                  title: 'Accounts (manual balances)',
                  icon: Icons.account_balance,
                  categories: ['Cash', 'Bank', 'E-money', 'Other'],
                  showAmount: true,
                  dateLabel: 'Opened / ආරම්භය',
                  notice:
                      'Manual balances only — no bank passwords, no bank login. '
                      'Amount = opening balance. / අතින් සටහන් කරන ශේෂ පමණි.',
                ),
              ),
              const GenericModuleScreen(
                config: ModuleConfig(
                  table: 'budgets',
                  title: 'Budgets',
                  icon: Icons.pie_chart,
                  categories: ['Food', 'Transport', 'Rent', 'Study', 'Other'],
                  showAmount: true,
                  dateLabel: 'Month / මාසය',
                  extraFields: ['period'],
                ),
              ),
              const GenericModuleScreen(
                config: ModuleConfig(
                  table: 'savings_goals',
                  title: 'Savings goals',
                  icon: Icons.savings,
                  statuses: ['active', 'done'],
                  showAmount: true,
                  dateLabel: 'Target date / ඉලක්ක දිනය',
                  extraFields: ['saved_so_far'],
                ),
              ),
              const GenericModuleScreen(
                config: ModuleConfig(
                  table: 'bills',
                  title: 'Bills',
                  icon: Icons.receipt_long,
                  categories: [
                    'Rent',
                    'Utilities',
                    'Phone',
                    'Insurance',
                    'Other',
                  ],
                  statuses: ['unpaid', 'paid'],
                  showAmount: true,
                  dateLabel: 'Due date / ගෙවිය යුතු දිනය',
                  extraFields: ['recurring'],
                ),
              ),
              const GenericModuleScreen(
                config: ModuleConfig(
                  table: 'salary_records',
                  title: 'Salary records (actual)',
                  icon: Icons.payments,
                  statuses: ['estimated', 'actual'],
                  showAmount: true,
                  dateLabel: 'Payment date / ගෙවන දිනය',
                  extraFields: ['employer', 'hours', 'hourly_wage'],
                  notice: 'Mark records as estimated or actual. Estimates are not payroll. / ඇස්තමේන්තු සහ සැබෑ වැටුප වෙන් කර සටහන් කරන්න.',
                ),
              ),
              const _SalaryEstimator(),
              const GenericModuleScreen(
                config: ModuleConfig(
                  table: 'debts',
                  title: 'Debts & loans',
                  icon: Icons.handshake,
                  categories: ['Borrowed / ණයට ගත්', 'Lent / ණයට දුන්'],
                  statuses: ['active', 'repaid'],
                  showAmount: true,
                  dateLabel: 'Due date / ගෙවිය යුතු දිනය',
                  extraFields: ['person', 'repaid_so_far'],
                  notice: 'Record repayments in repaid_so_far; mark repaid when done.',
                ),
              ),
              const CurrencyConverter(),
            ],
          ),
        ),
      ],
    );
  }
}

class _Overview extends ConsumerStatefulWidget {
  const _Overview({this.onSeeAll, this.onViewReport, this.onSetBudget});
  final VoidCallback? onSeeAll;
  final VoidCallback? onViewReport;
  final VoidCallback? onSetBudget;
  @override
  ConsumerState<_Overview> createState() => _OverviewState();
}

class _OverviewState extends ConsumerState<_Overview> {
  Future<List<List<Map<String, Object?>>>>? _future;
  int? _futureRevision;
  List<List<Map<String, Object?>>>? _lastData;
  bool _hideBalance = false;

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final now = DateTime.now();
    final from = monthStart(now);
    final to = monthEnd(now);
    if (app.db == null) return _dbError(app, app.error);
    if (_future == null || _futureRevision != app.revision) {
      _futureRevision = app.revision;
      _future = Future.wait([
        app.db!.list('transactions', orderBy: 'date DESC'),
        app.db!.list('accounts'),
        app.db!.list('budgets'),
      ]);
    }
    return FutureBuilder<List<List<Map<String, Object?>>>>(
      future: _future,
      initialData: _lastData,
      builder: (context, snap) {
        if (snap.hasData) _lastData = snap.data;
        if (!snap.hasData) {
          if (snap.hasError) return _dbError(app, snap.error);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              for (final h in [64.0, 210.0, 96.0, 160.0])
                Container(
                  height: h,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(28),
                  ),
                ),
            ],
          );
        }
        final rows = snap.data![0];
        final budgets = snap.data![2];
        final balances = accountBalances(snap.data![1], rows);
        final totalBalance = balances.values.fold<double>(0, (a, b) => a + b);
        final s = summarizeFinance(rows, from: from, to: to);
        final inRange = rows.where((r) {
          final d = DateTime.tryParse('${r['date']}');
          return d != null && !d.isBefore(from) && !d.isAfter(to);
        }).toList();
        final cats = expenseByCategory(inRange);
        // Donut entries, largest first; tail beyond 6 folds into "Other".
        final sortedCats = cats.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        final donutEntries = sortedCats.length <= 7
            ? sortedCats
            : [
                ...sortedCats.take(6),
                MapEntry(
                  app.l.tr('වෙනත්', 'Other', 'その他'),
                  sortedCats.skip(6).fold<double>(0, (a, e) => a + e.value),
                ),
              ];
        final monthSpent = expenseByCategory(
          rows.where((r) {
            final d = DateTime.tryParse('${r['date']}');
            return d != null &&
                !d.isBefore(monthStart(now)) &&
                !d.isAfter(monthEnd(now));
          }).toList(),
        );
        final recent = rows.take(6).toList();
        return ListView(
          scrollCacheExtent: const ScrollCacheExtent.pixels(600),
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            // ---- Greeting header ----
            Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: _lime,
                  child: Text(
                    app.profileName.isEmpty
                        ? 'P'
                        : app.profileName.characters.first.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: _onLime,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${app.l.tr('ආයුබෝවන්', 'Hello', 'こんにちは')}, '
                        '${app.profileName}さん',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        app.l.tr(
                          'මුදල් බුද්ධිමත්ව කළමනාකරණය කරමු!',
                          "Let's manage your money smartly!",
                          'お金を賢く管理しましょう！',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: _muted(context)),
                      ),
                    ],
                  ),
                ),
                Stack(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.notifications_outlined),
                      onPressed: widget.onSetBudget,
                    ),
                    if (budgets.isNotEmpty)
                      Positioned(
                        right: 6,
                        top: 6,
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: const BoxDecoration(
                            color: _roseDeep,
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: Text(
                              '${budgets.length}',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 18),
            // ---- Total Balance card: near-black like premium finance
            // apps (reference), lime accent pill, no cartoon gradient.
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                color: _dark(context)
                    ? const Color(0xFF101410)
                    : const Color(0xFF111613),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.28),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  // Lime side bar, echoing the reference card edge.
                  Positioned(
                    right: -22,
                    top: 24,
                    bottom: 24,
                    child: Container(
                      width: 10,
                      decoration: const BoxDecoration(
                        color: _lime,
                        borderRadius: BorderRadius.horizontal(
                          left: Radius.circular(8),
                        ),
                      ),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              app.l.tr('මුළු ශේෂය', 'Total Balance', '合計残高'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              _hideBalance
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              color: Colors.white,
                              size: 20,
                            ),
                            onPressed: () =>
                                setState(() => _hideBalance = !_hideBalance),
                          ),
                        ],
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _hideBalance
                              ? '¥ ••••••'
                              : formatMoney(totalBalance, app.currency),
                          style: const TextStyle(
                            fontSize: 44,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: _lime,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${s.balance >= 0 ? '↑ +' : '↓ '}'
                          '${formatMoney(s.balance, app.currency)} '
                          '${app.l.tr('මෙම මාසයේ', 'this month', '今月')}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: _onLime,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _HeroPill(
                              label: app.l.tr('ආදායම', 'Income', '収入'),
                              amount: '+${formatMoney(s.income, app.currency)}',
                              icon: Icons.arrow_downward,
                              color: _lime,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _HeroPill(
                              label: app.l.tr('වියදම', 'Expenses', '支出'),
                              amount:
                                  '-${formatMoney(s.expense, app.currency)}',
                              icon: Icons.arrow_upward,
                              color: _rose,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            // ---- 4 colorful quick action tiles ----
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _QuickAction(
                    icon: Icons.add,
                    label: app.l.tr('ආදායම එක් කරන්න', 'Add Income', '収入を追加'),
                    color: const Color(0xFF00A651),
                    tileColor: const Color(0xFFD9F7C4),
                    onTap: () => _editTransaction(
                      context,
                      app,
                      null,
                      initialType: 'income',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _QuickAction(
                    icon: Icons.remove,
                    label: app.l.tr('වියදම එක් කරන්න', 'Add Expense', '支出を追加'),
                    color: const Color(0xFFE5484D),
                    tileColor: const Color(0xFFFFD9DE),
                    onTap: () => _editTransaction(
                      context,
                      app,
                      null,
                      initialType: 'expense',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _QuickAction(
                    icon: Icons.bar_chart,
                    label: app.l.tr('වාර්තාව බලන්න', 'View Report', 'レポート'),
                    color: const Color(0xFF2F7DE1),
                    tileColor: const Color(0xFFD6E9FF),
                    onTap: widget.onViewReport ?? () {},
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _QuickAction(
                    icon: Icons.track_changes,
                    label: app.l.tr('අයවැය සකසන්න', 'Set Budget', '予算設定'),
                    color: const Color(0xFF8B5CF6),
                    tileColor: const Color(0xFFE9DEFF),
                    onTap: widget.onSetBudget ?? () {},
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(64, 50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    icon: const Icon(Icons.swap_horiz),
                    label: Text(app.l.tr('මාරුව', 'Transfer', '振替')),
                    onPressed: () => _editTransaction(
                      context,
                      app,
                      null,
                      initialType: 'transfer',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    style: _limeButtonStyle(),
                    icon: const Icon(Icons.add),
                    label: Text(
                      app.l.tr('ගනුදෙනුවක්', 'Transaction', '取引'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: () => _editTransaction(context, app, null),
                  ),
                ),
              ],
            ),
            // ---- Accounts ----
            _sectionTitle(
              context,
              app.l.tr(
                'ගිණුම් ශේෂ (අතින්)',
                'Account balances (manual)',
                '口座残高（手動）',
              ),
            ),
            SizedBox(
              // Grow with the text scale so the balance label is
              // never clipped at large accessibility font sizes.
              height:
                  104 +
                  (MediaQuery.textScalerOf(context).scale(1) - 1)
                          .clamp(0.0, 1.0) *
                      110,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: balances.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) {
                  final e = balances.entries.elementAt(i);
                  return SizedBox(
                    width: 156,
                    child: _FinCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.account_balance,
                                size: 18,
                                color: _incomeColor(context),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  e.key,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              formatMoney(e.value, app.currency),
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: e.value < 0
                                    ? _expenseColor(context)
                                    : null,
                              ),
                            ),
                          ),
                          Text(
                            app.l.t('balance'),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: _muted(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            // ---- Category donut ----
            _sectionTitle(
              context,
              app.l.tr('වර්ගය අනුව වියදම්', 'Expenses by category', 'カテゴリ別支出'),
            ),
            _FinCard(
              child: donutEntries.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(
                        children: [
                          Icon(
                            Icons.donut_large,
                            size: 40,
                            color: _muted(context),
                          ),
                          const SizedBox(height: 10),
                          Text(app.l.t('noData'), textAlign: TextAlign.center),
                        ],
                      ),
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 112,
                          height: 112,
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _DonutPainter(
                                    [for (final e in donutEntries) e.value],
                                    _donutColors,
                                    Theme.of(context).colorScheme.outlineVariant
                                        .withValues(alpha: 0.35),
                                  ),
                                ),
                              ),
                              Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 26,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        app.l.t('expense'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: _muted(context),
                                        ),
                                      ),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          formatMoney(s.expense, app.currency),
                                          style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            children: [
                              for (var i = 0; i < donutEntries.length; i++)
                                Padding(
                                  padding: EdgeInsets.only(
                                    bottom: i == donutEntries.length - 1
                                        ? 0
                                        : 10,
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 10,
                                        height: 10,
                                        decoration: BoxDecoration(
                                          color:
                                              _donutColors[i %
                                                  _donutColors.length],
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          donutEntries[i].key,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        s.expense <= 0
                                            ? '0%'
                                            : '${(donutEntries[i].value / s.expense * 100).round()}%',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: _muted(context),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 92,
                                        ),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            formatMoney(
                                              donutEntries[i].value,
                                              app.currency,
                                            ),
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
            // ---- Budget remaining preview ----
            if (budgets.isNotEmpty) ...[
              _sectionTitle(
                context,
                app.l.tr(
                  'අයවැය ඉතිරිය (මෙම මාසය)',
                  'Budget remaining (this month)',
                  '予算の残り（今月）',
                ),
              ),
              for (final b in budgets.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _budgetCard(context, app, b, monthSpent),
                ),
            ],
            // ---- Recent transactions ----
            _sectionHeader(
              context,
              app.l.tr('මෑත ගනුදෙනු', 'Recent Transactions', '最近の取引'),
              actionLabel: app.l.tr('සියල්ල', 'See All', 'すべて'),
              onAction: widget.onSeeAll,
            ),
            _FinCard(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: recent.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(18),
                      child: Text(
                        app.l.t('noData'),
                        textAlign: TextAlign.center,
                      ),
                    )
                  : Column(
                      children: [
                        for (var i = 0; i < recent.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 1, indent: 72, endIndent: 16),
                          _TxRow(
                            app: app,
                            row: recent[i],
                            onTap: () =>
                                _editTransaction(context, app, recent[i]),
                          ),
                        ],
                      ],
                    ),
            ),
            const SizedBox(height: 20),
            // ---- Smart Tip ----
            Builder(
              builder: (context) {
                final top = sortedCats.isEmpty ? null : sortedCats.first;
                final tip = top != null && s.expense > 0
                    ? app.l.tr(
                        'මෙම මාසයේ වැඩිම වියදම ${top.key} සඳහායි. එය ටිකක් අඩු කරමු!',
                        'Your biggest expense this month is ${top.key}. Let\'s reduce it a little!',
                        '今月一番の支出は${top.key}です。少し減らしましょう！',
                      )
                    : s.balance >= 0
                    ? app.l.tr(
                        'හොඳයි! මෙම මාසයේ ඉතිරිය ධනාත්මකයි. ඉලක්කයකට දාන්න.',
                        'Great! You are saving this month. Put it toward a goal.',
                        '素晴らしい！今月は黒字です。目標に回しましょう。',
                      )
                    : app.l.tr(
                        'වියදම් ආදායමට වඩා වැඩියි. අයවැයක් සකසමු.',
                        'Expenses are above income. Let\'s set a budget.',
                        '支出が収入を超えています。予算を設定しましょう。',
                      );
                return Material(
                  color: const Color(0xFF14532D),
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: InkWell(
                    onTap: widget.onSetBudget,
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Row(
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: const BoxDecoration(
                              color: _lime,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.lightbulb, color: _onLime),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  app.l.tr(
                                    'ස්මාර්ට් උපදෙස',
                                    'Smart Tip',
                                    'スマートヒント',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  tip,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right, color: Colors.white),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(64, 52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              icon: const Icon(Icons.download),
              label: Text(app.l.tr('CSV අපනයනය', 'Export CSV', 'CSV書き出し')),
              onPressed: () async {
                final csv = transactionsToCsv(rows);
                String msg;
                try {
                  final dir = await getApplicationDocumentsDirectory();
                  final f = File(
                    '${dir.path}/mylife_finance_${fmtDate(DateTime.now())}.csv',
                  );
                  await f.writeAsString(csv);
                  msg = 'Saved: ${f.path}';
                } catch (e) {
                  await Clipboard.setData(ClipboardData(text: csv));
                  msg = 'CSV copied to clipboard (file save failed: $e)';
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(msg)));
                }
              },
            ),
          ],
        );
      },
    );
  }
}

/// Statistics: Monthly/Yearly/Custom pills, balance card, income/expense,
/// expense-by-category donut with legend %, monthly trend bars.
class _Statistics extends ConsumerStatefulWidget {
  const _Statistics();
  @override
  ConsumerState<_Statistics> createState() => _StatisticsState();
}

class _StatisticsState extends ConsumerState<_Statistics> {
  String _range = 'month';
  final _from = TextEditingController();
  final _to = TextEditingController();
  Future<List<List<Map<String, Object?>>>>? _future;
  int? _futureRevision;
  List<List<Map<String, Object?>>>? _lastData;
  String? _rangeError;

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final now = DateTime.now();
    final (from, to) = switch (_range) {
      'year' => (DateTime(now.year), DateTime(now.year, 12, 31, 23, 59)),
      'custom' => (
        parseStrictDate(_from.text) ?? monthStart(now),
        parseStrictDate(_to.text) ?? monthEnd(now),
      ),
      _ => (monthStart(now), monthEnd(now)),
    };
    if (app.db == null) return _dbError(app, app.error);
    if (_future == null || _futureRevision != app.revision) {
      _futureRevision = app.revision;
      _future = Future.wait([
        app.db!.list('transactions', orderBy: 'date DESC'),
        app.db!.list('accounts'),
      ]);
    }
    return FutureBuilder<List<List<Map<String, Object?>>>>(
      future: _future,
      initialData: _lastData,
      builder: (context, snap) {
        if (snap.hasData) _lastData = snap.data;
        if (!snap.hasData) {
          if (snap.hasError) return _dbError(app, snap.error);
          return const Center(child: CircularProgressIndicator());
        }
        final rows = snap.data![0];
        final balances = accountBalances(snap.data![1], rows);
        final totalBalance = balances.values.fold<double>(0, (a, b) => a + b);
        final s = summarizeFinance(rows, from: from, to: to);
        final prev = summarizeFinance(
          rows,
          from: DateTime(from.year, from.month - 1),
          to: DateTime(from.year, from.month, 0, 23, 59),
        );
        final inRange = rows.where((r) {
          final d = DateTime.tryParse('${r['date']}');
          return d != null && !d.isBefore(from) && !d.isAfter(to);
        }).toList();
        final cats = expenseByCategory(inRange);
        final sortedCats = cats.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        final donutEntries = sortedCats.length <= 7
            ? sortedCats
            : [
                ...sortedCats.take(6),
                MapEntry(
                  app.l.tr('වෙනත්', 'Other', 'その他'),
                  sortedCats.skip(6).fold<double>(0, (a, e) => a + e.value),
                ),
              ];
        // Last 6 months expense trend.
        final trendMonths = [
          for (var i = 5; i >= 0; i--) DateTime(now.year, now.month - i),
        ];
        final trend = [
          for (final m in trendMonths)
            summarizeFinance(
              rows,
              from: monthStart(m),
              to: monthEnd(m),
            ).expense,
        ];
        const monthNames = [
          'Jan',
          'Feb',
          'Mar',
          'Apr',
          'May',
          'Jun',
          'Jul',
          'Aug',
          'Sep',
          'Oct',
          'Nov',
          'Dec',
        ];
        Widget pill(String value, String label) {
          final selected = _range == value;
          return Expanded(
            child: Material(
              color: selected ? _lime : _cardBg(context),
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
                side: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant
                      .withValues(alpha: 0.5),
                ),
              ),
              child: InkWell(
                onTap: () => setState(() => _range = value),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? _onLime
                          : Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return ListView(
          scrollCacheExtent: const ScrollCacheExtent.pixels(600),
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Text(
              app.l.tr('සංඛ්‍යාලේඛන', 'Statistics', '統計'),
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                pill('month', app.l.tr('මාසික', 'Monthly', '月間')),
                const SizedBox(width: 10),
                pill('year', app.l.tr('වාර්ෂික', 'Yearly', '年間')),
                const SizedBox(width: 10),
                pill('custom', app.l.tr('අභිරුචි', 'Custom', 'カスタム')),
              ],
            ),
            if (_range == 'custom') ...[
              const SizedBox(height: 12),
              TextField(
                controller: _from,
                keyboardType: TextInputType.datetime,
                decoration: InputDecoration(
                  labelText: '${app.l.tr('සිට', 'From', '開始')} YYYY-MM-DD',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _to,
                keyboardType: TextInputType.datetime,
                decoration: InputDecoration(
                  labelText: '${app.l.tr('දක්වා', 'To', '終了')} YYYY-MM-DD',
                ),
              ),
              if (_rangeError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _rangeError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              FilledButton(
                style: _limeButtonStyle(),
                onPressed: () {
                  final f = parseStrictDate(_from.text.trim());
                  final t = parseStrictDate(_to.text.trim());
                  setState(() {
                    _rangeError = (f == null || t == null || t.isBefore(f))
                        ? app.l.tr(
                            'නිවැරදි දින පරාසයක් දාන්න (YYYY-MM-DD).',
                            'Enter a valid date range (YYYY-MM-DD).',
                            '正しい日付範囲を入力してください (YYYY-MM-DD)。',
                          )
                        : null;
                  });
                },
                child: Text(app.l.tr('යොදන්න', 'Apply', '適用')),
              ),
            ],
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF00C853),
                    Color(0xFF1B7A43),
                    Color(0xFF0B3D24),
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '↗ ${app.l.tr('මෙම මාසයේ ශේෂය', 'This Month Balance', '今月の残高')}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      formatMoney(totalBalance, app.currency),
                      style: const TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: _lime,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${s.balance - prev.balance >= 0 ? '↑ +' : '↓ '}'
                      '${formatMoney(s.balance - prev.balance, app.currency)} '
                      '${app.l.tr('ගිය මාසයට වඩා', 'vs last month', '先月比')}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: _onLime,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _FinCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: const BoxDecoration(
                                color: Color(0xFF00A651),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.arrow_downward,
                                size: 18,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                app.l.tr('මුළු ආදායම', 'Total Income', '総収入'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: _muted(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            formatMoney(s.income, app.currency),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _FinCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: const BoxDecoration(
                                color: Color(0xFFE5484D),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.arrow_upward,
                                size: 18,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                app.l.tr('මුළු වියදම', 'Total Expenses', '総支出'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: _muted(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            formatMoney(s.expense, app.currency),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            _sectionTitle(
              context,
              app.l.tr('වර්ගය අනුව වියදම්', 'Expense by Category', 'カテゴリ別支出'),
            ),
            _FinCard(
              child: donutEntries.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        app.l.t('noData'),
                        textAlign: TextAlign.center,
                      ),
                    )
                  : Row(
                      children: [
                        SizedBox(
                          width: 132,
                          height: 132,
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _DonutPainter(
                                    [for (final e in donutEntries) e.value],
                                    _donutColors,
                                    Theme.of(context).colorScheme.outlineVariant
                                        .withValues(alpha: 0.35),
                                  ),
                                ),
                              ),
                              Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 30,
                                    ),
                                    child: Text(
                                      formatMoney(s.expense, app.currency),
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            children: [
                              for (var i = 0; i < donutEntries.length; i++)
                                Padding(
                                  padding: EdgeInsets.only(
                                    bottom: i == donutEntries.length - 1
                                        ? 0
                                        : 10,
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 10,
                                        height: 10,
                                        decoration: BoxDecoration(
                                          color:
                                              _donutColors[i %
                                                  _donutColors.length],
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          donutEntries[i].key,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        s.expense <= 0
                                            ? '0%'
                                            : '${(donutEntries[i].value / s.expense * 100).round()}%',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
            _sectionTitle(
              context,
              app.l.tr('මාසික ප්‍රවණතාව', 'Monthly Trend', '月次推移'),
            ),
            _FinCard(
              child: Column(
                children: [
                  SizedBox(
                    height: 150,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _TrendPainter(
                        trend,
                        const Color(0xFF00C853),
                        _muted(context),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final m in trendMonths)
                        Expanded(
                          child: Text(
                            monthNames[m.month - 1],
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: _muted(context),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Transactions extends ConsumerStatefulWidget {
  const _Transactions();
  @override
  ConsumerState<_Transactions> createState() => _TxState();
}

class _TxState extends ConsumerState<_Transactions> {
  String _query = '';
  Future<List<Map<String, Object?>>>? _future;
  int? _futureRevision;
  List<Map<String, Object?>>? _lastData;

  String _dayLabel(AppState app, String dateStr) {
    final d = DateTime.tryParse(dateStr);
    if (d == null) return dateStr;
    final now = DateTime.now();
    if (isSameDay(d, now)) return app.l.t('today');
    if (isSameDay(d, now.subtract(const Duration(days: 1)))) {
      return app.l.tr('ඊයේ', 'Yesterday', '昨日');
    }
    return dateStr;
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (app.db == null) return _dbError(app, app.error);
    if (_future == null || _futureRevision != app.revision) {
      _futureRevision = app.revision;
      _future = app.db!.list('transactions', orderBy: 'date DESC, id DESC');
    }
    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: app.l.t('search'),
                filled: true,
                fillColor: _cardBg(context),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant
                        .withValues(alpha: 0.6),
                  ),
                ),
              ),
              onChanged: (v) => setState(() => _query = v.toLowerCase()),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, Object?>>>(
              future: _future,
              initialData: _lastData,
              builder: (context, snap) {
                if (snap.hasData) _lastData = snap.data;
                if (!snap.hasData) {
                  if (snap.hasError) return _dbError(app, snap.error);
                  return const Center(child: CircularProgressIndicator());
                }
                var rows = snap.data!;
                if (_query.isNotEmpty) {
                  rows = rows
                      .where(
                        (r) =>
                            '${r['title']} ${r['category']} ${r['type']} '
                                    '${r['note']} ${r['account']} ${r['subcategory']}'
                                .toLowerCase()
                                .contains(_query),
                      )
                      .toList();
                }
                if (rows.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.receipt_long,
                            size: 52,
                            color: _muted(context),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            _query.isEmpty
                                ? app.l.t('noData')
                                : app.l.tr(
                                    'ගැළපෙන වාර්තා නැත.',
                                    'No matching records.',
                                    '一致する記録がありません。',
                                  ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  );
                }
                // Group by calendar date (rows arrive newest-first).
                final groups = <String, List<Map<String, Object?>>>{};
                for (final r in rows) {
                  final raw = '${r['date'] ?? ''}';
                  final key = raw.length >= 10 ? raw.substring(0, 10) : raw;
                  groups.putIfAbsent(key, () => []).add(r);
                }
                final days = groups.entries.toList();
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                  itemCount: days.length,
                  itemBuilder: (context, gi) {
                    final day = days[gi];
                    var net = 0.0;
                    for (final r in day.value) {
                      if (r['type'] == 'income') net += _amountOf(r);
                      if (r['type'] == 'expense') net -= _amountOf(r);
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(
                              left: 4,
                              right: 4,
                              bottom: 8,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _dayLabel(app, day.key),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: _muted(context),
                                    ),
                                  ),
                                ),
                                Text(
                                  '${net > 0 ? '+' : ''}'
                                  '${formatMoney(net, app.currency)}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: net < 0
                                        ? _expenseColor(context)
                                        : _incomeColor(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _FinCard(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(
                              children: [
                                for (var i = 0; i < day.value.length; i++) ...[
                                  if (i > 0)
                                    const Divider(
                                      height: 1,
                                      indent: 72,
                                      endIndent: 16,
                                    ),
                                  _TxRow(
                                    app: app,
                                    row: day.value[i],
                                    onTap: () => _editTransaction(
                                      context,
                                      app,
                                      day.value[i],
                                    ),
                                    onLongPress: () async {
                                      final r = day.value[i];
                                      if (_idOf(r) == null) return;
                                      if (await confirmDialog(
                                        context,
                                        app.l.t('delete'),
                                        '${r['title'] ?? ''}',
                                      )) {
                                        try {
                                          await app.deleteWithTrash(
                                            'transactions',
                                            r,
                                          );
                                        } catch (e) {
                                          if (context.mounted) {
                                            showSaveErrorSnack(context, app, e);
                                          }
                                        }
                                      }
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        backgroundColor: _lime,
        foregroundColor: _onLime,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        onPressed: () => _editTransaction(context, app, null),
        icon: const Icon(Icons.add),
        label: Text(
          app.l.t('add'),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

/// Add/edit a transaction. Shared by the Records tab and the
/// Overview quick-add actions so CRUD/validation stay identical.
/// Guarded against re-entry: double-tapping Add used to stack two
/// dialogs and saving both duplicated the transaction.
bool _editingTransaction = false;

Future<void> _editTransaction(
  BuildContext context,
  AppState app,
  Map<String, Object?>? existing, {
  String? initialType,
}) async {
  if (_editingTransaction || app.db == null) return;
  _editingTransaction = true;
  try {
    await _editTransactionInner(
      context,
      app,
      existing,
      initialType: initialType,
    );
  } finally {
    _editingTransaction = false;
  }
}

Future<void> _editTransactionInner(
  BuildContext context,
  AppState app,
  Map<String, Object?>? existing, {
  String? initialType,
}) async {
  if (app.db == null) return;
  final title = TextEditingController(text: '${existing?['title'] ?? ''}');
  final amount = TextEditingController(
    // Missing/invalid stored amount starts empty (prompting a real
    // value) instead of "0.0", which validation then rejected.
    text: existing == null || parseAmount('${existing['amount'] ?? ''}') == null
        ? ''
        : '${_amountOf(existing)}',
  );
  final date = TextEditingController(
    text: '${existing?['date'] ?? fmtDate(DateTime.now())}',
  );
  final note = TextEditingController(text: '${existing?['note'] ?? ''}');
  var type = '${existing?['type'] ?? initialType ?? 'expense'}';
  if (!['income', 'expense', 'transfer'].contains(type)) type = 'expense';
  var category = '${existing?['category'] ?? 'Food'}';
  var account = '${existing?['account'] ?? 'Cash'}';
  final subcategory = TextEditingController(
    text: '${existing?['subcategory'] ?? ''}',
  );
  String? receiptPath = existing?['receipt_path'] is String
      ? existing!['receipt_path'] as String
      : null;
  String? formError;
  var dialogOpen = true;
  try {
    // Fetch once: reused for account names, category suggestion,
    // frequent amounts and the duplicate check (no per-keystroke DB
    // queries, no FutureBuilder reload inside the dialog).
    final txRows = await app.db!.list('transactions');
    final accountRows = await app.db!.list('accounts');
    final accountNames = <String>{
      'Cash',
      ...accountRows
          .map((a) => '${a['title'] ?? ''}')
          .where((a) => a.isNotEmpty),
      account,
    }.toList();
    const cats = [
      'Salary',
      'Food',
      'Transport',
      'Rent',
      'Utilities',
      'Study',
      'Shopping',
      'Health',
      'Entertainment',
      'Other',
    ];
    if (!cats.contains(category)) category = 'Other';
    if (!context.mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          void safeSet(VoidCallback fn) {
            if (dialogOpen && ctx.mounted) setS(fn);
          }

          String? validate() {
            // parseAmount rejects NaN/Infinity/absurd magnitudes.
            final amt = parseAmount(amount.text);
            if (amt == null || amt <= 0) {
              return app.l.tr(
                '0 ට වැඩි නිවැරදි මුදලක් දාන්න.',
                'Enter a valid amount greater than 0.',
                '0より大きい正しい金額を入力してください。',
              );
            }
            if (parseStrictDate(date.text.trim()) == null) {
              return app.l.tr(
                'දිනය YYYY-MM-DD ලෙස දාන්න.',
                'Enter the date as YYYY-MM-DD.',
                '日付を YYYY-MM-DD 形式で入力してください。',
              );
            }
            if (type == 'transfer' &&
                (subcategory.text.trim().isEmpty ||
                    subcategory.text.trim() == account)) {
              return app.l.tr(
                'ලබන ගිණුම වෙනස් ගිණුමක් විය යුතුයි.',
                'Choose a different destination account.',
                '別の送金先口座を選んでください。',
              );
            }
            return null;
          }

          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            title: Text(existing == null ? app.l.t('add') : app.l.t('edit')),
            content: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (formError != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          formError!,
                          style: TextStyle(
                            color: Theme.of(ctx).colorScheme.error,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                          value: 'income',
                          label: Text(app.l.t('income')),
                        ),
                        ButtonSegment(
                          value: 'expense',
                          label: Text(app.l.t('expense')),
                        ),
                        ButtonSegment(
                          value: 'transfer',
                          label: Text(app.l.tr('මාරුව', 'Transfer', '振替')),
                        ),
                      ],
                      selected: {type},
                      onSelectionChanged: (v) => safeSet(() => type = v.first),
                    ),
                    TextField(
                      controller: title,
                      decoration: InputDecoration(labelText: app.l.t('title')),
                      onChanged: (v) {
                        final suggested = suggestCategory(v, txRows);
                        if (suggested != null &&
                            cats.contains(suggested) &&
                            suggested != category) {
                          safeSet(() => category = suggested);
                        }
                      },
                    ),
                    if (frequentAmounts(txRows).isNotEmpty)
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final a in frequentAmounts(txRows))
                            ActionChip(
                              label: Text(formatMoney(a, app.currency)),
                              onPressed: () => safeSet(
                                () => amount.text = a.toStringAsFixed(0),
                              ),
                            ),
                        ],
                      ),
                    DropdownButtonFormField<String>(
                      initialValue: category,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: app.l.t('category'),
                      ),
                      items: cats
                          .map(
                            (c) => DropdownMenuItem(value: c, child: Text(c)),
                          )
                          .toList(),
                      onChanged: (v) => safeSet(() => category = v ?? 'Other'),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: account,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: app.l.tr(
                          'ගිණුම (සිට)',
                          'Account (from)',
                          '口座（出金元）',
                        ),
                      ),
                      items: accountNames
                          .map(
                            (a) => DropdownMenuItem(value: a, child: Text(a)),
                          )
                          .toList(),
                      onChanged: (v) => safeSet(() => account = v ?? 'Cash'),
                    ),
                    TextField(
                      controller: subcategory,
                      decoration: InputDecoration(
                        labelText: type == 'transfer'
                            ? app.l.tr('ලබන ගිණුම', 'To account', '送金先口座')
                            : app.l.tr('උප වර්ගය', 'Subcategory', 'サブカテゴリ'),
                      ),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.receipt),
                      label: Text(
                        receiptPath == null
                            ? app.l.tr(
                                'රිසිට්පත එක් කරන්න',
                                'Add receipt photo',
                                'レシート写真を追加',
                              )
                            : receiptPath!.split('/').last,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: () async {
                        final f = await FilePicker.pickFile(
                          type: FileType.image,
                        );
                        final path = f?.path;
                        if (path == null) return;
                        safeSet(() => receiptPath = path);
                        // On-device receipt OCR: guess total; user confirms.
                        TextRecognizer? recognizer;
                        try {
                          recognizer = TextRecognizer(
                            script: TextRecognitionScript.japanese,
                          );
                          final result = await recognizer.processImage(
                            InputImage.fromFilePath(path),
                          );
                          final numbers =
                              RegExp(r'[0-9][0-9,]{2,}')
                                  .allMatches(result.text)
                                  .map(
                                    (m) => double.tryParse(
                                      m.group(0)!.replaceAll(',', ''),
                                    ),
                                  )
                                  .whereType<double>()
                                  .toList()
                                ..sort();
                          if (numbers.isNotEmpty && amount.text.isEmpty) {
                            safeSet(
                              () =>
                                  amount.text = numbers.last.toStringAsFixed(0),
                            );
                          }
                          if (title.text.isEmpty &&
                              result.text.trim().isNotEmpty) {
                            safeSet(
                              () => title.text = result.text
                                  .trim()
                                  .split('\n')
                                  .first,
                            );
                          }
                        } catch (_) {
                          // OCR optional; manual entry still works.
                        } finally {
                          await recognizer?.close();
                        }
                      },
                    ),
                    TextField(
                      controller: amount,
                      autofocus: existing == null,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: '${app.l.t('amount')} (${app.currency})',
                      ),
                    ),
                    TextField(
                      controller: date,
                      keyboardType: TextInputType.datetime,
                      decoration: InputDecoration(
                        labelText: '${app.l.t('date')} YYYY-MM-DD',
                      ),
                    ),
                    TextField(
                      controller: note,
                      decoration: InputDecoration(labelText: app.l.t('notes')),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(app.l.t('cancel')),
              ),
              FilledButton(
                onPressed: () {
                  final error = validate();
                  if (error != null) {
                    safeSet(() => formError = error);
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                child: Text(app.l.t('save')),
              ),
            ],
          );
        },
      ),
    );
    dialogOpen = false;
    if (saved != true) return;
    final amt = parseAmount(amount.text);
    if (amt == null || amt <= 0) return;
    final row = {
      'type': type,
      'account': account,
      'subcategory': subcategory.text.trim(),
      'receipt_path': receiptPath,
      'category': category,
      'title': title.text.trim().isEmpty ? category : title.text.trim(),
      'amount': amt,
      'date': fmtDate(DateTime.tryParse(date.text.trim()) ?? DateTime.now()),
      'note': note.text.trim(),
    };
    if (existing == null) {
      final dup = looksLikeDuplicate(
        row['title'] as String,
        amt,
        DateTime.tryParse(date.text.trim()) ?? DateTime.now(),
        txRows,
      );
      if (dup && context.mounted) {
        final proceed = await confirmDialog(
          context,
          app.l.tr('අනුපිටපතක් විය හැක', 'Possible duplicate?', '重複の可能性があります'),
          app.l.tr(
            'සමාන වාර්තාවක් දින 3ක් තුළ ඇත. එසේ වුවත් සුරකින්නද?',
            'A similar record exists within 3 days. Save anyway?',
            '3日以内に似た記録があります。それでも保存しますか？',
          ),
        );
        if (!proceed) return;
      }
      await app.db!.insert('transactions', row);
    } else {
      final id = _idOf(existing);
      if (id == null) return;
      final changed = await app.db!.update('transactions', id, row);
      if (changed == 0) {
        throw StateError('This record no longer exists. Please reopen.');
      }
    }
    app.bump();
    if (context.mounted) showSavedSnack(context, app);
    if (type == 'expense') {
      // Already saved: a budget-alert failure must not fall into the
      // catch below and tell the user "Could not save" (they would
      // re-enter it and duplicate the transaction).
      try {
        await FinanceReminders.checkBudgetAlert(app, category);
      } catch (_) {}
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            app.l.tr(
              'සුරකින්න බැරි වුණා. නැවත උත්සාහ කරන්න.',
              'Could not save. Please try again.',
              '保存できませんでした。もう一度お試しください。',
            ),
          ),
        ),
      );
    }
  } finally {
    dialogOpen = false;
    disposeControllersLater([title, amount, date, note, subcategory]);
  }
}

class _SalaryEstimator extends ConsumerStatefulWidget {
  const _SalaryEstimator();
  @override
  ConsumerState<_SalaryEstimator> createState() => _EstState();
}

class _EstState extends ConsumerState<_SalaryEstimator> {
  final _wage = TextEditingController(text: '1100');
  final _hours = TextEditingController(text: '80');
  final _ot = TextEditingController(text: '0');
  final _night = TextEditingController(text: '0');
  final _otMul = TextEditingController(text: '1.25');
  final _nightMul = TextEditingController(text: '1.25');
  final _dedRate = TextEditingController(text: '0');
  final _fixed = TextEditingController(text: '0');
  SalaryEstimate? _result;

  @override
  void dispose() {
    for (final c in [
      _wage,
      _hours,
      _ot,
      _night,
      _otMul,
      _nightMul,
      _dedRate,
      _fixed,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // parseAmount tolerates commas (1,100) and rejects NaN/Infinity;
  // negative or invalid input counts as 0.
  double _n(TextEditingController c) {
    final v = parseAmount(c.text) ?? 0;
    return v > 0 ? v : 0;
  }

  bool _savingEstimate = false;

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    Widget field(String label, TextEditingController c) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: label,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
    );
    return ListView(
      scrollCacheExtent: const ScrollCacheExtent.pixels(600),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      children: [
        Card(
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'ESTIMATE ONLY / ඇස්තමේන්තුවක් පමණි — this is not actual payroll. '
              'Tax and deduction assumptions are yours to configure; MyLife OS does not invent employer payroll rules.',
            ),
          ),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.work_history),
          label: const Text(
            'මෙම මාසයේ Work shifts වලින් පැය ගන්න Load hours from shifts',
          ),
          onPressed: () async {
            if (app.db == null) return;
            final now = DateTime.now();
            final List<Map<String, Object?>> shifts;
            try {
              shifts = await app.db!.list('work_shifts');
            } catch (e) {
              if (context.mounted) showSaveErrorSnack(context, app, e);
              return;
            }
            var totalMinutes = 0.0;
            var otMinutes = 0.0;
            var nightMinutes = 0.0;
            for (final sh in shifts) {
              final start = DateTime.tryParse('${sh['start_at'] ?? ''}');
              final end = DateTime.tryParse('${sh['end_at'] ?? ''}');
              if (start == null || end == null) continue;
              if (start.isBefore(monthStart(now)) ||
                  start.isAfter(monthEnd(now))) {
                continue;
              }
              // finiteAmount: a string break/wage from an import used
              // to throw on the `as num?` cast.
              final mins =
                  end.difference(start).inMinutes -
                  finiteAmount(sh['break_minutes']);
              if (mins <= 0) continue;
              totalMinutes += mins;
              if (sh['overtime'] == 1) otMinutes += mins;
              if (sh['night'] == 1) nightMinutes += mins;
              final wage = finiteAmount(sh['hourly_wage']);
              if (wage > 0) _wage.text = wage.toStringAsFixed(0);
            }
            if (!mounted) return;
            setState(() {
              _hours.text = (totalMinutes / 60).toStringAsFixed(1);
              _ot.text = (otMinutes / 60).toStringAsFixed(1);
              _night.text = (nightMinutes / 60).toStringAsFixed(1);
            });
          },
        ),
        field('Hourly wage (${app.currency}) / පැයක වැටුප', _wage),
        field('Regular hours / සාමාන්‍ය පැය', _hours),
        field('Overtime hours / අතිකාල පැය', _ot),
        field('Night hours / රාත්‍රී පැය', _night),
        field('Overtime multiplier / අතිකාල ගුණකය', _otMul),
        field('Night multiplier / රාත්‍රී ගුණකය', _nightMul),
        field('Deduction rate % (your assumption) / අඩු කිරීම %', _dedRate),
        field('Fixed deductions / ස්ථාවර අඩු කිරීම්', _fixed),
        FilledButton(
          style: _limeButtonStyle(),
          onPressed: () => setState(
            () => _result = estimateSalary(
              hourlyWage: _n(_wage),
              regularHours: _n(_hours),
              overtimeHours: _n(_ot),
              nightHours: _n(_night),
              overtimeMultiplier: _n(_otMul),
              nightMultiplier: _n(_nightMul),
              deductionRatePercent: _n(_dedRate),
              fixedDeductions: _n(_fixed),
            ),
          ),
          child: const Text('Calculate estimate / ඇස්තමේන්තුව ගණනය කරන්න'),
        ),
        if (_result != null) ...[
          const SizedBox(height: 12),
          Text('Base / මූලික: ${formatMoney(_result!.basePay, app.currency)}'),
          Text(
            'Overtime / අතිකාල: ${formatMoney(_result!.overtimePay, app.currency)}',
          ),
          Text(
            'Night / රාත්‍රී: ${formatMoney(_result!.nightPay, app.currency)}',
          ),
          Text('Gross estimate: ${formatMoney(_result!.gross, app.currency)}'),
          Text(
            'Deductions (assumed): ${formatMoney(_result!.deductions, app.currency)}',
          ),
          Text(
            'Net estimate / ශුද්ධ ඇස්තමේන්තුව: ${formatMoney(_result!.netEstimate, app.currency)}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          OutlinedButton(
            // Disabled while saving so a double-tap cannot duplicate.
            onPressed: _savingEstimate
                ? null
                : () async {
                    // Never save a negative or non-finite estimate as
                    // a salary record. The in-closure guard covers a
                    // second tap before the disabled state rebuilds.
                    if (app.db == null || _result == null || _savingEstimate) {
                      return;
                    }
                    if (!_result!.netEstimate.isFinite ||
                        _result!.netEstimate <= 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Net estimate must be greater than 0 to save.',
                          ),
                        ),
                      );
                      return;
                    }
                    setState(() => _savingEstimate = true);
                    try {
                      await app.db!.insert('salary_records', {
                        'title': 'Salary estimate ${fmtDate(DateTime.now())}',
                        'status': 'estimated',
                        'amount': _result!.netEstimate,
                        'date': fmtDate(DateTime.now()),
                        // jsonEncode: raw interpolation broke the JSON (and
                        // hid the fields) if the text contained a quote.
                        'extra': jsonEncode({
                          'hours': _hours.text.trim(),
                          'hourly_wage': _wage.text.trim(),
                        }),
                        'note': 'Estimate only, not actual payroll',
                      });
                      app.bump();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Saved as estimated salary record / සුරකින ලදී',
                            ),
                          ),
                        );
                      }
                    } catch (e) {
                      if (context.mounted) showSaveErrorSnack(context, app, e);
                    } finally {
                      if (mounted) {
                        setState(() => _savingEstimate = false);
                      } else {
                        _savingEstimate = false;
                      }
                    }
                  },
            child: const Text(
              'Save as estimated record / ඇස්තමේන්තුවක් ලෙස සුරකින්න',
            ),
          ),
        ],
      ],
    );
  }
}

/// Budgets with progress + alerts, computed from this month's expenses.
class _Budgets extends ConsumerStatefulWidget {
  const _Budgets();
  @override
  ConsumerState<_Budgets> createState() => _BudgetsState();
}

class _BudgetsState extends ConsumerState<_Budgets> {
  Future<List<List<Map<String, Object?>>>>? _future;
  int? _futureRevision;
  List<List<Map<String, Object?>>>? _lastData;
  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final now = DateTime.now();
    if (app.db == null) return _dbError(app, app.error);
    if (_future == null || _futureRevision != app.revision) {
      _futureRevision = app.revision;
      _future = Future.wait([
        app.db!.list('budgets'),
        app.db!.list('transactions'),
        app.db!.list('savings_goals'),
      ]);
    }
    return FutureBuilder<List<List<Map<String, Object?>>>>(
      future: _future,
      initialData: _lastData,
      builder: (context, snap) {
        if (snap.hasData) _lastData = snap.data;
        if (!snap.hasData) {
          if (snap.hasError) return _dbError(app, snap.error);
          return const Center(child: CircularProgressIndicator());
        }
        final budgets = snap.data![0];
        final tx = snap.data![1].where((r) {
          final d = DateTime.tryParse('${r['date']}');
          return d != null &&
              !d.isBefore(monthStart(now)) &&
              !d.isAfter(monthEnd(now));
        }).toList();
        final spent = expenseByCategory(tx);
        final goals = snap.data!.length > 2
            ? snap.data![2]
            : const <Map<String, Object?>>[];
        if (budgets.isEmpty && goals.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.pie_chart, size: 52, color: _muted(context)),
                  const SizedBox(height: 14),
                  Text(
                    app.l.tr(
                      'අයවැය වාර්තා tab එකෙන් අයවැය එක් කරන්න.',
                      'Add budgets in the Budget records tab.',
                      '予算記録タブで予算を追加してください。',
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          );
        }
        var totalLimit = 0.0;
        var totalUsed = 0.0;
        for (final b in budgets) {
          totalLimit += _amountOf(b);
          totalUsed += spent['${b['category']}'] ?? 0;
        }
        final totalRemaining = totalLimit - totalUsed;
        final totalRatio = totalLimit <= 0 ? 0.0 : totalUsed / totalLimit;
        return ListView(
          scrollCacheExtent: const ScrollCacheExtent.pixels(600),
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Text(
              app.l.tr('අයවැය සහ ඉලක්ක', 'Budget & Goals', '予算と目標'),
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF2A3D14),
                    Color(0xFF16210D),
                    Color(0xFF0E120B),
                  ],
                ),
                border: Border.all(color: _lime.withValues(alpha: 0.28)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '🎯 ${app.l.tr('මාසික අයවැය', 'Monthly Budget', '月予算')} '
                    '(${fmtDate(monthStart(now))})',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white70,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      formatMoney(totalLimit, app.currency),
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        color: totalRemaining < 0 ? _rose : Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${app.l.tr('වියදම් කර ඇත', 'Spent', '使用済み')}: '
                    '${formatMoney(totalUsed, app.currency)} / '
                    '${formatMoney(totalLimit, app.currency)} · '
                    '${app.l.tr('ඉතිරිය', 'Remaining', '残り')} '
                    '${formatMoney(totalRemaining, app.currency)} '
                    '(${(totalRatio * 100).round()}%)',
                    style: const TextStyle(fontSize: 13, color: Colors.white70),
                  ),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      height: 10,
                      color: Colors.white.withValues(alpha: 0.14),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: totalRatio.isFinite
                              ? totalRatio.clamp(0.0, 1.0)
                              : 0,
                          child: Container(
                            decoration: BoxDecoration(
                              color: totalRatio >= 1 ? _rose : _lime,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (goals.isNotEmpty) ...[
              _sectionTitle(
                context,
                app.l.tr('ඉතිරි කිරීමේ ඉලක්කය', 'Savings Goal', '貯金目標'),
              ),
              for (final g in goals)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Builder(
                    builder: (context) {
                      final target = _amountOf(g);
                      // saved_so_far lives in the extra JSON (generic
                      // module field), not a column: reading g[...] made
                      // progress always show 0. parseAmount also
                      // tolerates commas and rejects NaN.
                      final saved =
                          parseAmount(
                            '${AppDb.decodeExtra(g['extra'])['saved_so_far'] ?? g['saved_so_far'] ?? ''}',
                          ) ??
                          0;
                      final ratio = target <= 0 ? 0.0 : saved / target;
                      return _FinCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Text(
                                  '🐷',
                                  style: TextStyle(fontSize: 26),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        app.l.tr(
                                          'ඉතිරි කිරීමේ ඉලක්කය',
                                          'Savings Goal',
                                          '貯金目標',
                                        ),
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: _muted(context),
                                        ),
                                      ),
                                      Text(
                                        '${g['title'] ?? ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.flight_takeoff, size: 30),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              '${formatMoney(saved, app.currency)} / '
                              '${formatMoney(target, app.currency)}',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _ProgressBar(
                              ratio: ratio,
                              color: const Color(0xFF00C853),
                            ),
                            const SizedBox(height: 6),
                            Align(
                              alignment: Alignment.centerRight,
                              child: Text(
                                '${(ratio * 100).round()}%',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: _muted(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
            _sectionHeader(
              context,
              app.l.tr('වියදම් වර්ග', 'Expense Categories', '支出カテゴリ'),
            ),
            _FinCard(
              child: spent.isEmpty
                  ? Text(app.l.t('noData'), textAlign: TextAlign.center)
                  : Column(
                      children: [
                        for (final e
                            in (spent.entries.toList()
                              ..sort((a, b) => b.value.compareTo(a.value))))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Builder(
                              builder: (context) {
                                final totalSpent = spent.values.fold<double>(
                                  0,
                                  (a, b) => a + b,
                                );
                                final pct = totalSpent <= 0
                                    ? 0.0
                                    : e.value / totalSpent;
                                final (icon, color) = _catMeta(e.key);
                                return Row(
                                  children: [
                                    Container(
                                      width: 42,
                                      height: 42,
                                      decoration: BoxDecoration(
                                        color: color,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Icon(
                                        icon,
                                        size: 21,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            e.key,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 7),
                                          _ProgressBar(
                                            ratio: pct,
                                            color: color,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          formatMoney(e.value, app.currency),
                                          style: const TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Text(
                                          '${(pct * 100).round()}%',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: _muted(context),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                      ],
                    ),
            ),
            _sectionTitle(
              context,
              app.l.tr(
                'වර්ගය අනුව ඉතිරිය',
                'Remaining by category',
                'カテゴリ別の残り',
              ),
            ),
            for (final b in budgets)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _budgetCard(context, app, b, spent),
              ),
          ],
        );
      },
    );
  }
}

/// Account balances: opening balance + income - expenses ± transfers.
Map<String, double> accountBalances(
  List<Map<String, Object?>> accounts,
  List<Map<String, Object?>> transactions,
) {
  final balances = <String, double>{'Cash': 0};
  String nameOf(Object? v) {
    final s = '${v ?? ''}'.trim();
    return s.isEmpty ? 'Cash' : s;
  }

  for (final a in accounts) {
    // Sum, don't overwrite: two accounts with the same title used to
    // lose the first opening balance from the total.
    final name = nameOf(a['title']);
    balances[name] = (balances[name] ?? 0) + _amountOf(a);
  }
  for (final t in transactions) {
    final amt = _amountOf(t);
    final account = nameOf(t['account']);
    balances.putIfAbsent(account, () => 0);
    switch (t['type']) {
      case 'income':
        balances[account] = balances[account]! + amt;
      case 'expense':
        balances[account] = balances[account]! - amt;
      case 'transfer':
        balances[account] = balances[account]! - amt;
        final to = '${t['subcategory'] ?? ''}';
        if (to.isNotEmpty) {
          balances[to] = (balances[to] ?? 0) + amt;
        }
    }
  }
  return balances;
}

/// Monthly report: remaining by category + PDF save/share.
class _Report extends ConsumerStatefulWidget {
  const _Report();
  @override
  ConsumerState<_Report> createState() => _ReportState();
}

class _ReportState extends ConsumerState<_Report> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  bool _busy = false;
  Future<List<List<Map<String, Object?>>>>? _future;
  int? _futureRevision;
  List<List<Map<String, Object?>>>? _lastData;

  Future<void> _makePdf(AppState app, {required bool share}) async {
    if (_busy || app.db == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final tx = await app.db!.list('transactions');
      final budgets = await app.db!.list('budgets');
      final accounts = await app.db!.list('accounts');
      final regular = await rootBundle.load(
        'assets/fonts/NotoSansSinhala-Regular.ttf',
      );
      final bold = await rootBundle.load(
        'assets/fonts/NotoSansSinhala-Bold.ttf',
      );
      final bytes = await buildMonthlyReportPdf(
        month: _month,
        currency: app.currency,
        transactions: tx,
        budgets: budgets,
        balances: accountBalances(accounts, tx),
        sinhalaRegular: regular.buffer.asUint8List(),
        sinhalaBold: bold.buffer.asUint8List(),
      );
      final name =
          'MyLifeOS_${_month.year}-${_month.month.toString().padLeft(2, '0')}_Report.pdf';
      if (share) {
        await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(bytes, name: name, mimeType: 'application/pdf'),
            ],
            subject: name,
          ),
        );
      } else {
        final dir = await getApplicationDocumentsDirectory();
        final f = File('${dir.path}/$name');
        await f.writeAsBytes(bytes);
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('PDF saved ✓ ${f.path}')));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('PDF error: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (app.db == null) return _dbError(app, app.error);
    if (_future == null || _futureRevision != app.revision) {
      _futureRevision = app.revision;
      _future = Future.wait([
        app.db!.list('transactions'),
        app.db!.list('budgets'),
      ]);
    }
    return FutureBuilder<List<List<Map<String, Object?>>>>(
      future: _future,
      initialData: _lastData,
      builder: (context, snap) {
        if (snap.hasData) _lastData = snap.data;
        if (!snap.hasData) {
          if (snap.hasError) return _dbError(app, snap.error);
          return const Center(child: CircularProgressIndicator());
        }
        final categories = remainingByCategory(
          snap.data![0],
          snap.data![1],
          from: monthStart(_month),
          to: monthEnd(_month),
        );
        final summary = summarizeFinance(
          snap.data![0],
          from: monthStart(_month),
          to: monthEnd(_month),
        );
        Widget miniStat(String label, double value, Color color) => Expanded(
          child: _FinCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: _muted(context)),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatMoney(value, app.currency),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        return ListView(
          scrollCacheExtent: const ScrollCacheExtent.pixels(600),
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            _FinCard(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left),
                    onPressed: () => setState(
                      () => _month = DateTime(_month.year, _month.month - 1),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'මාසික වාර්තාව ${_month.year}-${_month.month.toString().padLeft(2, '0')}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    onPressed: () => setState(
                      () => _month = DateTime(_month.year, _month.month + 1),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                miniStat(
                  app.l.t('income'),
                  summary.income,
                  _incomeColor(context),
                ),
                const SizedBox(width: 10),
                miniStat(
                  app.l.t('expense'),
                  summary.expense,
                  _expenseColor(context),
                ),
                const SizedBox(width: 10),
                miniStat(
                  app.l.t('balance'),
                  summary.balance,
                  Theme.of(context).colorScheme.onSurface,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'ඉතිරිය = අයවැය − වියදම. අයවැයක් නැති වර්ගවල වියදම පමණක් පෙන්වයි.',
              style: TextStyle(fontSize: 12, color: _muted(context)),
            ),
            _sectionTitle(
              context,
              app.l.tr(
                'වර්ගය අනුව ඉතිරිය',
                'Remaining by category',
                'カテゴリ別の残り',
              ),
            ),
            for (final c in categories)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _FinCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            c.state == 'over'
                                ? Icons.warning
                                : c.state == 'warning'
                                ? Icons.warning_amber
                                : Icons.check_circle,
                            color: c.state == 'over'
                                ? _expenseColor(context)
                                : c.state == 'warning'
                                ? _amber
                                : _incomeColor(context),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              c.category,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (c.remaining != null)
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 150),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '${app.l.tr('ඉතිරිය', 'Remaining', '残り')} '
                                  '${formatMoney(c.remaining!, app.currency)}',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: c.remaining! < 0
                                        ? _expenseColor(context)
                                        : _incomeColor(context),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        // percentUsed is null for a ¥0 budget; the old
                        // `percentUsed!` crashed the whole Report tab.
                        c.limit == null || c.percentUsed == null
                            ? 'වියදම ${formatMoney(c.spent, app.currency)} (අයවැයක් නැත)'
                            : 'අයවැය ${formatMoney(c.limit!, app.currency)} · '
                                  'වියදම ${formatMoney(c.spent, app.currency)} · '
                                  'ඉතිරිය ${formatMoney(c.remaining!, app.currency)} '
                                  '(${c.percentUsed!.round()}%)',
                        style: TextStyle(fontSize: 13, color: _muted(context)),
                      ),
                      if (c.limit != null && c.limit! > 0) ...[
                        const SizedBox(height: 10),
                        _ProgressBar(
                          ratio: c.spent / c.limit!,
                          color: c.state == 'over'
                              ? _expenseColor(context)
                              : c.state == 'warning'
                              ? _amber
                              : _incomeColor(context),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: _limeButtonStyle(),
                    icon: const Icon(Icons.picture_as_pdf),
                    label: Text(
                      app.l.tr('PDF සුරකින්න', 'Save PDF', 'PDF保存'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: _busy ? null : () => _makePdf(app, share: false),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(64, 52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    icon: const Icon(Icons.share),
                    label: Text(
                      app.l.tr('PDF බෙදාගන්න', 'Share PDF', 'PDF共有'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: _busy ? null : () => _makePdf(app, share: true),
                  ),
                ),
              ],
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: LinearProgressIndicator(),
              ),
          ],
        );
      },
    );
  }
}
