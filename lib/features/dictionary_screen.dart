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
      final kind = await db.meta('pack_kind');
      final version = await db.meta('pack_version');
      final count = int.tryParse(await db.meta('pack_count') ?? '') ?? 0;
      final size = int.tryParse(await db.meta('pack_size_bytes') ?? '') ?? 0;
      final at = DateTime.tryParse(await db.meta('pack_downloaded_at') ?? '');
      if (mounted) {
        setState(() {
          // Pack word count only (entryCount would also include cached
          // Jisho/starter rows and overstate the pack).
          _packCount = kind == null ? 0 : count;
          _packInfo = kind == null
              ? null
              : [
                  '${kind == 'common' ? 'Common' : 'Full'} pack',
                  '$count words',
                  if (version != null && version.isNotEmpty) 'version $version',
                  if (at != null) 'downloaded ${fmtDate(at)}',
                  if (size > 0) formatApproxBytes(size),
                ].join(' · ');
        });
      }
    } catch (_) {
      // Pack info is optional; search still works with starter data.
    }
  }

  /// Bundled study vocab as Sinhala-meaning records (built once).
  static final List<StarterWord> _starterWords = [
    for (final v in vocabData) (word: v.word, reading: v.reading, si: v.si),
  ];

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
        normalizeDictQuery(raw),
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
      // Merge Sinhala from bundled study vocab into JMdict results
      // (strict word+reading match; user-saved meaning wins), then
      // de-duplicate and rank exact/prefix matches first.
      final results = rankDictResults(
        mergeSinhala([...starter, ...dbResults], _starterWords),
        raw,
      );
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
          _results = rankDictResults(
            mergeSinhala(dictEntries, _starterWords),
            q,
          );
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
              // LinearProgressIndicator asserts on values outside 0..1.
              _progress = p.isFinite ? p.clamp(0.0, 1.0) : 0;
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

  Future<void> _confirmDeletePack() async {
    final app = ref.read(appStateProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(app.l.tr('Pack එක මකන්නද?', 'Delete pack?', 'パックを削除しますか？')),
        content: Text(
          app.l.tr(
            'Offline JMdict වචන මැකෙයි. ඔබ සුරකින ලද සිංහල අර්ථ සහ starter වචන ඉතිරි වේ.',
            'Offline JMdict words will be removed. Your saved Sinhala meanings and starter words stay.',
            'オフラインのJMdict単語が削除されます。保存したシンハラ語の意味と基本単語は残ります。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(app.l.tr('අවලංගු කරන්න', 'Cancel', 'キャンセル')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(app.l.tr('මකන්න', 'Delete', '削除')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final db = await DictionaryDb.open();
      await db.deletePack();
      await _refreshPack();
      if (mounted) {
        setState(
          () => _message = app.l.tr(
            'Pack එක මැකුණා.',
            'Pack deleted.',
            'パックを削除しました。',
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _message = 'Delete failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openWriting(BuildContext context, String c) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text('ලිවීම $c')),
          body: StrokePractice(initialChar: c),
        ),
      ),
    );
  }

  /// One search result. All widths wrap (safe at 320px): headword,
  /// every reading/form, POS, English glosses, merged Sinhala, and a
  /// tap-to-practice chip per kanji character.
  Widget _resultCard(BuildContext context, DictEntry e) {
    final altForms = [...e.kanjiForms.skip(1), ...e.kanaForms.skip(1)];
    final kanji = kanjiCharsOf(e.headword);
    return Card(
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => _WordDetail(entry: e)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${e.headword}  ${e.reading}'
                '${e.romaji.isEmpty ? '' : '  (${e.romaji})'}'
                '${e.common ? ' ★' : ''}',
                softWrap: true,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (altForms.isNotEmpty)
                Text('Also: ${altForms.join(' · ')}', softWrap: true),
              if (e.pos.isNotEmpty)
                Text(
                  e.pos.join(', '),
                  softWrap: true,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (e.glossesEn.isNotEmpty)
                Text(e.glossesEn.join('; '), softWrap: true),
              if (e.sinhala != null && e.sinhala!.trim().isNotEmpty)
                Text(
                  'සිංහල: ${e.sinhala}',
                  softWrap: true,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              if (kanji.isNotEmpty) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final c in kanji)
                      ActionChip(
                        label: Text(
                          '$c ✎',
                          style: const TextStyle(fontSize: 16),
                        ),
                        onPressed: () => _openWriting(context, c),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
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
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.cloud),
            label: const Text('Online (Jisho)'),
            onPressed: _busy ? null : _searchOnline,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  app.l.tr(
                    'Offline dictionary pack (JMdict)',
                    'Offline dictionary pack (JMdict)',
                    'オフライン辞書パック (JMdict)',
                  ),
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  _packInfo == null
                      ? app.l.tr(
                          'තවම pack එකක් බාගත කර නැත. බාගත කළ පසු internet නැතිව සෙවිය හැක.',
                          'No pack downloaded yet. After downloading, search works offline.',
                          'パックは未ダウンロードです。ダウンロード後はオフラインで検索できます。',
                        )
                      : 'Downloaded: $_packInfo',
                ),
                const SizedBox(height: 8),
                for (final opt in dictPackOptions) ...[
                  OutlinedButton.icon(
                    icon: const Icon(Icons.download),
                    label: Text(
                      '${opt.label} — ${opt.approxLabel}',
                      textAlign: TextAlign.center,
                    ),
                    onPressed: _busy ? null : () => _download(opt.commonOnly),
                  ),
                  const SizedBox(height: 4),
                ],
                const Text(
                  'Sizes/counts are approximate and grow slightly with '
                  'each JMdict release. Data: JMdict © EDRDG, '
                  'CC BY-SA 4.0 (via jmdict-simplified).',
                  style: TextStyle(fontSize: 12),
                ),
                if (_packCount > 0)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.delete),
                      label: Text(
                        app.l.tr('Pack එක මකන්න', 'Delete pack', 'パックを削除'),
                      ),
                      onPressed: _busy ? null : _confirmDeletePack,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_progress != null) ...[
          const SizedBox(height: 8),
          LinearProgressIndicator(value: _progress),
          Text(
            '$_progressStage ${(_progress! * 100).round()}%',
            softWrap: true,
          ),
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
        for (final e in _results) _resultCard(context, e),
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
    // Show the bundled-vocab Sinhala meaning too, not only a saved one.
    _sinhalaCtrl = TextEditingController(
      text:
          widget.entry.sinhala ??
          sinhalaForEntry(widget.entry, _State._starterWords) ??
          '',
    );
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Added to flashcards ✓')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not save: $e')));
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
      final text = await controlCenterFor(ref.read(appStateProvider))
          .runNetwork(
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
      if (mounted) {
        setState(() => _message = 'AI translation failed. Tap Retry.');
      }
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final e = widget.entry;
    final kanjiChars = kanjiCharsOf(e.headword);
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
            '${e.headword}  ${e.reading}'
            '${e.romaji.isEmpty ? '' : '  (${e.romaji})'}'
            '${e.common ? ' ★' : ''}',
            softWrap: true,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          if (e.kanjiForms.length > 1)
            Text('Forms: ${e.kanjiForms.join(' · ')}', softWrap: true),
          if (e.kanaForms.length > 1)
            Text('Readings: ${e.kanaForms.join(' · ')}', softWrap: true),
          if (e.pos.isNotEmpty) Text(e.pos.join(', '), softWrap: true),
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
