import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import 'integrations.dart' show IntegrationException;

/// Live Japan transport via ODPT.
/// - Keyless public endpoint (api-public.odpt.org): Toei subway/bus data.
/// - With the user's free ODPT consumer key (api.odpt.org): more operators
///   (Tokyo Metro, JR East, etc. as granted).
/// Positions are never fabricated; timestamps (dc:date) are shown.
class TrainInfo {
  const TrainInfo(this.railway, this.textJa, this.date, [this.operator = '']);
  final String railway;
  final String textJa;
  final String date;
  final String operator;
}

class LiveTrain {
  const LiveTrain({
    this.operator = '',
    required this.railway,
    required this.fromStation,
    required this.toStation,
    required this.delaySeconds,
    required this.date,
  });
  final String railway;
  final String operator;
  final String fromStation;
  final String toStation;
  final int delaySeconds;
  final String date;
}

class StationPlace {
  const StationPlace({
    required this.name,
    required this.lat,
    required this.lon,
    required this.kind,
    this.distanceMeters,
  });
  final String name;
  final double lat;
  final double lon;
  final String kind; // station | bus_stop | tram_stop
  final double? distanceMeters;
}

/// 'odpt.Station:Toei.Asakusa.Sengakuji' -> 'Sengakuji',
/// 'odpt.Operator:Toei' -> 'Toei'. Null/empty -> ''.
String _shortId(Object? v) => '${v ?? ''}'.split(':').last.split('.').last;

List<TrainInfo> parseOdptTrainInfoList(Object? decoded) {
  if (decoded is! List) return const [];
  return decoded
      .whereType<Map>()
      .map((e) {
        final m = e.cast<String, Object?>();
        final text = m['odpt:trainInformationText'];
        return TrainInfo(
          _shortId(m['odpt:railway']),
          text is Map ? '${text['ja'] ?? ''}' : '$text',
          '${m['dc:date'] ?? ''}',
          _shortId(m['odpt:operator']),
        );
      })
      .where((t) => t.textJa.isNotEmpty)
      .toList();
}

List<LiveTrain> parseOdptTrains(Object? decoded) {
  if (decoded is! List) return const [];
  return decoded.whereType<Map>().map((e) {
    final m = e.cast<String, Object?>();
    return LiveTrain(
      operator: _shortId(m['odpt:operator']),
      railway: _shortId(m['odpt:railway']),
      fromStation: _shortId(m['odpt:fromStation']),
      toStation: _shortId(m['odpt:toStation']),
      delaySeconds: m['odpt:delay'] is num && (m['odpt:delay'] as num).isFinite
          ? (m['odpt:delay'] as num).round()
          : 0,
      date: '${m['dc:date'] ?? ''}',
    );
  }).toList();
}

List<StationPlace> parseOdptStations(Object? decoded) {
  if (decoded is! List) return const [];
  final out = <StationPlace>[];
  for (final e in decoded.whereType<Map>()) {
    final m = e.cast<String, Object?>();
    final lat = m['geo:lat'] is num ? (m['geo:lat'] as num).toDouble() : null;
    final lon = m['geo:long'] is num ? (m['geo:long'] as num).toDouble() : null;
    if (lat == null || lon == null || !lat.isFinite || !lon.isFinite) {
      continue;
    }
    final title = m['odpt:stationTitle'];
    final name = title is Map
        ? '${title['ja'] ?? title['en'] ?? m['dc:title'] ?? ''}'
        : '${m['dc:title'] ?? ''}';
    out.add(StationPlace(name: name, lat: lat, lon: lon, kind: 'station'));
  }
  return out;
}

class OdptLiveService {
  static String _base(String? consumerKey) =>
      (consumerKey == null || consumerKey.isEmpty)
      ? 'https://api-public.odpt.org/api/v4'
      : 'https://api.odpt.org/api/v4';

  static Uri _uri(
    String path,
    String? consumerKey, [
    Map<String, String>? params,
  ]) {
    final query = <String, String>{
      ...?params,
      if (consumerKey != null && consumerKey.isNotEmpty)
        'acl:consumerKey': consumerKey,
    };
    return Uri.parse('${_base(consumerKey)}/$path')
        .replace(queryParameters: query.isEmpty ? null : query);
  }

  static Future<Object?> _get(Uri uri) async {
    http.Response res;
    try {
      res = await http
          .get(
            uri,
            headers: {'User-Agent': 'MyLifeOS/0.1 (com.viduranga.mylifeos)'},
          )
          .timeout(const Duration(seconds: 25));
    } on TimeoutException {
      throw IntegrationException(
        'ODPT timed out. Check your connection and tap Retry.',
      );
    } catch (_) {
      throw IntegrationException(
        'Network error (offline?). Check your connection and tap Retry.',
      );
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw IntegrationException(
        'ODPT key rejected (${res.statusCode}). Check your key in Settings.',
        statusCode: res.statusCode,
      );
    }
    if (res.statusCode != 200) {
      throw IntegrationException(
        'ODPT error ${res.statusCode}',
        statusCode: res.statusCode,
      );
    }
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  /// Hosts: api-public.odpt.org (keyless, Toei), api.odpt.org (free
  /// consumer key: Tokyo Metro/Toei/others), api-challenge.odpt.org
  /// (separate challenge token, e.g. JR East).
  static Future<List<TrainInfo>> trainInfo(
    String? consumerKey, {
    String? challengeKey,
  }) async {
    final main = parseOdptTrainInfoList(
      await _get(_uri('odpt:TrainInformation', consumerKey)),
    );
    if (challengeKey == null || challengeKey.isEmpty) return main;
    try {
      final challenge = parseOdptTrainInfoList(
        await _get(
          Uri.parse(
            'https://api-challenge.odpt.org/api/v4/odpt:TrainInformation',
          ).replace(queryParameters: {'acl:consumerKey': challengeKey}),
        ),
      );
      final seen = main.map((t) => '${t.operator}/${t.railway}').toSet();
      return [
        ...main,
        ...challenge.where((t) => !seen.contains('${t.operator}/${t.railway}')),
      ];
    } on IntegrationException {
      return main;
    }
  }

  static Future<List<LiveTrain>> trains(String? consumerKey) async =>
      parseOdptTrains(await _get(_uri('odpt:Train', consumerKey)));

  static Future<List<StationPlace>> stations(String? consumerKey) async =>
      parseOdptStations(
        await _get(
          _uri(
            'odpt:Station',
            consumerKey,
            (consumerKey == null || consumerKey.isEmpty)
                ? {'odpt:operator': 'odpt.Operator:Toei'}
                : null,
          ),
        ),
      );
}

/// Nearby stations/bus stops from OpenStreetMap via Overpass (keyless).
/// User-triggered only, cached by caller, identifying User-Agent.
class NearbyService {
  static const _endpoints = [
    'https://overpass-api.de/api/interpreter',
    'https://overpass.kumi.systems/api/interpreter',
  ];

  static String buildQuery(double lat, double lon, int radiusMeters) =>
      '[out:json][timeout:25];('
      'node["railway"="station"](around:$radiusMeters,$lat,$lon);'
      'node["railway"="tram_stop"](around:$radiusMeters,$lat,$lon);'
      'node["highway"="bus_stop"](around:$radiusMeters,$lat,$lon);'
      ');out body 60;';

  static List<StationPlace> parseOverpass(
    Map<String, Object?> json,
    double lat,
    double lon,
  ) {
    final elements = json['elements'] is List
        ? json['elements'] as List
        : const [];
    final out = <StationPlace>[];
    for (final e in elements.whereType<Map>()) {
      final m = e.cast<String, Object?>();
      final elat = m['lat'] is num ? (m['lat'] as num).toDouble() : null;
      final elon = m['lon'] is num ? (m['lon'] as num).toDouble() : null;
      if (elat == null || elon == null || !elat.isFinite || !elon.isFinite) {
        continue;
      }
      final tags = (m['tags'] is Map ? m['tags'] as Map : const {})
          .cast<String, Object?>();
      final kind = tags['railway'] == 'station'
          ? 'station'
          : tags['railway'] == 'tram_stop'
          ? 'tram_stop'
          : 'bus_stop';
      out.add(
        StationPlace(
          name: '${tags['name'] ?? tags['name:en'] ?? kind}',
          lat: elat,
          lon: elon,
          kind: kind,
          distanceMeters: haversineMeters(lat, lon, elat, elon),
        ),
      );
    }
    out.sort(
      (a, b) => (a.distanceMeters ?? 0).compareTo(b.distanceMeters ?? 0),
    );
    return out;
  }

  static Future<List<StationPlace>> nearby(
    double lat,
    double lon, {
    int radiusMeters = 1200,
  }) async {
    IntegrationException? last;
    for (final endpoint in _endpoints) {
      try {
        final res = await http
            .post(
              Uri.parse(endpoint),
              headers: {
                'User-Agent': 'MyLifeOS/0.1 (com.viduranga.mylifeos)',
                'Content-Type': 'application/x-www-form-urlencoded',
              },
              body: {'data': buildQuery(lat, lon, radiusMeters)},
            )
            .timeout(const Duration(seconds: 35));
        if (res.statusCode != 200) {
          last = IntegrationException(
            'Overpass error ${res.statusCode} (server busy විය හැක)',
          );
          continue;
        }
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map) {
          return parseOverpass(decoded.cast<String, Object?>(), lat, lon);
        }
      } on TimeoutException {
        last = IntegrationException(
          'Overpass timeout / සේවාදායකය කාර්යබහුලයි.',
        );
      } catch (_) {
        last = IntegrationException('Overpass network error.');
      }
    }
    throw last ?? IntegrationException('Nearby search failed.');
  }

  /// Nominatim place search — explicit submit only (≤1 req/s policy),
  /// no autocomplete. Caller caches results.
  static Future<List<StationPlace>> searchPlace(String query) async {
    http.Response res;
    try {
      res = await http
          .get(
            Uri.https('nominatim.openstreetmap.org', '/search', {
              'q': query,
              'format': 'jsonv2',
              'limit': '8',
            }),
            headers: {'User-Agent': 'MyLifeOS/0.1 (com.viduranga.mylifeos)'},
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw IntegrationException('Search network error / සෙවීම අසාර්ථකයි.');
    }
    if (res.statusCode != 200) {
      throw IntegrationException('Nominatim error ${res.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! List) return const [];
    return decoded.whereType<Map>().map((e) {
      final m = e.cast<String, Object?>();
      final lat = double.tryParse('${m['lat']}');
      final lon = double.tryParse('${m['lon']}');
      return StationPlace(
        name: '${m['display_name'] ?? ''}',
        lat: (lat != null && lat.isFinite) ? lat : 0,
        lon: (lon != null && lon.isFinite) ? lon : 0,
        kind: 'place',
      );
    }).toList();
  }
}

double haversineMeters(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  final dLat = (lat2 - lat1) * math.pi / 180;
  final dLon = (lon2 - lon1) * math.pi / 180;
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180) *
          math.cos(lat2 * math.pi / 180) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  if (!a.isFinite) return 0;
  // Floating-point a can exceed 1 near antipodes; asin(>1) is NaN.
  return 2 * r * math.asin(math.sqrt(a.clamp(0.0, 1.0)));
}
