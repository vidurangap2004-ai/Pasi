import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';

/// Formats the calendar date of [d] as stored in `tasks.due_date`.
String dateKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

class TaskRepository {
  TaskRepository(this._db, {DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _now;

  Stream<List<Task>> watchAll() => (_db.select(_db.tasks)
        ..orderBy([
          (t) => OrderingTerm(expression: t.completedAt.isNotNull()),
          (t) => OrderingTerm(expression: t.dueDate.isNull()),
          (t) => OrderingTerm(expression: t.dueDate),
          (t) => OrderingTerm.desc(t.priority),
          (t) => OrderingTerm(expression: t.id),
        ]))
      .watch();

  /// Inserts when [id] is null, otherwise updates that task.
  Future<void> save({
    int? id,
    required String title,
    String notes = '',
    String category = '',
    int priority = 1,
    DateTime? due,
  }) async {
    final clean = title.trim();
    if (clean.isEmpty) throw ArgumentError.value(title, 'title', 'is empty');
    final stamp = _now().toUtc().millisecondsSinceEpoch;
    final dueDate = Value(due == null ? null : dateKey(due));
    if (id == null) {
      await _db.into(_db.tasks).insert(TasksCompanion.insert(
            title: clean,
            notes: Value(notes.trim()),
            category: Value(category.trim()),
            priority: Value(priority),
            dueDate: dueDate,
            createdAt: stamp,
            updatedAt: stamp,
          ));
    } else {
      await (_db.update(_db.tasks)..where((t) => t.id.equals(id)))
          .write(TasksCompanion(
        title: Value(clean),
        notes: Value(notes.trim()),
        category: Value(category.trim()),
        priority: Value(priority),
        dueDate: dueDate,
        updatedAt: Value(stamp),
      ));
    }
  }

  Future<void> setDone(int id, bool done) async {
    final stamp = _now().toUtc().millisecondsSinceEpoch;
    await (_db.update(_db.tasks)..where((t) => t.id.equals(id))).write(
      TasksCompanion(
        completedAt: Value(done ? stamp : null),
        updatedAt: Value(stamp),
      ),
    );
  }

  Future<void> delete(int id) =>
      (_db.delete(_db.tasks)..where((t) => t.id.equals(id))).go();
}

final taskRepositoryProvider =
    Provider((ref) => TaskRepository(ref.watch(databaseProvider)));

final tasksProvider = StreamProvider<List<Task>>(
    (ref) => ref.watch(taskRepositoryProvider).watchAll());
