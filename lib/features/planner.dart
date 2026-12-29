import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_state.dart';
import '../core/logic.dart';
import '../core/notifications.dart';
import 'clock_alarm.dart' show ClockScreen;
import 'stickers.dart';
import 'generic_module.dart'
    show
        confirmDialog,
        disposeControllersLater,
        parseStrictDate,
        showSaveErrorSnack;

const reminderOptions = <String, Duration>{
  '2 days before / දින 2කට පෙර': Duration(days: 2),
  '1 day before / දින 1කට පෙර': Duration(days: 1),
  '3 hours before / පැය 3කට පෙර': Duration(hours: 3),
  '1 hour before / පැය 1කට පෙර': Duration(hours: 1),
  'At event time / වේලාවටම': Duration.zero,
};

/// Stored reminder_offsets values are the [reminderOptions] keys; only the
/// displayed text is localized so old records keep matching.
String reminderLabel(AppState app, String key) => switch (key) {
  '2 days before / දින 2කට පෙර' => app.l.tr(
    'දින 2කට පෙර',
    '2 days before',
    '2日前',
  ),
  '1 day before / දින 1කට පෙර' => app.l.tr(
    'දින 1කට පෙර',
    '1 day before',
    '1日前',
  ),
  '3 hours before / පැය 3කට පෙර' => app.l.tr(
    'පැය 3කට පෙර',
    '3 hours before',
    '3時間前',
  ),
  '1 hour before / පැය 1කට පෙර' => app.l.tr(
    'පැය 1කට පෙර',
    '1 hour before',
    '1時間前',
  ),
  _ => app.l.tr('වේලාවටම', 'At event time', '開始時刻'),
};

/// Pure task-row builder (unit-testable persistence logic).
Map<String, Object?> buildTaskRow({
  required String title,
  String kind = 'task',
  String category = 'Personal',
  String priority = 'medium',
  String? dueAt,
  String? startAt,
  String? endAt,
  String recurrence = 'none',
  String reminderOffsets = '[]',
  String note = '',
  String status = 'pending',
}) => {
  'kind': kind,
  'title': title.trim(),
  'category': category.trim().isEmpty ? 'Personal' : category.trim(),
  'priority': priority,
  'due_at': (dueAt == null || dueAt.trim().isEmpty) ? null : dueAt.trim(),
  'start_at': (startAt == null || startAt.trim().isEmpty)
      ? null
      : startAt.trim(),
  'end_at': (endAt == null || endAt.trim().isEmpty) ? null : endAt.trim(),
  'recurrence': recurrence,
  'reminder_offsets': reminderOffsets,
  'note': note.trim(),
  'status': status,
};

class PlannerScreen extends ConsumerStatefulWidget {
  const PlannerScreen({super.key});
  @override
  ConsumerState<PlannerScreen> createState() => _State();
}

class _State extends ConsumerState<PlannerScreen> {
  String _query = '';
  String _view = 'list'; // list | day | week | month | clock
  DateTime _anchor = DateTime.now();
  Future<List<Map<String, Object?>>>? _future;
  int _loadedRevision = -1;
  // Double-tapping Add/a row used to stack two edit dialogs.
  bool _editing = false;

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (app.db == null) {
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
    // Cache: typing in search setStates this screen; a future created in
    // build (or keyed by revision) re-queried the DB on every keystroke.
    if (_future == null || _loadedRevision != app.revision) {
      _loadedRevision = app.revision;
      _future = app.db!.list('tasks', orderBy: 'due_at ASC, id DESC');
    }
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
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              icon: const Icon(Icons.emoji_emotions),
              label: Text(
                app.l.tr('Sticker සටහනක්', 'Sticker note', 'ステッカーメモ'),
              ),
              onPressed: () => showStickerPicker(context, (id) async {
                final now = DateTime.now();
                try {
                  await app.db!.insert('tasks', {
                    'kind': 'note',
                    'title': stickerMessage(id),
                    'category': 'Sticker',
                    'priority': 'low',
                    'status': 'pending',
                    'due_at':
                        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
                    'recurrence': 'none',
                    'reminder_offsets': '[]',
                  });
                  app.bump();
                } catch (e) {
                  if (context.mounted) showSaveErrorSnack(context, app, e);
                }
              }),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                for (final v in ['list', 'day', 'week', 'month', 'clock'])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(switch (v) {
                        'day' => app.l.tr('දවස', 'Day', '日'),
                        'week' => app.l.tr('සතිය', 'Week', '週'),
                        'month' => app.l.tr('මාසය', 'Month', '月'),
                        'clock' => app.l.tr('ඔරලෝසුව', 'Clock', '時計'),
                        _ => app.l.tr('සියල්ල', 'All', 'すべて'),
                      }),
                      selected: _view == v,
                      onSelected: (_) => setState(() => _view = v),
                    ),
                  ),
                if (_view == 'day' || _view == 'week' || _view == 'month') ...[
                  IconButton(
                    icon: const Icon(Icons.chevron_left),
                    onPressed: () => setState(
                      () => _anchor = _anchor.subtract(
                        Duration(
                          days: _view == 'month'
                              ? 30
                              : _view == 'day'
                              ? 1
                              : 7,
                        ),
                      ),
                    ),
                  ),
                  Text(fmtDate(_anchor)),
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    onPressed: () => setState(
                      () => _anchor = _anchor.add(
                        Duration(
                          days: _view == 'month'
                              ? 30
                              : _view == 'day'
                              ? 1
                              : 7,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: _view == 'clock'
                ? const ClockScreen()
                : FutureBuilder<List<Map<String, Object?>>>(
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
                      if (_query.isNotEmpty) {
                        rows = rows
                            .where(
                              (r) =>
                                  '${r['title']} ${r['category']} ${r['note']}'
                                      .toLowerCase()
                                      .contains(_query),
                            )
                            .toList();
                      }
                      rows = rows.where((r) {
                        final due = DateTime.tryParse(
                          '${r['due_at'] ?? r['start_at'] ?? ''}',
                        );
                        return switch (_view) {
                          'day' => due != null && isSameDay(due, _anchor),
                          'week' => () {
                            if (due == null) return false;
                            final start = DateTime(
                              _anchor.year,
                              _anchor.month,
                              _anchor.day - (_anchor.weekday - 1),
                            );
                            return !due.isBefore(start) &&
                                due.isBefore(
                                  start.add(const Duration(days: 7)),
                                );
                          }(),
                          'month' =>
                            due != null &&
                                due.year == _anchor.year &&
                                due.month == _anchor.month,
                          _ => true,
                        };
                      }).toList();
                      final done = rows
                          .where((r) => r['status'] == 'done')
                          .length;
                      if (rows.isEmpty) {
                        return Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.event_note, size: 56),
                              const SizedBox(height: 12),
                              Text(
                                app.l.tr(
                                  'තවම සැලසුම් නැහැ',
                                  'No plans yet',
                                  '予定はまだありません',
                                ),
                              ),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: () => _edit(context, app, null),
                                icon: const Icon(Icons.add),
                                label: Text(
                                  app.l.tr(
                                    'සැලසුමක් එකතු කරන්න',
                                    'Add plan',
                                    '予定を追加',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }
                      return Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(
                              '${app.l.tr('සම්පූර්ණ', 'Completed', '完了')}: $done/${rows.length} (${(completionRate(done, rows.length) * 100).round()}%)',
                            ),
                          ),
                          Expanded(
                            child: ListView.builder(
                              padding: const EdgeInsets.only(bottom: 96),
                              itemCount: rows.length,
                              itemBuilder: (context, i) {
                                final r = rows[i];
                                final isDone = r['status'] == 'done';
                                return Card(
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 4,
                                  ),
                                  child: ListTile(
                                    leading: Checkbox(
                                      value: isDone,
                                      onChanged: (v) async {
                                        final rawId = r['id'];
                                        final id = rawId is num
                                            ? rawId.toInt()
                                            : int.tryParse('${rawId ?? ''}');
                                        if (id == null) return;
                                        try {
                                          await app.db!.update('tasks', id, {
                                            'status': v == true
                                                ? 'done'
                                                : 'pending',
                                          });
                                          app.bump();
                                        } catch (e) {
                                          if (context.mounted) {
                                            showSaveErrorSnack(context, app, e);
                                          }
                                        }
                                      },
                                    ),
                                    title: Text(
                                      '${r['title'] ?? ''}',
                                      style: TextStyle(
                                        decoration: isDone
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    subtitle: Text(
                                      [
                                        '${r['kind']} · ${r['category'] ?? ''} · ${r['priority']}',
                                        if (r['due_at'] != null)
                                          '${app.l.tr('අවසන් දිනය', 'Due', '期限')}: ${r['due_at']}',
                                        if (r['start_at'] != null)
                                          '${r['start_at']} → ${r['end_at'] ?? ''}',
                                        if (r['recurrence'] != null &&
                                            r['recurrence'] != 'none')
                                          '${app.l.tr('නැවත', 'Recurring', '繰り返し')}: ${r['recurrence']}',
                                        if ('${r['note'] ?? ''}'.isNotEmpty)
                                          '${r['note']}',
                                      ].join('\n'),
                                    ),
                                    trailing: PopupMenuButton<String>(
                                      onSelected: (v) async {
                                        if (v == 'edit') {
                                          await _edit(context, app, r);
                                        } else if (v == 'snooze') {
                                          await _snooze(context, app, r);
                                        } else if (v == 'delete') {
                                          if (await confirmDialog(
                                                context,
                                                app.l.t('delete'),
                                                '${r['title'] ?? ''}',
                                              ) &&
                                              context.mounted) {
                                            try {
                                              await app.deleteWithTrash(
                                                'tasks',
                                                r,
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
                                          }
                                        }
                                      },
                                      itemBuilder: (_) => [
                                        PopupMenuItem(
                                          value: 'edit',
                                          child: Text(app.l.t('edit')),
                                        ),
                                        PopupMenuItem(
                                          value: 'snooze',
                                          child: Text(
                                            app.l.tr(
                                              'පැය 1ක් කල් දාන්න',
                                              'Snooze 1h',
                                              '1時間延期',
                                            ),
                                          ),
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
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => _edit(context, app, null),
        icon: const Icon(Icons.add),
        label: Text(app.l.tr('සැලසුමක් එකතු කරන්න', 'Add plan', '予定を追加')),
      ),
    );
  }

  Future<void> _snooze(
    BuildContext context,
    AppState app,
    Map<String, Object?> task,
  ) async {
    final rawId = task['id'];
    final taskId = rawId is num
        ? rawId.toInt()
        : int.tryParse('${rawId ?? ''}');
    if (taskId == null || app.db == null) return;
    final granted = await NotificationService.requestPermission();
    final when = DateTime.now().add(const Duration(hours: 1));
    final ok =
        granted &&
        await NotificationService.schedule(
          id: 900000 + taskId,
          title: '${task['title'] ?? ''}',
          body: app.l.tr(
            'කල් දැමූ සිහිපත් කිරීම',
            'Snoozed reminder',
            '延期したリマインダー',
          ),
          when: when,
        );
    try {
      await app.db!.insert('reminders', {
        'task_id': taskId,
        'remind_at': when.toIso8601String(),
        'offset_label': 'snooze 1h',
        'scheduled': ok ? 1 : 0,
      });
    } catch (e) {
      if (context.mounted) showSaveErrorSnack(context, app, e);
      return;
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? app.l.tr(
                    'සිහිපත් කිරීම සකසා ඇත',
                    'Reminder scheduled',
                    'リマインダーを設定しました',
                  )
                : app.l.tr(
                    'අවසරය නැත; ඇප් එක තුළ පමණක් සුරකින ලදී.',
                    'Notification permission denied or scheduling failed. In-app reminder saved only.',
                    '通知の許可がないため、アプリ内のみに保存しました。',
                  ),
          ),
        ),
      );
    }
    app.bump();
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
    final title = TextEditingController(text: '${existing?['title'] ?? ''}');
    final category = TextEditingController(
      text: '${existing?['category'] ?? 'Personal'}',
    );
    final note = TextEditingController(text: '${existing?['note'] ?? ''}');
    // New plan defaults to tomorrow; editing a plan with no due date
    // must not silently stamp tomorrow onto it when saved.
    final due = TextEditingController(
      text: existing == null
          ? fmtDate(DateTime.now().add(const Duration(days: 1)))
          : '${existing['due_at'] ?? ''}',
    );
    final start = TextEditingController(text: '${existing?['start_at'] ?? ''}');
    final end = TextEditingController(text: '${existing?['end_at'] ?? ''}');
    // Normalize stored values: a dropdown whose value is not among its
    // items asserts/crashes (e.g. sticker notes have kind 'note').
    var kind = '${existing?['kind'] ?? 'task'}';
    if (!['task', 'event', 'note'].contains(kind)) kind = 'task';
    var priority = '${existing?['priority'] ?? 'medium'}';
    if (!['low', 'medium', 'high'].contains(priority)) priority = 'medium';
    var recurrence = '${existing?['recurrence'] ?? 'none'}';
    if (!['none', 'daily', 'weekly', 'monthly'].contains(recurrence)) {
      recurrence = 'none';
    }
    var selectedReminders = <String>{};
    try {
      selectedReminders = (jsonDecode(
        '${existing?['reminder_offsets'] ?? '[]'}',
      ) as List).map((e) => '$e').where(reminderOptions.containsKey).toSet();
    } catch (_) {}
    String? error;

    bool validDate(String v) =>
        v.trim().isEmpty || parseStrictDate(v.trim()) != null;

    Future<void> pickDateTime(BuildContext ctx, TextEditingController c) async {
      var initial =
          DateTime.tryParse(c.text.trim()) ??
          DateTime.now().add(const Duration(days: 1));
      // showDatePicker asserts initialDate is within first/last; a
      // stored date outside 2020-2100 (import) crashed the picker.
      if (initial.isBefore(DateTime(2020))) initial = DateTime(2020);
      if (initial.isAfter(DateTime(2100))) initial = DateTime(2100);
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
                  initialValue: kind,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: app.l.tr('වර්ගය', 'Type', '種類'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'task',
                      child: Text(app.l.tr('කාර්යය', 'Task', 'タスク')),
                    ),
                    DropdownMenuItem(
                      value: 'event',
                      child: Text(app.l.tr('උත්සවය', 'Event', '予定')),
                    ),
                    DropdownMenuItem(
                      value: 'note',
                      child: Text(app.l.tr('සටහන', 'Note', 'メモ')),
                    ),
                  ],
                  onChanged: (v) => setS(() => kind = v ?? 'task'),
                ),
                TextField(
                  controller: category,
                  decoration: InputDecoration(labelText: app.l.t('category')),
                ),
                DropdownButtonFormField<String>(
                  initialValue: priority,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: app.l.tr('ප්‍රමුඛතාව', 'Priority', '優先度'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'low',
                      child: Text(app.l.tr('අඩු', 'Low', '低')),
                    ),
                    DropdownMenuItem(
                      value: 'medium',
                      child: Text(app.l.tr('මධ්‍යම', 'Medium', '中')),
                    ),
                    DropdownMenuItem(
                      value: 'high',
                      child: Text(app.l.tr('ඉහළ', 'High', '高')),
                    ),
                  ],
                  onChanged: (v) => setS(() => priority = v ?? 'medium'),
                ),
                TextField(
                  controller: due,
                  readOnly: true,
                  onTap: () => pickDateTime(ctx, due),
                  decoration: InputDecoration(
                    suffixIcon: const Icon(Icons.calendar_month),
                    labelText:
                        '${app.l.tr('අවසන් දිනය', 'Due', '期限')} (YYYY-MM-DD HH:MM)',
                  ),
                ),
                TextField(
                  controller: start,
                  readOnly: true,
                  onTap: () => pickDateTime(ctx, start),
                  decoration: InputDecoration(
                    suffixIcon: const Icon(Icons.calendar_month),
                    labelText:
                        '${app.l.tr('ආරම්භය (අත්‍යවශ්‍ය නොවේ)', 'Start (optional)', '開始（任意）')} (YYYY-MM-DD HH:MM)',
                  ),
                ),
                TextField(
                  controller: end,
                  readOnly: true,
                  onTap: () => pickDateTime(ctx, end),
                  decoration: InputDecoration(
                    suffixIcon: const Icon(Icons.calendar_month),
                    labelText:
                        '${app.l.tr('අවසානය (අත්‍යවශ්‍ය නොවේ)', 'End (optional)', '終了（任意）')} (YYYY-MM-DD HH:MM)',
                  ),
                ),
                DropdownButtonFormField<String>(
                  initialValue: recurrence,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: app.l.tr('නැවත සිදුවීම', 'Recurrence', '繰り返し'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'none',
                      child: Text(app.l.tr('නැත', 'None', 'なし')),
                    ),
                    DropdownMenuItem(
                      value: 'daily',
                      child: Text(app.l.tr('දිනපතා', 'Daily', '毎日')),
                    ),
                    DropdownMenuItem(
                      value: 'weekly',
                      child: Text(app.l.tr('සතිපතා', 'Weekly', '毎週')),
                    ),
                    DropdownMenuItem(
                      value: 'monthly',
                      child: Text(app.l.tr('මාසික', 'Monthly', '毎月')),
                    ),
                  ],
                  onChanged: (v) => setS(() => recurrence = v ?? 'none'),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    app.l.tr('සිහිපත් කිරීම්', 'Reminders', 'リマインダー'),
                  ),
                ),
                for (final label in reminderOptions.keys)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(reminderLabel(app, label)),
                    value: selectedReminders.contains(label),
                    onChanged: (v) => setS(
                      () => v == true
                          ? selectedReminders.add(label)
                          : selectedReminders.remove(label),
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
                final st = DateTime.tryParse(start.text.trim());
                final en = DateTime.tryParse(end.text.trim());
                if (title.text.trim().isEmpty) {
                  setS(
                    () => error = app.l.tr(
                      'මාතෘකාව ඇතුළත් කරන්න.',
                      'Please enter a title.',
                      'タイトルを入力してください。',
                    ),
                  );
                } else if (!validDate(due.text) ||
                    !validDate(start.text) ||
                    !validDate(end.text)) {
                  setS(
                    () => error = app.l.tr(
                      'දිනය YYYY-MM-DD HH:MM ආකාරයට ඇතුළත් කරන්න.',
                      'Enter dates as YYYY-MM-DD HH:MM.',
                      '日付は YYYY-MM-DD HH:MM 形式で入力してください。',
                    ),
                  );
                } else if (st != null && en != null && en.isBefore(st)) {
                  setS(
                    () => error = app.l.tr(
                      'අවසානය ආරම්භයට පෙර විය නොහැක.',
                      'End cannot be before start.',
                      '終了は開始より前にできません。',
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
    if (saved != true || title.text.trim().isEmpty) {
      disposeControllersLater([title, category, note, due, start, end]);
      return;
    }
    final row = buildTaskRow(
      title: title.text,
      kind: kind,
      category: category.text,
      priority: priority,
      dueAt: due.text,
      startAt: start.text,
      endAt: end.text,
      recurrence: recurrence,
      reminderOffsets: jsonEncode(selectedReminders.toList()),
      note: note.text,
      status: '${existing?['status'] ?? 'pending'}',
    );
    final dueText = due.text.trim();
    final startText = start.text.trim();
    final titleText = title.text.trim();
    disposeControllersLater([title, category, note, due, start, end]);
    final db = app.db!;
    int id;
    try {
      final rawId = existing?['id'];
      final existingId = rawId is num
          ? rawId.toInt()
          : int.tryParse('${rawId ?? ''}');
      if (existing == null || existingId == null) {
        id = await db.insert('tasks', row);
      } else {
        id = existingId;
        final changed = await db.update('tasks', id, row);
        if (changed == 0) {
          throw StateError('This plan no longer exists. Please reopen.');
        }
      }
    } catch (e) {
      if (context.mounted) showSaveErrorSnack(context, app, e);
      return;
    }
    // Refresh lists immediately; reminders below must not delay it.
    app.bump();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            app.l.tr('සැලසුම සුරකින ලදී ✓', 'Plan saved ✓', '予定を保存しました ✓'),
          ),
        ),
      );
    }
    // Schedule reminders; only claim success on plugin confirmation.
    final base = DateTime.tryParse(dueText) ?? DateTime.tryParse(startText);
    var scheduledCount = 0;
    if (base != null && selectedReminders.isNotEmpty) {
      final granted = await NotificationService.requestPermission();
      var i = 0;
      for (final label in selectedReminders) {
        final when = base.subtract(reminderOptions[label]!);
        final ok =
            granted &&
            await NotificationService.schedule(
              id: id * 10 + i,
              title: titleText,
              body: reminderLabel(app, label),
              when: when,
            );
        if (ok) scheduledCount++;
        // The plan itself is already saved; a reminder-row failure
        // must not become an unhandled exception after "saved".
        try {
          await db.insert('reminders', {
            'task_id': id,
            'remind_at': when.toIso8601String(),
            'offset_label': label,
            'scheduled': ok ? 1 : 0,
          });
        } catch (_) {}
        i++;
      }
    }
    if (context.mounted && selectedReminders.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            app.l.tr(
              '$scheduledCount/${selectedReminders.length} සිහිපත් කිරීම් සකසා ඇත.',
              '$scheduledCount/${selectedReminders.length} reminders scheduled by Android.',
              '$scheduledCount/${selectedReminders.length} 件のリマインダーを設定しました。',
            ),
          ),
        ),
      );
    }
    app.bump();
  }
}
