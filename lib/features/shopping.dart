import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/logic.dart' show formatMoney, fmtDate;
import '../core/report.dart';
import 'generic_module.dart' show confirmDialog;

Map<String, Object?> _extra(Map<String, Object?> row) {
  try {
    return (jsonDecode('${row['extra'] ?? '{}'}') as Map)
        .cast<String, Object?>();
  } catch (_) {
    return {};
  }
}

/// Shopping upgrade: lists with quantity/unit/estimated+actual price/store,
/// checked -> expense (confirmed), pantry low-stock suggestions,
/// meal-plan ingredients -> list, price history, budget-aware total.
class ShoppingScreen extends ConsumerWidget {
  const ShoppingScreen({super.key});

  Future<void> _addItem(
    BuildContext context,
    AppState app, {
    String presetTitle = '',
  }) async {
    final title = TextEditingController(text: presetTitle);
    final qty = TextEditingController(text: '1');
    final unit = TextEditingController(text: 'pcs');
    final est = TextEditingController();
    final store = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('සාප්පු අයිතමය Shopping item'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                decoration: const InputDecoration(labelText: 'නම Item'),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: qty,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'ප්‍රමාණය Qty',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: unit,
                      decoration: const InputDecoration(labelText: 'ඒකකය Unit'),
                    ),
                  ),
                ],
              ),
              TextField(
                controller: est,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'ඇස්තමේන්තු මිල Estimated (${app.currency})',
                ),
              ),
              TextField(
                controller: store,
                decoration: const InputDecoration(labelText: 'සාප්පුව Store'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('අවලංගු කරන්න'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('එකතු කරන්න'),
          ),
        ],
      ),
    );
    if (ok != true || title.text.trim().isEmpty) return;
    await app.db!.insert('shopping_items', {
      'title': title.text.trim(),
      'category': 'Food',
      'status': 'to buy',
      'amount': double.tryParse(est.text.trim()) ?? 0,
      'date': fmtDate(DateTime.now()),
      'extra': jsonEncode({
        'quantity': qty.text.trim(),
        'unit': unit.text.trim(),
        'store': store.text.trim(),
      }),
    });
    app.bump();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    return FutureBuilder<Map<String, List<Map<String, Object?>>>>(
      key: ValueKey(app.revision),
      future: () async {
        return {
          'items': await app.db!.list('shopping_items'),
          'pantry': await app.db!.list('pantry_items'),
          'meals': await app.db!.list('meal_plans'),
          'tx': await app.db!.list('transactions'),
          'budgets': await app.db!.list('budgets'),
          'purchases': await app.db!.list('purchases'),
        };
      }(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final d = snap.data!;
        final items = d['items']!;
        final toBuy = items.where((i) => i['status'] != 'bought').toList();
        final estTotal = toBuy.fold<double>(
          0,
          (s, i) => s + ((i['amount'] as num?)?.toDouble() ?? 0),
        );
        final remaining = remainingByCategory(
          d['tx']!,
          d['budgets']!,
          from: DateTime(DateTime.now().year, DateTime.now().month),
          to: DateTime(DateTime.now().year, DateTime.now().month + 1, 0),
        );
        final foodRemaining = remaining
            .where((r) => r.category == 'Food')
            .map((r) => r.remaining)
            .firstOrNull;
        final lowPantry = d['pantry']!.where((p) {
          final qty = double.tryParse('${p['amount'] ?? ''}') ?? 1;
          return qty <= 1 || '${p['status']}'.toLowerCase().contains('low');
        }).toList();
        // Price history per item from purchases.
        final history = <String, List<String>>{};
        for (final p in d['purchases']!) {
          history
              .putIfAbsent('${p['title']}', () => [])
              .add(
                '${p['category'] ?? ''}: '
                '${formatMoney((p['amount'] as num?)?.toDouble() ?? 0, app.currency)}',
              );
        }
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.shopping_cart),
                title: Text(
                  'ඇස්තමේන්තුව ${formatMoney(estTotal, app.currency)}',
                ),
                subtitle: Text(
                  foodRemaining == null
                      ? 'Food අයවැයක් නැත'
                      : 'Food අයවැයෙන් ඉතිරි '
                            '${formatMoney(foodRemaining, app.currency)}'
                            '${estTotal > foodRemaining ? ' ⚠️ ඉක්මවයි' : ''}',
                ),
                trailing: FilledButton(
                  onPressed: () => _addItem(context, app),
                  child: const Text('එකතු කරන්න'),
                ),
              ),
            ),
            if (lowPantry.isNotEmpty) ...[
              const Text(
                'අඩු pantry අයිතම Low stock',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final p in lowPantry)
                    ActionChip(
                      label: Text('+ ${p['title']}'),
                      onPressed: () =>
                          _addItem(context, app, presetTitle: '${p['title']}'),
                    ),
                ],
              ),
            ],
            if (d['meals']!.isNotEmpty)
              OutlinedButton.icon(
                icon: const Icon(Icons.restaurant_menu),
                label: const Text('Meal plan අමුද්‍රව්‍ය ලැයිස්තුවට'),
                onPressed: () async {
                  var added = 0;
                  for (final m in d['meals']!) {
                    final ingredients =
                        '${_extra(m)['ingredients'] ?? m['note'] ?? ''}';
                    for (final ing in ingredients.split(RegExp(r'[,\n]'))) {
                      final name = ing.trim();
                      if (name.isEmpty) continue;
                      await app.db!.insert('shopping_items', {
                        'title': name,
                        'category': 'Food',
                        'status': 'to buy',
                        'amount': 0,
                        'date': fmtDate(DateTime.now()),
                        'extra': '{}',
                      });
                      added++;
                    }
                  }
                  app.bump();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('අයිතම $added ක් එකතු කරන ලදී')),
                    );
                  }
                },
              ),
            const Divider(),
            if (items.isEmpty) const Text('ලැයිස්තුව හිස්ය. List is empty.'),
            for (final item in items)
              ListTile(
                leading: Checkbox(
                  value: item['status'] == 'bought',
                  onChanged: (v) async {
                    if (v == true) {
                      final actualCtrl = TextEditingController(
                        text: '${item['amount'] ?? ''}',
                      );
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text('${item['title']} ගත්තාද?'),
                          content: TextField(
                            controller: actualCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'සැබෑ මිල Actual (${app.currency})',
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('අවලංගු කරන්න'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('වියදමක් ලෙස සුරකින්න'),
                            ),
                          ],
                        ),
                      );
                      if (ok != true) return;
                      final actual =
                          double.tryParse(actualCtrl.text.trim()) ?? 0;
                      await app.db!.update(
                        'shopping_items',
                        item['id'] as int,
                        {'status': 'bought', 'amount': actual},
                      );
                      if (actual > 0) {
                        await app.db!.insert('transactions', {
                          'type': 'expense',
                          'category': 'Food',
                          'title': '${item['title']}',
                          'amount': actual,
                          'date': fmtDate(DateTime.now()),
                          'account': 'Cash',
                        });
                        await app.db!.insert('purchases', {
                          'title': '${item['title']}',
                          'category': '${_extra(item)['store'] ?? ''}',
                          'amount': actual,
                          'date': fmtDate(DateTime.now()),
                          'extra': '{}',
                        });
                      }
                    } else {
                      await app.db!.update(
                        'shopping_items',
                        item['id'] as int,
                        {'status': 'to buy'},
                      );
                    }
                    app.bump();
                  },
                ),
                title: Text(
                  '${item['title']} ×${_extra(item)['quantity'] ?? 1} '
                  '${_extra(item)['unit'] ?? ''}',
                  style: TextStyle(
                    decoration: item['status'] == 'bought'
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
                subtitle: Text(
                  '${formatMoney((item['amount'] as num?)?.toDouble() ?? 0, app.currency)}'
                  ' · ${_extra(item)['store'] ?? ''}'
                  '${history['${item['title']}'] != null ? '\nමිල ඉතිහාසය: ${history['${item['title']}']!.join(', ')}' : ''}',
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: () async {
                    if (await confirmDialog(
                      context,
                      'මකන්නද?',
                      '${item['title']}',
                    )) {
                      await app.db!.delete('shopping_items', item['id'] as int);
                      app.bump();
                    }
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}
