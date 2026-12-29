import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/strings.dart';
import 'task_editor.dart';
import 'task_repository.dart';
import 'task_tile.dart';

class PlannerScreen extends ConsumerStatefulWidget {
  const PlannerScreen({super.key});

  @override
  ConsumerState<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends ConsumerState<PlannerScreen> {
  String _filter = 'open';
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final tasks = ref.watch(tasksProvider);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showTaskEditor(context),
        icon: const Icon(Icons.add),
        label: Text(context.tr('addTask')),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: context.tr('search'),
            ),
            onChanged: (v) => setState(() => _query = v.toLowerCase()),
          ),
        ),
        SegmentedButton<String>(
          segments: [
            for (final f in ['open', 'done', 'all'])
              ButtonSegment(value: f, label: Text(context.tr(f))),
          ],
          selected: {_filter},
          onSelectionChanged: (s) => setState(() => _filter = s.first),
        ),
        Expanded(
          child: tasks.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text(context.tr('error'))),
            data: (all) {
              final shown = all.where((t) {
                final matchesState = _filter == 'all' ||
                    (_filter == 'done') == (t.completedAt != null);
                return matchesState &&
                    '${t.title} ${t.notes} ${t.category}'
                        .toLowerCase()
                        .contains(_query);
              }).toList();
              if (shown.isEmpty) {
                return Center(child: Text(context.tr('noTasks')));
              }
              return ListView.builder(
                padding: const EdgeInsets.only(bottom: 88),
                itemCount: shown.length,
                itemBuilder: (_, i) =>
                    TaskTile(shown[i], key: ValueKey(shown[i].id)),
              );
            },
          ),
        ),
      ]),
    );
  }
}
