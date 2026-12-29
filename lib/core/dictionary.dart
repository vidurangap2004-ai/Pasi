import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'integrations.dart' show IntegrationException;

/// Dictionary: JMdict offline pack (CC BY-SA 4.0, via jmdict-simplified),
/// Jisho/KanjiAPI online lookup with cache, Tatoeba example sentences
/// (CC BY 2.0 FR per sentence). Sinhala meanings come from the bundled
/// starter dataset, user edits, or clearly-labelled AI translation.
class DictEntry {
  const DictEntry({
    required this.id,
    required this.kanjiForms,
    required this.kanaForms,
    required this.romaji,
    required this.pos,
    required this.glossesEn,
    required this.common,
    this.sinhala,
    this.source = 'jmdict',
  });
  final String id;
  final List<String> kanjiForms;
  final List<String> kanaForms;
  final String romaji;
  final List<String> pos;
  final List<String> glossesEn;
  final bool common;
  final String? sinhala;
  final String source;

  String get headword =>
      kanjiForms.isNotEmpty ? kanjiForms.first : kanaForms.firstOrNull ?? '';
  String get reading => kanaForms.firstOrNull ?? '';

  DictEntry copyWith({String? sinhala}) => DictEntry(
    id: id,
    kanjiForms: kanjiForms,
    kanaForms: kanaForms,
    romaji: romaji,
    pos: pos,
    glossesEn: glossesEn,
    common: common,
    sinhala: sinhala ?? this.sinhala,
    source: source,
  );

  Map<String, Object?> toRow() => {
    'id': id,
    'kanji_forms': kanjiForms.join(' '),
    'kana_forms': kanaForms.join(' '),
    'romaji': romaji,
    'pos': pos.join(', '),
    'glosses_en': glossesEn.join('; '),
    'common': common ? 1 : 0,
    'source': source,
  };

  static DictEntry fromRow(Map<String, Object?> r) => DictEntry(
    id: '${r['id']}',
    kanjiForms: '${r['kanji_forms'] ?? ''}'
        .split(' ')
        .where((e) => e.isNotEmpty)
        .toList(),
    kanaForms: '${r['kana_forms'] ?? ''}'
        .split(' ')
        .where((e) => e.isNotEmpty)
        .toList(),
    romaji: '${r['romaji'] ?? ''}',
    pos: '${r['pos'] ?? ''}'.split(', ').where((e) => e.isNotEmpty).toList(),
    glossesEn: '${r['glosses_en'] ?? ''}'
        .split('; ')
        .where((e) => e.isNotEmpty)
        .toList(),
    common: r['common'] == 1,
    sinhala: r['sinhala'] is String ? r['sinhala'] as String : null,
    source: '${r['source'] ?? 'jmdict'}',
  );
}

/// Parses one jmdict-simplified word object. Malformed sub-entries are
/// skipped instead of throwing, so one bad word cannot abort a whole
/// pack index. Duplicate forms/POS/glosses are de-duplicated in order.
DictEntry? parseJmdictWord(Map<String, Object?> w) {
  List<Map> maps(Object? v) =>
      (v is List ? v : const []).whereType<Map>().toList();
  List<String> texts(Object? v) {
    final seen = <String>{};
    return [
      for (final e in maps(v))
        if ('${e['text'] ?? ''}'.trim().isNotEmpty &&
            seen.add('${e['text']}'.trim()))
          '${e['text']}'.trim(),
    ];
  }

  final kanji = texts(w['kanji']);
  final kana = texts(w['kana']);
  if (kanji.isEmpty && kana.isEmpty) return null;
  final common = [
    ...maps(w['kanji']),
    ...maps(w['kana']),
  ].any((e) => e['common'] == true);
  final pos = <String>{};
  final glosses = <String>[];
  final seenGloss = <String>{};
  for (final sense in maps(w['sense'])) {
    pos.addAll(
      (sense['partOfSpeech'] is List ? sense['partOfSpeech'] as List : const [])
          .map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty),
    );
    for (final gloss in maps(sense['gloss'])) {
      final text = '${gloss['text'] ?? ''}'.trim();
      if (gloss['lang'] == 'eng' && text.isNotEmpty && seenGloss.add(text)) {
        glosses.add(text);
      }
    }
  }
  return DictEntry(
    id: '${w['id'] ?? ''}',
    kanjiForms: kanji,
    kanaForms: kana,
    romaji: kana.isEmpty ? '' : kanaToRomaji(kana.first),
    pos: pos.toList(),
    glossesEn: glosses,
    common: common,
  );
}

// ---------------------------------------------------------- pack options

/// One downloadable JMdict pack. Word counts/sizes are honest
/// approximations of recent jmdict-simplified releases (common
/// ~22.6k words / ~1.5 MB zip; full ~219k words / ~11 MB zip, checked
/// 2026-12); both grow slowly with each weekly release, so the UI
/// must label them "approx".
class DictPackOption {
  const DictPackOption({
    required this.commonOnly,
    required this.label,
    required this.approxWords,
    required this.approxDownloadMb,
  });
  final bool commonOnly;
  final String label;
  final int approxWords;
  final double approxDownloadMb;

  String get approxLabel =>
      '~${(approxWords / 1000).round()}k words · '
      '~${approxDownloadMb.toStringAsFixed(approxDownloadMb < 2 ? 1 : 0)} MB '
      'download (approx)';
}

const dictPackOptions = <DictPackOption>[
  DictPackOption(
    commonOnly: true,
    label: 'Common pack',
    approxWords: 22000,
    approxDownloadMb: 1.5,
  ),
  DictPackOption(
    commonOnly: false,
    label: 'Full pack',
    approxWords: 219000,
    approxDownloadMb: 11,
  ),
];

/// Picks the right jmdict-simplified release asset name, or null.
/// The full pack must not accidentally match the common or
/// with-examples assets, which share the `jmdict-eng-` prefix area.
String? pickJmdictAssetName(
  Iterable<String> names, {
  required bool commonOnly,
}) {
  for (final name in names) {
    if (!name.endsWith('.json.zip')) continue;
    if (commonOnly) {
      if (name.startsWith('jmdict-eng-common-')) return name;
    } else if (name.startsWith('jmdict-eng-') &&
        !name.contains('common') &&
        !name.contains('examples')) {
      return name;
    }
  }
  return null;
}

/// "~1.5 MB" / "~11 MB" / "840 KB" for a downloaded byte count.
String formatApproxBytes(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  final mb = bytes / (1024 * 1024);
  return '~${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB';
}

// ------------------------------------------------- query / merge / rank

/// Normalizes a search query: trims, katakana -> hiragana (so ミズ
/// finds みず/水), Latin lowercased (romaji/English are stored lower).
String normalizeDictQuery(String q) {
  final buf = StringBuffer();
  for (final rune in q.trim().toLowerCase().runes) {
    // Katakana block ァ-ヶ maps to hiragana by -0x60.
    buf.writeCharCode(rune >= 0x30A1 && rune <= 0x30F6 ? rune - 0x60 : rune);
  }
  return buf.toString();
}

/// True for CJK kanji (incl. extension A and the iteration mark 々),
/// false for kana/Latin/punctuation.
bool isKanjiChar(String c) {
  if (c.isEmpty) return false;
  final r = c.runes.first;
  return (r >= 0x4E00 && r <= 0x9FFF) ||
      (r >= 0x3400 && r <= 0x4DBF) ||
      r == 0x3005;
}

/// Distinct kanji characters of [word], in order (for writing practice).
List<String> kanjiCharsOf(String word) {
  final seen = <String>{};
  return [
    for (final c in word.runes.map(String.fromCharCode))
      if (isKanjiChar(c) && seen.add(c)) c,
  ];
}

/// A bundled study-vocab word carrying a Sinhala meaning.
typedef StarterWord = ({String word, String reading, String si});

/// Sinhala meaning for [e] from bundled study vocab, or null.
///
/// Matching is deliberately strict: the written form must match AND
/// the reading must be compatible. A reading-only match is never used,
/// because homophones (e.g. 橋/箸 both はし) would show the wrong
/// Sinhala meaning.
String? sinhalaForEntry(DictEntry e, Iterable<StarterWord> starter) {
  for (final v in starter) {
    if (v.si.trim().isEmpty) continue;
    final wordMatches =
        e.kanjiForms.contains(v.word) || e.kanaForms.contains(v.word);
    if (!wordMatches) continue;
    final readingOk =
        e.kanaForms.isEmpty ||
        v.reading.isEmpty ||
        e.kanaForms.contains(v.reading) ||
        // Kana-only starter word whose word IS the reading.
        v.word == v.reading;
    if (readingOk) return v.si;
  }
  return null;
}

/// Fills in Sinhala meanings from bundled study vocab where an entry
/// has none. An existing (user-saved) Sinhala meaning always wins.
List<DictEntry> mergeSinhala(
  List<DictEntry> entries,
  Iterable<StarterWord> starter,
) {
  final list = starter.toList();
  return [
    for (final e in entries)
      if (e.sinhala != null && e.sinhala!.trim().isNotEmpty)
        e
      else
        e.copyWith(sinhala: sinhalaForEntry(e, list)),
  ];
}

/// Lower is better. Exact Japanese form beats exact romaji/English/
/// Sinhala, which beats prefix, which beats substring.
int dictMatchScore(DictEntry e, String rawQuery) {
  final q = normalizeDictQuery(rawQuery);
  if (q.isEmpty) return 6;
  final forms = [...e.kanjiForms, ...e.kanaForms];
  if (forms.contains(q)) return 0;
  final glosses = e.glossesEn.map((g) => g.toLowerCase()).toList();
  if (e.romaji.toLowerCase() == q ||
      glosses.contains(q) ||
      (e.sinhala ?? '').trim() == rawQuery.trim()) {
    return 1;
  }
  if (forms.any((f) => f.startsWith(q)) ||
      e.romaji.toLowerCase().startsWith(q)) {
    return 2;
  }
  if (glosses.any((g) => g.startsWith(q)) ||
      (e.sinhala ?? '').startsWith(rawQuery.trim())) {
    return 3;
  }
  if (forms.any((f) => f.contains(q)) || e.romaji.toLowerCase().contains(q)) {
    return 4;
  }
  if (glosses.any((g) => g.contains(q)) ||
      (e.sinhala ?? '').contains(rawQuery.trim())) {
    return 5;
  }
  return 6;
}

/// De-duplicates by headword+reading (keeping the richer entry: one
/// with Sinhala, then more glosses, then common) and sorts by
/// [dictMatchScore], common words first within a score.
List<DictEntry> rankDictResults(List<DictEntry> entries, String query) {
  final byKey = <String, DictEntry>{};
  int richness(DictEntry e) =>
      (e.sinhala != null && e.sinhala!.trim().isNotEmpty ? 100 : 0) +
      e.glossesEn.length * 2 +
      (e.common ? 1 : 0);
  for (final e in entries) {
    final key = '${e.headword}|${e.reading}';
    final old = byKey[key];
    if (old == null || richness(e) > richness(old)) byKey[key] = e;
  }
  final out = byKey.values.toList()
    ..sort((a, b) {
      final s = dictMatchScore(a, query).compareTo(dictMatchScore(b, query));
      if (s != 0) return s;
      if (a.common != b.common) return a.common ? -1 : 1;
      return a.headword.length.compareTo(b.headword.length);
    });
  return out;
}

const _romajiMap = {
  'あ': 'a',
  'い': 'i',
  'う': 'u',
  'え': 'e',
  'お': 'o',
  'か': 'ka',
  'き': 'ki',
  'く': 'ku',
  'け': 'ke',
  'こ': 'ko',
  'さ': 'sa',
  'し': 'shi',
  'す': 'su',
  'せ': 'se',
  'そ': 'so',
  'た': 'ta',
  'ち': 'chi',
  'つ': 'tsu',
  'て': 'te',
  'と': 'to',
  'な': 'na',
  'に': 'ni',
  'ぬ': 'nu',
  'ね': 'ne',
  'の': 'no',
  'は': 'ha',
  'ひ': 'hi',
  'ふ': 'fu',
  'へ': 'he',
  'ほ': 'ho',
  'ま': 'ma',
  'み': 'mi',
  'む': 'mu',
  'め': 'me',
  'も': 'mo',
  'や': 'ya',
  'ゆ': 'yu',
  'よ': 'yo',
  'ら': 'ra',
  'り': 'ri',
  'る': 'ru',
  'れ': 're',
  'ろ': 'ro',
  'わ': 'wa',
  'を': 'wo',
  'ん': 'n',
  'が': 'ga',
  'ぎ': 'gi',
  'ぐ': 'gu',
  'げ': 'ge',
  'ご': 'go',
  'ざ': 'za',
  'じ': 'ji',
  'ず': 'zu',
  'ぜ': 'ze',
  'ぞ': 'zo',
  'だ': 'da',
  'ぢ': 'ji',
  'づ': 'zu',
  'で': 'de',
  'ど': 'do',
  'ば': 'ba',
  'び': 'bi',
  'ぶ': 'bu',
  'べ': 'be',
  'ぼ': 'bo',
  'ぱ': 'pa',
  'ぴ': 'pi',
  'ぷ': 'pu',
  'ぺ': 'pe',
  'ぽ': 'po',
  'ぁ': 'a',
  'ぃ': 'i',
  'ぅ': 'u',
  'ぇ': 'e',
  'ぉ': 'o',
  'ゃ': 'ya',
  'ゅ': 'yu',
  'ょ': 'yo',
  'ゎ': 'wa',
  'ア': 'a',
  'イ': 'i',
  'ウ': 'u',
  'エ': 'e',
  'オ': 'o',
  'カ': 'ka',
  'キ': 'ki',
  'ク': 'ku',
  'ケ': 'ke',
  'コ': 'ko',
  'サ': 'sa',
  'シ': 'shi',
  'ス': 'su',
  'セ': 'se',
  'ソ': 'so',
  'タ': 'ta',
  'チ': 'chi',
  'ツ': 'tsu',
  'テ': 'te',
  'ト': 'to',
  'ナ': 'na',
  'ニ': 'ni',
  'ヌ': 'nu',
  'ネ': 'ne',
  'ノ': 'no',
  'ハ': 'ha',
  'ヒ': 'hi',
  'フ': 'fu',
  'ヘ': 'he',
  'ホ': 'ho',
  'マ': 'ma',
  'ミ': 'mi',
  'ム': 'mu',
  'メ': 'me',
  'モ': 'mo',
  'ヤ': 'ya',
  'ユ': 'yu',
  'ヨ': 'yo',
  'ラ': 'ra',
  'リ': 'ri',
  'ル': 'ru',
  'レ': 're',
  'ロ': 'ro',
  'ワ': 'wa',
  'ヲ': 'wo',
  'ン': 'n',
  'ガ': 'ga',
  'ギ': 'gi',
  'グ': 'gu',
  'ゲ': 'ge',
  'ゴ': 'go',
  'ザ': 'za',
  'ジ': 'ji',
  'ズ': 'zu',
  'ゼ': 'ze',
  'ゾ': 'zo',
  'ダ': 'da',
  'ヂ': 'ji',
  'ヅ': 'zu',
  'デ': 'de',
  'ド': 'do',
  'バ': 'ba',
  'ビ': 'bi',
  'ブ': 'bu',
  'ベ': 'be',
  'ボ': 'bo',
  'パ': 'pa',
  'ピ': 'pi',
  'プ': 'pu',
  'ペ': 'pe',
  'ポ': 'po',
  'ァ': 'a',
  'ィ': 'i',
  'ゥ': 'u',
  'ェ': 'e',
  'ォ': 'o',
  'ャ': 'ya',
  'ュ': 'yu',
  'ョ': 'yo',
  'ヮ': 'wa',
};

/// Hepburn-ish kana -> romaji (digraphs, sokuon, long-vowel mark).
String kanaToRomaji(String kana) {
  final chars = kana.runes.map(String.fromCharCode).toList();
  final out = StringBuffer();
  var i = 0;
  while (i < chars.length) {
    final c = chars[i];
    if (c == 'っ' || c == 'ッ') {
      // Double the next consonant.
      final next = i + 1 < chars.length ? (_romajiMap[chars[i + 1]] ?? '') : '';
      if (next.isNotEmpty && !'aiueo'.contains(next[0])) {
        out.write(next.startsWith('ch') ? 't' : next[0]);
      }
      i++;
      continue;
    }
    if (c == 'ー') {
      final s = out.toString();
      if (s.isNotEmpty && 'aiueo'.contains(s[s.length - 1])) {
        out.write(s[s.length - 1]);
      }
      i++;
      continue;
    }
    // Digraph: base + small ya/yu/yo
    if (i + 1 < chars.length && 'ゃゅょャュョ'.contains(chars[i + 1])) {
      final base = _romajiMap[c] ?? '';
      final small = _romajiMap[chars[i + 1]] ?? '';
      const digraphSpecial = {
        'し': 'sh',
        'ち': 'ch',
        'じ': 'j',
        'ぢ': 'j',
        'シ': 'sh',
        'チ': 'ch',
        'ジ': 'j',
        'ヂ': 'j',
      };
      if (small.length == 2 && digraphSpecial.containsKey(c)) {
        out.write(digraphSpecial[c]);
        out.write(small.substring(1));
        i += 2;
        continue;
      }
      if (base.endsWith('i') && small.length == 2) {
        out.write(base.substring(0, base.length - 1));
        out.write(small);
        i += 2;
        continue;
      }
    }
    out.write(_romajiMap[c] ?? c);
    i++;
  }
  return out.toString();
}

class DictionaryDb {
  DictionaryDb._(this.db);
  final Database db;
  static DictionaryDb? _instance;

  static Future<DictionaryDb> open() async {
    if (_instance != null) return _instance!;
    final dir = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dir, 'mylife_dictionary.db'),
      version: 1,
      onCreate: (db, v) async {
        final b = db.batch();
        b.execute('''CREATE TABLE entries(id TEXT PRIMARY KEY,
          kanji_forms TEXT, kana_forms TEXT, romaji TEXT, pos TEXT,
          glosses_en TEXT, common INTEGER DEFAULT 0, source TEXT)''');
        b.execute('CREATE INDEX idx_entries_kanji ON entries(kanji_forms)');
        b.execute('CREATE INDEX idx_entries_kana ON entries(kana_forms)');
        b.execute('CREATE INDEX idx_entries_romaji ON entries(romaji)');
        b.execute('''CREATE TABLE user_words(word_key TEXT PRIMARY KEY,
          sinhala TEXT, favorite INTEGER DEFAULT 0, updated_at TEXT)''');
        b.execute('''CREATE TABLE history(query TEXT, searched_at TEXT)''');
        b.execute('''CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)''');
        await b.commit(noResult: true);
      },
    );
    return _instance = DictionaryDb._(db);
  }

  Future<int> entryCount() async {
    final r = await db.rawQuery('SELECT COUNT(*) AS c FROM entries');
    return r.isEmpty || r.first['c'] is! num
        ? 0
        : (r.first['c'] as num).round();
  }

  Future<String?> meta(String key) async {
    final r = await db.query('meta', where: 'key = ?', whereArgs: [key]);
    if (r.isEmpty || r.first['value'] == null) return null;
    return '${r.first['value']}';
  }

  Future<void> setMeta(String key, String value) async {
    await db.insert('meta', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Offline search by kanji/kana/romaji/English/Sinhala (user meanings).
  Future<List<DictEntry>> search(String query, {int limit = 50}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    // Escape LIKE wildcards so a literal %/_ in the query can't match all.
    final esc = q
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    final like = '%$esc%';
    final rows = await db.rawQuery(
      '''SELECT e.*, u.sinhala AS sinhala FROM entries e
         LEFT JOIN user_words u ON u.word_key = e.id
         WHERE e.kanji_forms LIKE ? ESCAPE '\\'
            OR e.kana_forms LIKE ? ESCAPE '\\'
            OR e.romaji LIKE ? ESCAPE '\\'
            OR e.glosses_en LIKE ? ESCAPE '\\'
            OR u.sinhala LIKE ? ESCAPE '\\'
         ORDER BY
           CASE WHEN (' ' || e.kanji_forms || ' ') LIKE ? ESCAPE '\\'
                  OR (' ' || e.kana_forms || ' ') LIKE ? ESCAPE '\\'
                  OR e.romaji = ? THEN 0
                WHEN e.kanji_forms LIKE ? ESCAPE '\\'
                  OR e.kana_forms LIKE ? ESCAPE '\\'
                  OR e.romaji LIKE ? ESCAPE '\\' THEN 1
                ELSE 2 END,
           e.common DESC
         LIMIT ?''',
      [
        like, like, like, like, like, //
        '% $esc %', '% $esc %', q.toLowerCase(),
        '$esc%', '$esc%', '$esc%',
        limit,
      ],
    );
    return rows.map(DictEntry.fromRow).toList();
  }

  Future<void> cacheEntries(List<DictEntry> entries) async {
    final b = db.batch();
    for (final e in entries) {
      b.insert(
        'entries',
        e.toRow(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await b.commit(noResult: true);
  }

  Future<void> setSinhala(String wordKey, String sinhala) async {
    await db.insert('user_words', {
      'word_key': wordKey,
      'sinhala': sinhala,
      'updated_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> addHistory(String query) async {
    await db.insert('history', {
      'query': query,
      'searched_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<String>> history({int limit = 20}) async {
    final rows = await db.query(
      'history',
      orderBy: 'searched_at DESC',
      limit: limit,
    );
    return rows.map((r) => '${r['query']}').toList();
  }

  Future<void> deletePack() async {
    await db.delete('entries', where: "source = 'jmdict'");
    await db.delete('meta', where: "key LIKE 'pack_%'");
  }

  /// Downloads a JMdict pack (common or full), unzips, indexes into SQLite.
  /// Progress callback receives 0..1 (download) then indexing counts.
  Future<int> downloadPack({
    required bool commonOnly,
    required void Function(double progress, String stage) onProgress,
  }) async {
    // Resolve latest release asset via GitHub API.
    final relRes = await http
        .get(
          Uri.parse(
            'https://api.github.com/repos/scriptin/jmdict-simplified/releases/latest',
          ),
        )
        .timeout(const Duration(seconds: 30));
    if (relRes.statusCode != 200) {
      throw IntegrationException(
        'Dictionary release ලබාගත නොහැක (${relRes.statusCode})',
      );
    }
    final rel = (jsonDecode(relRes.body) as Map).cast<String, Object?>();
    final assets = (rel['assets'] is List ? rel['assets'] as List : const [])
        .whereType<Map>()
        .map((e) => e.cast<String, Object?>());
    final wantedName = pickJmdictAssetName(
      assets.map((a) => '${a['name']}'),
      commonOnly: commonOnly,
    );
    if (wantedName == null) {
      throw IntegrationException('Dictionary asset not found');
    }
    final asset = assets.firstWhere((a) => '${a['name']}' == wantedName);
    final url = '${asset['browser_download_url']}';
    final total = asset['size'] is num ? (asset['size'] as num).toInt() : 0;

    final client = http.Client();
    try {
      final req = http.Request('GET', Uri.parse(url));
      final streamed = await client.send(req);
      if (streamed.statusCode != 200) {
        throw IntegrationException('Download failed (${streamed.statusCode})');
      }
      final bytes = <int>[];
      await for (final chunk in streamed.stream) {
        bytes.addAll(chunk);
        if (total > 0) {
          onProgress(
            (bytes.length / total * 0.7).clamp(0.0, 0.7),
            'බාගත කරමින් Downloading',
          );
        }
      }
      onProgress(0.75, 'විවෘත කරමින් Unzipping');
      final archive = ZipDecoder().decodeBytes(bytes);
      final jsonFile = archive.files.firstWhere(
        (f) => f.name.endsWith('.json'),
        orElse: () => throw IntegrationException('Pack JSON not found'),
      );
      final doc = (jsonDecode(
        utf8.decode(jsonFile.content as List<int>),
      ) as Map).cast<String, Object?>();
      final words = (doc['words'] is List ? doc['words'] as List : const [])
          .whereType<Map>()
          .map((e) => e.cast<String, Object?>())
          .toList();
      onProgress(0.8, 'දර්ශකගත කරමින් Indexing ${words.length} words');
      await db.delete('entries', where: "source = 'jmdict'");
      var count = 0;
      var batch = db.batch();
      for (final w in words) {
        final entry = parseJmdictWord(w);
        if (entry == null) continue;
        batch.insert(
          'entries',
          entry.toRow(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        count++;
        if (count % 2000 == 0) {
          await batch.commit(noResult: true);
          batch = db.batch();
          onProgress(
            0.8 + 0.2 * count / words.length,
            'Indexing $count/${words.length}',
          );
        }
      }
      await batch.commit(noResult: true);
      await setMeta('pack_kind', commonOnly ? 'common' : 'full');
      await setMeta('pack_version', '${rel['tag_name']}');
      await setMeta('pack_count', '$count');
      await setMeta('pack_size_bytes', '${bytes.length}');
      await setMeta('pack_downloaded_at', DateTime.now().toIso8601String());
      onProgress(1, 'සම්පූර්ණයි Done');
      return count;
    } on SocketException {
      throw IntegrationException(
        'Download අසාර්ථකයි — internet පරීක්ෂා කරන්න.',
      );
    } finally {
      client.close();
    }
  }
}

// ------------------------------------------------------------- Tatoeba
class ExampleSentence {
  const ExampleSentence(
    this.japanese,
    this.english,
    this.sinhala,
    this.license,
    this.owner,
  );
  final String japanese;
  final String? english;
  final String? sinhala;
  final String license;
  final String owner;
}

List<ExampleSentence> parseTatoeba(Map<String, Object?> json) {
  final data = json['data'] is List ? json['data'] as List : const [];
  return data
      .whereType<Map>()
      .map((e) {
        final m = e.cast<String, Object?>();
        String? eng;
        String? sin;
        for (final t
            in (m['translations'] is List
                ? m['translations'] as List
                : const [])) {
          if (t is! Map) continue;
          final tr = t.cast<String, Object?>();
          if (tr['lang'] == 'eng') eng ??= '${tr['text']}';
          if (tr['lang'] == 'sin') sin ??= '${tr['text']}';
        }
        return ExampleSentence(
          '${m['text'] ?? ''}',
          eng,
          sin,
          '${m['license'] ?? 'CC BY 2.0 FR'}',
          '${m['owner'] ?? ''}',
        );
      })
      .where((s) => s.japanese.isNotEmpty)
      .toList();
}

class TatoebaService {
  static Future<List<ExampleSentence>> examples(String word) async {
    http.Response res;
    try {
      res = await http
          .get(
            Uri.https('api.tatoeba.org', '/v1/sentences', {
              'lang': 'jpn',
              'q': word,
              'sort': 'relevance',
              'showtrans': 'all',
              'limit': '5',
            }),
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw IntegrationException('Tatoeba network error (offline?).');
    }
    if (res.statusCode != 200) {
      throw IntegrationException('Tatoeba error ${res.statusCode}');
    }
    return parseTatoeba(
      (jsonDecode(utf8.decode(res.bodyBytes)) as Map).cast<String, Object?>(),
    );
  }
}
