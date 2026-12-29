import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/ai_chain.dart';
import 'package:mylife_os/core/integrations.dart';
import 'package:mylife_os/core/stroke_data.dart';
import 'package:mylife_os/core/transport_live.dart';

void main() {
  group('SVG stroke path parser', () {
    test('absolute M + relative cubic (KanjiVG style)', () {
      final pts = parseSvgPath(
        'M31.5,24.5c1.12,1.12,1.74,2.75,1.74,4.75c0,1.6-0.16,38.11-0.09,53.5',
      );
      expect(pts.first, const Offset(31.5, 24.5));
      expect(pts.length, greaterThan(20));
      expect(pts.last.dy, closeTo(82.75, 0.1));
    });

    test('H/V/L/S/Q/T/Z commands', () {
      final pts = parseSvgPath('M10,10 H50 V50 L10,50 Z');
      expect(pts, contains(const Offset(50, 10)));
      expect(pts.last, const Offset(10, 10));
      final curve = parseSvgPath('M0,0 C10,0 20,10 20,20 S40,40 40,20');
      expect(curve.last, const Offset(40, 20));
      final quad = parseSvgPath('M0,0 Q10,20 20,0 T40,0');
      expect(quad.last, const Offset(40, 0));
    });

    test('KanjiVG SVG extraction ordered by stroke id', () {
      const svg =
          '<path id="kvg:065e5-s2" d="M2,2 L3,3"/>'
          '<path id="kvg:065e5-s1" d="M1,1 L2,2"/>'
          '<text transform="matrix(1 0 0 1 25.25 32.63)">1</text>';
      final (paths, numbers) = parseKanjiVgSvg(svg, '065e5');
      expect(paths.first, 'M1,1 L2,2');
      expect(numbers.single.dx, 25.25);
    });
  });

  group('Stroke scoring', () {
    test('perfect copy scores high, reversed/wrong scores lower', () {
      final expected = [
        parseSvgPath('M20,20 L80,20'),
        parseSvgPath('M50,10 L50,90'),
      ];
      final perfect = scoreStrokes(expected, expected);
      expect(perfect.score, greaterThan(90));
      final wrong = scoreStrokes(expected, [parseSvgPath('M80,80 L20,80')]);
      expect(wrong.score, lessThan(perfect.score));
      expect(wrong.feedback.join(), contains('ඉරි ගණන'));
    });
  });

  group('AI fallback chain', () {
    test('auto-switches on 429 and respects cooldown', () async {
      final saved = <String, int>{};
      final chain = AiChain(
        cooldowns: {},
        saveCooldown: (id, until) async => saved[id] = until,
        now: () => DateTime.fromMillisecondsSinceEpoch(1000000),
      );
      var pollinationsCalls = 0;
      final attempts = [
        AiAttempt('own_gemini', 'Gemini', () async {
          throw IntegrationException(
            'quota',
            statusCode: 429,
            retryAfterSeconds: 600,
          );
        }),
        AiAttempt('pollinations', 'Pollinations', () async {
          pollinationsCalls++;
          return 'පිළිතුර';
        }),
        AiAttempt('llm7', 'LLM7', () async => 'should not run'),
      ];
      final result = await chain.ask(attempts);
      expect(result?.providerId, 'pollinations');
      expect(result?.triedProviders, ['own_gemini', 'pollinations']);
      expect(saved['own_gemini'], 1000000 + 600000);
      // Second ask: Gemini in cooldown, goes straight to Pollinations.
      final again = await chain.ask(attempts);
      expect(again?.triedProviders, ['pollinations']);
      expect(pollinationsCalls, 2);
    });

    test('full chain: 402 -> timeout -> 5xx -> LLM7 answers', () async {
      final chain = AiChain(cooldowns: {}, saveCooldown: (id, u) async {});
      final order = <String>[];
      AiAttempt fail(String id, Object e) => AiAttempt(id, id, () async {
        order.add(id);
        throw e;
      });
      final result = await chain.ask([
        fail('own_gemini', IntegrationException('quota', statusCode: 402)),
        fail('pollinations', IntegrationException('timeout')),
        AiAttempt('llm7', 'LLM7', () async {
          order.add('llm7');
          return 'LLM7 පිළිතුර';
        }),
      ]);
      expect(order, ['own_gemini', 'pollinations', 'llm7']);
      expect(result?.providerId, 'llm7');
      expect(result?.text, 'LLM7 පිළිතුර');
    });

    test('all failing returns null for on-device fallback', () async {
      final chain = AiChain(cooldowns: {}, saveCooldown: (id, u) async {});
      final result = await chain.ask([
        AiAttempt('pollinations', 'P', () async {
          throw IntegrationException('limit', statusCode: 402);
        }),
        AiAttempt('llm7', 'L', () async {
          throw IntegrationException('quota', statusCode: 429);
        }),
      ]);
      expect(result, isNull);
    });
  });

  test('priority ordering', () {
    expect(
      orderByPriority(['gemini', 'groq', 'openrouter'], 'openrouter,gemini'),
      ['openrouter', 'gemini', 'groq'],
    );
  });

  group('ODPT / Overpass parsers', () {
    test('train information (public Toei shape)', () {
      final info = parseOdptTrainInfoList([
        {
          'dc:date': '2026-12-29T03:01:00+09:00',
          'odpt:railway': 'odpt.Railway:Toei.Asakusa',
          'odpt:trainInformationText': {'ja': '現在、１５分以上の遅延はありません。'},
        },
      ]);
      expect(info.single.railway, 'Toei.Asakusa');
      expect(info.single.textJa, contains('遅延'));
    });

    test('trains and stations', () {
      final trains = parseOdptTrains([
        {
          'odpt:railway': 'odpt.Railway:Toei.Mita',
          'odpt:fromStation': 'odpt.Station:Toei.Mita.Hakusan',
          'odpt:toStation': 'odpt.Station:Toei.Mita.Sengoku',
          'odpt:delay': 120,
          'dc:date': '2026-12-29T08:00:00+09:00',
        },
      ]);
      expect(trains.single.delaySeconds, 120);
      final stations = parseOdptStations([
        {
          'geo:lat': 35.721682,
          'geo:long': 139.752134,
          'odpt:stationTitle': {'ja': '白山', 'en': 'Hakusan'},
        },
      ]);
      expect(stations.single.name, '白山');
    });

    test('overpass nearby sorted by distance', () {
      final places = NearbyService.parseOverpass(
        {
          'elements': [
            {
              'lat': 35.70,
              'lon': 139.70,
              'tags': {'name': 'Far', 'railway': 'station'},
            },
            {
              'lat': 35.6896,
              'lon': 139.6918,
              'tags': {'name': 'Near bus', 'highway': 'bus_stop'},
            },
          ],
        },
        35.6895,
        139.6917,
      );
      expect(places.first.name, 'Near bus');
      expect(places.first.kind, 'bus_stop');
      expect(places.first.distanceMeters, lessThan(50));
    });
  });
}

// Resilience: full chain order with mixed failures.
