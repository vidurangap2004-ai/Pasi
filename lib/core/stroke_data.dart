import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'integrations.dart' show IntegrationException;

/// KanjiVG stroke-order data (CC BY-SA 3.0, http://kanjivg.tagaini.net).
/// Starter kanji + kana are bundled as an asset for offline practice;
/// any other character can be fetched once online and cached on-device.
/// Coordinates are in KanjiVG's 109x109 viewBox.
class StrokeChar {
  const StrokeChar(this.char, this.strokePaths, this.numbers);
  final String char;
  final List<String> strokePaths;
  final List<Offset> numbers;
  int get strokeCount => strokePaths.length;
  List<List<Offset>> get polylines =>
      strokePaths.map(parseSvgPath).toList(growable: false);
}

List<Offset> _parseNumbers(Object? raw) => [
  if (raw is List)
    for (final e in raw)
      if (e is List && e.length >= 2 && e[0] is num && e[1] is num)
        Offset((e[0] as num).toDouble(), (e[1] as num).toDouble()),
];

class StrokeData {
  static Map<String, StrokeChar>? _bundled;

  static Future<Map<String, StrokeChar>> bundled() async {
    if (_bundled != null) return _bundled!;
    final raw = await rootBundle.loadString('assets/kanjivg_strokes.json');
    final doc = (jsonDecode(raw) as Map).cast<String, Object?>();
    final chars = (doc['characters'] as Map).cast<String, Object?>();
    _bundled = chars.map((char, v) {
      final m = (v as Map).cast<String, Object?>();
      return MapEntry(
        char,
        StrokeChar(
          char,
          ((m['strokes'] as List?) ?? const []).map((e) => '$e').toList(),
          _parseNumbers(m['numbers']),
        ),
      );
    });
    return _bundled!;
  }

  /// Bundled first, then on-device cache, then one online KanjiVG fetch.
  static Future<StrokeChar> load(String char) async {
    if (char.isEmpty) {
      throw IntegrationException('No character to load.');
    }
    final all = await bundled();
    final hit = all[char];
    if (hit != null) return hit;
    final dir = await getApplicationDocumentsDirectory();
    final cacheFile = File(
      '${dir.path}/kanjivg_${char.codeUnitAt(0).toRadixString(16)}.json',
    );
    if (await cacheFile.exists()) {
      try {
        final m = (jsonDecode(await cacheFile.readAsString()) as Map)
            .cast<String, Object?>();
        return StrokeChar(
          char,
          ((m['strokes'] as List?) ?? const []).map((e) => '$e').toList(),
          _parseNumbers(m['numbers']),
        );
      } catch (_) {
        // fall through to online fetch
      }
    }
    final cp = char.runes.first.toRadixString(16).padLeft(5, '0');
    http.Response res;
    try {
      res = await http
          .get(
            Uri.parse(
              'https://raw.githubusercontent.com/KanjiVG/kanjivg/master/kanji/$cp.svg',
            ),
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw IntegrationException(
        'Stroke data ලබාගත නොහැක (offline විය හැක). Bundled අකුරු offline වැඩ කරයි.',
      );
    }
    if (res.statusCode != 200) {
      throw IntegrationException(
        '“$char” සඳහා KanjiVG stroke data නැත (${res.statusCode}).',
      );
    }
    final parsed = parseKanjiVgSvg(res.body, cp);
    final result = StrokeChar(char, parsed.$1, parsed.$2);
    try {
      await cacheFile.writeAsString(
        jsonEncode({
          'strokes': result.strokePaths,
          'numbers': result.numbers.map((o) => [o.dx, o.dy]).toList(),
        }),
      );
    } catch (_) {}
    return result;
  }
}

/// Extracts ordered stroke paths + stroke-number positions from KanjiVG SVG.
(List<String>, List<Offset>) parseKanjiVgSvg(String svg, String codepoint) {
  final pathRe = RegExp(
    '<path[^>]*id="kvg:$codepoint-s(\\d+)"[^>]*d="([^"]+)"',
  );
  // tryParse: network SVG with a huge stroke number / malformed
  // coordinate ("1.2.3" matches [\d.]+) must skip, not throw.
  final found = <(int, String)>[
    for (final m in pathRe.allMatches(svg))
      if (int.tryParse(m.group(1)!) != null)
        (int.parse(m.group(1)!), m.group(2)!),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  final numRe = RegExp(
    r'<text transform="matrix\(1 0 0 1 ([\d.]+) ([\d.]+)\)">(\d+)</text>',
  );
  final nums = <(int, Offset)>[
    for (final m in numRe.allMatches(svg))
      if (int.tryParse(m.group(3)!) != null &&
          double.tryParse(m.group(1)!) != null &&
          double.tryParse(m.group(2)!) != null)
        (
          int.parse(m.group(3)!),
          Offset(double.parse(m.group(1)!), double.parse(m.group(2)!)),
        ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return (found.map((e) => e.$2).toList(), nums.map((e) => e.$2).toList());
}

class _TruncatedPath implements Exception {
  const _TruncatedPath();
}

/// Parses an SVG path (KanjiVG subset: M/m L/l H/h V/v C/c S/s Q/q T/t Z/z)
/// into a sampled polyline. Curves are sampled so animation and scoring
/// can work with plain points.
List<Offset> parseSvgPath(String d, {int curveSteps = 24}) {
  if (curveSteps < 1) curveSteps = 1; // 0 divided into Infinity points
  final tokens = RegExp(
    r'[MmLlHhVvCcSsQqTtZz]|[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?',
  ).allMatches(d).map((m) => m.group(0)!).toList();
  final points = <Offset>[];
  var i = 0;
  var cmd = '';
  var current = Offset.zero;
  var start = Offset.zero;
  Offset? prevCubicControl;
  Offset? prevQuadControl;

  bool isCmd(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
  // Truncated path (e.g. "M 10") used to RangeError on tokens[i++];
  // a missing/non-finite coordinate ends parsing with what we have.
  double num() {
    if (i >= tokens.length || isCmd(tokens[i])) {
      throw const _TruncatedPath();
    }
    final v = double.tryParse(tokens[i++]);
    if (v == null || !v.isFinite) throw const _TruncatedPath();
    return v;
  }

  Offset point(bool relative) {
    final p = Offset(num(), num());
    return relative ? current + p : p;
  }

  void addCubic(Offset c1, Offset c2, Offset end) {
    final p0 = current;
    for (var s = 1; s <= curveSteps; s++) {
      final t = s / curveSteps;
      final mt = 1 - t;
      points.add(
        Offset(
          mt * mt * mt * p0.dx +
              3 * mt * mt * t * c1.dx +
              3 * mt * t * t * c2.dx +
              t * t * t * end.dx,
          mt * mt * mt * p0.dy +
              3 * mt * mt * t * c1.dy +
              3 * mt * t * t * c2.dy +
              t * t * t * end.dy,
        ),
      );
    }
    prevCubicControl = c2;
    prevQuadControl = null;
    current = end;
  }

  void addQuad(Offset c, Offset end) {
    final p0 = current;
    for (var s = 1; s <= curveSteps; s++) {
      final t = s / curveSteps;
      final mt = 1 - t;
      points.add(
        Offset(
          mt * mt * p0.dx + 2 * mt * t * c.dx + t * t * end.dx,
          mt * mt * p0.dy + 2 * mt * t * c.dy + t * t * end.dy,
        ),
      );
    }
    prevQuadControl = c;
    prevCubicControl = null;
    current = end;
  }

  try {
    while (i < tokens.length) {
      if (isCmd(tokens[i])) {
        cmd = tokens[i++];
        if (cmd == 'Z' || cmd == 'z') {
          current = start;
          points.add(current);
          continue;
        }
      }
      if (cmd.isEmpty) break;
      final rel = cmd == cmd.toLowerCase();
      switch (cmd.toUpperCase()) {
        case 'M':
          current = point(rel);
          start = current;
          points.add(current);
          prevCubicControl = prevQuadControl = null;
          // Subsequent coordinate pairs are implicit lineto.
          cmd = rel ? 'l' : 'L';
        case 'L':
          current = point(rel);
          points.add(current);
          prevCubicControl = prevQuadControl = null;
        case 'H':
          final x = num();
          current = Offset(rel ? current.dx + x : x, current.dy);
          points.add(current);
          prevCubicControl = prevQuadControl = null;
        case 'V':
          final y = num();
          current = Offset(current.dx, rel ? current.dy + y : y);
          points.add(current);
          prevCubicControl = prevQuadControl = null;
        case 'C':
          final c1 = point(rel);
          final c2 = point(rel);
          final end = point(rel);
          addCubic(c1, c2, end);
        case 'S':
          final reflected = prevCubicControl == null
              ? current
              : current * 2 - prevCubicControl!;
          final c2 = point(rel);
          final end = point(rel);
          addCubic(reflected, c2, end);
        case 'Q':
          final c = point(rel);
          final end = point(rel);
          addQuad(c, end);
        case 'T':
          final reflected = prevQuadControl == null
              ? current
              : current * 2 - prevQuadControl!;
          final end = point(rel);
          addQuad(reflected, end);
        default:
          i = tokens.length;
      }
    }
  } on _TruncatedPath {
    // Keep the points parsed so far.
  }
  return points;
}

/// Approximate practice scoring in 109x109 space: stroke count, per-stroke
/// start/end proximity, direction and centroid. Deliberately forgiving —
/// it is guidance, not handwriting recognition.
class StrokeScore {
  const StrokeScore(this.score, this.feedback);
  final int score; // 0..100
  final List<String> feedback;
}

StrokeScore scoreStrokes(
  List<List<Offset>> expected,
  List<List<Offset>> drawn,
) {
  final feedback = <String>[];
  if (drawn.isEmpty) {
    return const StrokeScore(0, [
      'මුලින්ම අකුර අඳින්න / Draw the character first.',
    ]);
  }
  if (drawn.length != expected.length) {
    feedback.add(
      'ඉරි ගණන: ඔබ ${drawn.length} ක්, නිවැරදි ${expected.length} ක්. '
      '(Stroke count: yours ${drawn.length}, correct ${expected.length}.)',
    );
  }
  final n = math.min(expected.length, drawn.length);
  var total = 0.0;
  for (var s = 0; s < n; s++) {
    final e = expected[s];
    final u = drawn[s];
    if (e.length < 2 || u.length < 2) continue;
    double prox(Offset a, Offset b) {
      final d = (a - b).distance;
      return d.isFinite ? math.max(0, 1 - d / 45) : 0;
    }

    final startScore = prox(e.first, u.first);
    final endScore = prox(e.last, u.last);
    final eDir = e.last - e.first;
    final uDir = u.last - u.first;
    final denom = eDir.distance * uDir.distance;
    final dirScore = (denom == 0 || !denom.isFinite)
        ? 0.5
        : ((eDir.dx * uDir.dx + eDir.dy * uDir.dy) / denom + 1) / 2;
    Offset centroid(List<Offset> pts) =>
        pts.reduce((a, b) => a + b) / pts.length.toDouble();
    final centroidScore = prox(centroid(e), centroid(u));
    final strokeScore =
        startScore * 0.3 +
        endScore * 0.3 +
        dirScore * 0.2 +
        centroidScore * 0.2;
    total += strokeScore;
    if (strokeScore < 0.45) {
      feedback.add(
        'ඉර ${s + 1}: ආරම්භය/දිශාව නැවත බලන්න. (Stroke ${s + 1}: check start point and direction.)',
      );
    }
  }
  final countPenalty =
      (drawn.length - expected.length).abs() / math.max(1, expected.length);
  final raw = n == 0 ? 0.0 : total / n;
  final rawScore = raw * (1 - math.min(0.5, countPenalty)) * 100;
  final score = rawScore.isFinite ? rawScore.round() : 0;
  if (feedback.isEmpty) {
    feedback.add(
      score >= 75
          ? 'හොඳයි! ඉරි පිළිවෙළ නිවැරදියි. (Great — stroke order looks right.)'
          : 'තවත් පුහුණු වන්න. (Keep practicing.)',
    );
  }
  return StrokeScore(score.clamp(0, 100), feedback);
}
