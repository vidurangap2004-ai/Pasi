import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'logic.dart';

/// Remaining-by-category calculations shared by the report screen, the
/// budgets tab and the monthly PDF. Remaining = limit - spent (negative
/// when over budget). Categories without a budget show spent only.
class CategoryRemaining {
  const CategoryRemaining({
    required this.category,
    required this.spent,
    this.limit,
  });
  final String category;
  final double spent;
  final double? limit;
  double? get remaining =>
      (limit == null || !limit!.isFinite) ? null : limit! - finiteAmount(spent);
  double? get percentUsed => (limit == null || limit! <= 0 || !limit!.isFinite)
      ? null
      : finiteAmount(spent) / limit! * 100;
  String get state {
    final p = percentUsed;
    if (p == null) return 'no-budget';
    if (p >= 100) return 'over';
    if (p >= 80) return 'warning';
    return 'ok';
  }
}

List<CategoryRemaining> remainingByCategory(
  List<Map<String, Object?>> transactions,
  List<Map<String, Object?>> budgets, {
  required DateTime from,
  required DateTime to,
}) {
  final inRange = transactions.where((r) {
    final d = DateTime.tryParse('${r['date'] ?? ''}');
    return d != null && !d.isBefore(from) && !d.isAfter(to);
  }).toList();
  final spent = expenseByCategory(inRange);
  final limits = <String, double>{};
  for (final b in budgets) {
    final cat = '${b['category'] ?? ''}';
    if (cat.isEmpty) continue;
    limits[cat] = (limits[cat] ?? 0) + finiteAmount(b['amount']);
  }
  final categories = {...spent.keys, ...limits.keys};
  final out =
      categories
          .map(
            (c) => CategoryRemaining(
              category: c,
              spent: spent[c] ?? 0,
              limit: limits[c],
            ),
          )
          .toList()
        ..sort((a, b) => b.spent.compareTo(a.spent));
  return out;
}

/// Builds the monthly finance report PDF. Sinhala labels use the bundled
/// Noto Sans Sinhala font (OFL). Returns PDF bytes.
Future<Uint8List> buildMonthlyReportPdf({
  required DateTime month,
  required String currency,
  required List<Map<String, Object?>> transactions,
  required List<Map<String, Object?>> budgets,
  required Map<String, double> balances,
  required Uint8List sinhalaRegular,
  required Uint8List sinhalaBold,
}) async {
  final from = monthStart(month);
  final to = monthEnd(month);
  final summary = summarizeFinance(transactions, from: from, to: to);
  final categories = remainingByCategory(
    transactions,
    budgets,
    from: from,
    to: to,
  );
  final inRange = transactions.where((r) {
    final d = DateTime.tryParse('${r['date'] ?? ''}');
    return d != null && !d.isBefore(from) && !d.isAfter(to);
  }).toList();
  final topExpenses = inRange.where((r) => r['type'] == 'expense').toList()
    ..sort(
      (a, b) => finiteAmount(b['amount']).compareTo(finiteAmount(a['amount'])),
    );
  final maxSpent = categories.fold<double>(
    0,
    (m, c) => c.spent > m ? c.spent : m,
  );

  bool validTtf(Uint8List b) =>
      b.length > 1000 &&
      ((b[0] == 0 && b[1] == 1 && b[2] == 0 && b[3] == 0) ||
          String.fromCharCodes(b.take(4)) == 'true' ||
          String.fromCharCodes(b.take(4)) == 'OTTO');
  final font = validTtf(sinhalaRegular)
      ? pw.Font.ttf(ByteData.view(sinhalaRegular.buffer))
      : pw.Font.helvetica();
  final fontBold = validTtf(sinhalaBold)
      ? pw.Font.ttf(ByteData.view(sinhalaBold.buffer))
      : pw.Font.helveticaBold();
  final doc = pw.Document();
  pw.TextStyle style({double size = 11, bool bold = false}) =>
      pw.TextStyle(font: bold ? fontBold : font, fontSize: size);
  String money(double v) => formatMoney(v, currency);

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      build: (context) => [
        pw.Text(
          'MyLife OS — මාසික වියදම් වාර්තාව',
          style: style(size: 20, bold: true),
        ),
        pw.Text(
          'Monthly Expense Report · ${fmtDate(from)} -> ${fmtDate(to)}',
          style: style(size: 12),
        ),
        pw.SizedBox(height: 16),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400),
          children: [
            pw.TableRow(
              children: [
                pw.Padding(
                  padding: const pw.EdgeInsets.all(6),
                  child: pw.Text('ආදායම Income', style: style()),
                ),
                pw.Padding(
                  padding: const pw.EdgeInsets.all(6),
                  child: pw.Text(money(summary.income), style: style()),
                ),
              ],
            ),
            pw.TableRow(
              children: [
                pw.Padding(
                  padding: const pw.EdgeInsets.all(6),
                  child: pw.Text('වියදම Expense', style: style()),
                ),
                pw.Padding(
                  padding: const pw.EdgeInsets.all(6),
                  child: pw.Text(money(summary.expense), style: style()),
                ),
              ],
            ),
            pw.TableRow(
              children: [
                pw.Padding(
                  padding: const pw.EdgeInsets.all(6),
                  child: pw.Text(
                    'ශේෂය / ඉතිරිය Balance / Savings',
                    style: style(bold: true),
                  ),
                ),
                pw.Padding(
                  padding: const pw.EdgeInsets.all(6),
                  child: pw.Text(
                    money(summary.balance),
                    style: style(bold: true),
                  ),
                ),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 16),
        pw.Text(
          'වර්ගය අනුව අයවැය සහ ඉතිරිය Category budget & remaining',
          style: style(size: 14, bold: true),
        ),
        pw.SizedBox(height: 6),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400),
          columnWidths: const {
            0: pw.FlexColumnWidth(2),
            1: pw.FlexColumnWidth(1.4),
            2: pw.FlexColumnWidth(1.4),
            3: pw.FlexColumnWidth(1.4),
            4: pw.FlexColumnWidth(1),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: PdfColors.grey200),
              children: [
                for (final h in [
                  'වර්ගය Category',
                  'අයවැය Limit',
                  'වියදම Spent',
                  'ඉතිරිය Remaining',
                  '%',
                ])
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(5),
                    child: pw.Text(h, style: style(bold: true, size: 10)),
                  ),
              ],
            ),
            for (final c in categories)
              pw.TableRow(
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(5),
                    child: pw.Text(c.category, style: style(size: 10)),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(5),
                    child: pw.Text(
                      c.limit == null ? '—' : money(c.limit!),
                      style: style(size: 10),
                    ),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(5),
                    child: pw.Text(money(c.spent), style: style(size: 10)),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(5),
                    child: pw.Text(
                      c.remaining == null ? '—' : money(c.remaining!),
                      style: style(size: 10),
                    ),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(5),
                    child: pw.Text(
                      c.percentUsed == null
                          ? '—'
                          : '${c.percentUsed!.round()}%',
                      style: style(size: 10),
                    ),
                  ),
                ],
              ),
          ],
        ),
        pw.SizedBox(height: 16),
        pw.Text(
          'වියදම් ප්‍රස්ථාරය Spending chart',
          style: style(size: 14, bold: true),
        ),
        pw.SizedBox(height: 6),
        for (final c in categories.take(10))
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2),
            child: pw.Row(
              children: [
                pw.SizedBox(
                  width: 110,
                  child: pw.Text(c.category, style: style(size: 10)),
                ),
                pw.Container(
                  width: maxSpent <= 0 ? 0 : 300 * c.spent / maxSpent,
                  height: 12,
                  color: c.state == 'over'
                      ? PdfColors.red
                      : c.state == 'warning'
                      ? PdfColors.orange
                      : PdfColors.teal,
                ),
                pw.SizedBox(width: 6),
                pw.Text(money(c.spent), style: style(size: 10)),
              ],
            ),
          ),
        pw.SizedBox(height: 16),
        pw.Text(
          'වැඩිම වියදම් Top expenses',
          style: style(size: 14, bold: true),
        ),
        for (final t in topExpenses.take(10))
          pw.Text(
            '• ${t['date']} ${t['title']} (${t['category']}) — '
            '${money(finiteAmount(t['amount']))}',
            style: style(size: 10),
          ),
        pw.SizedBox(height: 16),
        pw.Text(
          'ගිණුම් ශේෂ Account balances',
          style: style(size: 14, bold: true),
        ),
        for (final e in balances.entries)
          pw.Text('• ${e.key}: ${money(e.value)}', style: style(size: 10)),
        pw.SizedBox(height: 20),
        pw.Text(
          'Generated by MyLife OS · Manual records · '
          'Font: Noto Sans Sinhala (OFL)',
          style: style(size: 9),
        ),
      ],
    ),
  );
  return doc.save();
}
