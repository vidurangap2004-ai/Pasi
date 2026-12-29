import 'dart:async';
import 'dart:convert';

import 'sinhala_ai.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// Integration layer for MyLife OS.
///
/// Keyless public APIs (no account needed):
///  - Open-Meteo weather + geocoding (non-commercial use; attribution shown)
///  - KanjiAPI.dev kanji lookup
///  - Jisho word search (undocumented public endpoint; labelled as such)
///  - ExchangeRate-API keyless endpoint + Frankfurter fallback for currency
///
/// Key-based services (the user's own key, entered in-app, stored only in
/// Android Keystore-backed secure storage — never hardcoded, never logged):
///  - Free AI providers: Google Gemini (free tier), Groq (free plan),
///    OpenRouter (:free models), or any OpenAI-compatible endpoint.
///  - ODPT Japan transport (free developer registration + consumer key).
///
/// Every client has timeouts and throws [IntegrationException] with a
/// user-readable message; callers fall back to local/manual data so the app
/// stays smooth with or without keys/network.
class IntegrationException implements Exception {
  IntegrationException(this.message, {this.statusCode, this.retryAfterSeconds});
  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;
  bool get isQuota => statusCode == 429;
  @override
  String toString() => message;
}

// 12s x2 attempts + backoff stays under ~25s; POST is single-shot.
const _timeout = Duration(seconds: 12);

Future<Map<String, Object?>> _getJson(
  Uri uri, {
  Map<String, String>? headers,
}) async {
  // Safe GET: retry once with backoff on timeout/network/5xx so a single
  // hiccup never breaks a feature. Callers fall back to cache/local data.
  IntegrationException? lastError;
  for (var attempt = 0; attempt < 2; attempt++) {
    if (attempt > 0) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
    }
    http.Response res;
    try {
      res = await http.get(uri, headers: headers).timeout(_timeout);
    } on TimeoutException {
      lastError = IntegrationException(
        'internet නැහැ/ප්‍රමාදයි — අන්තිමට ගත්ත තොරතුරු පෙන්වනවා. '
        'Network timeout; showing last saved data.',
      );
      continue;
    } catch (e) {
      lastError = IntegrationException(
        'internet නැහැ — අන්තිමට ගත්ත තොරතුරු පෙන්වනවා. '
        'Network error; you may be offline.',
      );
      continue;
    }
    if (res.statusCode == 429) {
      throw IntegrationException(
        'Rate limit / quota exceeded (429). ටික වේලාවකින් නැවත උත්සාහ කරන්න.',
        statusCode: 429,
        retryAfterSeconds: parseRetryAfter(res),
      );
    }
    if (res.statusCode >= 500 && attempt == 0) {
      lastError = IntegrationException(
        'Server error ${res.statusCode}',
        statusCode: res.statusCode,
      );
      continue;
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw IntegrationException(
        'Server error ${res.statusCode}',
        statusCode: res.statusCode,
      );
    }
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw IntegrationException(
        'Unexpected response / අනපේක්ෂිත ප්‍රතිචාරයකි',
      );
    }
    if (decoded is! Map) throw IntegrationException('Unexpected response');
    return decoded.cast<String, Object?>();
  }
  throw lastError ?? IntegrationException('Network error');
}

Future<Map<String, Object?>> _postJson(
  Uri uri,
  Object body, {
  Map<String, String>? headers,
}) async {
  http.Response res;
  try {
    res = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json', ...?headers},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 20));
  } on TimeoutException {
    throw IntegrationException('Network timeout / ජාලය ප්‍රමාදයි.');
  } catch (e) {
    throw IntegrationException('Network error / ජාල දෝෂයකි.');
  }
  if (res.statusCode == 429 || res.statusCode == 402) {
    throw IntegrationException(
      'Free quota/rate limit reached (${res.statusCode}). පසුව නැවත උත්සාහ කරන්න; '
      'එතෙක් උපාංගයේ සහායකයා භාවිතා වේ.',
      statusCode: res.statusCode,
      retryAfterSeconds: parseRetryAfter(res),
    );
  }
  if (res.statusCode == 401 || res.statusCode == 403) {
    throw IntegrationException(
      'API key rejected (${res.statusCode}). යතුර පරීක්ෂා කරන්න.',
      statusCode: res.statusCode,
    );
  }
  if (res.statusCode < 200 || res.statusCode >= 300) {
    throw IntegrationException(
      'Server error ${res.statusCode}',
      statusCode: res.statusCode,
    );
  }
  Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(res.bodyBytes));
  } catch (_) {
    throw IntegrationException('Unexpected response / අනපේක්ෂිත ප්‍රතිචාරයකි');
  }
  if (decoded is! Map) throw IntegrationException('Unexpected response');
  return decoded.cast<String, Object?>();
}

/// Secure key storage (Android Keystore-backed). Keys are never shown
/// again after saving and never written to the database or logs.
class SecureKeys {
  static const _storage = FlutterSecureStorage();
  static Future<String?> get(String key) async {
    try {
      return await _storage.read(key: key).timeout(const Duration(seconds: 5));
    } catch (_) {
      return null;
    }
  }

  static Future<bool> has(String key) async {
    final v = await get(key);
    return v != null && v.trim().isNotEmpty;
  }

  static Future<void> set(String key, String value) => _storage
      .write(key: key, value: value.trim())
      .timeout(const Duration(seconds: 5));
  static Future<void> delete(String key) =>
      _storage.delete(key: key).timeout(const Duration(seconds: 5));
}

// ---------------------------------------------------------------- weather
class WeatherNow {
  const WeatherNow({
    required this.city,
    required this.temperatureC,
    required this.weatherCode,
    required this.rainChancePercent,
    required this.observedAt,
  });
  final String city;
  final double temperatureC;
  final int weatherCode;
  final int? rainChancePercent;
  final String observedAt;

  String conditionLabel(String lang) {
    final c = weatherCode;
    final (en, si) = switch (c) {
      0 => ('Clear sky', 'පැහැදිලි අහස'),
      1 || 2 => ('Partly cloudy', 'අර්ධ වලාකුළු'),
      3 => ('Overcast', 'වලාකුළු සහිත'),
      45 || 48 => ('Fog', 'මීදුම'),
      51 || 53 || 55 => ('Drizzle', 'සියුම් වැස්ස'),
      61 || 63 || 65 => ('Rain', 'වැස්ස'),
      66 || 67 => ('Freezing rain', 'අයිස් වැස්ස'),
      71 || 73 || 75 || 77 => ('Snow', 'හිම'),
      80 || 81 || 82 => ('Rain showers', 'වැසි ධාරා'),
      85 || 86 => ('Snow showers', 'හිම ධාරා'),
      95 || 96 || 99 => ('Thunderstorm', 'ගිගුරුම් සහිත වැස්ස'),
      _ => ('Unknown', 'නොදනී'),
    };
    return lang == 'si' ? si : en; // ja uses English label (no ja table yet)
  }
}

WeatherNow parseWeather(Map<String, Object?> json, String city) {
  final current = json['current'] is Map
      ? (json['current'] as Map).cast<String, Object?>()
      : const <String, Object?>{};
  int? rain;
  final hourly = json['hourly'] is Map
      ? (json['hourly'] as Map).cast<String, Object?>()
      : null;
  final times = hourly?['time'] is List ? hourly!['time'] as List : const [];
  final probs = hourly?['precipitation_probability'] is List
      ? hourly!['precipitation_probability'] as List
      : const [];
  final nowTime = '${current['time'] ?? ''}';
  final hourPrefix = nowTime.length >= 13 ? nowTime.substring(0, 13) : nowTime;
  for (var i = 0; i < times.length && i < probs.length; i++) {
    if ('${times[i]}'.startsWith(hourPrefix)) {
      rain = probs[i] is num && (probs[i] as num).isFinite
          ? (probs[i] as num).round()
          : null;
      break;
    }
  }
  return WeatherNow(
    city: city,
    temperatureC:
        current['temperature_2m'] is num &&
            (current['temperature_2m'] as num).isFinite
        ? (current['temperature_2m'] as num).toDouble()
        : 0,
    weatherCode:
        current['weather_code'] is num &&
            (current['weather_code'] as num).isFinite
        ? (current['weather_code'] as num).round()
        : -1,
    rainChancePercent: rain,
    observedAt: nowTime,
  );
}

({String name, double lat, double lon, String timezone})? parseGeocode(
  Map<String, Object?> json,
) {
  final results = json['results'];
  if (results is! List || results.isEmpty || results.first is! Map) {
    return null;
  }
  final r = (results.first as Map).cast<String, Object?>();
  if (r['latitude'] is! num ||
      r['longitude'] is! num ||
      !(r['latitude'] as num).isFinite ||
      !(r['longitude'] as num).isFinite) {
    return null;
  }
  return (
    name: '${r['name'] ?? ''}',
    lat: (r['latitude'] as num).toDouble(),
    lon: (r['longitude'] as num).toDouble(),
    timezone: '${r['timezone'] ?? 'Asia/Tokyo'}',
  );
}

class WeatherService {
  static Future<WeatherNow> fetchForCity(String city) async {
    final geo = await _getJson(
      Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
        'name': city,
        'count': '1',
        'language': 'en',
      }),
    );
    final place = parseGeocode(geo);
    if (place == null) {
      throw IntegrationException('City not found / නගරය හමු නොවීය: $city');
    }
    final forecast = await _getJson(
      Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': '${place.lat}',
        'longitude': '${place.lon}',
        'current': 'temperature_2m,weather_code',
        'hourly': 'precipitation_probability',
        'forecast_days': '1',
        'timezone': place.timezone,
      }),
    );
    return parseWeather(forecast, place.name);
  }
}

// ----------------------------------------------------------------- kanji
class KanjiInfo {
  const KanjiInfo({
    required this.kanji,
    required this.meanings,
    required this.onReadings,
    required this.kunReadings,
    required this.strokeCount,
    required this.jlpt,
    required this.grade,
  });
  final String kanji;
  final List<String> meanings;
  final List<String> onReadings;
  final List<String> kunReadings;
  final int? strokeCount;
  final int? jlpt;
  final int? grade;
}

KanjiInfo parseKanji(Map<String, Object?> json) {
  List<String> strs(Object? v) =>
      v is List ? v.map((e) => '$e').toList() : const [];
  int? numOrNull(Object? v) => v is num && v.isFinite ? v.round() : null;
  return KanjiInfo(
    kanji: '${json['kanji'] ?? ''}',
    meanings: strs(json['meanings']),
    onReadings: strs(json['on_readings']),
    kunReadings: strs(json['kun_readings']),
    strokeCount: numOrNull(json['stroke_count']),
    jlpt: numOrNull(json['jlpt']),
    grade: numOrNull(json['grade']),
  );
}

class KanjiService {
  static Future<KanjiInfo> lookup(String kanji) async {
    final json = await _getJson(
      Uri.https('kanjiapi.dev', '/v1/kanji/${Uri.encodeComponent(kanji)}'),
    );
    return parseKanji(json);
  }
}

// ----------------------------------------------------------------- jisho
class JishoEntry {
  const JishoEntry({
    required this.word,
    required this.reading,
    required this.definitions,
    required this.jlpt,
    required this.isCommon,
  });
  final String word;
  final String reading;
  final List<String> definitions;
  final List<String> jlpt;
  final bool isCommon;
}

List<JishoEntry> parseJisho(Map<String, Object?> json) {
  final data = json['data'] is List ? json['data'] as List : const [];
  Map<String, Object?> asMap(Object? v) =>
      v is Map ? v.cast<String, Object?>() : const {};
  List asList(Object? v) => v is List ? v : const [];
  return data
      .whereType<Map>()
      .take(10)
      .map((e) {
        final m = asMap(e);
        final japanese = asList(m['japanese']);
        final first = japanese.isEmpty
            ? const <String, Object?>{}
            : asMap(japanese.first);
        final defs = <String>[];
        for (final s in asList(m['senses']).take(3)) {
          defs.addAll(asList(asMap(s)['english_definitions']).map((d) => '$d'));
        }
        return JishoEntry(
          word: '${first['word'] ?? m['slug'] ?? ''}',
          reading: '${first['reading'] ?? ''}',
          definitions: defs,
          jlpt: asList(m['jlpt']).map((d) => '$d').toList(),
          isCommon: m['is_common'] == true,
        );
      })
      .where((e) => e.word.isNotEmpty || e.reading.isNotEmpty)
      .toList();
}

class JishoService {
  /// Jisho's search endpoint is public but undocumented; requests are
  /// user-initiated only (no loops/scraping) and failures fall back to the
  /// bundled local dataset.
  static Future<List<JishoEntry>> search(String keyword) async {
    final json = await _getJson(
      Uri.https('jisho.org', '/api/v1/search/words', {'keyword': keyword}),
    );
    return parseJisho(json);
  }
}

// -------------------------------------------------------------- currency
class CurrencyRates {
  const CurrencyRates({
    required this.base,
    required this.rates,
    required this.dateLabel,
    required this.source,
  });
  final String base;
  final Map<String, double> rates;
  final String dateLabel;
  final String source;
  double? convert(double amount, String from, String to) {
    final rf = from == base ? 1.0 : rates[from];
    final rt = to == base ? 1.0 : rates[to];
    if (rf == null ||
        rt == null ||
        rf <= 0 ||
        rt <= 0 ||
        !rf.isFinite ||
        !rt.isFinite ||
        !amount.isFinite) {
      return null;
    }
    final result = amount / rf * rt;
    return result.isFinite ? result : null;
  }
}

CurrencyRates parseErApiRates(Map<String, Object?> json) {
  final rates = <String, double>{};
  (json['rates'] is Map ? json['rates'] as Map : const {}).forEach((k, v) {
    if (v is num && v.isFinite && v > 0) rates['$k'] = v.toDouble();
  });
  return CurrencyRates(
    base: '${json['base_code'] ?? 'JPY'}',
    rates: rates,
    dateLabel: '${json['time_last_update_utc'] ?? ''}',
    source: 'ExchangeRate-API (keyless)',
  );
}

CurrencyRates parseFrankfurterRates(Map<String, Object?> json) {
  final rates = <String, double>{};
  (json['rates'] is Map ? json['rates'] as Map : const {}).forEach((k, v) {
    if (v is num && v.isFinite && v > 0) rates['$k'] = v.toDouble();
  });
  return CurrencyRates(
    base: '${json['base'] ?? 'JPY'}',
    rates: rates,
    dateLabel: '${json['date'] ?? ''}',
    source: 'Frankfurter (ECB, keyless)',
  );
}

class CurrencyService {
  /// Primary: ExchangeRate-API keyless endpoint (includes LKR).
  /// Fallback: Frankfurter (ECB currencies; no LKR).
  static Future<CurrencyRates> fetchJpyRates() async {
    try {
      final json = await _getJson(
        Uri.https('open.er-api.com', '/v6/latest/JPY'),
      );
      if (json['result'] != 'success') {
        throw IntegrationException('Currency service error');
      }
      return parseErApiRates(json);
    } on IntegrationException {
      final json = await _getJson(
        Uri.https('api.frankfurter.dev', '/v1/latest', {
          'base': 'JPY',
          'symbols': 'USD,EUR,GBP',
        }),
      );
      return parseFrankfurterRates(json);
    }
  }
}

// ------------------------------------------------------------------ ODPT
class OdptService {
  /// ODPT (odpt.org) is free for developers but requires registration and
  /// a consumer key (manual approval). No keyless live train data exists
  /// legitimately; we never scrape.
  static Uri trainInfoUri(String consumerKey) => Uri.https(
    'api.odpt.org',
    '/api/v4/odpt:TrainInformation',
    {'acl:consumerKey': consumerKey},
  );

  static List<String> parseTrainInfo(Object? decoded) {
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map>()
        .take(20)
        .map((e) {
          final m = e.cast<String, Object?>();
          final text = m['odpt:trainInformationText'];
          final ja = text is Map ? '${text['ja'] ?? ''}' : '$text';
          final railway = '${m['odpt:railway'] ?? ''}'.split(':').last;
          return railway.isEmpty ? ja : '$railway: $ja';
        })
        .where((s) => s.trim().isNotEmpty)
        .toList();
  }

  static Future<List<String>> fetchTrainInfo(String consumerKey) async {
    http.Response res;
    try {
      res = await http.get(trainInfoUri(consumerKey)).timeout(_timeout);
    } on TimeoutException {
      throw IntegrationException('Network timeout / ජාලය ප්‍රමාදයි.');
    } catch (_) {
      throw IntegrationException('Network error / ජාල දෝෂයකි.');
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw IntegrationException(
        'ODPT key rejected (${res.statusCode}). යතුර පරීක්ෂා කරන්න.',
        statusCode: res.statusCode,
      );
    }
    if (res.statusCode != 200) {
      throw IntegrationException(
        'ODPT error ${res.statusCode}',
        statusCode: res.statusCode,
      );
    }
    try {
      return parseTrainInfo(jsonDecode(utf8.decode(res.bodyBytes)));
    } catch (_) {
      throw IntegrationException('Unexpected ODPT response');
    }
  }
}

// -------------------------------------------------------------------- AI
enum AiProvider {
  gemini(
    'gemini',
    'Google Gemini (free tier)',
    'gemini_api_key',
    'gemini-2.5-flash',
  ),
  groq('groq', 'Groq (free plan)', 'groq_api_key', 'llama-3.3-70b-versatile'),
  openrouter(
    'openrouter',
    'OpenRouter (:free models)',
    'openrouter_api_key',
    'openrouter/free',
  );

  const AiProvider(this.id, this.label, this.keyStorageKey, this.defaultModel);
  final String id;
  final String label;
  final String keyStorageKey;
  final String defaultModel;

  static AiProvider fromId(String? id) => AiProvider.values.firstWhere(
    (p) => p.id == id,
    orElse: () => AiProvider.gemini,
  );
}

/// Default (Sinhala) system prompt; see aiSystemPromptFor.
String get aiSystemPrompt => aiSystemPromptFor('si');

String parseOpenAiText(Map<String, Object?> json) {
  final choices = json['choices'] is List ? json['choices'] as List : const [];
  if (choices.isEmpty || choices.first is! Map) {
    throw IntegrationException('Empty AI response');
  }
  final rawMsg = (choices.first as Map)['message'];
  final msg = rawMsg is Map ? rawMsg : const {};
  final raw = msg['content'];
  final text =
      (raw is List
              ? raw.map((e) => e is Map ? '${e['text'] ?? ''}' : '$e').join()
              : '${raw ?? ''}')
          .trim();
  if (text.isEmpty) throw IntegrationException('Empty AI response');
  return text;
}

String parseGeminiText(Map<String, Object?> json) {
  final candidates = json['candidates'] is List
      ? json['candidates'] as List
      : const [];
  if (candidates.isEmpty || candidates.first is! Map) {
    throw IntegrationException('Empty AI response');
  }
  final rawContent = (candidates.first as Map)['content'];
  final content = rawContent is Map ? rawContent : const {};
  final parts = content['parts'] is List ? content['parts'] as List : const [];
  final text = parts
      .map((p) => p is Map ? '${p['text'] ?? ''}' : '')
      .join()
      .trim();
  if (text.isEmpty) throw IntegrationException('Empty AI response');
  return text;
}

/// Sinhala signup/key guides. Chat stays in-app; browser is only for
/// creating the user's own API key with their email account.
const aiProviderGuides = <String, String>{
  'gemini':
      'aistudio.google.com → Google ගිණුමෙන් ඇතුළු වන්න → Get API key → '
      'Create API key → යතුර මෙහි අලවන්න. (නොමිලේ tier ඇත)',

  'groq': 'console.groq.com → API Keys → Create API Key → මෙහි අලවන්න. (නොමිලේ plan)',
  'openrouter':
      'openrouter.ai → Keys → Create Key → මෙහි අලවන්න. (:free models නොමිලේ)',
};

class AiService {
  static String _openAiBase(AiProvider p, String? customBase) {
    final raw = customBase?.trim() ?? '';
    if (raw.isNotEmpty) {
      final uri = Uri.tryParse(raw);
      final okHost =
          uri != null &&
          (uri.scheme == 'https' ||
              (uri.scheme == 'http' &&
                  (uri.host == 'localhost' || uri.host == '127.0.0.1')));
      if (!okHost) {
        throw IntegrationException(
          'Custom AI base URL must be https://… / https ලිපිනයක් දාන්න.',
        );
      }
    }
    return switch (p) {
      AiProvider.groq => 'https://api.groq.com/openai/v1',
      AiProvider.openrouter => 'https://openrouter.ai/api/v1',
      _ =>
        (customBase == null || customBase.trim().isEmpty)
            ? 'https://api.groq.com/openai/v1'
            : customBase.trim().replaceAll(RegExp(r'/+$'), ''),
    };
  }

  /// Validates a key against the provider. Returns a short OK message.
  static Future<String> testConnection(
    AiProvider provider,
    String apiKey,
    String model, {
    String? customBase,
  }) async {
    if (provider == AiProvider.gemini) {
      await _getJson(
        Uri.https('generativelanguage.googleapis.com', '/v1beta/models/$model'),
        headers: {'x-goog-api-key': apiKey},
      );
    } else {
      await _getJson(
        Uri.parse('${_openAiBase(provider, customBase)}/models'),
        headers: {'Authorization': 'Bearer $apiKey'},
      );
    }
    return 'Connected / සම්බන්ධයි (${provider.label})';
  }

  static Future<String> chat(
    AiProvider provider,
    String apiKey,
    String model,
    String userMessage, {
    String? customBase,
    String? localContext,
    String replyLanguage = 'si',
    List<(String, String)> history = const [],
  }) async {
    final base = aiSystemPromptFor(replyLanguage);
    final system = localContext == null
        ? base
        : '$base\n\nLocal data summary (from the app, may be '
              'incomplete): $localContext';
    if (provider == AiProvider.gemini) {
      final json = await _postJson(
        Uri.https(
          'generativelanguage.googleapis.com',
          '/v1beta/models/$model:generateContent',
        ),
        {
          'systemInstruction': {
            'parts': [
              {'text': system},
            ],
          },
          'contents': [
            for (final h in history)
              {
                'role': h.$1 == 'assistant' ? 'model' : 'user',
                'parts': [
                  {'text': h.$2},
                ],
              },
            {
              'role': 'user',
              'parts': [
                {'text': userMessage},
              ],
            },
          ],
        },
        headers: {'x-goog-api-key': apiKey},
      );
      return parseGeminiText(json);
    }
    final json = await _postJson(
      Uri.parse('${_openAiBase(provider, customBase)}/chat/completions'),
      {
        'model': model,
        'messages': [
          {'role': 'system', 'content': system},
          for (final h in history) {'role': h.$1, 'content': h.$2},
          {'role': 'user', 'content': userMessage},
        ],
      },
      headers: {'Authorization': 'Bearer $apiKey'},
    );
    return parseOpenAiText(json);
  }
}

/// Parses Retry-After header or a JSON `retry_after`/`error.retry_after`.
int? parseRetryAfter(http.Response res) {
  final header = int.tryParse(res.headers['retry-after'] ?? '');
  if (header != null) return header;
  try {
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    if (body is Map) {
      final direct = body['retry_after'];
      if (direct is num) return direct.round();
      final err = body['error'];
      if (err is Map && err['retry_after'] is num) {
        return (err['retry_after'] as num).round();
      }
    }
  } catch (_) {}
  return null;
}

/// Keyless free AI providers (best-effort, rate-limited). Only the user's
/// typed question + system prompt are sent — never personal DB contents.
class FreeAiService {
  /// Pollinations Classic (keyless). No Authorization header: any auth
  /// triggers 402 on the classic endpoint.
  static Future<String> pollinations(
    String userMessage, {
    String replyLanguage = 'si',
    List<(String, String)> history = const [],
  }) async {
    final json = await _postJson(
      Uri.parse('https://text.pollinations.ai/openai'),
      {
        'model': 'openai',
        'messages': [
          {'role': 'system', 'content': aiSystemPromptFor(replyLanguage)},
          for (final h in history) {'role': h.$1, 'content': h.$2},
          {'role': 'user', 'content': userMessage},
        ],
      },
    );
    return parseOpenAiText(json);
  }

  /// LLM7 anonymous OpenAI-compatible endpoint, model 'default'.
  static Future<String> llm7(
    String userMessage, {
    String replyLanguage = 'si',
    List<(String, String)> history = const [],
  }) async {
    final json = await _postJson(
      Uri.parse('https://api.llm7.io/v1/chat/completions'),
      {
        'model': 'default',
        'messages': [
          {'role': 'system', 'content': aiSystemPromptFor(replyLanguage)},
          for (final h in history) {'role': h.$1, 'content': h.$2},
          {'role': 'user', 'content': userMessage},
        ],
      },
      headers: {'Authorization': 'Bearer unused'},
    );
    return parseOpenAiText(json);
  }
}
