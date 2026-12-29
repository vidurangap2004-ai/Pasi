import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/dictionary.dart';
import '../core/integrations.dart';
import '../core/logic.dart' show fmtDate;
import 'stroke_practice.dart' show StrokePractice;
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
  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<DictEntry> _results = const [];
  String? _message;
  bool _busy = false;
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
  }

  String? _starterSinhala(DictEntry e) {
    for (final v in vocabData) {
      if (v.word == e.headword || v.reading == e.reading) return v.si;
    }
    return null;
  }

  Future<void> _searchOffline() async {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final db = await DictionaryDb.open();
    await db.addHistory(q);
    final dbResults = await db.search(q);
    // Always merge starter dataset (has Sinhala meanings), even when a
    // pack is downloaded, so Sinhala/English queries always find it.
    final starter = searchStarterVocab(q)
        .map(
          (v) => DictEntry(
            id: 'starter:${v.word}',
            kanjiForms: [v.word],
            kanaForms: [v.reading],
            romaji: v.romaji,
            pos: [v.type],
            glossesEn: [v.en],
            common: true,
            sinhala: v.si,
            source: 'starter',
          ),
        )
        .toList();
    final seen = <String>{};
    final results = <DictEntry>[
      for (final e in [...starter, ...dbResults])
        if (seen.add('${e.headword}|${e.reading}')) e,
    ];
    if (results.isEmpty && mounted) {
      // No local match: try online automatically instead of a dead end.
      setState(() => _busy = false);
      await _searchOnline();
      return;
    }
    if (mounted) {
      setState(() {
        _results = results;
        _busy = false;
        _message = results.isEmpty
            ? 'ප්‍රතිඵල නැත. වෙන වචනයක් උත්සාහ කරන්න.'
            : null;
      });
    }
  }

  Future<void> _searchOnline() async {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _busy = true;
      _message = null;
    });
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
      if (mounted) {
        setState(() {
          _results = dictEntries;
          _message =
              'Jisho.org (undocumented public endpoint) — cached offline.';
        });
      }
    } on IntegrationException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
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
      padding: const EdgeInsets.all(12),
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
                decoration: const InputDecoration(
                  hintText: '水 / みず / mizu / water / වතුර',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _searchOffline(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _busy ? null : _searchOffline,
              child: Text(app.l.t('search')),
            ),
          ],
        ),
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
                label: const Text('Pack එක මකන්න'),
                onPressed: () async {
                  final db = await DictionaryDb.open();
                  await db.deletePack();
                  await _refreshPack();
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
  late final TextEditingController _sinhalaCtrl;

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
    }
  }

  Future<void> _addFlashcard() async {
    final app = ref.read(appStateProvider);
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
          content: Text('Flashcards වලට එක් කරන ලදී / Added to flashcards'),
        ),
      );
    }
  }

  Future<void> _aiTranslate() async {
    setState(() => _message = 'AI පරිවර්තනය කරමින්…');
    try {
      final text = await FreeAiService.pollinations(
        'Translate this English dictionary meaning to Sinhala only, '
        'short: ${widget.entry.glossesEn.join('; ')}',
      );
      if (mounted) {
        setState(() {
          _aiSinhala = text.trim();
          _message = null;
        });
      }
    } on IntegrationException catch (e) {
      if (mounted) setState(() => _message = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final kanjiChars = e.headword.runes
        .map(String.fromCharCode)
        .where((c) => c.codeUnitAt(0) > 0x4E00)
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text(e.headword)),
      body: ListView(
        padding: const EdgeInsets.all(16),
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
                  final tts = FlutterTts();
                  await tts.setLanguage('ja-JP');
                  await tts.setSpeechRate(0.45);
                  await tts.speak(e.headword);
                },
              ),
              FilledButton(
                onPressed: () async {
                  final db = await DictionaryDb.open();
                  await db.setSinhala(e.id, _sinhalaCtrl.text.trim());
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('සුරකින ලදී Saved')),
                    );
                  }
                },
                child: const Text('සිංහල අර්ථය සුරකින්න'),
              ),
              OutlinedButton(
                onPressed: _aiTranslate,
                child: const Text('AI වලින් සිංහලට'),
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
