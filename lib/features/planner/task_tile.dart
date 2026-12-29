import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/l10n/strings.dart';
import 'task_editor.dart';
import 'task_repository.dart';

const priorityKeys = ['low', 'medium', 'high'];

class TaskTile extends ConsumerWidget {
  const TaskTile(this.task, {super.key});

  final Task task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final done = task.completedAt != null;
    return ListTile(
      leading: Checkbox(
        value: done,
        onChanged: (v) async {
          final messenger = ScaffoldMessenger.of(context);
          final failed = context.tr('saveFailed');
          try {
            await ref
                .read(taskRepositoryProvider)
                .setDone(task.id, v ?? false);
          } catch (_) {
            messenger.showSnackBar(SnackBar(content: Text(failed)));
          }
        },
      ),
      title: Text(task.title,
          style: done
              ? const TextStyle(decoration: TextDecoration.lineThrough)
              : null),
      subtitle: Text([
        task.dueDate ?? context.tr('noDate'),
        context.tr(priorityKeys[task.priority]),
        if (task.category.isNotEmpty) task.category,
      ].join(' · ')),
      onTap: () => showTaskEditor(context, task: task),
    );
  }
}
