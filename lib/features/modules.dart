import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_state.dart';
import '../core/database.dart';
import '../core/logic.dart';
import 'generic_module.dart';
import 'shopping.dart' show ShoppingScreen;
import 'call_manager.dart' show CallManagerScreen, TranslatorScreen;
import 'chat.dart' show ChatScreen;
import 'nostr_chat.dart' show NostrChatScreen;
import 'transport_map.dart' show OdptLiveTab, TransportMap;
import 'study_data.dart' show workplacePhrases;

// ---------- Documents ----------
class DocumentsScreen extends ConsumerWidget {
  const DocumentsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    return Scaffold(
      body: Column(
        children: [
          Card(
            margin: const EdgeInsets.all(12),
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                app.l.tr(
                  'ගමන් බලපත්‍ර / නේවාසික කාඩ් අංක සටහන් වල නොතබන්න. සංකේතනය සහ ජෛවමිතික අගුල ඊළඟ අදියරට සැලසුම් කර ඇත — v0.1 හි තවම ක්‍රියාත්මක නැත.',
                  'Do NOT store passport / residence-card numbers in notes. '
                      'Encryption & biometric lock are planned for the next phase — not yet active in v0.1.',
                  'パスポートや在留カードの番号をメモに書かないでください。暗号化と生体認証ロックは次期フェーズの予定で、v0.1では未対応です。',
                ),
              ),
            ),
          ),
          Expanded(child: _DocumentsList(app: app)),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: null,
        onPressed: () => _editDoc(context, app, null),
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _DocumentsList extends StatefulWidget {
  const _DocumentsList({required this.app});
  final AppState app;
  @override
  State<_DocumentsList> createState() => _DocumentsListState();
}

class _DocumentsListState extends State<_DocumentsList> {
  Future<List<Map<String, Object?>>>? _future;
  int _loadedRevision = -1;

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final now = DateTime.now();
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
      _future = app.db!.list('documents', orderBy: 'expiry_date ASC');
    }
    return FutureBuilder<List<Map<String, Object?>>>(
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
        final rows = snap.data!;
        if (rows.isEmpty) return Center(child: Text(app.l.t('noData')));
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 96),
          itemCount: rows.length,
          itemBuilder: (context, i) {
            final r = rows[i];
            final exp = DateTime.tryParse('${r['expiry_date'] ?? ''}');
            final days = exp == null ? null : daysUntil(exp, now);
            final warn = days != null && days <= 90;
            return Card(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              color: warn && days < 0
                  ? Theme.of(context).colorScheme.errorContainer
                  : null,
              child: ListTile(
                leading: Icon(warn ? Icons.warning : Icons.folder),
                title: Text('${r['title'] ?? ''}'),
                subtitle: Text(
                  [
                    if ('${r['category'] ?? ''}'.isNotEmpty) '${r['category']}',
                    if (r['issue_date'] != null)
                      '${app.l.tr('නිකුත් කළා', 'Issued', '発行日')}: ${r['issue_date']}',
                    if (r['expiry_date'] != null)
                      '${app.l.tr('කල් ඉකුත්වීම', 'Expiry', '有効期限')}: ${r['expiry_date']}${days != null ? ' (${app.l.tr('දින $days', '$days days', '$days日')})' : ''}',
                    if ('${r['tags'] ?? ''}'.isNotEmpty)
                      '${app.l.tr('ටැග්', 'Tags', 'タグ')}: ${r['tags']}',
                    if (r['file_path'] != null)
                      '${app.l.tr('ගොනුව', 'File', 'ファイル')}: ${'${r['file_path']}'.split('/').last}',
                    if ('${r['note'] ?? ''}'.isNotEmpty) '${r['note']}',
                  ].join('\n'),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: () async {
                    if (await confirmDialog(
                          context,
                          app.l.t('delete'),
                          '${r['title'] ?? ''}',
                        ) &&
                        context.mounted) {
                      await app.deleteWithTrash('documents', r);
                    }
                  },
                ),
                onTap: () => _editDoc(context, app, r),
              ),
            );
          },
        );
      },
    );
  }
}

Future<void> _editDoc(
  BuildContext context,
  AppState app,
  Map<String, Object?>? existing,
) async {
  if (app.db == null) return;
  // Dedicated dialog (documents table has dedicated columns, not the
  // generic shape).
  final title = TextEditingController(text: '${existing?['title'] ?? ''}');
  final issue = TextEditingController(text: '${existing?['issue_date'] ?? ''}');
  final expiry = TextEditingController(
    text: '${existing?['expiry_date'] ?? ''}',
  );
  final tags = TextEditingController(text: '${existing?['tags'] ?? ''}');
  final note = TextEditingController(text: '${existing?['note'] ?? ''}');
  var category = '${existing?['category'] ?? 'Passport'}';
  const cats = [
    'Passport',
    'Residence card',
    'School',
    'Employment',
    'Insurance',
    'Tax',
    'Receipt',
    'Other',
  ];
  if (!cats.contains(category)) category = 'Other';
  String catLabel(String c) => switch (c) {
    'Passport' => app.l.tr('ගමන් බලපත්‍රය', 'Passport', 'パスポート'),
    'Residence card' => app.l.tr('නේවාසික කාඩ්පත', 'Residence card', '在留カード'),
    'School' => app.l.tr('පාසල', 'School', '学校'),
    'Employment' => app.l.tr('රැකියාව', 'Employment', '雇用'),
    'Insurance' => app.l.tr('රක්ෂණය', 'Insurance', '保険'),
    'Tax' => app.l.tr('බදු', 'Tax', '税金'),
    'Receipt' => app.l.tr('රිසිට්පත', 'Receipt', '領収書'),
    _ => app.l.tr('වෙනත්', 'Other', 'その他'),
  };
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
            children: [
              TextField(
                controller: title,
                autofocus: existing == null,
                decoration: InputDecoration(labelText: app.l.t('title')),
              ),
              DropdownButtonFormField<String>(
                initialValue: category,
                isExpanded: true,
                decoration: InputDecoration(labelText: app.l.t('category')),
                items: cats
                    .map(
                      (c) => DropdownMenuItem(
                        value: c,
                        child: Text(
                          catLabel(c),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setS(() => category = v ?? 'Other'),
              ),
              TextField(
                controller: issue,
                decoration: InputDecoration(
                  labelText:
                      '${app.l.tr('නිකුත් කළ දිනය', 'Issue date', '発行日')} (YYYY-MM-DD)',
                ),
              ),
              TextField(
                controller: expiry,
                decoration: InputDecoration(
                  labelText:
                      '${app.l.tr('කල් ඉකුත්වන දිනය', 'Expiry date', '有効期限')} (YYYY-MM-DD)',
                ),
              ),
              TextField(
                controller: tags,
                decoration: InputDecoration(
                  labelText: app.l.tr('ටැග්', 'Tags', 'タグ'),
                ),
              ),
              TextField(
                controller: note,
                maxLines: 2,
                decoration: InputDecoration(labelText: app.l.t('notes')),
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
              bool badDate(TextEditingController c) =>
                  c.text.trim().isNotEmpty &&
                  DateTime.tryParse(c.text.trim()) == null;
              final issueDate = DateTime.tryParse(issue.text.trim());
              final expiryDate = DateTime.tryParse(expiry.text.trim());
              if (title.text.trim().isEmpty) {
                setS(
                  () => error = app.l.tr(
                    'මාතෘකාව ඇතුළත් කරන්න.',
                    'Please enter a title.',
                    'タイトルを入力してください。',
                  ),
                );
              } else if (badDate(issue) || badDate(expiry)) {
                setS(
                  () => error = app.l.tr(
                    'දිනය YYYY-MM-DD ආකාරයට ඇතුළත් කරන්න.',
                    'Enter dates as YYYY-MM-DD.',
                    '日付は YYYY-MM-DD 形式で入力してください。',
                  ),
                );
              } else if (issueDate != null &&
                  expiryDate != null &&
                  expiryDate.isBefore(issueDate)) {
                setS(
                  () => error = app.l.tr(
                    'කල් ඉකුත්වීම නිකුත් කළ දිනයට පෙර විය නොහැක.',
                    'Expiry cannot be before the issue date.',
                    '有効期限は発行日より前にできません。',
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
  void disposeAll() {
    for (final c in [title, issue, expiry, tags, note]) {
      c.dispose();
    }
  }

  if (saved != true || title.text.trim().isEmpty) {
    disposeAll();
    return;
  }
  final row = {
    'title': title.text.trim(),
    'category': category,
    'issue_date': issue.text.trim().isEmpty ? null : issue.text.trim(),
    'expiry_date': expiry.text.trim().isEmpty ? null : expiry.text.trim(),
    'tags': tags.text.trim(),
    'note': note.text.trim(),
    'file_path': existing?['file_path'],
  };
  disposeAll();
  try {
    final existingId = existing?['id'];
    if (existing == null || existingId is! int) {
      await app.db!.insert('documents', row);
    } else {
      await app.db!.update('documents', existingId, row);
    }
    app.bump();
    if (context.mounted) showSavedSnack(context, app);
  } catch (e) {
    if (context.mounted) showSaveErrorSnack(context, app, e);
  }
}

// ---------- Work & Career ----------
class WorkScreen extends ConsumerWidget {
  const WorkScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    return TabbedModule(
      tabs: [
        (app.l.tr('වැඩ මුර', 'Shifts', 'シフト'), const _Shifts()),
        (
          app.l.tr('අයදුම්පත්', 'Applications', '応募'),
          GenericModuleScreen(
            config: ModuleConfig(
              table: 'job_applications',
              title: 'Job applications',
              icon: Icons.business_center,
              statuses: const ['applied', 'interview', 'offer', 'rejected'],
              dateLabel: app.l.tr(
                'සම්මුඛ පරීක්ෂණ / අයදුම් කළ දිනය',
                'Interview / application date',
                '面接・応募日',
              ),
              extraFields: const ['company', 'position', 'contact'],
            ),
          ),
        ),
        (app.l.tr('වාක්‍ය', 'Phrases', 'フレーズ'), const _Phrases()),
      ],
    );
  }
}

class _Phrases extends ConsumerWidget {
  const _Phrases();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      itemCount: workplacePhrases.length,
      itemBuilder: (context, i) {
        final p = workplacePhrases[i];
        return Card(
          child: ListTile(
            title: Text(p.$1),
            subtitle: Text('${p.$2}\n${p.$3}'),
            trailing: IconButton(
              icon: const Icon(Icons.copy),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: p.$1));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        app.l.tr('පිටපත් කළා', 'Copied', 'コピーしました'),
                      ),
                    ),
                  );
                }
              },
            ),
          ),
        );
      },
    );
  }
}

/// Pure shift-row builder (unit-testable persistence logic).
/// Returns null when the shift is invalid (empty employer, bad times,
/// end not after start, negative wage/break).
Map<String, Object?>? buildShiftRow({
  required String employer,
  required String startAt,
  required String endAt,
  required String hourlyWage,
  required String breakMinutes,
  bool overtime = false,
  bool night = false,
}) {
  final st = DateTime.tryParse(startAt.trim());
  final en = DateTime.tryParse(endAt.trim());
  final wage = double.tryParse(hourlyWage.trim());
  final brk = int.tryParse(breakMinutes.trim());
  if (employer.trim().isEmpty ||
      st == null ||
      en == null ||
      !en.isAfter(st) ||
      wage == null ||
      wage < 0 ||
      brk == null ||
      brk < 0) {
    return null;
  }
  return {
    'employer': employer.trim(),
    'start_at': startAt.trim(),
    'end_at': endAt.trim(),
    'hourly_wage': wage,
    'break_minutes': brk,
    'overtime': overtime ? 1 : 0,
    'night': night ? 1 : 0,
  };
}

class _Shifts extends ConsumerStatefulWidget {
  const _Shifts();
  @override
  ConsumerState<_Shifts> createState() => _ShiftsState();
}

class _ShiftsState extends ConsumerState<_Shifts> {
  Future<List<Map<String, Object?>>>? _future;
  int _loadedRevision = -1;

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
      _future = app.db!.list('work_shifts', orderBy: 'start_at ASC');
    }
    return Scaffold(
      body: FutureBuilder<List<Map<String, Object?>>>(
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
          final rows = snap.data!;
          if (rows.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.schedule, size: 56),
                  const SizedBox(height: 12),
                  Text(
                    app.l.tr(
                      'තවම වැඩ මුර නැහැ',
                      'No shifts yet',
                      'シフトはまだありません',
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => _editShift(context, app, null),
                    icon: const Icon(Icons.add),
                    label: Text(
                      app.l.tr('වැඩ මුරයක් එකතු කරන්න', 'Add shift', 'シフトを追加'),
                    ),
                  ),
                ],
              ),
            );
          }
          var totalHours = 0.0, totalPay = 0.0;
          for (final r in rows) {
            final h = _shiftHours(r);
            totalHours += h;
            totalPay += h * ((r['hourly_wage'] as num?)?.toDouble() ?? 0);
          }
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '${app.l.tr('මුළු', 'Total', '合計')}: ${totalHours.toStringAsFixed(1)}h · '
                  '${app.l.tr('ඇස්තමේන්තු ගෙවීම', 'Estimated pay', '給与の見積もり')}: '
                  '${formatMoney(totalPay, app.currency)} '
                  '(${app.l.tr('ඇස්තමේන්තුවක් පමණි', 'estimate, not payroll', '見積もりです')})',
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final r = rows[i];
                    final h = _shiftHours(r);
                    final pay =
                        h * ((r['hourly_wage'] as num?)?.toDouble() ?? 0);
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        leading: const Icon(Icons.schedule),
                        title: Text(
                          '${r['employer'] ?? app.l.tr('වැඩ මුරය', 'Shift', 'シフト')}',
                        ),
                        subtitle: Text(
                          '${r['start_at'] ?? ''} → ${r['end_at'] ?? ''}\n'
                          '${h.toStringAsFixed(1)}h · ${app.l.t('estimate')} ${formatMoney(pay, app.currency)}'
                          '${r['overtime'] == 1 ? ' · ${app.l.tr('අතිකාල', 'overtime', '残業')}' : ''}'
                          '${r['night'] == 1 ? ' · ${app.l.tr('රාත්‍රී', 'night', '夜勤')}' : ''}',
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete),
                          onPressed: () async {
                            if (await confirmDialog(
                                  context,
                                  app.l.t('delete'),
                                  '${r['employer'] ?? ''}',
                                ) &&
                                context.mounted) {
                              await app.deleteWithTrash('work_shifts', r);
                            }
                          },
                        ),
                        onTap: () => _editShift(context, app, r),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => _editShift(context, app, null),
        icon: const Icon(Icons.add),
        label: Text(app.l.tr('වැඩ මුරයක් එකතු කරන්න', 'Add shift', 'シフトを追加')),
      ),
    );
  }

  double _shiftHours(Map<String, Object?> r) {
    final s = DateTime.tryParse('${r['start_at'] ?? ''}');
    final e = DateTime.tryParse('${r['end_at'] ?? ''}');
    if (s == null || e == null) return 0;
    final mins =
        e.difference(s).inMinutes -
        ((r['break_minutes'] as num?)?.toInt() ?? 0);
    return mins <= 0 ? 0 : mins / 60;
  }

  Future<void> _editShift(
    BuildContext context,
    AppState app,
    Map<String, Object?>? existing,
  ) async {
    if (app.db == null) return;
    final employer = TextEditingController(
      text: '${existing?['employer'] ?? ''}',
    );
    final start = TextEditingController(
      text:
          '${existing?['start_at'] ?? '${fmtDate(DateTime.now().add(const Duration(days: 1)))} 09:00'}',
    );
    final end = TextEditingController(
      text:
          '${existing?['end_at'] ?? '${fmtDate(DateTime.now().add(const Duration(days: 1)))} 17:00'}',
    );
    final wage = TextEditingController(
      text: '${existing?['hourly_wage'] ?? '1100'}',
    );
    final breakM = TextEditingController(
      text: '${existing?['break_minutes'] ?? '60'}',
    );
    Future<void> pickDateTime(BuildContext ctx, TextEditingController c) async {
      final initial =
          DateTime.tryParse(c.text.trim()) ??
          DateTime.now().add(const Duration(days: 1));
      final date = await showDatePicker(
        context: ctx,
        initialDate: initial,
        firstDate: DateTime(2020),
        lastDate: DateTime(2100),
      );
      if (date == null || !ctx.mounted) return;
      final time = await showTimePicker(
        context: ctx,
        initialTime: TimeOfDay.fromDateTime(initial),
      );
      if (time == null) return;
      final dt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
      c.text =
          '${fmtDate(dt)} ${dt.hour.toString().padLeft(2, '0')}:'
          '${dt.minute.toString().padLeft(2, '0')}';
    }

    var overtime = existing?['overtime'] == 1;
    var night = existing?['night'] == 1;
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
              children: [
                TextField(
                  controller: employer,
                  autofocus: existing == null,
                  decoration: InputDecoration(
                    labelText: app.l.tr('සේවායෝජකයා', 'Employer', '勤務先'),
                  ),
                ),
                TextField(
                  controller: start,
                  readOnly: true,
                  onTap: () => pickDateTime(ctx, start),
                  decoration: InputDecoration(
                    suffixIcon: const Icon(Icons.calendar_month),
                    labelText:
                        '${app.l.tr('ආරම්භය', 'Start', '開始')} (YYYY-MM-DD HH:MM)',
                  ),
                ),
                TextField(
                  controller: end,
                  readOnly: true,
                  onTap: () => pickDateTime(ctx, end),
                  decoration: InputDecoration(
                    suffixIcon: const Icon(Icons.calendar_month),
                    labelText:
                        '${app.l.tr('අවසානය', 'End', '終了')} (YYYY-MM-DD HH:MM)',
                  ),
                ),
                TextField(
                  controller: wage,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText:
                        '${app.l.tr('පැයක වැටුප', 'Hourly wage', '時給')} (${app.currency})',
                  ),
                ),
                TextField(
                  controller: breakM,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: app.l.tr(
                      'විවේක මිනිත්තු',
                      'Break minutes',
                      '休憩（分）',
                    ),
                  ),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(app.l.tr('අතිකාල', 'Overtime', '残業')),
                  value: overtime,
                  onChanged: (v) => setS(() => overtime = v ?? false),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(app.l.tr('රාත්‍රී මුරය', 'Night shift', '夜勤')),
                  value: night,
                  onChanged: (v) => setS(() => night = v ?? false),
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
                final st = DateTime.tryParse(start.text.trim());
                final en = DateTime.tryParse(end.text.trim());
                final wageValue = double.tryParse(wage.text.trim());
                final breakValue = int.tryParse(breakM.text.trim());
                if (employer.text.trim().isEmpty) {
                  setS(
                    () => error = app.l.tr(
                      'සේවායෝජකයා ඇතුළත් කරන්න.',
                      'Please enter the employer.',
                      '勤務先を入力してください。',
                    ),
                  );
                } else if (st == null || en == null) {
                  setS(
                    () => error = app.l.tr(
                      'වේලාව YYYY-MM-DD HH:MM ආකාරයට ඇතුළත් කරන්න.',
                      'Enter times as YYYY-MM-DD HH:MM.',
                      '時刻は YYYY-MM-DD HH:MM 形式で入力してください。',
                    ),
                  );
                } else if (!en.isAfter(st)) {
                  setS(
                    () => error = app.l.tr(
                      'අවසානය ආරම්භයට පසු විය යුතුය.',
                      'End must be after start.',
                      '終了は開始より後でなければなりません。',
                    ),
                  );
                } else if (wageValue == null ||
                    wageValue < 0 ||
                    breakValue == null ||
                    breakValue < 0) {
                  setS(
                    () => error = app.l.tr(
                      'වැටුප සහ විවේකය නිවැරදි සංඛ්‍යා විය යුතුය.',
                      'Wage and break must be valid numbers.',
                      '時給と休憩は正しい数値で入力してください。',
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
    void disposeAll() {
      for (final c in [employer, start, end, wage, breakM]) {
        c.dispose();
      }
    }

    if (saved != true) {
      disposeAll();
      return;
    }
    final row = buildShiftRow(
      employer: employer.text,
      startAt: start.text,
      endAt: end.text,
      hourlyWage: wage.text,
      breakMinutes: breakM.text,
      overtime: overtime,
      night: night,
    );
    if (row == null) {
      disposeAll();
      return;
    }
    disposeAll();
    try {
      final existingId = existing?['id'];
      if (existing == null || existingId is! int) {
        await app.db!.insert('work_shifts', row);
      } else {
        await app.db!.update('work_shifts', existingId, row);
      }
    } catch (e) {
      if (context.mounted) showSaveErrorSnack(context, app, e);
      return;
    }
    app.bump();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            app.l.tr('වැඩ මුරය සුරකින ලදී ✓', 'Shift saved ✓', 'シフトを保存しました ✓'),
          ),
        ),
      );
    }
    app.bump();
  }
}

// ---------- Simple tabbed generic modules ----------
class TransportScreen extends ConsumerWidget {
  const TransportScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    return TabbedModule(
      tabs: [
        (
          app.l.tr('මාර්ග', 'Routes', 'ルート'),
          GenericModuleScreen(
            config: ModuleConfig(
              table: 'transport_routes',
              title: 'Saved routes',
              icon: Icons.train,
              categories: const ['Train', 'Bus', 'Walk', 'Other'],
              showAmount: true,
              dateLabel: app.l.t('date'),
              extraFields: const [
                'from_station',
                'to_station',
                'duration',
                'transfers',
              ],
              notice: app.l.tr(
                'ඔබේම වාර්තා. සජීවී තොරතුරු සඳහා Live tab එකේ ODPT (නොමිලේ යතුරක් අවශ්‍යයි) භාවිතා කරන්න.',
                'Manual records; live info via ODPT with your free key in the Live tab.',
                '手動の記録です。リアルタイム情報はLiveタブのODPT（無料キーが必要）をご利用ください。',
              ),
            ),
          ),
        ),
        ('Map', const TransportMap()),
        ('Live trains', const OdptLiveTab()),
        (
          'History',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'travel_history',
              title: 'Travel history',
              icon: Icons.history,
              categories: ['Train', 'Bus', 'Other'],
              showAmount: true,
              extraFields: ['from_station', 'to_station'],
            ),
          ),
        ),
      ],
    );
  }
}

class FoodScreen extends ConsumerWidget {
  const FoodScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    return TabbedModule(
      tabs: [
        (
          app.l.tr('ආහාර සැලසුම', 'Meal plan', '食事プラン'),
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'meal_plans',
              title: 'Meal plans',
              icon: Icons.restaurant_menu,
              categories: ['Breakfast', 'Lunch', 'Dinner', 'Snack'],
              extraFields: ['ingredients'],
            ),
          ),
        ),
        (
          app.l.tr('වට්ටෝරු', 'Recipes', 'レシピ'),
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'recipes',
              title: 'Recipes',
              icon: Icons.menu_book,
              categories: ['Sri Lankan', 'Japanese', 'Other'],
              extraFields: ['ingredients', 'steps'],
            ),
          ),
        ),
        (
          app.l.tr('සාප්පු ලැයිස්තුව', 'Shopping', '買い物リスト'),
          const ShoppingScreen(),
        ),
        (
          app.l.tr('ගබඩාව', 'Pantry', '食品庫'),
          GenericModuleScreen(
            config: ModuleConfig(
              table: 'pantry_items',
              title: 'Pantry',
              icon: Icons.kitchen,
              categories: const ['Dry', 'Fridge', 'Frozen', 'Other'],
              dateLabel: app.l.tr('කල් ඉකුත්වන දිනය', 'Expiry', '賞味期限'),
              extraFields: const ['quantity'],
            ),
          ),
        ),
        (
          app.l.tr('මිලදී ගැනීම්', 'Purchases', '購入品'),
          GenericModuleScreen(
            config: ModuleConfig(
              table: 'purchases',
              title: 'Purchases',
              icon: Icons.shopping_bag,
              categories: const ['Electronics', 'Clothes', 'Food', 'Other'],
              showAmount: true,
              dateLabel: app.l.tr('මිලදී ගත් දිනය', 'Purchase date', '購入日'),
              extraFields: const ['warranty_until', 'return_deadline', 'store'],
            ),
          ),
        ),
      ],
    );
  }
}

class WellnessScreen extends ConsumerWidget {
  const WellnessScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    return TabbedModule(
      tabs: [
        (
          app.l.t('habits'),
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'habits',
              title: 'Habits',
              icon: Icons.check_circle,
              statuses: ['pending', 'done'],
              extraFields: ['target', 'streak'],
            ),
          ),
        ),
        (
          app.l.tr('වාර්තා', 'Records', '記録'),
          GenericModuleScreen(
            config: ModuleConfig(
              table: 'wellness_records',
              title: 'Wellness records',
              icon: Icons.favorite,
              categories: const [
                'Sleep',
                'Water',
                'Exercise',
                'Medication',
                'Appointment',
                'Note',
              ],
              extraFields: const ['value', 'unit'],
              notice: app.l.tr(
                'පුද්ගලික වාර්තා පමණි — මෙය වෛද්‍ය උපදෙස් නොවේ. Health Connect ඒකාබද්ධතාවයට ඔබේ පැහැදිලි අවසරය අවශ්‍ය අතර එය සැලසුම් කර ඇත, v0.1 හි ක්‍රියාත්මක නැත.',
                'Personal records only — not medical advice or diagnosis. '
                    'Health Connect integration needs your explicit permission and is planned, not active in v0.1.',
                '個人の記録のみで、医療アドバイスではありません。Health Connect連携は明示的な許可が必要で、v0.1では未対応です。',
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class CommunicationScreen extends ConsumerWidget {
  const CommunicationScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    return TabbedModule(
      tabs: [
        (
          app.l.tr('MyLife චැට්', 'MyLife Chat', 'MyLifeチャット'),
          const NostrChatScreen(),
        ),
        (
          app.l.tr('බෙදාගැනීම සහ Telegram', 'Share & Telegram', '共有・Telegram'),
          const ChatScreen(),
        ),
        (
          app.l.tr('ආකෘති', 'Templates', 'テンプレート'),
          GenericModuleScreen(
            config: ModuleConfig(
              table: 'communication_items',
              title: 'Message templates',
              icon: Icons.message,
              categories: const ['Email', 'Message', 'Work', 'School'],
              extraFields: const ['recipient'],
              notice: app.l.tr(
                'ඔබේ තහවුරු කිරීමකින් තොරව කිසිවක් නොයවයි. යැවීමට සම්බන්ධිත සේවාවක් සහ ඔබේ පැහැදිලි තහවුරු කිරීම අවශ්‍යයි — v0.1 හි සම්බන්ධ වී නැත; ආකෘති අතින් පිටපත් කරන්න.',
                'MyLife OS never sends messages silently. Sending requires a connected provider and your explicit confirmation — not connected in v0.1; copy templates manually.',
                '確認なしに送信することはありません。送信には連携サービスと明示的な確認が必要で、v0.1では未連携です。テンプレートを手動でコピーしてください。',
              ),
            ),
          ),
        ),
        (
          app.l.tr('සම්බන්ධතා', 'Contacts', '連絡先'),
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'contacts',
              title: 'Contact references',
              icon: Icons.contacts,
              extraFields: ['phone_or_email', 'relationship'],
            ),
          ),
        ),
        (
          app.l.tr('පිළිතුරු සිහිපත් කිරීම්', 'Reply reminders', '返信リマインダー'),
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'communication_items',
              title: 'Reply reminders',
              icon: Icons.reply,
              categories: ['Reply'],
              statuses: ['pending', 'done'],
              extraFields: ['recipient'],
            ),
          ),
        ),
      ],
    );
  }
}

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return const GenericModuleScreen(
      config: ModuleConfig(
        table: 'library_items',
        title: 'Library',
        icon: Icons.library_books,
        categories: ['Book', 'PDF', 'Note', 'Link', 'Learning'],
        statuses: ['to read', 'reading', 'done'],
        extraFields: ['author_or_url', 'progress'],
        filePicker: true,
      ),
    );
  }
}

class TravelScreen extends ConsumerWidget {
  const TravelScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    return GenericModuleScreen(
      config: ModuleConfig(
        table: 'travel_plans',
        title: 'Travel',
        icon: Icons.flight,
        categories: const [
          'Trip',
          'Itinerary',
          'Packing',
          'Accommodation',
          'Transport',
        ],
        statuses: const ['planned', 'booked', 'done'],
        showAmount: true,
        dateLabel: app.l.tr('ගමන් දිනය', 'Travel date', '旅行日'),
        extraFields: const ['destination', 'details'],
      ),
    );
  }
}

// ---------- Phone Manager ----------
class PhoneScreen extends ConsumerWidget {
  const PhoneScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    final integrations = <(String, String, String)>[
      (
        app.l.tr('දැනුම්දීම්', 'Notifications', '通知'),
        app.l.tr(
          'කාර්ය සහ ලේඛන සිහිපත් කිරීම්',
          'Task & document reminders',
          'タスクと書類のリマインダー',
        ),
        app.l.tr(
          'සිහිපත් කිරීමක් සුරකින විට පමණක් ඉල්ලයි. විකල්පය: ඇප් එක තුළ ලැයිස්තුව.',
          'Requested just-in-time when you save a reminder. Manual alternative: in-app reminder list.',
          'リマインダー保存時にのみ求めます。代替：アプリ内リスト。',
        ),
      ),
      (
        app.l.tr('ගොනු / ඡායාරූප තේරීම', 'File / Photo picker', 'ファイル・写真選択'),
        app.l.tr(
          'ලේඛන සහ පුස්තකාල ගොනු අමුණන්න',
          'Attach documents & library files',
          '書類とライブラリファイルを添付',
        ),
        app.l.tr(
          'Android පද්ධති තේරීම භාවිතා කරයි; පුළුල් ගබඩා අවසරයක් නැත. විකල්පය: සටහන් ලියන්න.',
          'Uses Android system picker; no broad storage permission. Manual alternative: type notes.',
          'Androidのシステムピッカーを使用し、広範なストレージ権限は不要です。代替：メモ入力。',
        ),
      ),
      (
        app.l.tr('දින දර්ශනය', 'Calendar', 'カレンダー'),
        app.l.tr(
          'උත්සව සමමුහුර්තය (සැලසුම් කර ඇත)',
          'Sync events (planned)',
          '予定の同期（予定）',
        ),
        app.l.tr(
          'READ/WRITE_CALENDAR අවසරය සහ ඔබේ අනුමැතිය අවශ්‍යයි. විකල්පය: සැලසුම්කරු.',
          'Needs READ/WRITE_CALENDAR permission + your approval. Manual alternative: Planner module.',
          'READ/WRITE_CALENDAR権限と承認が必要です。代替：プランナー。',
        ),
      ),
      (
        app.l.tr('සම්බන්ධතා', 'Contacts', '連絡先'),
        app.l.tr(
          'සම්බන්ධතා යොමු (සැලසුම් කර ඇත)',
          'Contact references (planned)',
          '連絡先参照（予定）',
        ),
        app.l.tr(
          'READ_CONTACTS අවශ්‍යයි. විකල්පය: සන්නිවේදනය → සම්බන්ධතා.',
          'Needs READ_CONTACTS. Manual alternative: Communication → Contacts.',
          'READ_CONTACTSが必要です。代替：コミュニケーション → 連絡先。',
        ),
      ),
      (
        app.l.tr('කැමරාව / මයික්‍රෆෝනය', 'Camera / Microphone', 'カメラ・マイク'),
        app.l.tr(
          'ස්කෑන් සහ හඬ (සැලසුම් කර ඇත)',
          'Scanning & voice (planned)',
          'スキャンと音声（予定）',
        ),
        app.l.tr(
          'භාවිතා කරන විට පමණක් ඉල්ලයි. විකල්පය: ගොනු තේරීම / ලිවීම.',
          'Requested only when used. Manual alternative: file picker / typing.',
          '使用時にのみ求めます。代替：ファイル選択・入力。',
        ),
      ),
      (
        app.l.tr('ස්ථානය', 'Location', '位置情報'),
        app.l.tr(
          'ප්‍රවාහන සහාය (සැලසුම් කර ඇත)',
          'Transport help (planned)',
          '交通サポート（予定）',
        ),
        app.l.tr(
          'පෙරබිමේ පමණි, පැහැදිලි කිරීමක් සමඟ. විකල්පය: ස්ථාන නම් ලියන්න.',
          'Foreground only, with explanation. Manual alternative: type station names.',
          'フォアグラウンドのみ、説明付き。代替：駅名を入力。',
        ),
      ),
      (
        'Health Connect',
        app.l.tr(
          'සුවතා සමමුහුර්තය (සැලසුම් කර ඇත)',
          'Wellness sync (planned)',
          '健康同期（予定）',
        ),
        app.l.tr(
          'පැහැදිලි Health Connect කැමැත්ත අවශ්‍යයි. විකල්පය: සුවතා වාර්තා.',
          'Explicit Health Connect consent. Manual alternative: Wellness records.',
          'Health Connectの明示的な同意が必要です。代替：健康記録。',
        ),
      ),
      (
        app.l.tr('ඇමතුම් ඉතිහාසය', 'Call history', '通話履歴'),
        app.l.tr('ඉල්ලන්නේ නැත', 'Not requested', '要求しません'),
        app.l.tr(
          'Google Play ප්‍රතිපත්තියෙන් සීමා කර ඇත; ඒ වෙනුවට අතින් ඇමතුම් වාර්තා භාවිතා කරයි.',
          'Restricted by Google Play policy; MyLife OS uses manual call records instead.',
          'Google Playポリシーで制限されるため、手動の通話記録を使用します。',
        ),
      ),
    ];
    return TabbedModule(
      tabs: [
        (
          app.l.tr('ඒකාබද්ධතා', 'Integrations', '連携'),
          ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    app.l.tr(
                      'අවසර ඉල්ලන්නේ අවශ්‍ය විට පමණි, රහසිගතව නොවේ. ඔබේ පැහැදිලි කැමැත්තෙන් තොරව කිසිවක් උඩුගත නොකරයි. අපනයන/මැකීමේ පාලන සැකසුම් වල ඇත.',
                      'Permissions are requested just-in-time, never secretly. '
                          'Nothing is uploaded without your explicit consent. '
                          'Export/delete controls are in Settings.',
                      '権限は必要なときにのみ求め、秘密裏には行いません。明示的な同意なしにアップロードしません。書き出し・削除は設定にあります。',
                    ),
                  ),
                ),
              ),
              for (final i in integrations)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.phone_android),
                    title: Text(i.$1),
                    subtitle: Text('${i.$2}\n${i.$3}'),
                  ),
                ),
            ],
          ),
        ),
        (
          app.l.tr('ඇමතුම් කළමනාකරණය', 'Call manager', '通話マネージャー'),
          const CallManagerScreen(),
        ),
        (app.l.tr('පරිවර්තකය', 'Translator', '翻訳'), const TranslatorScreen()),
        (
          app.l.tr('ඇමතුම් වාර්තා', 'Call records', '通話記録'),
          GenericModuleScreen(
            config: ModuleConfig(
              table: 'call_records',
              title: 'Manual call records',
              icon: Icons.call,
              categories: const ['Incoming', 'Outgoing', 'Missed'],
              extraFields: const ['person', 'duration'],
              notice: app.l.tr(
                'අතින් වාර්තා. ඇමතුම් ලොගය කියවන්නේ ඔබේ අවසරය ඇතිව ඇමතුම් කළමනාකරණ tab එකේ පමණි.',
                'Manual records. Call log is read only with your permission in Call manager tab.',
                '手動の記録です。通話ログは許可がある場合のみ通話マネージャータブで読み取ります。',
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------- Analytics ----------
class AnalyticsScreen extends ConsumerStatefulWidget {
  const AnalyticsScreen({super.key});
  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsState();
}

class _AnalyticsState extends ConsumerState<AnalyticsScreen> {
  Future<Map<String, List<Map<String, Object?>>>>? _future;
  int _loadedRevision = -1;

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final db = app.db;
    final now = DateTime.now();
    if (db == null) {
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
          'tasks': await db.list('tasks'),
          'tx': await db.list('transactions'),
          'shifts': await db.list('work_shifts'),
          'progress': await db.list('study_progress'),
          'habits': await db.list('habits'),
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
        final tasks = d['tasks'] ?? const [];
        final done = tasks.where((t) => t['status'] == 'done').length;
        final tx = d['tx'] ?? const [];
        final month = summarizeFinance(
          tx,
          from: monthStart(now),
          to: monthEnd(now),
        );
        final cats = expenseByCategory(
          tx.where((r) {
            final dt = DateTime.tryParse('${r['date']}');
            return dt != null &&
                !dt.isBefore(monthStart(now)) &&
                !dt.isAfter(monthEnd(now));
          }).toList(),
        );
        var workHours = 0.0;
        for (final s in d['shifts'] ?? const []) {
          final st = DateTime.tryParse('${s['start_at'] ?? ''}');
          final en = DateTime.tryParse('${s['end_at'] ?? ''}');
          if (st != null && en != null) {
            final mins =
                en.difference(st).inMinutes -
                ((s['break_minutes'] as num?)?.toInt() ?? 0);
            if (mins > 0) workHours += mins / 60;
          }
        }
        final habits = d['habits'] ?? const [];
        final habitsDone = habits.where((h) => h['status'] == 'done').length;
        Widget section(String title, String body) => Card(
          margin: const EdgeInsets.symmetric(vertical: 6),
          child: ListTile(
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(body),
          ),
        );
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            Text(
              '${app.l.tr('වාර්තා කාලය', 'Report range', 'レポート期間')}: '
              '${fmtDate(monthStart(now))} → ${fmtDate(monthEnd(now))} '
              '(${app.l.t('finance')}) · '
              '${app.l.tr('සියලු කාලය (කාර්ය/රැකියා/අධ්‍යාපනය)', 'all-time (tasks/work/study)', '全期間（タスク・仕事・学習）')}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            section(
              app.l.tr('ඵලදායිතාව', 'Productivity', '生産性'),
              '${app.l.tr('සම්පූර්ණ කාර්යයන්', 'Tasks done', '完了タスク')}: '
              '$done/${tasks.length} (${(completionRate(done, tasks.length) * 100).round()}%)',
            ),
            section(
              app.l.t('finance'),
              '${app.l.t('income')} ${formatMoney(month.income, app.currency)} · '
              '${app.l.t('expense')} ${formatMoney(month.expense, app.currency)} · '
              '${app.l.t('balance')} ${formatMoney(month.balance, app.currency)}',
            ),
            section(
              app.l.tr('වර්ගය අනුව වියදම', 'Spending by category', 'カテゴリ別支出'),
              cats.isEmpty
                  ? '—'
                  : cats.entries
                        .map(
                          (e) =>
                              '${e.key}: ${formatMoney(e.value, app.currency)}',
                        )
                        .join('\n'),
            ),
            section(
              app.l.t('work'),
              '${app.l.tr('වාර්තා කළ මුර පැය', 'Recorded shift hours', '記録したシフト時間')}: '
              '${workHours.toStringAsFixed(1)}h',
            ),
            section(
              app.l.t('study'),
              '${app.l.tr('ඉගෙනගත් අයිතම', 'Items studied', '学習済み項目')}: '
              '${(d['progress'] ?? const []).length}',
            ),
            section(
              app.l.t('habits'),
              '${app.l.tr('සම්පූර්ණයි', 'Done', '完了')}: $habitsDone/${habits.length}',
            ),
            Text(
              app.l.tr(
                'සියලු අගයන් ඔබේ දේශීය වාර්තා වලින් විනිවිදභාවයෙන් ගණනය කෙරේ.',
                'All figures are calculated transparently from your local records.',
                'すべての数値は端末内の記録から透明に計算されます。',
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Helper for audit/debug: counts per table.
Future<Map<String, int>> tableCounts(AppDb db) async {
  final out = <String, int>{};
  for (final t in AppDb.allTables) {
    out[t] = (await db.list(t)).length;
  }
  return out;
}
