import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/l10n/strings.dart';
import 'task_repository.dart';
import 'task_tile.dart';

Future<void> showTaskEditor(BuildContext context, {Task? task}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _TaskEditor(task),
    );

class _TaskEditor extends ConsumerStatefulWidget {
  const _TaskEditor(this.task);

  final Task? task;

  @override
  ConsumerState<_TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends ConsumerState<_TaskEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.task?.title);
  late final _notes = TextEditingController(text: widget.task?.notes);
  late final _category = TextEditingController(text: widget.task?.category);
  late int _priority = widget.task?.priority ?? 1;
  late DateTime? _due = DateTime.tryParse(widget.task?.dueDate ?? '');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    _category.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(TaskRepository repo) action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(ref.read(taskRepositoryProvider));
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = context.tr('saveFailed');
        });
      }
    }
  }

  Future<void> _delete(int id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(context.tr('deleteConfirm')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.tr('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.tr('delete'))),
        ],
      ),
    );
    if (ok == true && mounted) await _run((repo) => repo.delete(id));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _due ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) setState(() => _due = picked);
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: Column(spacing: 12, mainAxisSize: MainAxisSize.min, children: [
          Text(context.tr(task == null ? 'addTask' : 'editTask'),
              style: Theme.of(context).textTheme.titleLarge),
          TextFormField(
            controller: _title,
            decoration: InputDecoration(labelText: context.tr('title')),
            validator: (v) => (v ?? '').trim().isEmpty
                ? context.tr('titleRequired')
                : null,
          ),
          TextFormField(
            controller: _notes,
            maxLines: 3,
            decoration: InputDecoration(labelText: context.tr('notes')),
          ),
          TextFormField(
            controller: _category,
            decoration: InputDecoration(labelText: context.tr('category')),
          ),
          SegmentedButton<int>(
            segments: [
              for (var i = 0; i < priorityKeys.length; i++)
                ButtonSegment(
                    value: i, label: Text(context.tr(priorityKeys[i]))),
            ],
            selected: {_priority},
            onSelectionChanged: (s) => setState(() => _priority = s.first),
          ),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today),
                label: Text(_due == null
                    ? context.tr('dueDate')
                    : dateKey(_due!)),
              ),
            ),
            if (_due != null)
              IconButton(
                tooltip: context.tr('noDate'),
                onPressed: () => setState(() => _due = null),
                icon: const Icon(Icons.clear),
              ),
          ]),
          Text(context.tr('noReminders'),
              style: Theme.of(context).textTheme.bodySmall),
          if (_error != null)
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          Row(children: [
            if (task != null)
              TextButton(
                onPressed: _busy ? null : () => _delete(task.id),
                child: Text(context.tr('delete')),
              ),
            const Spacer(),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () {
                      if (!_form.currentState!.validate()) return;
                      _run((repo) => repo.save(
                            id: task?.id,
                            title: _title.text,
                            notes: _notes.text,
                            category: _category.text,
                            priority: _priority,
                            due: _due,
                          ));
                    },
              child: Text(context.tr('save')),
            ),
          ]),
        ]),
      ),
    );
  }
}
