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
import '../core/logic.dart';
import '../core/reminders.dart';
import '../core/report.dart';
import '../core/smart.dart';
import 'generic_module.dart';
import 'integrations_screen.dart' show CurrencyConverter;

class FinanceScreen extends ConsumerWidget {
  const FinanceScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TabbedModule(
      tabs: [
        ('Overview / සාරාංශය', const _Overview()),
        ('වාර්තාව Report PDF', const _Report()),
        ('Records / වාර්තා', const _Transactions()),
        (
          'Accounts / ගිණුම්',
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
        ),
        ('Budgets / අයවැය', const _Budgets()),
        (
          'Budget records',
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
        ),
        (
          'Goals / ඉලක්ක',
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
        ),
        (
          'Bills / බිල්පත්',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'bills',
              title: 'Bills',
              icon: Icons.receipt_long,
              categories: ['Rent', 'Utilities', 'Phone', 'Insurance', 'Other'],
              statuses: ['unpaid', 'paid'],
              showAmount: true,
              dateLabel: 'Due date / ගෙවිය යුතු දිනය',
              extraFields: ['recurring'],
            ),
          ),
        ),
        (
          'Salary / වැටුප',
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
        ),
        ('Estimator / ඇස්තමේන්තුව', const _SalaryEstimator()),
        (
          'Debts / ණය',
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
              notice:
                  'Record repayments in repaid_so_far; mark repaid when done.',
            ),
          ),
        ),
        ('Converter / පරිවර්තනය', const CurrencyConverter()),
      ],
    );
  }
}

class _Overview extends ConsumerStatefulWidget {
  const _Overview();
  @override
  ConsumerState<_Overview> createState() => _OverviewState();
}

class _OverviewState extends ConsumerState<_Overview> {
  String _range = 'month';
  final _from = TextEditingController();
  final _to = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final now = DateTime.now();
    final (from, to) = switch (_range) {
      'year' => (DateTime(now.year), DateTime(now.year, 12, 31, 23, 59)),
      'custom' => (
        DateTime.tryParse(_from.text) ?? monthStart(now),
        DateTime.tryParse(_to.text) ?? monthEnd(now),
      ),
      _ => (monthStart(now), monthEnd(now)),
    };
    return FutureBuilder<List<List<Map<String, Object?>>>>(
      key: ValueKey(app.revision),
      future: Future.wait([
        app.db!.list('transactions', orderBy: 'date DESC'),
        app.db!.list('accounts'),
      ]),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final rows = snap.data![0];
        final balances = accountBalances(snap.data![1], rows);
        final s = summarizeFinance(rows, from: from, to: to);
        final inRange = rows.where((r) {
          final d = DateTime.tryParse('${r['date']}');
          return d != null && !d.isBefore(from) && !d.isAfter(to);
        }).toList();
        final cats = expenseByCategory(inRange);
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'month', label: Text('Month / මාසය')),
                ButtonSegment(value: 'year', label: Text('Year / වසර')),
                ButtonSegment(value: 'custom', label: Text('Custom / අභිරුචි')),
              ],
              selected: {_range},
              onSelectionChanged: (v) => setState(() => _range = v.first),
            ),
            if (_range == 'custom') ...[
              TextField(
                controller: _from,
                decoration: const InputDecoration(labelText: 'From YYYY-MM-DD'),
              ),
              TextField(
                controller: _to,
                decoration: const InputDecoration(labelText: 'To YYYY-MM-DD'),
              ),
              FilledButton(
                onPressed: () => setState(() {}),
                child: const Text('Apply / යොදන්න'),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              '${fmtDate(from)} → ${fmtDate(to)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            _row(
              app.l.t('income'),
              formatMoney(s.income, app.currency),
              Colors.green,
            ),
            _row(
              app.l.t('expense'),
              formatMoney(s.expense, app.currency),
              Colors.red,
            ),
            _row(
              app.l.t('balance'),
              formatMoney(s.balance, app.currency),
              Theme.of(context).colorScheme.primary,
            ),
            const Divider(),
            Text(
              'ගිණුම් ශේෂ Account balances (manual)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final e in balances.entries)
              _row(
                e.key,
                formatMoney(e.value, app.currency),
                Theme.of(context).colorScheme.primary,
              ),
            const Divider(),
            Text(
              'Expenses by category / වර්ගය අනුව වියදම්',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (cats.isEmpty) Text(app.l.t('noData')),
            for (final e in cats.entries) ...[
              Row(
                children: [
                  Expanded(child: Text(e.key)),
                  Text(formatMoney(e.value, app.currency)),
                ],
              ),
              LinearProgressIndicator(
                value: s.expense <= 0 ? 0 : e.value / s.expense,
              ),
              const SizedBox(height: 8),
            ],
            if (cats.isNotEmpty)
              SizedBox(
                height: 180,
                child: CustomPaint(painter: _BarPainter(cats, context)),
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.download),
              label: const Text('Export CSV / CSV අපනයනය'),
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

  Widget _row(String label, String value, Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(
          value,
          style: TextStyle(color: color, fontWeight: FontWeight.bold),
        ),
      ],
    ),
  );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.data, this.context);
  final Map<String, double> data;
  final BuildContext context;
  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;
    final maxV = data.values.reduce(max);
    final paint = Paint()..color = Theme.of(context).colorScheme.primary;
    final entries = data.entries.toList();
    final bw = size.width / (entries.length * 2);
    for (var i = 0; i < entries.length; i++) {
      final h = maxV <= 0 ? 0.0 : entries[i].value / maxV * (size.height - 24);
      canvas.drawRect(
        Rect.fromLTWH(bw * (i * 2 + 0.5), size.height - 24 - h, bw, h),
        paint,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: entries[i].key,
          style: TextStyle(
            fontSize: 10,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: bw * 2);
      tp.paint(canvas, Offset(bw * i * 2, size.height - 20));
    }
  }

  @override
  bool shouldRepaint(covariant _BarPainter old) => old.data != data;
}

class _Transactions extends ConsumerStatefulWidget {
  const _Transactions();
  @override
  ConsumerState<_Transactions> createState() => _TxState();
}

class _TxState extends ConsumerState<_Transactions> {
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: app.l.t('search'),
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v.toLowerCase()),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, Object?>>>(
              key: ValueKey(app.revision),
              future: app.db!.list(
                'transactions',
                orderBy: 'date DESC, id DESC',
              ),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                var rows = snap.data!;
                if (_query.isNotEmpty) {
                  rows = rows
                      .where(
                        (r) => '${r['title']} ${r['category']} ${r['type']}'
                            .toLowerCase()
                            .contains(_query),
                      )
                      .toList();
                }
                if (rows.isEmpty) return Center(child: Text(app.l.t('noData')));
                return ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final r = rows[i];
                    final income = r['type'] == 'income';
                    final transfer = r['type'] == 'transfer';
                    return ListTile(
                      leading: Icon(
                        transfer
                            ? Icons.swap_horiz
                            : income
                            ? Icons.arrow_downward
                            : Icons.arrow_upward,
                        color: transfer
                            ? Colors.blue
                            : income
                            ? Colors.green
                            : Colors.red,
                      ),
                      title: Text('${r['title'] ?? r['category']}'),
                      subtitle: Text(
                        '${r['date']} · ${r['category']} · ${r['account'] ?? 'Cash'}'
                        '${transfer ? ' → ${r['subcategory'] ?? ''}' : ''}',
                      ),
                      trailing: Text(
                        '${transfer
                            ? ''
                            : income
                            ? '+'
                            : '-'}${formatMoney((r['amount'] as num).toDouble(), app.currency)}',
                      ),
                      onTap: () => _edit(context, app, r),
                      onLongPress: () async {
                        if (await confirmDialog(
                          context,
                          app.l.t('delete'),
                          '${r['title']}',
                        )) {
                          await app.deleteWithTrash('transactions', r);
                          app.bump();
                        }
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _edit(context, app, null),
        child: const Icon(Icons.add),
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    AppState app,
    Map<String, Object?>? existing,
  ) async {
    final title = TextEditingController(text: '${existing?['title'] ?? ''}');
    final amount = TextEditingController(text: '${existing?['amount'] ?? ''}');
    final date = TextEditingController(
      text: '${existing?['date'] ?? fmtDate(DateTime.now())}',
    );
    final note = TextEditingController(text: '${existing?['note'] ?? ''}');
    var type = '${existing?['type'] ?? 'expense'}';
    var category = '${existing?['category'] ?? 'Food'}';
    var account = '${existing?['account'] ?? 'Cash'}';
    final subcategory = TextEditingController(
      text: '${existing?['subcategory'] ?? ''}',
    );
    String? receiptPath = existing?['receipt_path'] as String?;
    final accountRows = await app.db!.list('accounts');
    final accountNames = <String>{
      'Cash',
      ...accountRows.map((a) => '${a['title']}'),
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
        builder: (ctx, setS) => AlertDialog(
          title: Text(existing == null ? app.l.t('add') : app.l.t('edit')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'income',
                      label: Text(app.l.t('income')),
                    ),
                    ButtonSegment(
                      value: 'expense',
                      label: Text(app.l.t('expense')),
                    ),
                    const ButtonSegment(
                      value: 'transfer',
                      label: Text('Transfer / මාරුව'),
                    ),
                  ],
                  selected: {type},
                  onSelectionChanged: (v) => setS(() => type = v.first),
                ),
                TextField(
                  controller: title,
                  decoration: InputDecoration(labelText: app.l.t('title')),
                  onChanged: (v) async {
                    final tx = await app.db!.list('transactions');
                    final suggested = suggestCategory(v, tx);
                    if (suggested != null && cats.contains(suggested)) {
                      setS(() => category = suggested);
                    }
                  },
                ),
                FutureBuilder<List<Map<String, Object?>>>(
                  future: app.db!.list('transactions'),
                  builder: (context, snap) {
                    if (!snap.hasData) return const SizedBox.shrink();
                    final amounts = frequentAmounts(snap.data!);
                    if (amounts.isEmpty) return const SizedBox.shrink();
                    return Wrap(
                      spacing: 6,
                      children: [
                        for (final a in amounts)
                          ActionChip(
                            label: Text(formatMoney(a, app.currency)),
                            onPressed: () =>
                                setS(() => amount.text = a.toStringAsFixed(0)),
                          ),
                      ],
                    );
                  },
                ),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: InputDecoration(labelText: app.l.t('category')),
                  items: cats
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) => setS(() => category = v ?? 'Other'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: account,
                  decoration: const InputDecoration(
                    labelText: 'ගිණුම Account (from)',
                  ),
                  items: accountNames
                      .map((a) => DropdownMenuItem(value: a, child: Text(a)))
                      .toList(),
                  onChanged: (v) => setS(() => account = v ?? 'Cash'),
                ),
                TextField(
                  controller: subcategory,
                  decoration: InputDecoration(
                    labelText: type == 'transfer'
                        ? 'ලබන ගිණුම To account'
                        : 'උප වර්ගය Subcategory',
                  ),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.receipt),
                  label: Text(
                    receiptPath == null
                        ? 'Receipt photo එක් කරන්න'
                        : receiptPath!.split('/').last,
                  ),
                  onPressed: () async {
                    final f = await FilePicker.pickFile(type: FileType.image);
                    if (f?.path != null) {
                      setS(() => receiptPath = f!.path);
                      // On-device receipt OCR: guess total; user confirms.
                      try {
                        final recognizer = TextRecognizer(
                          script: TextRecognitionScript.japanese,
                        );
                        final result = await recognizer.processImage(
                          InputImage.fromFilePath(f!.path!),
                        );
                        await recognizer.close();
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
                          setS(
                            () => amount.text = numbers.last.toStringAsFixed(0),
                          );
                        }
                        if (title.text.isEmpty &&
                            result.text.trim().isNotEmpty) {
                          setS(
                            () => title.text = result.text
                                .trim()
                                .split('\n')
                                .first,
                          );
                        }
                      } catch (_) {
                        // OCR optional; manual entry still works.
                      }
                    }
                  },
                ),
                TextField(
                  controller: amount,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: '${app.l.t('amount')} (${app.currency})',
                  ),
                ),
                TextField(
                  controller: date,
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
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(app.l.t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(app.l.t('save')),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final amt = double.tryParse(amount.text.trim());
    if (amt == null || amt <= 0) return;
    final row = {
      'type': type,
      'account': account,
      'subcategory': subcategory.text.trim(),
      'receipt_path': receiptPath,
      'category': category,
      'title': title.text.trim().isEmpty ? category : title.text.trim(),
      'amount': amt,
      'date': date.text.trim(),
      'note': note.text.trim(),
    };
    if (existing == null) {
      final tx = await app.db!.list('transactions');
      final dup = looksLikeDuplicate(
        row['title'] as String,
        amt,
        DateTime.tryParse(date.text.trim()) ?? DateTime.now(),
        tx,
      );
      if (dup && context.mounted) {
        final proceed = await confirmDialog(
          context,
          'අනුපිටපතක් විය හැක Duplicate?',
          'සමාන වාර්තාවක් දින 3ක් තුළ ඇත. එසේ වුවත් සුරකින්නද?',
        );
        if (!proceed) return;
      }
      await app.db!.insert('transactions', row);
    } else {
      await app.db!.update('transactions', existing['id'] as int, row);
    }
    app.bump();
    if (type == 'expense') {
      await FinanceReminders.checkBudgetAlert(app, category);
    }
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

  double _n(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    Widget field(String label, TextEditingController c) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: TextField(
        controller: c,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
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
            final now = DateTime.now();
            final shifts = await app.db!.list('work_shifts');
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
              final mins =
                  end.difference(start).inMinutes -
                  ((sh['break_minutes'] as num?)?.toDouble() ?? 0);
              if (mins <= 0) continue;
              totalMinutes += mins;
              if (sh['overtime'] == 1) otMinutes += mins;
              if (sh['night'] == 1) nightMinutes += mins;
              final wage = (sh['hourly_wage'] as num?)?.toDouble() ?? 0;
              if (wage > 0) _wage.text = wage.toStringAsFixed(0);
            }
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
            onPressed: () async {
              await app.db!.insert('salary_records', {
                'title': 'Salary estimate ${fmtDate(DateTime.now())}',
                'status': 'estimated',
                'amount': _result!.netEstimate,
                'date': fmtDate(DateTime.now()),
                'extra':
                    '{"hours":"${_hours.text}","hourly_wage":"${_wage.text}"}',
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
class _Budgets extends ConsumerWidget {
  const _Budgets();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    final now = DateTime.now();
    return FutureBuilder<List<List<Map<String, Object?>>>>(
      key: ValueKey(app.revision),
      future: Future.wait([
        app.db!.list('budgets'),
        app.db!.list('transactions'),
      ]),
      builder: (context, snap) {
        if (!snap.hasData) {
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
        if (budgets.isEmpty) {
          return const Center(
            child: Text(
              'Budget records tab එකෙන් අයවැය එක් කරන්න. '
              'Add budgets in the Budget records tab.',
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'මෙම මාසයේ අයවැය ප්‍රගතිය Budget progress (${fmtDate(monthStart(now))})',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final b in budgets) ...[
              Builder(
                builder: (context) {
                  final limit = (b['amount'] as num?)?.toDouble() ?? 0;
                  final used = spent['${b['category']}'] ?? 0;
                  final ratio = limit <= 0 ? 0.0 : used / limit;
                  final alert = ratio >= 1
                      ? ' ⚠️ අයවැය ඉක්මවා ඇත Over budget!'
                      : ratio >= 0.8
                      ? ' ⚠️ 80% ඉක්මවා ඇත'
                      : '';
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${b['title']} (${b['category']})$alert',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            '${formatMoney(used, app.currency)} / '
                            '${formatMoney(limit, app.currency)} '
                            '(${(ratio * 100).round()}%)',
                          ),
                          LinearProgressIndicator(
                            value: ratio.clamp(0, 1),
                            color: ratio >= 1
                                ? Colors.red
                                : ratio >= 0.8
                                ? Colors.orange
                                : null,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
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
  for (final a in accounts) {
    balances['${a['title']}'] = (a['amount'] as num?)?.toDouble() ?? 0;
  }
  for (final t in transactions) {
    final amt = (t['amount'] as num?)?.toDouble() ?? 0;
    final account = '${t['account'] ?? 'Cash'}';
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

  Future<void> _makePdf(AppState app, {required bool share}) async {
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
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('PDF සුරකින ලදී Saved: ${f.path}')),
          );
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
    return FutureBuilder<List<List<Map<String, Object?>>>>(
      key: ValueKey('${app.revision}-${_month.year}-${_month.month}'),
      future: Future.wait([
        app.db!.list('transactions'),
        app.db!.list('budgets'),
      ]),
      builder: (context, snap) {
        if (!snap.hasData) {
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
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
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
                    style: Theme.of(context).textTheme.titleMedium,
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
            Text(
              'ආදායම ${formatMoney(summary.income, app.currency)} · '
              'වියදම ${formatMoney(summary.expense, app.currency)} · '
              'ඉතිරිය ${formatMoney(summary.balance, app.currency)}',
            ),
            const SizedBox(height: 8),
            const Text(
              'ඉතිරිය = අයවැය − වියදම. අයවැයක් නැති වර්ගවල වියදම පමණක් පෙන්වයි.',
              style: TextStyle(fontSize: 12),
            ),
            for (final c in categories)
              Card(
                child: ListTile(
                  leading: Icon(
                    c.state == 'over'
                        ? Icons.warning
                        : c.state == 'warning'
                        ? Icons.warning_amber
                        : Icons.check_circle,
                    color: c.state == 'over'
                        ? Colors.red
                        : c.state == 'warning'
                        ? Colors.orange
                        : Colors.green,
                  ),
                  title: Text(c.category),
                  subtitle: Text(
                    c.limit == null
                        ? 'වියදම ${formatMoney(c.spent, app.currency)} (අයවැයක් නැත)'
                        : 'අයවැය ${formatMoney(c.limit!, app.currency)} · '
                              'වියදම ${formatMoney(c.spent, app.currency)} · '
                              'ඉතිරිය ${formatMoney(c.remaining!, app.currency)} '
                              '(${c.percentUsed!.round()}%)',
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.icon(
                  icon: const Icon(Icons.picture_as_pdf),
                  label: const Text('PDF සුරකින්න Save PDF'),
                  onPressed: _busy ? null : () => _makePdf(app, share: false),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.share),
                  label: const Text('PDF බෙදාගන්න Share'),
                  onPressed: _busy ? null : () => _makePdf(app, share: true),
                ),
              ],
            ),
            if (_busy) const LinearProgressIndicator(),
          ],
        );
      },
    );
  }
}
