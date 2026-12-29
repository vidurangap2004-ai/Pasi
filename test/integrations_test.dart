import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/integrations.dart';

void main() {
  group('Open-Meteo parsers (fixture from live-verified shape)', () {
    test('geocode Tokyo', () {
      final place = parseGeocode({
        'results': [
          {
            'name': 'Tokyo',
            'latitude': 35.6895,
            'longitude': 139.69171,
            'timezone': 'Asia/Tokyo',
          },
        ],
      });
      expect(place?.name, 'Tokyo');
      expect(place?.lat, closeTo(35.6895, 0.001));
    });

    test('weather with rain chance for current hour', () {
      final w = parseWeather({
        'current': {
          'time': '2026-12-29T02:45',
          'temperature_2m': 2.5,
          'weather_code': 61,
        },
        'hourly': {
          'time': ['2026-12-29T02:00', '2026-12-29T03:00'],
          'precipitation_probability': [40, 70],
        },
      }, 'Tokyo');
      expect(w.temperatureC, 2.5);
      expect(w.rainChancePercent, 40);
      expect(w.conditionLabel('si'), 'වැස්ස');
      expect(w.conditionLabel('en'), 'Rain');
    });
  });

  test('KanjiAPI parser', () {
    final k = parseKanji({
      'kanji': '日',
      'meanings': ['day', 'sun'],
      'on_readings': ['ニチ', 'ジツ'],
      'kun_readings': ['ひ'],
      'stroke_count': 4,
      'jlpt': 5,
      'grade': 1,
    });
    expect(k.meanings, contains('sun'));
    expect(k.onReadings.first, 'ニチ');
    expect(k.jlpt, 5);
  });

  test('Jisho parser', () {
    final entries = parseJisho({
      'meta': {'status': 200},
      'data': [
        {
          'slug': '水',
          'is_common': true,
          'jlpt': ['jlpt-n5'],
          'japanese': [
            {'word': '水', 'reading': 'みず'},
          ],
          'senses': [
            {
              'english_definitions': ['water'],
            },
          ],
        },
      ],
    });
    expect(entries.single.word, '水');
    expect(entries.single.reading, 'みず');
    expect(entries.single.definitions, ['water']);
    expect(entries.single.jlpt, ['jlpt-n5']);
  });

  group('Currency parsers + conversion', () {
    test('ExchangeRate-API JPY base incl LKR', () {
      final r = parseErApiRates({
        'result': 'success',
        'base_code': 'JPY',
        'time_last_update_utc': 'Mon, 28 Dec 2026 00:02:31 +0000',
        'rates': {'JPY': 1, 'LKR': 2.059486, 'USD': 0.006176},
      });
      expect(r.convert(10000, 'JPY', 'LKR'), closeTo(20594.86, 0.01));
      expect(r.convert(100, 'USD', 'JPY'), closeTo(16191.7, 1));
    });

    test('Frankfurter fallback shape', () {
      final r = parseFrankfurterRates({
        'amount': 1.0,
        'base': 'JPY',
        'date': '2026-12-28',
        'rates': {'USD': 0.0061511},
      });
      expect(r.dateLabel, '2026-12-28');
      expect(r.convert(10000, 'JPY', 'USD'), closeTo(61.511, 0.001));
      expect(r.convert(100, 'JPY', 'LKR'), isNull);
    });
  });

  test('ODPT train info parser', () {
    final lines = OdptService.parseTrainInfo([
      {
        'odpt:railway': 'odpt.Railway:TokyoMetro.Ginza',
        'odpt:trainInformationText': {'ja': '平常通り運転しています'},
      },
    ]);
    expect(lines.single, contains('平常通り'));
  });

  group('AI response parsers', () {
    test('OpenAI-compatible (Groq/OpenRouter)', () {
      expect(
        parseOpenAiText({
          'choices': [
            {
              'message': {'content': 'ආයුබෝවන්'},
            },
          ],
        }),
        'ආයුබෝවන්',
      );
    });

    test('Gemini', () {
      expect(
        parseGeminiText({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'හරි'},
                ],
              },
            },
          ],
        }),
        'හරි',
      );
    });

    test('provider defaults are free-tier oriented', () {
      expect(AiProvider.gemini.defaultModel, contains('flash'));
      expect(AiProvider.openrouter.defaultModel, endsWith(':free'));
    });
  });
}
