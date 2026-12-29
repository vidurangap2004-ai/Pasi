import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_state.dart';
import '../core/logic.dart';
import '../core/notifications.dart';
import 'clock_alarm.dart' show ClockScreen;
import 'stickers.dart';
import 'generic_module.dart' show confirmDialog;

const reminderOptions = <String, Duration>{
  '2 days before / දින 2කට පෙර': Duration(days: 2),
  '1 day before / දින 1කට පෙර': Duration(days: 1),
  '3 hours before / පැය 3කට පෙර': Duration(hours: 3),
  '1 hour before / පැය 1කට පෙර': Duration(hours: 1),
  'At event time / වේලාවටම': Duration.zero,
};

class PlannerScreen extends ConsumerStatefulWidget {
  const PlannerScreen({super.key});
  @override
  ConsumerState<PlannerScreen> createState() => _State();
}

class _State extends ConsumerState<PlannerScreen> {
  String _query = '';
  String _view = 'list'; // list | day | week | month
  DateTime _anchor = DateTime.now();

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
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              icon: const Icon(Icons.emoji_emotions),
              label: const Text('Sticker සටහනක්'),
              onPressed: () => showStickerPicker(context, (id) async {
                final now = DateTime.now();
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
                        'day' => 'Day / දවස',
                        'week' => 'Week / සතිය',
                        'month' => 'Month / මාසය',
                        'clock' => 'Clock / ඔරලෝසුව',
                        _ => 'All / සියල්ල',
                      }),
                      selected: _view == v,
                      onSelected: (_) => setState(() => _view = v),
                    ),
                  ),
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => setState(
                    () => _anchor = _anchor.subtract(
                      Duration(days: _view == 'month' ? 30 : 7),
                    ),
                  ),
                ),
                Text(fmtDate(_anchor)),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => setState(
                    () => _anchor = _anchor.add(
                      Duration(days: _view == 'month' ? 30 : 7),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _view == 'clock'
                ? const ClockScreen()
                : FutureBuilder<List<Map<String, Object?>>>(
                    key: ValueKey(app.revision),
                    future: app.db!.list(
                      'tasks',
                      orderBy: 'due_at ASC, id DESC',
                    ),
                    builder: (context, snap) {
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
                          'week' =>
                            due != null &&
                                !due.isBefore(
                                  _anchor.subtract(
                                    Duration(days: _anchor.weekday - 1),
                                  ),
                                ) &&
                                due.isBefore(
                                  _anchor.add(const Duration(days: 7)),
                                ),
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
                        return Center(child: Text(app.l.t('noData')));
                      }
                      return Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(
                              'Completed / සම්පූර්ණ: $done/${rows.length} (${(completionRate(done, rows.length) * 100).round()}%)',
                            ),
                          ),
                          Expanded(
                            child: ListView.builder(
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
                                        await app.db!.update(
                                          'tasks',
                                          r['id'] as int,
                                          {
                                            'status': v == true
                                                ? 'done'
                                                : 'pending',
                                          },
                                        );
                                        app.bump();
                                      },
                                    ),
                                    title: Text(
                                      '${r['title']}',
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
                                          'Due: ${r['due_at']}',
                                        if (r['start_at'] != null)
                                          '${r['start_at']} → ${r['end_at'] ?? ''}',
                                        if (r['recurrence'] != 'none')
                                          'Recurring / නැවත: ${r['recurrence']}',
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
                                            '${r['title']}',
                                          )) {
                                            await app.deleteWithTrash(
                                              'tasks',
                                              r,
                                            );
                                          }
                                        }
                                      },
                                      itemBuilder: (_) => [
                                        PopupMenuItem(
                                          value: 'edit',
                                          child: Text(app.l.t('edit')),
                                        ),
                                        const PopupMenuItem(
                                          value: 'snooze',
                                          child: Text(
                                            'Snooze 1h / පැය 1ක් කල් දාන්න',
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
      floatingActionButton: FloatingActionButton(
        onPressed: () => _edit(context, app, null),
        child: const Icon(Icons.add),
      ),
    );
  }

  Future<void> _snooze(
    BuildContext context,
    AppState app,
    Map<String, Object?> task,
  ) async {
    final granted = await NotificationService.requestPermission();
    final when = DateTime.now().add(const Duration(hours: 1));
    final ok =
        granted &&
        await NotificationService.schedule(
          id: 900000 + (task['id'] as int),
          title: '${task['title']}',
          body: 'Snoozed reminder / කල් දැමූ සිහිපත් කිරීම',
          when: when,
        );
    await app.db!.insert('reminders', {
      'task_id': task['id'],
      'remind_at': when.toIso8601String(),
      'offset_label': 'snooze 1h',
      'scheduled': ok ? 1 : 0,
    });
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok ? 'Reminder scheduled / සිහිපත් කිරීම සකසා ඇත' : 'Notification permission denied or scheduling failed. In-app reminder saved only. / අවසරය නැත; ඇප් එක තුළ පමණක් සුරකින ලදී.',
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
    final title = TextEditingController(text: '${existing?['title'] ?? ''}');
    final category = TextEditingController(
      text: '${existing?['category'] ?? 'Personal'}',
    );
    final note = TextEditingController(text: '${existing?['note'] ?? ''}');
    final due = TextEditingController(
      text:
          '${existing?['due_at'] ?? fmtDate(DateTime.now().add(const Duration(days: 1)))}',
    );
    final start = TextEditingController(text: '${existing?['start_at'] ?? ''}');
    final end = TextEditingController(text: '${existing?['end_at'] ?? ''}');
    var kind = '${existing?['kind'] ?? 'task'}';
    var priority = '${existing?['priority'] ?? 'medium'}';
    var recurrence = '${existing?['recurrence'] ?? 'none'}';
    var selectedReminders = <String>{};
    try {
      selectedReminders = (jsonDecode(
        '${existing?['reminder_offsets'] ?? '[]'}',
      ) as List).map((e) => '$e').toSet();
    } catch (_) {}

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
                DropdownButtonFormField<String>(
                  initialValue: kind,
                  decoration: const InputDecoration(labelText: 'Type / වර්ගය'),
                  items: const [
                    DropdownMenuItem(
                      value: 'task',
                      child: Text('Task / කාර්යය'),
                    ),
                    DropdownMenuItem(
                      value: 'event',
                      child: Text('Event / උත්සවය'),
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
                  decoration: const InputDecoration(
                    labelText: 'Priority / ප්‍රමුඛතාව',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'low', child: Text('Low / අඩු')),
                    DropdownMenuItem(
                      value: 'medium',
                      child: Text('Medium / මධ්‍යම'),
                    ),
                    DropdownMenuItem(value: 'high', child: Text('High / ඉහළ')),
                  ],
                  onChanged: (v) => setS(() => priority = v ?? 'medium'),
                ),
                TextField(
                  controller: due,
                  decoration: const InputDecoration(
                    labelText: 'Due (YYYY-MM-DD HH:MM) / අවසන් දිනය',
                  ),
                ),
                TextField(
                  controller: start,
                  decoration: const InputDecoration(
                    labelText: 'Start (optional) / ආරම්භය',
                  ),
                ),
                TextField(
                  controller: end,
                  decoration: const InputDecoration(
                    labelText: 'End (optional) / අවසානය',
                  ),
                ),
                DropdownButtonFormField<String>(
                  initialValue: recurrence,
                  decoration: const InputDecoration(
                    labelText: 'Recurrence / නැවත සිදුවීම',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'none', child: Text('None / නැත')),
                    DropdownMenuItem(
                      value: 'daily',
                      child: Text('Daily / දිනපතා'),
                    ),
                    DropdownMenuItem(
                      value: 'weekly',
                      child: Text('Weekly / සතිපතා'),
                    ),
                    DropdownMenuItem(
                      value: 'monthly',
                      child: Text('Monthly / මාසික'),
                    ),
                  ],
                  onChanged: (v) => setS(() => recurrence = v ?? 'none'),
                ),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Reminders / සිහිපත් කිරීම්'),
                ),
                for (final label in reminderOptions.keys)
                  CheckboxListTile(
                    dense: true,
                    title: Text(label),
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
    final row = <String, Object?>{
      'kind': kind,
      'title': title.text.trim(),
      'category': category.text.trim(),
      'priority': priority,
      'due_at': due.text.trim().isEmpty ? null : due.text.trim(),
      'start_at': start.text.trim().isEmpty ? null : start.text.trim(),
      'end_at': end.text.trim().isEmpty ? null : end.text.trim(),
      'recurrence': recurrence,
      'reminder_offsets': jsonEncode(selectedReminders.toList()),
      'note': note.text.trim(),
      'status': existing?['status'] ?? 'pending',
    };
    int id;
    if (existing == null) {
      id = await app.db!.insert('tasks', row);
    } else {
      id = existing['id'] as int;
      await app.db!.update('tasks', id, row);
    }
    // Schedule reminders; only claim success on plugin confirmation.
    final base =
        DateTime.tryParse(due.text.trim()) ??
        DateTime.tryParse(start.text.trim());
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
              title: title.text.trim(),
              body: label,
              when: when,
            );
        if (ok) scheduledCount++;
        await app.db!.insert('reminders', {
          'task_id': id,
          'remind_at': when.toIso8601String(),
          'offset_label': label,
          'scheduled': ok ? 1 : 0,
        });
        i++;
      }
    }
    if (context.mounted && selectedReminders.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$scheduledCount/${selectedReminders.length} reminders scheduled by Android. / සිහිපත් කිරීම් සකසා ඇත.',
          ),
        ),
      );
    }
    app.bump();
  }
}
