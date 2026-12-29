import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'kana_keyboard.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_state.dart';
import '../core/logic.dart';
import 'generic_module.dart' show TabbedModule;
import 'integrations_screen.dart' show OnlineLookup;
import 'dictionary_screen.dart' show DictionaryScreen;
import 'extras.dart' show PomodoroScreen;
import 'stroke_practice.dart' show StrokePractice;
import 'study_data.dart';
import 'grammar_lessons.dart';

import 'package:video_player/video_player.dart';

const levels = ['N5', 'N4'];

/// One level of the syllabus checklist. Counts are computed from the real
/// bundled data; targets are the commonly-cited cumulative textbook
/// figures (JLPT publishes no official word/kanji/grammar list).
/// Adjectives and verbs are subsets of [vocab] and have no separate
/// commonly-cited target, so none is invented for them.
class SyllabusLevel {
  const SyllabusLevel({
    required this.level,
    required this.vocab,
    required this.adjectives,
    required this.verbs,
    required this.grammar,
    required this.kanji,
    required this.cumulativeVocab,
    required this.cumulativeGrammar,
    required this.cumulativeKanji,
    required this.vocabTarget,
    required this.grammarTarget,
    required this.kanjiTarget,
  });
  final String level;

  /// Items tagged with this level alone.
  final int vocab, adjectives, verbs, grammar, kanji;

  /// This level plus every easier level (N4 targets are cumulative).
  final int cumulativeVocab, cumulativeGrammar, cumulativeKanji;

  /// Commonly-cited cumulative targets: vocab ~800/~1500,
  /// grammar ~100/~180, kanji ~100/~300 for N5 / through N4.
  final int vocabTarget, grammarTarget, kanjiTarget;
}

/// Syllabus checklist figures for N5 and N4, from the actual data lists.
List<SyllabusLevel> syllabusChecklist() {
  int vocab(String level, [bool Function(Vocab)? test]) => vocabData
      .where((v) => v.level == level && (test == null || test(v)))
      .length;
  int grammar(String level) =>
      allGrammarLessons.where((g) => g.level == level).length;
  int kanji(String level) => kanjiData.where((k) => k.level == level).length;
  SyllabusLevel make(
    String level,
    List<String> upTo,
    int vocabTarget,
    int grammarTarget,
    int kanjiTarget,
  ) => SyllabusLevel(
    level: level,
    vocab: vocab(level),
    adjectives: vocab(level, (v) => v.type.contains('adjective')),
    verbs: vocab(level, (v) => v.type == 'verb'),
    grammar: grammar(level),
    kanji: kanji(level),
    cumulativeVocab: upTo.fold(0, (a, l) => a + vocab(l)),
    cumulativeGrammar: upTo.fold(0, (a, l) => a + grammar(l)),
    cumulativeKanji: upTo.fold(0, (a, l) => a + kanji(l)),
    vocabTarget: vocabTarget,
    grammarTarget: grammarTarget,
    kanjiTarget: kanjiTarget,
  );
  return [
    make('N5', const ['N5'], 800, 100, 100),
    make('N4', const ['N5', 'N4'], 1500, 180, 300),
  ];
}

/// Opens stroke-order writing practice for one character (same route
/// pattern the dictionary already uses).
void _openWriting(BuildContext context, String char) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text('ලිවීම Write $char')),
        body: StrokePractice(initialChar: char),
      ),
    ),
  );
}

class StudyScreen extends StatefulWidget {
  const StudyScreen({super.key});
  @override
  State<StudyScreen> createState() => _StudyScreenState();
}

class _StudyScreenState extends State<StudyScreen> {
  int _tab = 0;
  String _level = 'N5';
  void _go(int i) => setState(() => _tab = i);
  void _goLevel(int i, String level) => setState(() {
    _tab = i;
    _level = level;
  });
  @override
  Widget build(BuildContext context) {
    // Tab indexes: 0 Home, 1 Dictionary, 2 Kana, 3 Vocab, 4 Grammar,
    // 5 Adjectives, 6 Verbs, 7 Kanji, 8 Flashcards, 9 Quiz,
    // 10 Progress, 11 Syllabus, 12 Online, 13 Writing, 14 Focus.
    return Column(
      children: [
        const _StudyHero(),
        Expanded(
          child: TabbedModule(
            key: ValueKey(_tab),
            initialIndex: _tab,
            tabs: [
              ('Home', _StudyHome(onGo: _go, onGoLevel: _goLevel)),
              ('Dictionary', const DictionaryScreen()),
              ('Kana', const _Kana()),
              (
                'Vocab',
                _VocabList(
                  key: ValueKey('vocab-$_level'),
                  initialLevel: _level,
                ),
              ),
              (
                'Grammar',
                _GrammarLessons(
                  key: ValueKey('grammar-$_level'),
                  initialLevel: _level,
                ),
              ),
              (
                'Adjectives',
                _Adjectives(key: ValueKey('adj-$_level'), initialLevel: _level),
              ),
              (
                'Verbs',
                _Verbs(key: ValueKey('verbs-$_level'), initialLevel: _level),
              ),
              (
                'Kanji',
                _KanjiList(
                  key: ValueKey('kanji-$_level'),
                  initialLevel: _level,
                ),
              ),
              (
                'Flashcards',
                _Flashcards(
                  key: ValueKey('flash-$_level'),
                  initialLevel: _level,
                ),
              ),
              (
                'Quiz',
                _Quiz(key: ValueKey('quiz-$_level'), initialLevel: _level),
              ),
              ('Progress', const _Progress()),
              ('Syllabus', const _Syllabus()),
              ('Online lookup', const OnlineLookup()),
              ('Writing', const StrokePractice()),
              ('Focus', const PomodoroScreen()),
            ],
          ),
        ),
      ],
    );
  }
}

/// Progress ring with a cached future: creating the DB future in
/// build() re-queried on every rebuild (flicker/reload loop feel).
class _StudyProgressRing extends ConsumerStatefulWidget {
  const _StudyProgressRing({required this.total, required this.builder});
  final int total;
  final Widget Function(BuildContext, int studied) builder;
  @override
  ConsumerState<_StudyProgressRing> createState() => _StudyProgressRingState();
}

class _StudyProgressRingState extends ConsumerState<_StudyProgressRing> {
  Future<List<Map<String, Object?>>>? _future;
  int? _revision;
  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (_future == null || _revision != app.revision) {
      _revision = app.revision;
      _future = app.db?.list('study_progress') ?? Future.value(const []);
    }
    return FutureBuilder<List<Map<String, Object?>>>(
      future: _future,
      builder: (context, snap) =>
          widget.builder(context, snap.data?.length ?? 0),
    );
  }
}

/// Study home like the reference: hero photo, progress ring, colourful
/// tiles, quick study and recent lessons. All data is real local data.
class _StudyHome extends ConsumerWidget {
  const _StudyHome({required this.onGo, required this.onGoLevel});
  final void Function(int) onGo;
  final void Function(int, String) onGoLevel;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final total =
        allGrammarLessons.length + vocabData.length + kanjiData.length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Stack(
            children: [
              Image.asset(
                'assets/images/study_hero.webp',
                height: 150,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  height: 150,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF1D3A4A), Color(0xFF7FB069)],
                    ),
                  ),
                ),
              ),
              Container(
                height: 150,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.55),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              const Positioned(
                left: 16,
                bottom: 14,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'がんばってください！',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '(Ganbatte kudasai!) “You can do it!”',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                _StudyProgressRing(
                  total: total,
                  builder: (context, studied) {
                    final pct = total == 0
                        ? 0.0
                        : (studied / total).clamp(0.0, 1.0);
                    return SizedBox(
                      width: 76,
                      height: 76,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CircularProgressIndicator(
                            value: pct,
                            strokeWidth: 8,
                            backgroundColor: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest,
                          ),
                          Center(
                            child: Text(
                              '${(pct * 100).round()}%',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Your Study Progress',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'N5 → N4 · ${allGrammarLessons.length} grammar lessons · '
                        '${kanjiData.length} kanji · ${vocabData.length} words',
                        style: const TextStyle(fontSize: 12),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: () => onGo(4),
                        icon: const Icon(Icons.play_arrow, size: 18),
                        label: const Text('Continue'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            _tile(context, 'あ', 'Hiragana', const Color(0xFFE5484D), 2),
            _tile(context, 'ア', 'Katakana', const Color(0xFF3E7CB1), 2),
            _tile(context, '漢', 'Kanji', const Color(0xFFD9A441), 7),
            _tile(context, '📖', 'Vocabulary', const Color(0xFF8E5EA2), 3),
            _tile(context, '文', 'Grammar', const Color(0xFF2F9E44), 4),
          ],
        ),
        const SizedBox(height: 18),
        const Text(
          '⚡ Quick Study',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _quick(context, 'JLPT N5', 'Basic Level', 4, 'N5'),
            _quick(context, 'JLPT N4', 'Intermediate', 4, 'N4'),
            _quick(context, 'JLPT N3', 'Coming soon', null, null),
          ],
        ),
        const SizedBox(height: 18),
        const Text(
          'Recent Lessons',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        for (final g in allGrammarLessons.take(5))
          Card(
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.menu_book)),
              title: Text('${g.title} · ${g.level}'),
              subtitle: Text('${g.pattern} — ${g.meaningEn}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => onGo(4),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.style, size: 18),
              label: const Text('Flashcards'),
              onPressed: () => onGo(8),
            ),
            ActionChip(
              avatar: const Icon(Icons.quiz, size: 18),
              label: const Text('Quiz'),
              onPressed: () => onGo(9),
            ),
            ActionChip(
              avatar: const Icon(Icons.search, size: 18),
              label: const Text('Dictionary'),
              onPressed: () => onGo(1),
            ),
            ActionChip(
              avatar: const Icon(Icons.translate, size: 18),
              label: const Text('Adjectives'),
              onPressed: () => onGo(5),
            ),
            ActionChip(
              avatar: const Icon(Icons.swap_horiz, size: 18),
              label: const Text('Verbs'),
              onPressed: () => onGo(6),
            ),
            ActionChip(
              avatar: const Icon(Icons.checklist, size: 18),
              label: const Text('Syllabus'),
              onPressed: () => onGo(11),
            ),
            ActionChip(
              avatar: const Icon(Icons.edit, size: 18),
              label: const Text('Writing'),
              onPressed: () => onGo(13),
            ),
          ],
        ),
      ],
    );
  }

  Widget _tile(
    BuildContext context,
    String glyph,
    String label,
    Color color,
    int tab,
  ) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Material(
          color: color,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => onGo(tab),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 2),
              child: Column(
                children: [
                  Text(
                    glyph,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _quick(
    BuildContext context,
    String title,
    String sub,
    int? tab,
    String? level,
  ) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: tab == null
                ? null
                : () => level == null ? onGo(tab) : onGoLevel(tab, level),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.auto_stories),
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(sub, style: const TextStyle(fontSize: 11)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// All N5/N4 verbs from vocabData, level-filtered, with conjugation.
class _Verbs extends StatefulWidget {
  const _Verbs({super.key, this.initialLevel = 'N5'});
  final String initialLevel;
  @override
  State<_Verbs> createState() => _VerbsState();
}

class _VerbsState extends State<_Verbs> {
  late String? _level = widget.initialLevel;
  @override
  Widget build(BuildContext context) {
    final items = vocabData
        .where((v) => v.type == 'verb' && (_level == null || v.level == _level))
        .toList();
    final n5 = vocabData
        .where((v) => v.type == 'verb' && v.level == 'N5')
        .length;
    final n4 = vocabData
        .where((v) => v.type == 'verb' && v.level == 'N4')
        .length;
    return Column(
      children: [
        _notice(
          context,
          'Verbs: N5 $n5 + N4 $n4 = ${n5 + n4} (commonly-cited core sets; JLPT publishes no official list). '
          'Group 1 (u-verbs) change the last sound; Group 2 (ru-verbs) drop る; する/来る irregular. '
          'Te-form: う・つ・る→って, む・ぶ・ぬ→んで, く→いて, ぐ→いで, す→して. Exception: 行く→行って.',
        ),
        _LevelFilter(_level, (v) => setState(() => _level = v)),
        Expanded(
          child: ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, i) {
              final v = items[i];
              final f = conjugateVerb(v.reading);
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: ExpansionTile(
                  title: Text('${v.word} (${v.reading} · ${v.romaji})'),
                  subtitle: Text('${v.si} · ${v.en} · ${v.level} · ${f.group}'),
                  children: [
                    ListTile(
                      title: Text(
                        'Polite (masu): ${f.masu}\nTe-form: ${f.te}\n'
                        'Negative (nai): ${f.nai}\nPast (ta): ${f.ta}\n'
                        'Potential (can): ${f.potential}\nExample: ${v.example}',
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Calm rain-and-leaves animated hero for the education screen.
/// Original CustomPainter animation (no copyrighted video/song).
/// Pauses offstage (TickerMode) and respects reduce-motion.
class _StudyHero extends ConsumerStatefulWidget {
  const _StudyHero();
  @override
  ConsumerState<_StudyHero> createState() => _StudyHeroState();
}

class _StudyHeroState extends ConsumerState<_StudyHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );
  bool _playing = true;
  String _sound = 'off'; // off | rain | campfire | forest | calm
  double _volume = 0.6;
  VideoPlayerController? _player;
  int _soundGeneration = 0;

  Future<void> _setSound(String sound) async {
    if (!mounted) return;
    // Generation guard: rapid sound switches interleaved at the awaits
    // below and could leave a disposed/wrong player playing.
    final generation = ++_soundGeneration;
    setState(() => _sound = sound);
    final old = _player;
    _player = null;
    await old?.pause();
    await old?.dispose();
    if (sound == 'off' || !mounted || generation != _soundGeneration) return;
    try {
      final c = VideoPlayerController.asset('assets/sounds/$sound.wav');
      _player = c;
      await c.initialize();
      if (!mounted || generation != _soundGeneration) {
        if (_player == c) _player = null;
        await c.dispose();
        return;
      }
      await c.setLooping(true);
      await c.setVolume(_volume);
      if (mounted && generation == _soundGeneration && _sound == sound) {
        await c.play();
      }
    } catch (_) {
      // Sound is optional; never crash study for audio.
    }
  }

  @override
  void dispose() {
    _soundGeneration++;
    _player?.pause();
    _player?.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceSetting = ref.watch(
      appStateProvider.select((a) => a.settings['reduce_motion'] == 'true'),
    );
    final reduce = reduceSetting || MediaQuery.disableAnimationsOf(context);
    final tickersOn = TickerMode.valuesOf(context).enabled;
    if (_playing && !reduce && tickersOn) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
    if (!tickersOn) {
      _player?.pause();
    } else if (_sound != 'off' &&
        _player != null &&
        _player!.value.isInitialized &&
        !_player!.value.isPlaying) {
      _player!.play();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          height: 118,
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(28)),
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedBuilder(
                animation: _c,
                builder: (_, _) =>
                    CustomPaint(painter: _RainPainter(_c.value, _sound)),
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    const Text(
                      'Japanese Study',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'N5 · N4 grammar, words and adjectives',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton.filledTonal(
                  tooltip: _playing ? 'Pause animation' : 'Play animation',
                  onPressed: () => setState(() => _playing = !_playing),
                  icon: Icon(
                    _playing ? Icons.pause : Icons.play_arrow,
                    size: 18,
                  ),
                ),
              ),
            ],
          ),
        ),
        _soundBar(),
      ],
    );
  }

  Widget _soundBar() {
    const options = [
      ('off', 'Off', Icons.volume_off),
      ('rain', 'Rain', Icons.water_drop),
      ('campfire', 'Campfire', Icons.local_fire_department),
      ('forest', 'Forest', Icons.forest),
      ('calm', 'Calm music', Icons.music_note),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (id, label, icon) in options)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        avatar: Icon(icon, size: 16),
                        label: Text(
                          label,
                          style: const TextStyle(fontSize: 12),
                        ),
                        selected: _sound == id,
                        onSelected: (_) => _setSound(id),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_sound != 'off') ...[
            const Icon(Icons.volume_down, size: 18),
            SizedBox(
              width: 70,
              child: Slider(
                value: _volume,
                onChanged: (v) {
                  setState(() => _volume = v);
                  _player?.setVolume(v);
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RainPainter extends CustomPainter {
  _RainPainter(this.t, [this.mode = 'rain']);
  final double t;
  final String mode;
  @override
  void paint(Canvas canvas, Size size) {
    final sky = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF1D3A4A), Color(0xFF2E5E4E), Color(0xFF7FB069)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, sky);
    // Soft moon glow.
    canvas.drawCircle(
      Offset(size.width * 0.82, size.height * 0.28),
      26,
      Paint()..color = Colors.white.withValues(alpha: 0.25),
    );
    canvas.drawCircle(
      Offset(size.width * 0.82, size.height * 0.28),
      15,
      Paint()..color = Colors.white.withValues(alpha: 0.8),
    );
    // Hills.
    final hill = Paint()
      ..color = const Color(0xFF16301A).withValues(alpha: 0.75);
    final path = Path()
      ..moveTo(0, size.height)
      ..quadraticBezierTo(
        size.width * 0.3,
        size.height * 0.55,
        size.width * 0.55,
        size.height * 0.8,
      )
      ..quadraticBezierTo(
        size.width * 0.8,
        size.height * 0.6,
        size.width,
        size.height * 0.85,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, hill);
    if (mode == 'campfire') {
      // Warm flickering glow + rising sparks.
      final flicker = 0.75 + 0.25 * (t * 6.28).abs() % 1;
      canvas.drawCircle(
        Offset(size.width * 0.5, size.height * 0.95),
        70 * flicker,
        Paint()..color = const Color(0xFFFF8A3D).withValues(alpha: 0.35),
      );
      canvas.drawCircle(
        Offset(size.width * 0.5, size.height * 0.98),
        34 * flicker,
        Paint()..color = const Color(0xFFFFC46B).withValues(alpha: 0.8),
      );
      final spark = Paint()..color = const Color(0xFFFFD28A);
      for (var i = 0; i < 26; i++) {
        final seed = (i * 41 % 100) / 100;
        final x = size.width * (0.35 + seed * 0.3);
        final y = size.height * (1 - ((seed + t * 0.5) % 1.0));
        canvas.drawCircle(Offset(x, y), 1.8, spark);
      }
      return;
    }
    // Rain streaks (deterministic pseudo-random positions).
    final rain = Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; mode == 'rain' && i < 60; i++) {
      final seed = (i * 37 % 100) / 100;
      final x = seed * size.width;
      final speed = 0.6 + (i % 5) * 0.15;
      final y = ((seed + t * speed) % 1.0) * (size.height + 20) - 10;
      canvas.drawLine(Offset(x, y), Offset(x - 3, y + 12), rain);
    }
    // Drifting leaves.
    final leaf = Paint()
      ..color = const Color(0xFFB6F09C).withValues(alpha: 0.8);
    for (var i = 0; i < 14; i++) {
      final seed = (i * 53 % 100) / 100;
      final x = ((seed + t * 0.08) % 1.0) * size.width;
      final y =
          ((seed * 0.7 + t * (0.12 + (i % 3) * 0.05)) % 1.0) * size.height;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate((t * 6.28) + i);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 9, height: 5),
        leaf,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_RainPainter old) => old.t != t || old.mode != mode;
}

class _GrammarLessons extends StatefulWidget {
  const _GrammarLessons({super.key, this.initialLevel = 'N5'});
  final String initialLevel;
  @override
  State<_GrammarLessons> createState() => _GrammarLessonsState();
}

class _GrammarLessonsState extends State<_GrammarLessons> {
  late String? _level = widget.initialLevel;
  final Map<String, int> _answers = {};
  @override
  Widget build(BuildContext context) {
    final items = allGrammarLessons
        .where((g) => _level == null || g.level == _level)
        .toList();
    return Column(
      children: [
        _notice(
          context,
          '${allGrammarLessons.length} original N5/N4 core grammar lessons written for MyLife OS '
          '(standard beginner order, not copied textbook text, not a complete official JLPT list).',
        ),
        _LevelFilter(_level, (v) => setState(() => _level = v)),
        Expanded(
          child: ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, i) {
              final g = items[i];
              final picked = _answers[g.id];
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: ExpansionTile(
                  title: Text('${i + 1}. ${g.title}'),
                  subtitle: Text('${g.pattern} · ${g.level}'),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${g.meaningEn} · ${g.meaningSi}'),
                          const SizedBox(height: 6),
                          Text('Formation: ${g.formation}'),
                          const SizedBox(height: 8),
                          Text(
                            g.exampleJp,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(g.exampleRomaji),
                          Text('${g.exampleEn} · ${g.exampleSi}'),
                          const Divider(height: 24),
                          Text(
                            'Quiz: ${g.quizQuestion}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: [
                              for (var o = 0; o < g.quizOptions.length; o++)
                                ChoiceChip(
                                  label: Text(g.quizOptions[o]),
                                  selected: picked == o,
                                  onSelected: (_) =>
                                      setState(() => _answers[g.id] = o),
                                ),
                            ],
                          ),
                          if (picked != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                picked == g.quizAnswer
                                    ? 'Correct ✓'
                                    : 'Answer: ${g.quizOptions[g.quizAnswer]}',
                                style: TextStyle(
                                  color: picked == g.quizAnswer
                                      ? Colors.green
                                      : Colors.red,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Adjectives extends StatefulWidget {
  const _Adjectives({super.key, this.initialLevel = 'N5'});
  final String initialLevel;
  @override
  State<_Adjectives> createState() => _AdjectivesState();
}

class _AdjectivesState extends State<_Adjectives> {
  late String? _level = widget.initialLevel;
  @override
  Widget build(BuildContext context) {
    final items = vocabData
        .where(
          (v) =>
              v.type.contains('adjective') &&
              (_level == null || v.level == _level),
        )
        .toList();
    return Column(
      children: [
        _notice(
          context,
          'Keiyoushi: N5 ${vocabData.where((v) => v.type.contains('adjective') && v.level == 'N5').length} + '
          'N4 ${vocabData.where((v) => v.type.contains('adjective') && v.level == 'N4').length} adjectives '
          '(commonly-cited core sets; no official JLPT list). i-adjectives end in い, na-adjectives take な. Tap for all forms.',
        ),
        _LevelFilter(_level, (v) => setState(() => _level = v)),
        Expanded(
          child: ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, i) {
              final v = items[i];
              final type = v.type.startsWith('na')
                  ? AdjType.naAdj
                  : AdjType.iAdj;
              String f(AdjForm form) => conjugateAdj(v.reading, type, form);
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: ExpansionTile(
                  title: Text('${v.word} (${v.reading})'),
                  subtitle: Text('${v.si} · ${v.en} · ${v.type} · ${v.level}'),
                  children: [
                    ListTile(
                      title: Text(
                        'Present: ${f(AdjForm.present)}\n'
                        'Negative: ${f(AdjForm.negative)}\n'
                        'Past: ${f(AdjForm.past)}\n'
                        'Past negative: ${f(AdjForm.pastNegative)}\n'
                        'Te-form: ${f(AdjForm.te)}\n'
                        'Adverbial: ${f(AdjForm.adverbial)}\n'
                        'Example: ${v.example}',
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

Widget _empty(BuildContext context, String text) => Center(
  child: Padding(
    padding: const EdgeInsets.all(24),
    child: Text(text, textAlign: TextAlign.center),
  ),
);

Widget _notice(BuildContext context, String text) => Card(
  margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
  color: Theme.of(context).colorScheme.secondaryContainer,
  // Cap + scroll: a long notice at a large text scale must never
  // push the list below it off the screen (Column overflow).
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: 92),
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(10),
      child: Text(text, style: const TextStyle(fontSize: 12.5, height: 1.35)),
    ),
  ),
);

String get _starterNote =>
    'Vocabulary: N5 ${vocabData.where((v) => v.level == 'N5').length} + '
    'N4 ${vocabData.where((v) => v.level == 'N4').length} words (commonly-cited core sets; '
    'JLPT publishes no official word list). Original examples written for MyLife OS.';

class _Kana extends StatefulWidget {
  const _Kana();
  @override
  State<_Kana> createState() => _KanaState();
}

class _KanaState extends State<_Kana> {
  bool _katakana = false;
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('ひらがな')),
            ButtonSegment(value: true, label: Text('カタカナ')),
          ],
          selected: {_katakana},
          onSelectionChanged: (v) => setState(() => _katakana = v.first),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 5,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 0.78,
            ),
            itemCount: kanaChart.length,
            itemBuilder: (context, i) {
              final k = kanaChart[i];
              final shown = _katakana ? k.katakana : k.hiragana;
              return Card(
                child: InkWell(
                  onLongPress: () => _openWriting(context, shown),
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      title: Text(
                        '${k.hiragana} / ${k.katakana}',
                        style: const TextStyle(fontSize: 40),
                      ),
                      content: Text('Romaji: ${k.romaji}'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const Text('Close'),
                        ),
                        FilledButton.icon(
                          icon: const Icon(Icons.edit, size: 18),
                          label: const Text('Write / Practice'),
                          onPressed: () {
                            Navigator.pop(dialogContext);
                            _openWriting(context, shown);
                          },
                        ),
                      ],
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _katakana ? k.katakana : k.hiragana,
                          style: const TextStyle(fontSize: 26),
                        ),
                        Text(
                          k.romaji,
                          style: const TextStyle(fontSize: 11),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _LevelFilter extends StatelessWidget {
  const _LevelFilter(this.value, this.onChanged);
  final String? value;
  final void Function(String?) onChanged;
  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          ChoiceChip(
            label: const Text('All'),
            selected: value == null,
            onSelected: (_) => onChanged(null),
          ),
          for (final l in levels)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: ChoiceChip(
                label: Text(l),
                selected: value == l,
                onSelected: (_) => onChanged(l),
              ),
            ),
        ],
      ),
    );
  }
}

class _VocabList extends StatefulWidget {
  const _VocabList({super.key, this.initialLevel = 'N5'});
  final String initialLevel;
  @override
  State<_VocabList> createState() => _VocabState();
}

class _VocabState extends State<_VocabList> {
  late String? _level = widget.initialLevel;
  String _q = '';
  final _searchCtrl = TextEditingController();
  bool _kanaOpen = false;
  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = vocabData
        .where(
          (v) =>
              (_level == null || v.level == _level) &&
              ('${v.word} ${v.reading} ${v.romaji} ${v.si} ${v.en}'
                  .toLowerCase()
                  .contains(_q)),
        )
        .toList();
    return Column(
      children: [
        _notice(context, _starterNote),
        _LevelFilter(_level, (v) => setState(() => _level = v)),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  scrollPadding: const EdgeInsets.only(bottom: 160),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search / සොයන්න',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _q = v.toLowerCase()),
                ),
              ),
              KanaToggleButton(
                open: _kanaOpen,
                onPressed: () => setState(() => _kanaOpen = !_kanaOpen),
              ),
            ],
          ),
        ),
        if (_kanaOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: KanaKeyboard(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _q = v.toLowerCase()),
              onClose: () => setState(() => _kanaOpen = false),
            ),
          ),
        Expanded(
          child: items.isEmpty
              ? _empty(
                  context,
                  'මෙම මට්ටමේ/සෙවුමට අයිතම නැත. No starter items match.',
                )
              : ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final v = items[i];
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ExpansionTile(
                        title: Text('${v.word} (${v.reading})'),
                        subtitle: Text('${v.si} · ${v.en} · ${v.level}'),
                        children: [
                          ListTile(
                            title: Text(
                              'Romaji: ${v.romaji}\nType: ${v.type}\nExample: ${v.example}',
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _KanjiList extends StatefulWidget {
  const _KanjiList({super.key, this.initialLevel = 'N5'});
  final String initialLevel;
  @override
  State<_KanjiList> createState() => _KanjiState();
}

class _KanjiState extends State<_KanjiList> {
  late String? _level = widget.initialLevel;
  @override
  Widget build(BuildContext context) {
    final items = kanjiData
        .where((k) => _level == null || k.level == _level)
        .toList();
    return Column(
      children: [
        _notice(
          context,
          'Core kanji list: N5 ${kanjiData.where((k) => k.level == 'N5').length} + N4 ${kanjiData.where((k) => k.level == 'N4').length} more. JLPT has no official kanji list; these are the commonly-cited textbook core sets. Tap a kanji for details, long-press to practise writing it.',
        ),
        _LevelFilter(_level, (v) => setState(() => _level = v)),
        Expanded(
          child: items.isEmpty
              ? _empty(
                  context,
                  'මෙම මට්ටමේ කන්ජි නැත. No kanji at this level yet.',
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.72,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final k = items[i];
                    return Card(
                      child: InkWell(
                        onLongPress: () => _openWriting(context, k.char),
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (dialogContext) => AlertDialog(
                            title: Text(
                              k.char,
                              style: const TextStyle(fontSize: 48),
                            ),
                            content: SingleChildScrollView(
                              child: Text(
                                'On-yomi: ${k.onYomi}\nKun-yomi: ${k.kunYomi}\n'
                                'සිංහල: ${k.si}\nEnglish: ${k.en}\n'
                                'උදාහරණ වචනය Example word: ${k.examples}\n'
                                'Level: ${k.level}',
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dialogContext),
                                child: const Text('Close'),
                              ),
                              FilledButton.icon(
                                icon: const Icon(Icons.edit, size: 18),
                                label: const Text('Write / Practice'),
                                onPressed: () {
                                  Navigator.pop(dialogContext);
                                  _openWriting(context, k.char);
                                },
                              ),
                            ],
                          ),
                        ),
                        child: Stack(
                          children: [
                            Positioned(
                              top: 4,
                              right: 4,
                              child: Icon(
                                Icons.edit,
                                size: 13,
                                color: Theme.of(context).colorScheme.outline,
                              ),
                            ),
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        k.char,
                                        style: const TextStyle(
                                          fontSize: 32,
                                          height: 1.1,
                                        ),
                                      ),
                                      Text(
                                        k.si,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          height: 1.2,
                                        ),
                                        maxLines: 1,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

Future<void> _recordReview(
  AppState app,
  String key,
  String type,
  String level,
  int quality,
) async {
  if (app.db == null) return;
  final rows = await app.db!.list(
    'study_progress',
    where: 'item_key = ?',
    args: [key],
  );
  final now = DateTime.now();
  if (rows.isEmpty) {
    final interval = nextReviewIntervalDays(0, 2.5, quality);
    await app.db!.insert('study_progress', {
      'item_key': key,
      'item_type': type,
      'level': level,
      'interval_days': interval,
      'ease': updatedEase(2.5, quality),
      'repetitions': 1,
      'correct': quality > 0 ? 1 : 0,
      'wrong': quality == 0 ? 1 : 0,
      'next_review': fmtDate(now.add(Duration(days: interval))),
    });
  } else {
    final r = rows.first;
    final interval = nextReviewIntervalDays(
      (r['interval_days'] as num?)?.toInt() ?? 0,
      (r['ease'] as num?)?.toDouble() ?? 2.5,
      quality,
    );
    if (r['id'] is! num) return;
    await app.db!.update('study_progress', (r['id'] as num).toInt(), {
      'interval_days': interval,
      'ease': updatedEase((r['ease'] as num?)?.toDouble() ?? 2.5, quality),
      'repetitions': ((r['repetitions'] as num?)?.toInt() ?? 0) + 1,
      'correct': ((r['correct'] as num?)?.toInt() ?? 0) + (quality > 0 ? 1 : 0),
      'wrong': ((r['wrong'] as num?)?.toInt() ?? 0) + (quality == 0 ? 1 : 0),
      'next_review': fmtDate(now.add(Duration(days: interval))),
    });
  }
  app.bump();
}

class _Flashcards extends ConsumerStatefulWidget {
  const _Flashcards({super.key, this.initialLevel = 'N5'});
  final String initialLevel;
  @override
  ConsumerState<_Flashcards> createState() => _FlashState();
}

class _FlashState extends ConsumerState<_Flashcards> {
  int _index = 0;
  bool _show = false;
  bool _grading = false;
  String _deck = 'Vocab'; // Vocab | Kanji | Grammar
  late String? _level = widget.initialLevel;
  bool _inLevel(String l) => _level == null || l == _level;
  List<(String, String, String, String, String)> get _cards => switch (_deck) {
    'Kanji' => [
      for (final k in kanjiData.where((k) => _inLevel(k.level)))
        (
          k.char,
          '${k.onYomi} · ${k.kunYomi}',
          '${k.si} · ${k.en}',
          k.examples,
          k.level,
        ),
    ],
    'Grammar' => [
      for (final g in allGrammarLessons.where((g) => _inLevel(g.level)))
        (
          g.pattern,
          g.title,
          '${g.meaningSi} · ${g.meaningEn}',
          g.exampleJp,
          g.level,
        ),
    ],
    _ => [
      for (final v in vocabData.where((v) => _inLevel(v.level)))
        (
          v.word,
          '${v.reading} · ${v.romaji}',
          '${v.si} · ${v.en}',
          v.example,
          v.level,
        ),
    ],
  };
  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final cards = _cards;
    if (cards.isEmpty) return _empty(context, app.l.t('noData'));
    final card = cards[_index % cards.length];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final d in const ['Vocab', 'Kanji', 'Grammar'])
              ChoiceChip(
                label: Text(d),
                selected: _deck == d,
                onSelected: (_) => setState(() {
                  _deck = d;
                  _index = 0;
                  _show = false;
                }),
              ),
          ],
        ),
        _LevelFilter(
          _level,
          (v) => setState(() {
            _level = v;
            _index = 0;
            _show = false;
          }),
        ),
        const SizedBox(height: 10),
        Text(
          'Card ${(_index % cards.length) + 1} / ${cards.length} · $_deck · ${_level ?? 'All'} · ${card.$5}',
        ),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF16301A), Color(0xFF2F6B26), Color(0xFF7FB069)],
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2F6B26).withValues(alpha: 0.35),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(28),
              onTap: () => setState(() => _show = !_show),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 350),
                      transitionBuilder: (child, anim) => AnimatedBuilder(
                        animation: anim,
                        builder: (_, _) => Transform(
                          alignment: Alignment.center,
                          transform: Matrix4.identity()
                            ..setEntry(3, 2, 0.001)
                            ..rotateY((1 - anim.value) * 1.57),
                          child: child,
                        ),
                      ),
                      child: Column(
                        key: ValueKey('$_deck-$_index-$_show'),
                        children: [
                          Text(
                            card.$1,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 40,
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (_show) ...[
                            Text(
                              card.$2,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Color(0xFFD9F7C6)),
                            ),
                            Text(
                              card.$3,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 18,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              card.$4,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ] else
                            const Text(
                              'Tap to reveal',
                              style: TextStyle(color: Colors.white70),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: _grading || !_show ? null : () => _grade(app, card, 0),
              child: Text(app.l.tr('නැවත', 'Again', 'もう一度')),
            ),
            FilledButton(
              onPressed: _grading || !_show ? null : () => _grade(app, card, 1),
              child: Text(app.l.tr('හොඳයි', 'Good', '良い')),
            ),
            FilledButton.tonal(
              onPressed: _grading || !_show ? null : () => _grade(app, card, 2),
              child: Text(app.l.tr('පහසුයි', 'Easy', '簡単')),
            ),
          ],
        ),
        if (!_show)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              app.l.tr(
                'මුලින් කාඩ්පත ඔබා පිළිතුර බලන්න.',
                'Tap the card to reveal the answer first.',
                'まずカードをタップして答えを見てください。',
              ),
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }

  Future<void> _grade(
    AppState app,
    (String, String, String, String, String) card,
    int quality,
  ) async {
    if (_grading) return;
    setState(() => _grading = true);
    try {
      await _recordReview(
        app,
        '${_deck.toLowerCase()}:${card.$1}',
        _deck.toLowerCase(),
        card.$5,
        quality,
      );
    } catch (_) {
      // Still advance; progress recording is best-effort offline.
    }
    if (!mounted) return;
    setState(() {
      _index = (_index + 1) % _cards.length;
      _show = false;
      _grading = false;
    });
  }
}

class _Quiz extends ConsumerStatefulWidget {
  const _Quiz({super.key, this.initialLevel = 'N5'});
  final String initialLevel;
  @override
  ConsumerState<_Quiz> createState() => _QuizState();
}

class _QuizState extends ConsumerState<_Quiz> {
  final _rng = Random();
  late Vocab _q;
  late List<Vocab> _options;
  String? _feedback;
  bool _answering = false;
  int _score = 0, _total = 0;
  late String? _level = widget.initialLevel;
  List<Vocab> get _pool =>
      vocabData.where((v) => _level == null || v.level == _level).toList();

  @override
  void initState() {
    super.initState();
    _next();
  }

  void _next() {
    final pool = _pool;
    if (pool.isEmpty) return;
    _q = pool[_rng.nextInt(pool.length)];
    final others = pool.where((v) => v.word != _q.word).toList()..shuffle(_rng);
    _options = [_q, ...others.take(3)]..shuffle(_rng);
    _feedback = null;
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (_pool.isEmpty) return _empty(context, app.l.t('noData'));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _LevelFilter(
          _level,
          (v) => setState(() {
            _level = v;
            _next();
          }),
        ),
        Text(
          '${app.l.tr('ලකුණු', 'Score', 'スコア')}: $_score / $_total · ${_level ?? 'All'}',
        ),
        const SizedBox(height: 12),
        Text(
          '「${_q.word}」(${_q.reading}) — meaning? / අර්ථය කුමක්ද?',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        for (final o in _options)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: OutlinedButton(
              onPressed: _feedback != null || _answering
                  ? null
                  : () async {
                      final correct = o.word == _q.word;
                      setState(() => _answering = true);
                      try {
                        await _recordReview(
                          app,
                          'vocab:${_q.word}',
                          'quiz',
                          _q.level,
                          correct ? 1 : 0,
                        );
                      } catch (_) {}
                      if (!mounted) return;
                      setState(() {
                        _answering = false;
                        _total++;
                        if (correct) _score++;
                        _feedback = correct
                            ? '${app.l.tr('නිවැරදියි!', 'Correct!', '正解！')} ${_q.example}'
                            : '${app.l.tr('පිළිතුර', 'Answer', '答え')}: ${_q.si} · ${_q.en}. ${_q.example}';
                      });
                    },
              child: Text('${o.si} · ${o.en}'),
            ),
          ),
        if (_feedback != null) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_feedback!),
            ),
          ),
          FilledButton(
            onPressed: () => setState(_next),
            child: Text(app.l.tr('ඊළඟ', 'Next', '次へ')),
          ),
        ],
      ],
    );
  }
}

/// Syllabus checklist: what the app actually contains per level versus
/// the commonly-cited cumulative JLPT targets. Honest by design — a bar
/// below 100% means content is still missing, not that it is hidden.
class _Syllabus extends StatelessWidget {
  const _Syllabus();
  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      children: [
        _notice(
          context,
          'JLPT publishes no official vocabulary, kanji or grammar list. '
          'Targets below are the commonly-cited cumulative textbook '
          'figures (vocabulary ~800 for N5, ~1500 through N4; grammar '
          '~100/~180; kanji ~100/~300). Counts are the real items in '
          'this app. Adjectives and verbs are part of vocabulary, so '
          'they have no separate target.',
        ),
        for (final s in syllabusChecklist()) _levelCard(context, s),
      ],
    );
  }

  Widget _levelCard(BuildContext context, SyllabusLevel s) {
    final cumulative = s.level == 'N5' ? '' : ' (N5+N4 cumulative)';
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'JLPT ${s.level} syllabus',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            _row(
              context,
              'Vocabulary$cumulative',
              s.cumulativeVocab,
              s.vocabTarget,
              detail: s.level == 'N5' ? null : '${s.level} alone: ${s.vocab}',
            ),
            _subsetRow(context, 'Adjectives', s.adjectives, s.vocab),
            _subsetRow(context, 'Verbs', s.verbs, s.vocab),
            _row(
              context,
              'Grammar$cumulative',
              s.cumulativeGrammar,
              s.grammarTarget,
              detail: s.level == 'N5' ? null : '${s.level} alone: ${s.grammar}',
            ),
            _row(
              context,
              'Kanji$cumulative',
              s.cumulativeKanji,
              s.kanjiTarget,
              detail: s.level == 'N5' ? null : '${s.level} alone: ${s.kanji}',
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    String label,
    int count,
    int target, {
    String? detail,
  }) {
    final pct = target == 0 ? 0 : (count / target * 100).round();
    final done = count >= target;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                done ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 20,
                color: done
                    ? Colors.green
                    : Theme.of(context).colorScheme.outline,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(label)),
              Flexible(
                child: Text(
                  '$count / ~$target ($pct%)',
                  textAlign: TextAlign.end,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (detail != null)
            Padding(
              padding: const EdgeInsets.only(left: 28, top: 2),
              child: Text(detail, style: const TextStyle(fontSize: 12)),
            ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: target == 0 ? 0 : (count / target).clamp(0.0, 1.0),
            minHeight: 8,
            borderRadius: BorderRadius.circular(999),
            semanticsLabel: '$label: $count of about $target',
          ),
        ],
      ),
    );
  }

  /// Adjectives/verbs: count plus their share of this level's vocabulary
  /// (no separate commonly-cited target exists to measure against).
  Widget _subsetRow(
    BuildContext context,
    String label,
    int count,
    int vocabTotal,
  ) {
    final pct = vocabTotal == 0 ? 0 : (count / vocabTotal * 100).round();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.radio_button_unchecked,
                size: 20,
                color: Theme.of(context).colorScheme.outline,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text('$label (in vocabulary)')),
              Text(
                '$count',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 28, top: 2),
            child: Text(
              '$pct% of this level\'s vocabulary; no separate target',
              style: const TextStyle(fontSize: 12),
            ),
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: vocabTotal == 0 ? 0 : (count / vocabTotal).clamp(0.0, 1.0),
            minHeight: 8,
            borderRadius: BorderRadius.circular(999),
            semanticsLabel: '$label: $count',
          ),
        ],
      ),
    );
  }
}

class _Progress extends ConsumerStatefulWidget {
  const _Progress();
  @override
  ConsumerState<_Progress> createState() => _ProgressState();
}

class _ProgressState extends ConsumerState<_Progress> {
  Future<List<Map<String, Object?>>>? _future;
  int? _futureRevision;
  List<Map<String, Object?>>? _lastData;
  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (app.db == null) return _empty(context, app.l.t('noData'));
    if (_future == null || _futureRevision != app.revision) {
      _futureRevision = app.revision;
      _future = app.db!.list('study_progress', orderBy: 'next_review ASC');
    }
    return FutureBuilder<List<Map<String, Object?>>>(
      future: _future,
      initialData: _lastData,
      builder: (context, snap) {
        if (snap.hasData) _lastData = snap.data;
        if (!snap.hasData) {
          if (snap.hasError) return _empty(context, app.l.t('noData'));
          return const Center(child: CircularProgressIndicator());
        }
        final rows = snap.data!;
        final now = DateTime.now();
        final due = rows.where((r) {
          final n = DateTime.tryParse('${r['next_review'] ?? ''}');
          return n == null || !n.isAfter(now);
        }).length;
        final correct = rows.fold<int>(
          0,
          (a, r) => a + ((r['correct'] as num?)?.toInt() ?? 0),
        );
        final wrong = rows.fold<int>(
          0,
          (a, r) => a + ((r['wrong'] as num?)?.toInt() ?? 0),
        );
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (rows.isEmpty) Text(app.l.t('noData')),
            Text(
              '${app.l.tr('ඉගෙනගත් අයිතම', 'Items studied', '学習項目')}: ${rows.length}',
            ),
            Text('${app.l.tr('අද පුනරීක්ෂණ', 'Reviews due', '今日の復習')}: $due'),
            Text(
              '${app.l.tr('නිවැරදි', 'Correct', '正解')}: $correct · ${app.l.tr('වැරදි', 'Wrong', '不正解')}: $wrong',
            ),
            const Divider(),
            for (final l in levels)
              Text(
                '$l: ${rows.where((r) => r['level'] == l).length} items (starter set)',
              ),
            const Divider(),
            for (final r in rows)
              ListTile(
                title: Text('${r['item_key']}'),
                subtitle: Text(
                  'Next review: ${r['next_review']} · interval ${r['interval_days']}d · reps ${r['repetitions']}',
                ),
              ),
          ],
        );
      },
    );
  }
}
