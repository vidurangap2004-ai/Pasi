import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/dictionary.dart';
import '../core/integrations.dart';
import '../core/logic.dart' show fmtDate;
import 'report_problem.dart' show controlCenterFor;
import 'stroke_practice.dart' show StrokePractice;
import 'kana_keyboard.dart';
import 'study_data.dart' show searchStarterVocab, vocabData;

/// Dictionary: offline JMdict pack + online Jisho/KanjiAPI + Tatoeba
/// examples. Search accepts kanji/kana/romaji/English/Sinhala.
/// Meanings: English always; Sinhala from starter data, user edits, or
/// clearly-labelled AI translation.
class DictionaryScreen extends ConsumerStatefulWidget {
  const DictionaryScreen({super.key});
  @override
  ConsumerState<DictionaryScreen> createState() => _State();
}

class _State extends ConsumerState<DictionaryScreen> {
  final _query = TextEditingController();
  final _queryFocus = FocusNode();
  bool _kanaOpen = false;
  @override
  void dispose() {
    _query.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  List<DictEntry> _results = const [];
  String? _message;
  bool _busy = false;
  bool _searched = false;
  int _searchSeq = 0;
  double? _progress;
  String _progressStage = '';
  int _packCount = 0;
  String? _packInfo;

  @override
  void initState() {
    super.initState();
    _refreshPack();
  }

  Future<void> _refreshPack() async {
    try {
      final db = await DictionaryDb.open();
      final count = await db.entryCount();
      final kind = await db.meta('pack_kind');
      final version = await db.meta('pack_version');
      if (mounted) {
        setState(() {
          _packCount = count;
          _packInfo = kind == null
              ? null
              : '$kind pack · $version · $count entries';
        });
      }
    } catch (_) {
      // Pack info is optional; search still works with starter data.
    }
  }

  /// Katakana -> hiragana so ミズ finds みず/水 readings; also trims spaces.
  static String _normalizeQuery(String q) {
    final buf = StringBuffer();
    for (final rune in q.trim().runes) {
      // Katakana block ァ-ヶ maps to hiragana by -0x60.
      buf.writeCharCode(rune >= 0x30A1 && rune <= 0x30F6 ? rune - 0x60 : rune);
    }
    return buf.toString();
  }

  String? _starterSinhala(DictEntry e) {
    for (final v in vocabData) {
      if (v.word == e.headword || v.reading == e.reading) return v.si;
    }
    return null;
  }

  Future<void> _searchOffline() async {
    final app = ref.read(appStateProvider);
    final raw = _query.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _results = const [];
        _searched = false;
        _message = app.l.tr(
          'සොයන්න වචනයක් දාන්න (සිංහල/English/ජපන්/romaji).',
          'Type a word to search (Sinhala/English/Japanese/romaji).',
          '検索する単語を入力してください。',
        );
      });
      return;
    }
    final seq = ++_searchSeq;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      // Try the raw query plus kana-normalized / lowercased variants so
      // katakana, romaji and English capitalisation all hit local data.
      final variants = <String>{
        raw,
        _normalizeQuery(raw),
        raw.toLowerCase(),
      }.where((v) => v.isNotEmpty).toList();
      final db = await DictionaryDb.open();
      await db.addHistory(raw);
      final dbResults = <DictEntry>[];
      for (final v in variants) {
        dbResults.addAll(await db.search(v));
      }
      // Always merge starter dataset (has Sinhala meanings), even when a
      // pack is downloaded, so Sinhala/English queries always find it.
      final starter = <DictEntry>[];
      for (final v in variants) {
        starter.addAll(
          searchStarterVocab(v).map(
            (w) => DictEntry(
              id: 'starter:${w.word}',
              kanjiForms: [w.word],
              kanaForms: [w.reading],
              romaji: w.romaji,
              pos: [w.type],
              glossesEn: [w.en],
              common: true,
              sinhala: w.si,
              source: 'starter',
            ),
          ),
        );
      }
      final seen = <String>{};
      final results = <DictEntry>[
        for (final e in [...starter, ...dbResults])
          if (seen.add('${e.headword}|${e.reading}')) e,
      ];
      if (!mounted || seq != _searchSeq) return;
      if (results.isEmpty) {
        // No local match: try online automatically instead of a dead end.
        await _searchOnline(seq: seq);
        return;
      }
      setState(() {
        _results = results;
        _searched = true;
        _busy = false;
        _message = null;
      });
    } catch (_) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _busy = false;
        _searched = true;
        _results = const [];
        _message = app.l.tr(
          'සෙවීම අසාර්ථකයි. නැවත උත්සාහ කරන්න.',
          'Search failed. Please try again.',
          '検索に失敗しました。もう一度お試しください。',
        );
      });
    }
  }

  Future<void> _searchOnline({int? seq}) async {
    final app = ref.read(appStateProvider);
    final q = _query.text.trim();
    if (q.isEmpty) return;
    final mySeq = seq ?? ++_searchSeq;
    if (mounted) {
      setState(() {
        _busy = true;
        _message = null;
      });
    }
    try {
      final entries = await JishoService.search(q);
      final dictEntries = entries
          .map(
            (e) => DictEntry(
              id: 'jisho:${e.word}:${e.reading}',
              kanjiForms: e.word.isEmpty ? const [] : [e.word],
              kanaForms: e.reading.isEmpty ? const [] : [e.reading],
              romaji: kanaToRomaji(e.reading),
              pos: e.jlpt,
              glossesEn: e.definitions,
              common: e.isCommon,
              source: 'jisho',
            ),
          )
          .toList();
      final db = await DictionaryDb.open();
      await db.cacheEntries(dictEntries);
      await db.addHistory(q);
      if (mounted && mySeq == _searchSeq) {
        setState(() {
          _results = dictEntries;
          _searched = true;
          _message = dictEntries.isEmpty
              ? app.l.tr(
                  'ප්‍රතිඵල නැත. වෙන වචනයක් උත්සාහ කරන්න.',
                  'No results. Try another word.',
                  '結果がありません。別の単語をお試しください。',
                )
              : 'Jisho.org (undocumented public endpoint) — cached offline.';
        });
      }
    } on IntegrationException catch (e) {
      if (mounted && mySeq == _searchSeq) {
        setState(() {
          _results = const [];
          _searched = true;
          _message = e.message;
        });
      }
    } catch (_) {
      if (mounted && mySeq == _searchSeq) {
        setState(() {
          _results = const [];
          _searched = true;
          _message = app.l.tr(
            'Online සෙවීම අසාර්ථකයි.',
            'Online search failed.',
            'オンライン検索に失敗しました。',
          );
        });
      }
    } finally {
      if (mounted && mySeq == _searchSeq) setState(() => _busy = false);
    }
  }

  Future<void> _download(bool commonOnly) async {
    setState(() {
      _busy = true;
      _progress = 0;
      _message = null;
    });
    try {
      final db = await DictionaryDb.open();
      final count = await db.downloadPack(
        commonOnly: commonOnly,
        onProgress: (p, stage) {
          if (mounted) {
            setState(() {
              _progress = p;
              _progressStage = stage;
            });
          }
        },
      );
      await _refreshPack();
      if (mounted) {
        setState(
          () => _message =
              'Dictionary pack සම්පූර්ණයි: වචන $count ක් offline සෙවිය හැක. (JMdict, CC BY-SA 4.0)',
        );
      }
    } on IntegrationException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (e) {
      if (mounted) setState(() => _message = 'Download error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    return ListView(
      padding: EdgeInsets.fromLTRB(
        12,
        12,
        12,
        12 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      children: [
        Text(
          app.l.t('dictionary'),
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        Text(
          app.l.tr(
            'සිංහල, English, ජපන් හෝ romaji වලින් සොයන්න. උදා: වතුර / water / 水 / mizu',
            'Search in Sinhala, English, Japanese or romaji. E.g. වතුර / water / 水 / mizu',
            'シンハラ語・英語・日本語・ローマ字で検索できます。例: වතුර / water / 水 / mizu',
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _query,
                focusNode: _queryFocus,
                scrollPadding: const EdgeInsets.only(bottom: 160),
                decoration: const InputDecoration(
                  hintText: '水 / みず / mizu / water / වතුර',
                  border: OutlineInputBorder(),
                ),
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _searchOffline(),
              ),
            ),
            const SizedBox(width: 8),
            KanaToggleButton(
              open: _kanaOpen,
              onPressed: () => setState(() => _kanaOpen = !_kanaOpen),
            ),
            FilledButton(
              onPressed: _busy ? null : _searchOffline,
              child: Text(app.l.t('search')),
            ),
          ],
        ),
        if (_kanaOpen) ...[
          const SizedBox(height: 8),
          KanaKeyboard(
            controller: _query,
            onClose: () {
              setState(() => _kanaOpen = false);
              _queryFocus.requestFocus();
            },
          ),
        ],
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.cloud),
              label: const Text('Online (Jisho)'),
              onPressed: _busy ? null : _searchOnline,
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.download),
              label: const Text('Common pack (~22k, ~1.5MB)'),
              onPressed: _busy ? null : () => _download(true),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.download),
              label: const Text('Full pack (~219k, ~12MB)'),
              onPressed: _busy ? null : () => _download(false),
            ),
            if (_packCount > 0)
              TextButton.icon(
                icon: const Icon(Icons.delete),
                label: Text(app.l.tr('Pack එක මකන්න', 'Delete pack', 'パックを削除')),
                onPressed: _busy
                    ? null
                    : () async {
                        try {
                          final db = await DictionaryDb.open();
                          await db.deletePack();
                          await _refreshPack();
                        } catch (_) {}
                      },
              ),
          ],
        ),
        if (_packInfo != null) Text('Offline pack: $_packInfo'),
        if (_progress != null) ...[
          LinearProgressIndicator(value: _progress),
          Text(_progressStage),
        ],
        if (_busy && _progress == null) const LinearProgressIndicator(),
        if (_message != null) Text(_message!),
        const Divider(),
        if (_searched && !_busy && _results.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              app.l.tr(
                'ප්‍රතිඵල නැත. වෙන වචනයක් උත්සාහ කරන්න.',
                'No results. Try another word.',
                '結果がありません。別の単語をお試しください。',
              ),
              textAlign: TextAlign.center,
            ),
          ),
        for (final e in _results)
          Card(
            child: ListTile(
              title: Text(
                '${e.headword}  ${e.reading}  (${e.romaji})${e.common ? ' ★' : ''}',
              ),
              subtitle: Text(
                [
                  if (e.pos.isNotEmpty) e.pos.join(', '),
                  e.glossesEn.join('; '),
                  if ((e.sinhala ?? _starterSinhala(e)) != null)
                    'සිංහල: ${e.sinhala ?? _starterSinhala(e)}',
                ].join('\n'),
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => _WordDetail(entry: e)),
              ),
            ),
          ),
        const SizedBox(height: 8),
        const Text(
          'Attribution: JMdict © EDRDG, CC BY-SA 4.0 (via jmdict-simplified) · '
          'Jisho.org · KanjiAPI.dev · Tatoeba (CC BY 2.0 FR) · KanjiVG (CC BY-SA 3.0)',
          style: TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}

class _WordDetail extends ConsumerStatefulWidget {
  const _WordDetail({required this.entry});
  final DictEntry entry;
  @override
  ConsumerState<_WordDetail> createState() => _DetailState();
}

class _DetailState extends ConsumerState<_WordDetail> {
  List<ExampleSentence> _examples = const [];
  String? _message;
  String? _aiSinhala;
  bool _aiBusy = false;
  bool _saving = false;
  late final TextEditingController _sinhalaCtrl;

  @override
  void dispose() {
    _sinhalaCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _sinhalaCtrl = TextEditingController(text: widget.entry.sinhala ?? '');
    _loadExamples();
  }

  Future<void> _loadExamples() async {
    try {
      final ex = await TatoebaService.examples(widget.entry.headword);
      if (mounted) setState(() => _examples = ex);
    } on IntegrationException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'උදාහරණ පටවන්න බැරි වුණා.');
      }
    }
  }

  Future<void> _addFlashcard() async {
    final app = ref.read(appStateProvider);
    if (app.db == null) return;
    try {
    final e = widget.entry;
    final key = 'vocab:${e.headword}';
    final rows = await app.db!.list(
      'study_progress',
      where: 'item_key = ?',
      args: [key],
    );
    if (rows.isEmpty) {
      await app.db!.insert('study_progress', {
        'item_key': key,
        'item_type': 'vocab',
        'level': '',
        'interval_days': 0,
        'ease': 2.5,
        'repetitions': 0,
        'correct': 0,
        'wrong': 0,
        'next_review': fmtDate(DateTime.now()),
      });
    }
    app.bump();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Added to flashcards ✓'),
        ),
      );
    }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save: $e')),
        );
      }
    }
  }

  Future<void> _aiTranslate() async {
    if (_aiBusy) return;
    setState(() {
      _aiBusy = true;
      _message = 'Translating with AI…';
    });
    try {
      // Translation goes through the Control Center (timeout/retry/log).
      final text = await controlCenterFor(
        ref.read(appStateProvider),
      ).runNetwork(
        'translation',
        () => FreeAiService.pollinations(
          'Translate this English dictionary meaning to Sinhala only, '
          'short: ${widget.entry.glossesEn.join('; ')}',
        ),
      );
      if (mounted) {
        setState(() {
          _aiSinhala = text.trim();
          _message = null;
        });
      }
    } on IntegrationException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } catch (_) {
      if (mounted) setState(() => _message = 'AI translation failed. Tap Retry.');
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final e = widget.entry;
    final kanjiChars = e.headword.runes
        .map(String.fromCharCode)
        .where((c) => c.codeUnitAt(0) > 0x4E00)
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text(e.headword)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        children: [
          Text(
            '${e.headword}  ${e.reading}  (${e.romaji})',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          if (e.pos.isNotEmpty) Text(e.pos.join(', ')),
          const SizedBox(height: 8),
          Text('English: ${e.glossesEn.join('; ')}'),
          const SizedBox(height: 12),
          TextField(
            controller: _sinhalaCtrl,
            decoration: const InputDecoration(
              labelText: 'සිංහල අර්ථය Sinhala meaning (ඔබට වෙනස් කළ හැක)',
              border: OutlineInputBorder(),
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.volume_up),
                label: const Text('උච්චාරණය Listen'),
                onPressed: () async {
                  try {
                    final tts = FlutterTts();
                    await tts.setLanguage('ja-JP');
                    await tts.setSpeechRate(0.45);
                    await tts.speak(e.headword);
                  } catch (_) {}
                },
              ),
              FilledButton(
                onPressed: _saving
                    ? null
                    : () async {
                        setState(() => _saving = true);
                        try {
                          final db = await DictionaryDb.open();
                          // Cache starter/Jisho entries too, otherwise the
                          // saved Sinhala meaning never joins back on search.
                          await db.cacheEntries([e]);
                          await db.setSinhala(e.id, _sinhalaCtrl.text.trim());
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  app.l.tr('සුරකින ලදී', 'Saved', '保存しました'),
                                ),
                              ),
                            );
                          }
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  app.l.tr(
                                    'සුරකින්න බැරි වුණා',
                                    'Could not save',
                                    '保存できませんでした',
                                  ),
                                ),
                              ),
                            );
                          }
                        } finally {
                          if (mounted) setState(() => _saving = false);
                        }
                      },
                child: Text(
                  app.l.tr(
                    'සිංහල අර්ථය සුරකින්න',
                    'Save Sinhala meaning',
                    'シンハラ語の意味を保存',
                  ),
                ),
              ),
              OutlinedButton(
                onPressed: _aiBusy ? null : _aiTranslate,
                child: Text(
                  _aiBusy
                      ? app.l.tr('පරිවර්තනය කරමින්…', 'Translating…', '翻訳中…')
                      : app.l.tr(
                          'AI වලින් සිංහලට',
                          'AI to Sinhala',
                          'AIでシンハラ語へ',
                        ),
                ),
              ),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.style),
                label: const Text('Flashcard එකට එක් කරන්න'),
                onPressed: _addFlashcard,
              ),
            ],
          ),
          if (_aiSinhala != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text('AI-generated සිංහල: $_aiSinhala'),
              ),
            ),
          if (kanjiChars.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('Kanji / ලිවීම පුහුණු වන්න:'),
            Wrap(
              spacing: 8,
              children: [
                for (final c in kanjiChars)
                  ActionChip(
                    label: Text(c, style: const TextStyle(fontSize: 20)),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: Text('ලිවීම $c')),
                          body: StrokePractice(initialChar: c),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'උදාහරණ වාක්‍ය Example sentences (Tatoeba)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (_message != null) Text(_message!),
          if (_examples.isEmpty && _message == null)
            Text(app.l.tr('උදාහරණ නැත.', 'No examples yet.', '例文がまだありません。')),
          for (final ex in _examples)
            Card(
              child: ListTile(
                title: Text(ex.japanese),
                subtitle: Text(
                  [
                    if (ex.english != null) ex.english!,
                    if (ex.sinhala != null) 'සිංහල: ${ex.sinhala}',
                    '${ex.license} · ${ex.owner} · Tatoeba',
                  ].join('\n'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
