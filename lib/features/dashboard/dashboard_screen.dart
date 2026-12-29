import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/strings.dart';
import '../planner/task_repository.dart';
import '../planner/task_tile.dart';

/// Ticks so the clock and "today" stay correct while the screen is open.
final clockProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream.periodic(const Duration(seconds: 15), (_) => DateTime.now());
});

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider).value ?? DateTime.now();
    final material = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    final greeting = now.hour >= 4 && now.hour < 12
        ? 'morning'
        : now.hour >= 12 && now.hour < 18
            ? 'afternoon'
            : 'evening';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(context.tr(greeting), style: theme.textTheme.headlineMedium),
        Text('${material.formatFullDate(now)}  '
            '${material.formatTimeOfDay(TimeOfDay.fromDateTime(now))}'),
        const SizedBox(height: 16),
        ...ref.watch(tasksProvider).when(
              loading: () => [const Center(child: CircularProgressIndicator())],
              error: (e, _) => [Text(context.tr('error'))],
              data: (tasks) {
                final today = dateKey(now);
                final open =
                    tasks.where((t) => t.completedAt == null).toList();
                final overdue = open
                    .where((t) =>
                        t.dueDate != null && t.dueDate!.compareTo(today) < 0)
                    .toList();
                final due = open.where((t) => t.dueDate == today).toList();
                return [
                  Card(
                    child: ListTile(
                      title: Text(context.tr('pending')),
                      trailing: Text('${open.length}',
                          style: theme.textTheme.headlineSmall),
                    ),
                  ),
                  if (overdue.isNotEmpty) ...[
                    Text(context.tr('overdue'),
                        style: theme.textTheme.titleMedium),
                    for (final t in overdue) TaskTile(t),
                  ],
                  Text(context.tr('today'), style: theme.textTheme.titleMedium),
                  if (due.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(context.tr('nothingDue')),
                    ),
                  for (final t in due) TaskTile(t),
                ];
              },
            ),
      ],
    );
  }
}
