import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/transport_live.dart';
import 'package:mylife_os/features/modules.dart' show buildShiftRow;
import 'package:mylife_os/features/planner.dart' show buildTaskRow;

void main() {
  group('add plan persistence row', () {
    test('builds a valid task row that shows in list filters', () {
      final row = buildTaskRow(
        title: '  Buy train pass  ',
        dueAt: '2026-12-30 09:00',
      );
      expect(row['title'], 'Buy train pass');
      expect(row['kind'], 'task');
      expect(row['status'], 'pending');
      expect(DateTime.tryParse('${row['due_at']}'), isNotNull);
    });

    test('empty optional dates become null, not invalid strings', () {
      final row = buildTaskRow(title: 'Note', dueAt: '', startAt: ' ');
      expect(row['due_at'], isNull);
      expect(row['start_at'], isNull);
    });
  });

  group('add shift persistence row', () {
    test('builds a valid shift row', () {
      final row = buildShiftRow(
        employer: 'Lawson',
        startAt: '2026-12-30 09:00',
        endAt: '2026-12-30 17:00',
        hourlyWage: '1200',
        breakMinutes: '60',
        night: true,
      );
      expect(row, isNotNull);
      expect(row!['employer'], 'Lawson');
      expect(row['hourly_wage'], 1200);
      expect(row['night'], 1);
    });

    test('rejects invalid shifts instead of saving garbage', () {
      expect(
        buildShiftRow(
          employer: '',
          startAt: '2026-12-30 09:00',
          endAt: '2026-12-30 17:00',
          hourlyWage: '1200',
          breakMinutes: '60',
        ),
        isNull,
      );
      expect(
        buildShiftRow(
          employer: 'Lawson',
          startAt: '2026-12-30 17:00',
          endAt: '2026-12-30 09:00',
          hourlyWage: '1200',
          breakMinutes: '60',
        ),
        isNull,
      );
      expect(
        buildShiftRow(
          employer: 'Lawson',
          startAt: 'not a date',
          endAt: '2026-12-30 17:00',
          hourlyWage: 'abc',
          breakMinutes: '60',
        ),
        isNull,
      );
    });
  });

  group('ODPT live trains parsing (real endpoint shape)', () {
    test('parses train information with Japanese text map', () {
      final info = parseOdptTrainInfoList([
        {
          'dc:date': '2026-12-29T17:34:00+09:00',
          'odpt:railway': 'odpt.Railway:Toei.Asakusa',
          'odpt:operator': 'odpt.Operator:Toei',
          'odpt:trainInformationText': {'ja': '現在、１５分以上の遅延はありません。'},
        },
      ]);
      expect(info, hasLength(1));
      expect(info.first.operator, 'Toei');
      expect(info.first.railway, 'Asakusa');
      expect(info.first.textJa, contains('遅延'));
    });

    test('parses trains incl. null toStation', () {
      final trains = parseOdptTrains([
        {
          'dc:date': '2026-12-29T17:33:26+09:00',
          'odpt:delay': 0,
          'odpt:railway': 'odpt.Railway:Toei.Asakusa',
          'odpt:operator': 'odpt.Operator:Toei',
          'odpt:toStation': null,
          'odpt:fromStation': 'odpt.Station:Toei.Asakusa.Sengakuji',
        },
        {
          'dc:date': '2026-12-29T17:33:26+09:00',
          'odpt:delay': 300,
          'odpt:railway': 'odpt.Railway:Toei.Mita',
          'odpt:operator': 'odpt.Operator:Toei',
          'odpt:toStation': 'odpt.Station:Toei.Mita.Mita',
          'odpt:fromStation': 'odpt.Station:Toei.Mita.ShirokaneTakanawa',
        },
      ]);
      expect(trains, hasLength(2));
      expect(trains.first.fromStation, 'Sengakuji');
      expect(trains.first.toStation, isEmpty);
      expect(trains.last.delaySeconds, 300);
    });

    test('non-list payloads return empty, never crash', () {
      expect(parseOdptTrains(null), isEmpty);
      expect(parseOdptTrainInfoList({'error': 'x'}), isEmpty);
    });
  });
}
