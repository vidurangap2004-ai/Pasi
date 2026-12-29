import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/logic.dart' show formatMoney, fmtDate;
import '../core/report.dart';
import 'generic_module.dart'
    show
        confirmDialog,
        disposeControllersLater,
        parseAmount,
        showSavedSnack,
        showSaveErrorSnack;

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
class ShoppingScreen extends ConsumerStatefulWidget {
  const ShoppingScreen({super.key});

  @override
  ConsumerState<ShoppingScreen> createState() => _ShoppingState();
}

class _ShoppingState extends ConsumerState<ShoppingScreen> {
  Future<Map<String, List<Map<String, Object?>>>>? _future;
  int _loadedRevision = -1;

  Future<void> _addItem(
    BuildContext context,
    AppState app, {
    String presetTitle = '',
  }) async {
    if (app.db == null) return;
    final title = TextEditingController(text: presetTitle);
    final qty = TextEditingController(text: '1');
    final unit = TextEditingController(text: 'pcs');
    final est = TextEditingController();
    final store = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: EdgeInsets.fromLTRB(
            16,
            24,
            16,
            24 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          title: Text(app.l.tr('සාප්පු අයිතමය', 'Shopping item', '買い物アイテム')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  autofocus: presetTitle.isEmpty,
                  decoration: InputDecoration(
                    labelText: app.l.tr('නම', 'Item', '品名'),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: qty,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: app.l.tr('ප්‍රමාණය', 'Qty', '数量'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: unit,
                        decoration: InputDecoration(
                          labelText: app.l.tr('ඒකකය', 'Unit', '単位'),
                        ),
                      ),
                    ),
                  ],
                ),
                TextField(
                  controller: est,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText:
                        '${app.l.tr('ඇස්තමේන්තු මිල', 'Estimated price', '見積もり価格')} (${app.currency})',
                  ),
                ),
                TextField(
                  controller: store,
                  decoration: InputDecoration(
                    labelText: app.l.tr('සාප්පුව', 'Store', '店'),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    error!,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(app.l.t('cancel')),
            ),
            FilledButton(
              onPressed: () {
                final q = double.tryParse(qty.text.trim());
                final e = est.text.trim();
                if (title.text.trim().isEmpty) {
                  setS(
                    () => error = app.l.tr(
                      'නම ඇතුළත් කරන්න.',
                      'Please enter an item name.',
                      '品名を入力してください。',
                    ),
                  );
                } else if (q == null || q <= 0) {
                  setS(
                    () => error = app.l.tr(
                      'ප්‍රමාණය 0 ට වැඩි විය යුතුය.',
                      'Quantity must be greater than 0.',
                      '数量は0より大きくしてください。',
                    ),
                  );
                } else if (e.isNotEmpty &&
                    (parseAmount(e) == null || parseAmount(e)! < 0)) {
                  setS(
                    () => error = app.l.tr(
                      'නිවැරදි ඇස්තමේන්තු මිලක් ඇතුළත් කරන්න.',
                      'Enter a valid estimated price.',
                      '正しい見積もり価格を入力してください。',
                    ),
                  );
                } else {
                  Navigator.pop(ctx, true);
                }
              },
              child: Text(app.l.t('add')),
            ),
          ],
        ),
      ),
    );
    void disposeAll() =>
        disposeControllersLater([title, qty, unit, est, store]);

    if (ok != true || title.text.trim().isEmpty) {
      disposeAll();
      return;
    }
    final row = {
      'title': title.text.trim(),
      'category': 'Food',
      'status': 'to buy',
      'amount': parseAmount(est.text) ?? 0,
      'date': fmtDate(DateTime.now()),
      'extra': jsonEncode({
        'quantity': qty.text.trim(),
        'unit': unit.text.trim(),
        'store': store.text.trim(),
      }),
    };
    disposeAll();
    try {
      await app.db!.insert('shopping_items', row);
      app.bump();
      if (context.mounted) showSavedSnack(context, app);
    } catch (e) {
      if (context.mounted) showSaveErrorSnack(context, app, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (app.db == null) {
      return Center(
        child: Text(
          app.l.tr(
            'දත්ත ගබඩාව විවෘත වී නැත.',
            'Database is not open.',
            'データベースが開いていません。',
          ),
        ),
      );
    }
    if (_future == null || _loadedRevision != app.revision) {
      _loadedRevision = app.revision;
      _future = () async {
        return {
          'items': await app.db!.list('shopping_items'),
          'pantry': await app.db!.list('pantry_items'),
          'meals': await app.db!.list('meal_plans'),
          'tx': await app.db!.list('transactions'),
          'budgets': await app.db!.list('budgets'),
          'purchases': await app.db!.list('purchases'),
        };
      }();
    }
    return FutureBuilder<Map<String, List<Map<String, Object?>>>>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: FilledButton(
              onPressed: () => setState(() {
                _future = null;
                _loadedRevision = -1;
              }),
              child: Text(app.l.tr('නැවත උත්සාහ කරන්න', 'Retry', '再試行')),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final d = snap.data!;
        final items = d['items'] ?? const [];
        final toBuy = items.where((i) => i['status'] != 'bought').toList();
        final estTotal = toBuy.fold<double>(
          0,
          (s, i) => s + ((i['amount'] as num?)?.toDouble() ?? 0),
        );
        final remaining = remainingByCategory(
          d['tx'] ?? const [],
          d['budgets'] ?? const [],
          from: DateTime(DateTime.now().year, DateTime.now().month),
          to: DateTime(DateTime.now().year, DateTime.now().month + 1, 0),
        );
        final foodRemaining = remaining
            .where((r) => r.category == 'Food')
            .map((r) => r.remaining)
            .firstOrNull;
        // Pantry quantity lives in extra JSON (generic module has no
        // amount field for pantry), so check there; items with no
        // quantity recorded are not assumed to be low.
        final lowPantry = (d['pantry'] ?? const []).where((p) {
          final qty = double.tryParse('${_extra(p)['quantity'] ?? ''}');
          return (qty != null && qty <= 1) ||
              '${p['status']}'.toLowerCase().contains('low');
        }).toList();
        // Price history per item from purchases.
        final history = <String, List<String>>{};
        for (final p in d['purchases'] ?? const []) {
          history
              .putIfAbsent('${p['title']}', () => [])
              .add(
                '${p['category'] ?? ''}: '
                '${formatMoney((p['amount'] as num?)?.toDouble() ?? 0, app.currency)}',
              );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.shopping_cart),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${app.l.t('estimate')} ${formatMoney(estTotal, app.currency)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                foodRemaining == null
                                    ? app.l.tr(
                                        'Food අයවැයක් නැත',
                                        'No Food budget',
                                        '食費の予算がありません',
                                      )
                                    : '${app.l.tr('Food අයවැයෙන් ඉතිරි', 'Food budget remaining', '食費予算の残り')} '
                                          '${formatMoney(foodRemaining, app.currency)}'
                                          '${estTotal > foodRemaining ? ' ⚠️ ${app.l.tr('ඉක්මවයි', 'over budget', '予算超過')}' : ''}',
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        onPressed: () => _addItem(context, app),
                        child: Text(app.l.t('add')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (lowPantry.isNotEmpty) ...[
              Text(
                app.l.tr('අඩු pantry අයිතම', 'Low stock', '在庫が少ないもの'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final p in lowPantry)
                    ActionChip(
                      label: Text('+ ${p['title'] ?? ''}'),
                      onPressed: () => _addItem(
                        context,
                        app,
                        presetTitle: '${p['title'] ?? ''}',
                      ),
                    ),
                ],
              ),
            ],
            if ((d['meals'] ?? const []).isNotEmpty)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.restaurant_menu),
                  label: Text(
                    app.l.tr(
                      'Meal plan අමුද්‍රව්‍ය ලැයිස්තුවට',
                      'Add meal-plan ingredients',
                      '食事プランの材料を追加',
                    ),
                    textAlign: TextAlign.center,
                  ),
                  onPressed: () async {
                    // Skip ingredients already on the to-buy list so
                    // repeated taps do not duplicate everything.
                    final existing = toBuy
                        .map((i) => '${i['title']}'.trim().toLowerCase())
                        .toSet();
                    var added = 0;
                    for (final m in d['meals'] ?? const []) {
                      final ingredients =
                          '${_extra(m)['ingredients'] ?? m['note'] ?? ''}';
                      for (final ing in ingredients.split(RegExp(r'[,\n]'))) {
                        final name = ing.trim();
                        if (name.isEmpty || !existing.add(name.toLowerCase())) {
                          continue;
                        }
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
                        SnackBar(
                          content: Text(
                            app.l.tr(
                              'අයිතම $added ක් එකතු කරන ලදී',
                              'Added $added item(s)',
                              '$added 件追加しました',
                            ),
                          ),
                        ),
                      );
                    }
                  },
                ),
              ),
            const Divider(),
            if (items.isEmpty)
              Text(app.l.tr('ලැයිස්තුව හිස්ය.', 'List is empty.', 'リストは空です。')),
            for (final item in items)
              ListTile(
                leading: Checkbox(
                  value: item['status'] == 'bought',
                  onChanged: (v) async {
                    final id = item['id'];
                    if (id is! int) return;
                    if (v == true) {
                      final actualCtrl = TextEditingController(
                        text: '${item['amount'] ?? ''}',
                      );
                      String? error;
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => StatefulBuilder(
                          builder: (ctx, setS) => AlertDialog(
                            insetPadding: EdgeInsets.fromLTRB(
                              16,
                              24,
                              16,
                              24 + MediaQuery.of(ctx).viewInsets.bottom,
                            ),
                            title: Text(
                              app.l.tr(
                                '${item['title'] ?? ''} ගත්තාද?',
                                'Bought ${item['title'] ?? ''}?',
                                '${item['title'] ?? ''} を買いましたか？',
                              ),
                            ),
                            content: SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TextField(
                                    controller: actualCtrl,
                                    autofocus: true,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: InputDecoration(
                                      labelText:
                                          '${app.l.tr('සැබෑ මිල', 'Actual price', '実際の価格')} (${app.currency})',
                                    ),
                                  ),
                                  if (error != null) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      error!,
                                      style: TextStyle(
                                        color: Theme.of(ctx).colorScheme.error,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: Text(app.l.t('cancel')),
                              ),
                              FilledButton(
                                onPressed: () {
                                  final value = double.tryParse(
                                    actualCtrl.text.trim(),
                                  );
                                  if (value == null || value < 0) {
                                    setS(
                                      () => error = app.l.tr(
                                        'නිවැරදි මිලක් ඇතුළත් කරන්න (0 = නොමිලේ).',
                                        'Enter a valid price (0 = free).',
                                        '正しい価格を入力してください（0＝無料）。',
                                      ),
                                    );
                                  } else {
                                    Navigator.pop(ctx, true);
                                  }
                                },
                                child: Text(
                                  app.l.tr(
                                    'වියදමක් ලෙස සුරකින්න',
                                    'Save as expense',
                                    '支出として保存',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                      final actual =
                          double.tryParse(actualCtrl.text.trim()) ?? 0;
                      disposeControllersLater([actualCtrl]);
                      if (ok != true) return;
                      await app.db!.update('shopping_items', id, {
                        'status': 'bought',
                        'amount': actual,
                      });
                      if (actual > 0) {
                        await app.db!.insert('transactions', {
                          'type': 'expense',
                          'category': 'Food',
                          'title': '${item['title'] ?? ''}',
                          'amount': actual,
                          'date': fmtDate(DateTime.now()),
                          'account': 'Cash',
                        });
                        await app.db!.insert('purchases', {
                          'title': '${item['title'] ?? ''}',
                          'category': '${_extra(item)['store'] ?? ''}',
                          'amount': actual,
                          'date': fmtDate(DateTime.now()),
                          'extra': '{}',
                        });
                      }
                    } else {
                      await app.db!.update('shopping_items', id, {
                        'status': 'to buy',
                      });
                    }
                    app.bump();
                  },
                ),
                title: Text(
                  '${item['title'] ?? ''} ×${_extra(item)['quantity'] ?? 1} '
                  '${_extra(item)['unit'] ?? ''}',
                  style: TextStyle(
                    decoration: item['status'] == 'bought'
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
                subtitle: Text(
                  [
                    formatMoney(
                      (item['amount'] as num?)?.toDouble() ?? 0,
                      app.currency,
                    ),
                    if ('${_extra(item)['store'] ?? ''}'.isNotEmpty)
                      '${_extra(item)['store']}',
                    if (history['${item['title']}'] != null)
                      '${app.l.tr('මිල ඉතිහාසය', 'Price history', '価格履歴')}: ${history['${item['title']}']!.join(', ')}',
                  ].join(' · '),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: () async {
                    if (await confirmDialog(
                          context,
                          app.l.t('delete'),
                          '${item['title'] ?? ''}',
                        ) &&
                        context.mounted) {
                      await app.deleteWithTrash('shopping_items', item);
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
