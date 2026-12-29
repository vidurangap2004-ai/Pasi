import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/database/app_database.dart';
import 'package:mylife_os/features/planner/task_repository.dart';

void main() {
  late AppDatabase db;
  late TaskRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = TaskRepository(db, now: () => DateTime.utc(2026, 12, 29));
  });
  tearDown(() => db.close());

  test('saves, completes, edits and deletes a task', () async {
    await repo.save(title: '  Renew card  ', due: DateTime(2027, 1, 5));
    var task = (await repo.watchAll().first).single;
    expect(task.title, 'Renew card');
    expect(task.dueDate, '2027-01-05');

    await repo.setDone(task.id, true);
    expect((await repo.watchAll().first).single.completedAt, isNotNull);
    await repo.setDone(task.id, false);
    expect((await repo.watchAll().first).single.completedAt, isNull);

    await repo.save(id: task.id, title: 'Renew passport');
    task = (await repo.watchAll().first).single;
    expect(task.title, 'Renew passport');
    expect(task.dueDate, isNull);

    await repo.delete(task.id);
    expect(await repo.watchAll().first, isEmpty);
  });

  test('rejects an empty title', () async {
    await expectLater(repo.save(title: '   '), throwsArgumentError);
    expect(await repo.watchAll().first, isEmpty);
  });

  test('orders open, dated tasks first', () async {
    await repo.save(title: 'no date');
    await repo.save(title: 'later', due: DateTime(2027, 2, 1));
    await repo.save(title: 'soon', due: DateTime(2027, 1, 1));
    final titles = (await repo.watchAll().first).map((t) => t.title);
    expect(titles, ['soon', 'later', 'no date']);
  });
}
