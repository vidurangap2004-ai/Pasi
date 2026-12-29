import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_state.dart';
import '../core/database.dart';
import '../core/logic.dart';

/// Configuration for a real persisted CRUD module backed by a generic table.
class ModuleConfig {
  const ModuleConfig({
    required this.table,
    required this.title,
    required this.icon,
    this.categories = const [],
    this.statuses = const [],
    this.showAmount = false,
    this.dateLabel = 'Date / දිනය',
    this.extraFields = const [],
    this.notice,
    this.filePicker = false,
  });
  final String table;
  final String title;
  final IconData icon;
  final List<String> categories;
  final List<String> statuses;
  final bool showAmount;
  final String dateLabel;
  final List<String> extraFields; // keys stored in extra JSON
  final String? notice;
  final bool filePicker;
}

/// Dispose dialog controllers after the dialog exit animation.
/// Disposing as soon as showDialog returns left the animating dialog
/// rebuilding TextFields with disposed controllers ("used after being
/// disposed" assertion on every save/cancel in debug builds).
void disposeControllersLater(List<TextEditingController> controllers) {
  // Frame-counted, not time-based: a stalled frame during the exit
  // animation must not let a timer dispose controllers the dialog is
  // still rebuilding with.
  var frames = 0;
  void tick(Duration _) {
    if (++frames >= 30) {
      for (final c in controllers) {
        c.dispose();
      }
    } else {
      WidgetsBinding.instance.addPostFrameCallback(tick);
    }
  }

  WidgetsBinding.instance.addPostFrameCallback(tick);
}

/// Visible save feedback for every add/edit flow: success and failure
/// must never be silent (user reported "save/add don't work").
void showSavedSnack(BuildContext context, AppState app) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(app.l.tr('සුරකින ලදී ✓', 'Saved ✓', '保存しました ✓')),
      duration: const Duration(seconds: 2),
    ),
  );
}

void showSaveErrorSnack(BuildContext context, AppState app, Object e) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        '${app.l.tr('සුරකින්න බැරි වුණා', 'Could not save', '保存できませんでした')}: $e',
      ),
      duration: const Duration(seconds: 5),
    ),
  );
}

/// Parse an amount tolerating thousands commas (¥1,000). Rejects
/// NaN/Infinity (double.tryParse accepts both, and they used to pass
/// the "valid amount" check, get stored, then crash money formatting)
/// and absurd magnitudes from a stuck/pasted digit run.
double? parseAmount(String text) {
  final v = double.tryParse(
    text.trim().replaceAll(',', '').replaceAll(' ', ''),
  );
  if (v == null || !v.isFinite || v.abs() > 1e15) return null;
  return v;
}

/// Strict YYYY-MM-DD[ HH:MM[:SS]] parse. DateTime.tryParse silently
/// normalises overflow (2026-02-30 -> Mar 2, 25:00 -> next day), so a
/// mistyped date used to be saved as a different day without warning.
DateTime? parseStrictDate(String text) {
  final m = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2})(?::(\d{2}))?)?$',
  ).firstMatch(text.trim());
  if (m == null) return null;
  int g(int i) => int.parse(m.group(i)!);
  final d = DateTime(
    g(1),
    g(2),
    g(3),
    m.group(4) == null ? 0 : g(4),
    m.group(5) == null ? 0 : g(5),
    m.group(6) == null ? 0 : g(6),
  );
  final ok =
      d.year == g(1) &&
      d.month == g(2) &&
      d.day == g(3) &&
      (m.group(4) == null || d.hour == g(4)) &&
      (m.group(5) == null || d.minute == g(5)) &&
      (m.group(6) == null || d.second == g(6));
  return ok ? d : null;
}

Future<bool> confirmDialog(
  BuildContext context,
  String title,
  String body,
) async {
  // Localize from app state when available; fall back to bilingual text
  // (e.g. if called outside the ProviderScope).
  String cancel = 'Cancel / අවලංගු කරන්න';
  String confirm = 'Confirm / තහවුරු කරන්න';
  try {
    final app = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(appStateProvider);
    cancel = app.l.t('cancel');
    confirm = app.l.t('confirm');
  } catch (_) {}
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      insetPadding: EdgeInsets.fromLTRB(
        16,
        24,
        16,
        24 + MediaQuery.of(ctx).viewInsets.bottom,
      ),
      title: Text(title),
      content: SingleChildScrollView(child: Text(body)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Display text for stored category/status/extra-field values. Stored
/// values themselves never change, so filters and old records keep working.
String displayValue(AppState app, String value) => switch (value) {
  'All' => app.l.tr('සියල්ල', 'All', 'すべて'),
  'pending' => app.l.tr('ඉතිරි', 'Pending', '未完了'),
  'done' => app.l.tr('සම්පූර්ණයි', 'Done', '完了'),
  'applied' => app.l.tr('අයදුම් කළා', 'Applied', '応募済み'),
  'interview' => app.l.tr('සම්මුඛ පරීක්ෂණය', 'Interview', '面接'),
  'offer' => app.l.tr('රැකියා දීමනාව', 'Offer', '内定'),
  'rejected' => app.l.tr('ප්‍රතික්ෂේප විය', 'Rejected', '不採用'),
  'to read' => app.l.tr('කියවීමට', 'To read', '読みたい'),
  'reading' => app.l.tr('කියවමින්', 'Reading', '読書中'),
  'planned' => app.l.tr('සැලසුම් කළා', 'Planned', '計画済み'),
  'booked' => app.l.tr('වෙන් කළා', 'Booked', '予約済み'),
  'to buy' => app.l.tr('ගැනීමට', 'To buy', '購入予定'),
  'bought' => app.l.tr('ගත්තා', 'Bought', '購入済み'),
  'Breakfast' => app.l.tr('උදෑසන ආහාරය', 'Breakfast', '朝食'),
  'Lunch' => app.l.tr('දිවා ආහාරය', 'Lunch', '昼食'),
  'Dinner' => app.l.tr('රාත්‍රී ආහාරය', 'Dinner', '夕食'),
  'Snack' => app.l.tr('අතුරුපස', 'Snack', '軽食'),
  'Train' => app.l.tr('දුම්රිය', 'Train', '電車'),
  'Bus' => app.l.tr('බස් රථය', 'Bus', 'バス'),
  'Walk' => app.l.tr('ඇවිදීම', 'Walk', '徒歩'),
  'Other' => app.l.tr('වෙනත්', 'Other', 'その他'),
  'Food' => app.l.tr('ආහාර', 'Food', '食事'),
  'company' => app.l.tr('සමාගම', 'Company', '会社'),
  'position' => app.l.tr('තනතුර', 'Position', '職種'),
  'contact' => app.l.tr('සම්බන්ධතාව', 'Contact', '連絡先'),
  'from_station' => app.l.tr('ආරම්භක ස්ථානය', 'From station', '出発駅'),
  'to_station' => app.l.tr('ගමනාන්ත ස්ථානය', 'To station', '到着駅'),
  'duration' => app.l.tr('කාලය', 'Duration', '所要時間'),
  'transfers' => app.l.tr('මාරු කිරීම්', 'Transfers', '乗り換え'),
  'ingredients' => app.l.tr('අමුද්‍රව්‍ය', 'Ingredients', '材料'),
  'steps' => app.l.tr('පියවර', 'Steps', '手順'),
  'quantity' => app.l.tr('ප්‍රමාණය', 'Quantity', '数量'),
  'warranty_until' => app.l.tr('වගකීම අවසන්', 'Warranty until', '保証期限'),
  'return_deadline' => app.l.tr(
    'ආපසු දීමේ අවසන් දිනය',
    'Return deadline',
    '返品期限',
  ),
  'store' => app.l.tr('සාප්පුව', 'Store', '店'),
  'target' => app.l.tr('ඉලක්කය', 'Target', '目標'),
  'streak' => app.l.tr('අඛණ්ඩ දින', 'Streak', '連続日数'),
  'value' => app.l.tr('අගය', 'Value', '値'),
  'unit' => app.l.tr('ඒකකය', 'Unit', '単位'),
  'recipient' => app.l.tr('ලබන්නා', 'Recipient', '宛先'),
  'phone_or_email' => app.l.tr('දුරකථනය / ඊමේල්', 'Phone / email', '電話・メール'),
  'relationship' => app.l.tr('සම්බන්ධතාව', 'Relationship', '関係'),
  'author_or_url' => app.l.tr('කතුවරයා / URL', 'Author / URL', '著者・URL'),
  'progress' => app.l.tr('ප්‍රගතිය', 'Progress', '進捗'),
  'destination' => app.l.tr('ගමනාන්තය', 'Destination', '目的地'),
  'details' => app.l.tr('විස්තර', 'Details', '詳細'),
  'person' => app.l.tr('පුද්ගලයා', 'Person', '相手'),
  _ => value,
};

class GenericModuleScreen extends ConsumerStatefulWidget {
  const GenericModuleScreen({super.key, required this.config});
  final ModuleConfig config;
  @override
  ConsumerState<GenericModuleScreen> createState() => _State();
}

class _State extends ConsumerState<GenericModuleScreen> {
  String _query = '';
  String? _filter;
  Future<List<Map<String, Object?>>>? _future;
  int _loadedRevision = -1;
  // Double-tapping Add/FAB/a row (or the double-tap-to-add gesture)
  // used to stack two edit dialogs; saving both duplicated the record.
  bool _editing = false;

  @override
  void didUpdateWidget(GenericModuleScreen old) {
    super.didUpdateWidget(old);
    // Same State reused for a different module table must not keep
    // showing the previous table's rows/filter.
    if (old.config.table != widget.config.table) {
      _future = null;
      _loadedRevision = -1;
      _filter = null;
      _query = '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final db = app.db;
    if (db == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            app.l.tr(
              'දත්ත ගබඩාව විවෘත වී නැත.',
              'Database is not open.',
              'データベースが開いていません。',
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    // Cache the future: search typing setStates this screen and must not
    // re-query (or reset scroll via a revision key) on every keystroke.
    if (_future == null || _loadedRevision != app.revision) {
      _loadedRevision = app.revision;
      _future = db.list(widget.config.table);
    }
    return Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onDoubleTap: () => _edit(context, app, null),
        child: Column(
        children: [
          if (widget.config.notice != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 110),
              child: SingleChildScrollView(
                child: Card(
              margin: const EdgeInsets.all(12),
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(widget.config.notice!),
              ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: app.l.t('search'),
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (v) => setState(() => _query = v.toLowerCase()),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: () => _edit(context, app, null),
                  icon: const Icon(Icons.add),
                  label: Text(app.l.t('add')),
                ),
              ],
            ),
          ),
          if (widget.config.categories.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  ChoiceChip(
                    label: Text(displayValue(app, 'All')),
                    selected: _filter == null,
                    onSelected: (_) => setState(() => _filter = null),
                  ),
                  for (final c in widget.config.categories)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: ChoiceChip(
                        label: Text(displayValue(app, c)),
                        selected: _filter == c,
                        onSelected: (_) => setState(() => _filter = c),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: FutureBuilder<List<Map<String, Object?>>>(
              future: _future,
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(
                    child: FilledButton(
                      onPressed: () => setState(() {
                        _future = null;
                        _loadedRevision = -1;
                      }),
                      child: Text(
                        app.l.tr('නැවත උත්සාහ කරන්න', 'Retry', '再試行'),
                      ),
                    ),
                  );
                }
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                var rows = snap.data!;
                if (_filter != null) {
                  rows = rows.where((r) => r['category'] == _filter).toList();
                }
                if (_query.isNotEmpty) {
                  rows = rows
                      .where(
                        (r) =>
                            '${r['title']} ${r['category']} ${r['note']} ${r['extra']}'
                                .toLowerCase()
                                .contains(_query),
                      )
                      .toList();
                }
                if (rows.isEmpty) {
                  return Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          widget.config.icon,
                          size: 52,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(app.l.t('noData')),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => _edit(context, app, null),
                          icon: const Icon(Icons.add),
                          label: Text(app.l.t('add')),
                        ),
                        const SizedBox(height: 8),
                        const Text('Tip: double-tap anywhere to add.'),
                      ],
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final r = rows[i];
                    final extra = AppDb.decodeExtra(r['extra']);
                    // parseAmount also rejects a stored NaN/Infinity,
                    // which formatMoney must never be handed.
                    final amountValue = r['amount'] == null
                        ? null
                        : parseAmount('${r['amount']}');
                    final subtitle = [
                      if ('${r['category'] ?? ''}'.isNotEmpty)
                        displayValue(app, '${r['category']}'),
                      if ('${r['status'] ?? ''}'.isNotEmpty)
                        displayValue(app, '${r['status']}'),
                      if (r['date'] != null) '${r['date']}',
                      if (amountValue != null)
                        formatMoney(amountValue, app.currency),
                      if (extra.isNotEmpty)
                        extra.entries
                            .where((e) => e.key != 'file_path')
                            .map(
                              (e) => '${displayValue(app, e.key)}: ${e.value}',
                            )
                            .join(' · '),
                      if ('${r['note'] ?? ''}'.isNotEmpty) '${r['note']}',
                    ].join('\n');
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        leading: Icon(widget.config.icon),
                        title: Text('${r['title'] ?? ''}'),
                        subtitle: Text(subtitle),
                        isThreeLine: subtitle.contains('\n'),
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) async {
                            if (v == 'edit') {
                              await _edit(context, app, r);
                            } else if (v == 'delete') {
                              if (await confirmDialog(
                                    context,
                                    app.l.t('delete'),
                                    '${r['title'] ?? ''}',
                                  ) &&
                                  context.mounted) {
                                try {
                                  await app.deleteWithTrash(
                                    widget.config.table,
                                    r,
                                  );
                                } catch (e) {
                                  if (context.mounted) {
                                    showSaveErrorSnack(context, app, e);
                                  }
                                  return;
                                }
                                if (context.mounted) {
                                  final trashIndex = app.trashItems.length - 1;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        app.l.tr(
                                          'කුණු බඳුනට දැම්මා (දින 30)',
                                          'Moved to trash (30 days)',
                                          'ゴミ箱に移動しました（30日間）',
                                        ),
                                      ),
                                      action: trashIndex < 0
                                          ? null
                                          : SnackBarAction(
                                              label: app.l.tr(
                                                'අවලංගු කරන්න',
                                                'Undo',
                                                '元に戻す',
                                              ),
                                              onPressed: () async {
                                                try {
                                                  await app.restoreFromTrash(
                                                    trashIndex,
                                                  );
                                                } catch (e) {
                                                  if (context.mounted) {
                                                    showSaveErrorSnack(
                                                      context,
                                                      app,
                                                      e,
                                                    );
                                                  }
                                                }
                                              },
                                            ),
                                    ),
                                  );
                                }
                              }
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'edit',
                              child: Text(app.l.t('edit')),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(app.l.t('delete')),
                            ),
                          ],
                        ),
                        onTap: () => _edit(context, app, r),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => _edit(context, app, null),
        icon: const Icon(Icons.add),
        label: Text(app.l.t('add')),
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    AppState app,
    Map<String, Object?>? existing,
  ) async {
    if (_editing || app.db == null) return;
    _editing = true;
    try {
      await _editInner(context, app, existing);
    } finally {
      _editing = false;
    }
  }

  Future<void> _editInner(
    BuildContext context,
    AppState app,
    Map<String, Object?>? existing,
  ) async {
    if (app.db == null) return;
    final extra = AppDb.decodeExtra(existing?['extra']);
    final title = TextEditingController(text: '${existing?['title'] ?? ''}');
    final note = TextEditingController(text: '${existing?['note'] ?? ''}');
    final amount = TextEditingController(text: '${existing?['amount'] ?? ''}');
    // New record defaults to today; editing a record with no date must
    // not silently stamp today onto it when saved.
    final date = TextEditingController(
      text: existing == null
          ? fmtDate(DateTime.now())
          : '${existing['date'] ?? ''}',
    );
    final extraCtrls = {
      for (final f in widget.config.extraFields)
        f: TextEditingController(text: '${extra[f] ?? ''}'),
    };
    // A stored category/status outside the configured list (e.g. a shop
    // name saved as a purchase category) must be added to the items,
    // otherwise DropdownButtonFormField asserts and the dialog crashes.
    // Stringify instead of casting: an imported row can carry a numeric
    // category/status, and `as String?` crashed the edit dialog.
    String? storedText(Object? v) {
      final s = v == null ? '' : '$v'.trim();
      return s.isEmpty ? null : s;
    }

    final categories = [...widget.config.categories];
    String? category =
        storedText(existing?['category']) ??
        (categories.isEmpty ? null : categories.first);
    if (category != null && !categories.contains(category)) {
      categories.add(category);
    }
    final statuses = [...widget.config.statuses];
    String? status =
        storedText(existing?['status']) ??
        (statuses.isEmpty ? null : statuses.first);
    if (status != null && !statuses.contains(status)) {
      statuses.add(status);
    }
    String? filePath = storedText(extra['file_path']);
    String? error;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: EdgeInsets.fromLTRB(
            16,
            24,
            16,
            24 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          title: Text(existing == null ? app.l.t('add') : app.l.t('edit')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error != null) ...[
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(ctx).colorScheme.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: title,
                  autofocus: existing == null,
                  decoration: InputDecoration(labelText: app.l.t('title')),
                ),
                if (categories.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: app.l.t('category')),
                    items: categories
                        .map(
                          (c) => DropdownMenuItem(
                            value: c,
                            child: Text(
                              displayValue(app, c),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setS(() => category = v),
                  ),
                if (statuses.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: status,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: app.l.t('status')),
                    items: statuses
                        .map(
                          (c) => DropdownMenuItem(
                            value: c,
                            child: Text(
                              displayValue(app, c),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setS(() => status = v),
                  ),
                TextField(
                  controller: date,
                  decoration: InputDecoration(
                    labelText:
                        '${widget.config.dateLabel == 'Date / දිනය' ? app.l.t('date') : widget.config.dateLabel} (YYYY-MM-DD)',
                  ),
                ),
                if (widget.config.showAmount)
                  TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(labelText: app.l.t('amount')),
                  ),
                for (final f in widget.config.extraFields)
                  TextField(
                    controller: extraCtrls[f],
                    decoration: InputDecoration(
                      labelText: displayValue(app, f),
                    ),
                  ),
                TextField(
                  controller: note,
                  maxLines: 3,
                  decoration: InputDecoration(labelText: app.l.t('notes')),
                ),
                if (widget.config.filePicker) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.attach_file),
                    label: Text(
                      filePath == null
                          ? app.l.tr('ගොනුව අමුණන්න', 'Attach file', 'ファイルを添付')
                          : filePath!.split('/').last,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: () async {
                      final res = await FilePicker.pickFile();
                      // Dialog may have been dismissed while picking.
                      if (res != null && res.path != null && ctx.mounted) {
                        setS(() => filePath = res.path);
                      }
                    },
                  ),
                  Text(
                    app.l.tr(
                      'ගොනුව ඔබේ දුරකථනයේම පවතී; එහි මාර්ගය පමණක් සුරැකේ. හැඳුනුම් අංක සටහන් වල නොතබන්න.',
                      'File stays on your device; only its path is saved. Do not store identity numbers in notes.',
                      'ファイルは端末内に残り、パスだけが保存されます。身分証番号をメモに書かないでください。',
                    ),
                    style: const TextStyle(fontSize: 12),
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
                final amt = amount.text.trim();
                if (title.text.trim().isEmpty) {
                  setS(
                    () => error = app.l.tr(
                      'මාතෘකාව ඇතුළත් කරන්න.',
                      'Please enter a title.',
                      'タイトルを入力してください。',
                    ),
                  );
                } else if (date.text.trim().isNotEmpty &&
                    parseStrictDate(date.text.trim()) == null) {
                  setS(
                    () => error = app.l.tr(
                      'දිනය YYYY-MM-DD ආකාරයට ඇතුළත් කරන්න.',
                      'Enter the date as YYYY-MM-DD.',
                      '日付は YYYY-MM-DD 形式で入力してください。',
                    ),
                  );
                } else if (widget.config.showAmount &&
                    amt.isNotEmpty &&
                    (parseAmount(amt) == null || parseAmount(amt)! < 0)) {
                  setS(
                    () => error = app.l.tr(
                      'නිවැරදි මුදලක් ඇතුළත් කරන්න.',
                      'Enter a valid amount.',
                      '正しい金額を入力してください。',
                    ),
                  );
                } else {
                  Navigator.pop(ctx, true);
                }
              },
              child: Text(app.l.t('save')),
            ),
          ],
        ),
      ),
    );
    void disposeAll() => disposeControllersLater([
      title,
      note,
      amount,
      date,
      ...extraCtrls.values,
    ]);

    if (saved != true || title.text.trim().isEmpty) {
      disposeAll();
      return;
    }
    // Start from the stored extra so keys this module's config does not
    // edit (written by another screen) survive an edit instead of
    // being wiped; a cleared field removes its key.
    final newExtra = <String, Object?>{...extra};
    for (final e in extraCtrls.entries) {
      if (e.value.text.trim().isEmpty) {
        newExtra.remove(e.key);
      } else {
        newExtra[e.key] = e.value.text.trim();
      }
    }
    if (filePath == null) {
      newExtra.remove('file_path');
    } else {
      newExtra['file_path'] = filePath;
    }
    final row = <String, Object?>{
      'title': title.text.trim(),
      'category': category,
      'status': status,
      'date': date.text.trim().isEmpty ? null : date.text.trim(),
      'amount': widget.config.showAmount
          ? parseAmount(amount.text)
          : existing?['amount'],
      'note': note.text.trim(),
      'extra': jsonEncode(newExtra),
    };
    disposeAll();
    try {
      // id may come back as a num from an imported row; treating a
      // non-int id as "new" duplicated the record on every edit.
      final rawId = existing?['id'];
      final existingId = rawId is num
          ? rawId.toInt()
          : int.tryParse('${rawId ?? ''}');
      final int savedId;
      if (existing == null || existingId == null) {
        savedId = await app.db!.insert(widget.config.table, row);
      } else {
        savedId = existingId;
        final changed = await app.db!.update(
          widget.config.table,
          existingId,
          row,
        );
        if (changed == 0) {
          throw StateError('This record no longer exists. Please reopen.');
        }
      }
      // Verify the row really exists before claiming success.
      final check = await app.db!.list(
        widget.config.table,
        where: 'id = ?',
        args: [savedId],
      );
      if (check.isEmpty) {
        throw StateError('Save could not be verified. Please try again.');
      }
      if (mounted) {
        setState(() {
          _future = app.db!.list(widget.config.table);
          _loadedRevision = app.revision + 1;
        });
      }
      app.bump();
      if (context.mounted) showSavedSnack(context, app);
    } catch (e) {
      if (context.mounted) showSaveErrorSnack(context, app, e);
    }
  }
}

/// Tabbed container for modules with several record types.
class TabbedModule extends StatefulWidget {
  const TabbedModule({super.key, required this.tabs, this.initialIndex = 0});
  final List<(String, Widget)> tabs;
  final int initialIndex;
  @override
  State<TabbedModule> createState() => _TabbedModuleState();
}

class _TabbedModuleState extends State<TabbedModule>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late final PageController _pages;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    // clamp(0, -1) throws for an empty tab list before build's guard.
    _index = widget.tabs.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.tabs.length - 1);
    _tabs = TabController(length: widget.tabs.length, vsync: this, initialIndex: _index);
    _pages = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _select(int i) {
    if (i == _index || i < 0 || i >= widget.tabs.length) return;
    setState(() => _index = i);
    _tabs.animateTo(i);
    _pages.jumpToPage(i);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tabs.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        // Pill tab bar like the reference apps.
        Container(
          margin: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            dividerColor: Colors.transparent,
            indicator: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(999),
            ),
            indicatorSize: TabBarIndicatorSize.tab,
            labelColor: scheme.onPrimary,
            unselectedLabelColor: scheme.onSurfaceVariant,
            labelStyle: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
            splashBorderRadius: BorderRadius.circular(999),
            onTap: _select,
            tabs: [for (final t in widget.tabs) Tab(text: t.$1, height: 42)],
          ),
        ),
        Expanded(
          // Lazy: only the visible tab (and swipe neighbour) builds.
          // TabBarView built every tab up front — Finance has 13 tabs,
          // Study 11, each firing DB queries on open = freeze.
          child: PageView.builder(
            controller: _pages,
            itemCount: widget.tabs.length,
            onPageChanged: (i) {
              if (i != _index) {
                setState(() => _index = i);
                _tabs.animateTo(i);
              }
            },
            itemBuilder: (_, i) => widget.tabs[i].$2,
          ),
        ),
      ],
    );
  }
}
