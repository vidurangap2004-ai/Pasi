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

Future<bool> confirmDialog(
  BuildContext context,
  String title,
  String body,
) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel / අවලංගු'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Confirm / තහවුරු'),
        ),
      ],
    ),
  );
  return r ?? false;
}

class GenericModuleScreen extends ConsumerStatefulWidget {
  const GenericModuleScreen({super.key, required this.config});
  final ModuleConfig config;
  @override
  ConsumerState<GenericModuleScreen> createState() => _State();
}

class _State extends ConsumerState<GenericModuleScreen> {
  String _query = '';
  String? _filter;

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final db = app.db!;
    return Scaffold(
      body: Column(
        children: [
          if (widget.config.notice != null)
            Card(
              margin: const EdgeInsets.all(12),
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(widget.config.notice!),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: app.l.t('search'),
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v.toLowerCase()),
            ),
          ),
          if (widget.config.categories.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  ChoiceChip(
                    label: const Text('All / සියල්ල'),
                    selected: _filter == null,
                    onSelected: (_) => setState(() => _filter = null),
                  ),
                  for (final c in widget.config.categories)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: ChoiceChip(
                        label: Text(c),
                        selected: _filter == c,
                        onSelected: (_) => setState(() => _filter = c),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: FutureBuilder<List<Map<String, Object?>>>(
              key: ValueKey(app.revision),
              future: db.list(widget.config.table),
              builder: (context, snap) {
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
                  return Center(child: Text(app.l.t('noData')));
                }
                return ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final r = rows[i];
                    final extra = AppDb.decodeExtra(r['extra']);
                    final subtitle = [
                      if (r['category'] != null) '${r['category']}',
                      if (r['status'] != null) '${r['status']}',
                      if (r['date'] != null) '${r['date']}',
                      if (r['amount'] != null)
                        formatMoney(
                          (r['amount'] as num).toDouble(),
                          app.currency,
                        ),
                      if (extra.isNotEmpty)
                        extra.entries
                            .map((e) => '${e.key}: ${e.value}')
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
                        title: Text('${r['title']}'),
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
                                '${r['title']}',
                              )) {
                                await app.deleteWithTrash(
                                  widget.config.table,
                                  r,
                                );
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: const Text(
                                        'කුණු බඳුනට දැම්මා (දින 30) Moved to trash',
                                      ),
                                      action: SnackBarAction(
                                        label: 'Undo',
                                        onPressed: () => app.restoreFromTrash(
                                          app.trashItems.length - 1,
                                        ),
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
    final extra = AppDb.decodeExtra(existing?['extra']);
    final title = TextEditingController(text: '${existing?['title'] ?? ''}');
    final note = TextEditingController(text: '${existing?['note'] ?? ''}');
    final amount = TextEditingController(text: '${existing?['amount'] ?? ''}');
    final date = TextEditingController(
      text: '${existing?['date'] ?? fmtDate(DateTime.now())}',
    );
    final extraCtrls = {
      for (final f in widget.config.extraFields)
        f: TextEditingController(text: '${extra[f] ?? ''}'),
    };
    String? category =
        existing?['category'] as String? ??
        (widget.config.categories.isEmpty
            ? null
            : widget.config.categories.first);
    String? status =
        existing?['status'] as String? ??
        (widget.config.statuses.isEmpty ? null : widget.config.statuses.first);
    String? filePath = extra['file_path'] as String?;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(existing == null ? app.l.t('add') : app.l.t('edit')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  decoration: InputDecoration(labelText: app.l.t('title')),
                ),
                if (widget.config.categories.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    decoration: InputDecoration(labelText: app.l.t('category')),
                    items: widget.config.categories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) => setS(() => category = v),
                  ),
                if (widget.config.statuses.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: status,
                    decoration: InputDecoration(labelText: app.l.t('status')),
                    items: widget.config.statuses
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) => setS(() => status = v),
                  ),
                TextField(
                  controller: date,
                  decoration: InputDecoration(
                    labelText: '${widget.config.dateLabel} (YYYY-MM-DD)',
                  ),
                ),
                if (widget.config.showAmount)
                  TextField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: app.l.t('amount')),
                  ),
                for (final f in widget.config.extraFields)
                  TextField(
                    controller: extraCtrls[f],
                    decoration: InputDecoration(labelText: f),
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
                          ? 'Attach file / ගොනුව අමුණන්න'
                          : filePath!.split('/').last,
                    ),
                    onPressed: () async {
                      final res = await FilePicker.pickFile();
                      if (res != null && res.path != null) {
                        setS(() => filePath = res.path);
                      }
                    },
                  ),
                  const Text(
                    'File stays on your device; only its path is saved. Do not store identity numbers in notes. / ගොනුව ඔබේ දුරකථනයේම පවතී.',
                    style: TextStyle(fontSize: 12),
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
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(app.l.t('save')),
            ),
          ],
        ),
      ),
    );
    if (saved != true || title.text.trim().isEmpty) return;
    final newExtra = {
      for (final e in extraCtrls.entries)
        if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
      'file_path': ?filePath,
    };
    final row = <String, Object?>{
      'title': title.text.trim(),
      'category': category,
      'status': status,
      'date': date.text.trim().isEmpty ? null : date.text.trim(),
      'amount': widget.config.showAmount
          ? double.tryParse(amount.text.trim())
          : existing?['amount'],
      'note': note.text.trim(),
      'extra': jsonEncode(newExtra),
    };
    if (existing == null) {
      await app.db!.insert(widget.config.table, row);
    } else {
      await app.db!.update(widget.config.table, existing['id'] as int, row);
    }
    app.bump();
  }
}

/// Tabbed container for modules with several record types.
class TabbedModule extends StatelessWidget {
  const TabbedModule({super.key, required this.tabs});
  final List<(String, Widget)> tabs;
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: tabs.length,
      child: Column(
        children: [
          TabBar(
            isScrollable: true,
            tabs: [for (final t in tabs) Tab(text: t.$1)],
          ),
          Expanded(child: TabBarView(children: [for (final t in tabs) t.$2])),
        ],
      ),
    );
  }
}
