import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/l10n.dart';
import '../core/integrations.dart' show IntegrationException;
import '../core/logic.dart' show fmtDate;
import '../core/stroke_data.dart';
import 'study_data.dart';

/// Built-in N5/N4 info for [char], or null when the character is not in
/// [kanjiData] (kana, higher-level kanji, anything from search/dictionary).
/// Callers must show an honest fallback for null instead of inventing
/// readings or meanings.
KanjiItem? kanjiInfoFor(String char) {
  for (final k in kanjiData) {
    if (k.char == char) return k;
  }
  return null;
}

/// Kanji/kana stroke-order writing practice.
/// Data: KanjiVG (CC BY-SA 3.0) bundled offline + online fetch/cache.
class StrokePractice extends ConsumerStatefulWidget {
  const StrokePractice({super.key, this.initialChar});
  final String? initialChar;
  @override
  ConsumerState<StrokePractice> createState() => _State();
}

class _State extends ConsumerState<StrokePractice> {
  String _char = '日';
  StrokeChar? _data;
  String? _error;
  bool _loading = true;
  final List<List<Offset>> _drawn = [];
  List<Offset>? _currentStroke;
  int _step = 0; // strokes revealed in step mode
  bool _playing = false;
  double _animProgress = 0; // 0..strokeCount fractional
  double _speed = 1;
  Timer? _timer;
  String? _feedback;
  final _search = TextEditingController();
  final _selectorScroll = ScrollController();

  /// Kanji selector level filter: 'N5', 'N4', or null for all 320.
  String? _levelFilter = 'N5';

  @override
  void initState() {
    super.initState();
    _char = widget.initialChar ?? _char;
    // Open on the level that contains the starting character so the
    // selector shows it selected instead of a wall of all 320 chips.
    _levelFilter = kanjiInfoFor(_char)?.level ?? 'N5';
    _load(_char);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToChar(_char));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    _selectorScroll.dispose();
    super.dispose();
  }

  List<KanjiItem> get _selectorItems => [
    for (final k in kanjiData)
      if (_levelFilter == null || k.level == _levelFilter) k,
  ];

  /// Scrolls the compact horizontal selector so [char] is visible.
  /// Cells are 3 rows tall, ~52px per column (46px cell + 6px gap).
  void _scrollToChar(String char) {
    if (!mounted || !_selectorScroll.hasClients) return;
    final index = _selectorItems.indexWhere((k) => k.char == char);
    if (index < 0) return;
    final target = (index ~/ 3) * 52.0;
    _selectorScroll.jumpTo(
      target.clamp(0, _selectorScroll.position.maxScrollExtent),
    );
  }

  void _loadFromSearch() {
    final t = _search.text.trim();
    if (t.isNotEmpty) _load(String.fromCharCode(t.runes.first));
  }

  int _loadGeneration = 0;

  Future<void> _load(String char) async {
    final generation = ++_loadGeneration;
    if (!mounted) return;
    // Show the new character (and its readings/meaning) immediately, even
    // while stroke data loads or if that load fails.
    final info = kanjiInfoFor(char);
    final filterChanged =
        info != null && _levelFilter != null && _levelFilter != info.level;
    setState(() {
      _char = char;
      if (filterChanged) _levelFilter = info.level;
      _loading = true;
      _error = null;
      _drawn.clear();
      _currentStroke = null;
      _feedback = null;
      _step = 0;
      _animProgress = 0;
      _playing = false;
    });
    if (filterChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToChar(char));
    }
    _timer?.cancel();
    try {
      final data = await StrokeData.load(char);
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _char = char;
          _data = data;
          _loading = false;
        });
      }
    } on IntegrationException catch (e) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    } catch (e) {
      // Any other load failure must clear the spinner, not hang forever.
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  void _togglePlay() {
    if (_playing) {
      _timer?.cancel();
      setState(() => _playing = false);
      return;
    }
    final total = _data?.strokeCount ?? 0;
    if (_animProgress >= total) _animProgress = 0;
    setState(() => _playing = true);
    _timer = Timer.periodic(const Duration(milliseconds: 40), (t) {
      if (!mounted) return;
      setState(() {
        _animProgress += 0.04 * _speed;
        _step = _animProgress.ceil().clamp(0, total);
        if (_animProgress >= total) {
          _animProgress = total.toDouble();
          _playing = false;
          t.cancel();
        }
      });
    });
  }

  Future<void> _check() async {
    final data = _data;
    if (data == null) return;
    final l = L10n(ref.read(appStateProvider).language);
    if (_drawn.isEmpty) {
      // Do not record a failed attempt for an accidental tap.
      setState(
        () => _feedback = l.tr(
          'මුලින් අකුර අඳින්න.',
          'Draw the character first.',
          'まず文字を書いてください。',
        ),
      );
      return;
    }
    final result = scoreStrokes(data.polylines, _drawn);
    setState(() {
      _feedback =
          'ලකුණු Score: ${result.score}/100\n${result.feedback.join('\n')}';
    });
    // Save practice progress (skipped if the DB failed to open).
    final app = ref.read(appStateProvider);
    final db = app.db;
    if (db == null) return;
    final key = 'writing:$_char';
    final List<Map<String, Object?>> rows;
    try {
      rows = await db.list(
        'study_progress',
        where: 'item_key = ?',
        args: [key],
      );
      final now = DateTime.now();
      final passed = result.score >= 60;
      if (rows.isEmpty) {
        await db.insert('study_progress', {
          'item_key': key,
          'item_type': 'writing',
          'level': '',
          'interval_days': passed ? 1 : 0,
          'ease': 2.5,
          'repetitions': 1,
          'correct': passed ? 1 : 0,
          'wrong': passed ? 0 : 1,
          'next_review': fmtDate(now.add(Duration(days: passed ? 1 : 0))),
        });
      } else {
        final r = rows.first;
        await db.update('study_progress', (r['id'] as num).toInt(), {
          'repetitions': ((r['repetitions'] as num?)?.toInt() ?? 0) + 1,
          'correct': ((r['correct'] as num?)?.toInt() ?? 0) + (passed ? 1 : 0),
          'wrong': ((r['wrong'] as num?)?.toInt() ?? 0) + (passed ? 0 : 1),
          'next_review': fmtDate(now.add(Duration(days: passed ? 1 : 0))),
        });
      }
      app.bump();
    } catch (_) {
      // Progress saving is best-effort; the score feedback already showed.
    }
  }

  /// Readings/meaning for the selected character from the built-in data.
  /// Characters outside the N5/N4 list (search, dictionary, kana) get an
  /// honest note — never invented readings.
  Widget _infoCard(BuildContext context) {
    final info = kanjiInfoFor(_char);
    final kana = kanaChart
        .where((k) => k.hiragana == _char || k.katakana == _char)
        .firstOrNull;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _char,
              style: const TextStyle(fontSize: 44, height: 1.1),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: info != null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${info.level} · On-yomi: ${info.onYomi} · '
                          'Kun-yomi: ${info.kunYomi}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text('සිංහල: ${info.si}'),
                        Text('English: ${info.en}'),
                        Text('උදාහරණ වචනය Example word: ${info.examples}'),
                      ],
                    )
                  : Text(
                      kana != null
                          ? 'Kana: ${kana.hiragana} / ${kana.katakana} · '
                                'Romaji: ${kana.romaji}'
                          : 'මෙම අකුර built-in N5/N4 ලැයිස්තුවේ නැත — '
                                'කියවීම/අර්ථය මෙහි පෙන්වන්නේ නැත. '
                                'Not in the built-in N5/N4 list, so no '
                                'reading/meaning is shown here; check the '
                                'Dictionary tab. Stroke practice still '
                                'works when KanjiVG data is available.',
                    ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n(ref.watch(appStateProvider.select((a) => a.language)));
    final data = _data;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(
          l.tr(
            'අකුරු ලිවීම (ඉරි පිළිවෙළ)',
            'Writing practice (stroke order)',
            '書き取り練習（筆順）',
          ),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Text(
          'ඉරි පිළිවෙළ බලලා ඇඟිල්ලෙන් අඳින්න. දත්ත: KanjiVG (CC BY-SA 3.0), '
          'offline වැඩ කරයි.',
        ),
        const SizedBox(height: 8),
        // Level filter first: 320 kanji as one Wrap filled the whole
        // screen. The selector below is a compact 3-row horizontal grid.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final level in const <String?>['N5', 'N4', null])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(
                      level == null
                          ? 'All (${kanjiData.length})'
                          : '$level (${kanjiData.where((k) => k.level == level).length})',
                    ),
                    selected: _levelFilter == level,
                    onSelected: (_) {
                      setState(() => _levelFilter = level);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        // Keep the selected character visible, or start
                        // the new level from its first kanji.
                        if (_selectorItems.any((k) => k.char == _char)) {
                          _scrollToChar(_char);
                        } else if (_selectorScroll.hasClients) {
                          _selectorScroll.jumpTo(0);
                        }
                      });
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 150,
          child: GridView.builder(
            controller: _selectorScroll,
            scrollDirection: Axis.horizontal,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              childAspectRatio: 1,
            ),
            itemCount: _selectorItems.length,
            itemBuilder: (context, i) {
              final k = _selectorItems[i];
              final selected = _char == k.char;
              final scheme = Theme.of(context).colorScheme;
              return Material(
                color: selected
                    ? scheme.primaryContainer
                    : scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _load(k.char),
                  child: Center(
                    child: Text(
                      k.char,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: selected
                            ? FontWeight.w800
                            : FontWeight.normal,
                        color: selected
                            ? scheme.onPrimaryContainer
                            : scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final k in kanaChart.take(15))
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(k.hiragana),
                    selected: _char == k.hiragana,
                    onSelected: (_) => _load(k.hiragana),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText:
                      'ඕනෑම අකුරක් Any character (first character is used)',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _loadFromSearch(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _loadFromSearch,
              child: Text(l.tr('ගන්න', 'Load', '取得')),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _infoCard(context),
        const SizedBox(height: 12),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (data != null) ...[
          Text(
            '$_char · ඉරි ${data.strokeCount} ක් · පෙන්වන ඉර: '
            '${_step.clamp(0, data.strokeCount)}/${data.strokeCount} · '
            'ඇඟිල්ලෙන් ලා පැහැති අකුර උඩ අඳින්න (draw with your finger '
            'over the faint ghost outline)',
          ),
          const SizedBox(height: 8),
          AspectRatio(
            aspectRatio: 1,
            child: Card(
              margin: EdgeInsets.zero,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = constraints.maxWidth;
                  Offset toLocal(Offset p) => p / 109 * size;
                  Offset fromLocal(Offset p) {
                    final v = p / size * 109;
                    return Offset(
                      v.dx.clamp(0, 109),
                      v.dy.clamp(0, 109),
                    );
                  }

                  // Raw pointer events, not a pan gesture: inside the
                  // page ListView a pan recognizer can lose the gesture
                  // arena to scrolling, eating the user's strokes.
                  // The canvas is a drawing surface; the page still
                  // scrolls from anywhere outside it.
                  void finishStroke() => setState(() {
                    if (_currentStroke != null &&
                        _currentStroke!.length > 1) {
                      _drawn.add(_currentStroke!);
                    }
                    _currentStroke = null;
                  });
                  return Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (d) => setState(
                      () => _currentStroke = [fromLocal(d.localPosition)],
                    ),
                    onPointerMove: (d) => setState(
                      () => _currentStroke?.add(fromLocal(d.localPosition)),
                    ),
                    onPointerUp: (_) => finishStroke(),
                    onPointerCancel: (_) => finishStroke(),
                    child: CustomPaint(
                      size: Size.square(size),
                      painter: _StrokePainter(
                        data: data,
                        animProgress: _animProgress,
                        step: _step,
                        drawn: [..._drawn, ?_currentStroke],
                        toLocal: toLocal,
                        colors: Theme.of(context).colorScheme,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton.icon(
                icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                label: Text(
                  _playing
                      ? l.t('pause')
                      : l.tr('ඉරි පිළිවෙළ බලන්න', 'Watch strokes', '筆順を見る'),
                ),
                onPressed: data.strokeCount == 0 ? null : _togglePlay,
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.skip_previous),
                label: Text(l.tr('පෙර ඉර', 'Prev stroke', '前の画')),
                onPressed: () => setState(() {
                  _timer?.cancel();
                  _playing = false;
                  _step = (_step - 1).clamp(0, data.strokeCount);
                  _animProgress = _step.toDouble();
                }),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.skip_next),
                label: Text(l.tr('ඊළඟ ඉර', 'Next stroke', '次の画')),
                onPressed: () => setState(() {
                  _timer?.cancel();
                  _playing = false;
                  _step = (_step + 1).clamp(0, data.strokeCount);
                  _animProgress = _step.toDouble();
                }),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.undo),
                label: Text(l.tr('අහෝසි කරන්න', 'Undo', '取り消し')),
                onPressed: _drawn.isEmpty
                    ? null
                    : () => setState(() => _drawn.removeLast()),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.clear),
                label: Text(l.tr('මකන්න', 'Clear', '消す')),
                onPressed: () => setState(() {
                  _drawn.clear();
                  _feedback = null;
                }),
              ),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.check_circle),
                label: Text(l.tr('පරීක්ෂා කරන්න', 'Check', 'チェック')),
                onPressed: _check,
              ),
            ],
          ),
          Row(
            children: [
              Text(l.tr('වේගය', 'Speed', '速度')),
              Expanded(
                child: Slider(
                  value: _speed,
                  min: 0.4,
                  max: 2.4,
                  divisions: 10,
                  label: '${_speed.toStringAsFixed(1)}x',
                  onChanged: (v) => setState(() => _speed = v),
                ),
              ),
            ],
          ),
          if (_feedback != null)
            Card(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_feedback!),
              ),
            ),
        ],
      ],
    );
  }
}

class _StrokePainter extends CustomPainter {
  _StrokePainter({
    required this.data,
    required this.animProgress,
    required this.step,
    required this.drawn,
    required this.toLocal,
    required this.colors,
  });
  final StrokeChar data;
  final double animProgress;
  final int step;
  final List<List<Offset>> drawn;
  final Offset Function(Offset) toLocal;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = colors.outlineVariant
      ..strokeWidth = 1;
    // 十字 guide + border
    canvas.drawRect(Offset.zero & size, grid..style = PaintingStyle.stroke);
    canvas.drawLine(
      Offset(size.width / 2, 0),
      Offset(size.width / 2, size.height),
      grid,
    );
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      grid,
    );
    canvas.drawLine(
      Offset.zero,
      Offset(size.width, size.height),
      grid..color = colors.outlineVariant.withValues(alpha: 0.4),
    );
    canvas.drawLine(Offset(size.width, 0), Offset(0, size.height), grid);

    final polylines = data.polylines;
    // Ghost: full character faint
    final ghost = Paint()
      ..color = colors.onSurface.withValues(alpha: 0.12)
      ..strokeWidth = size.width / 109 * 5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final line in polylines) {
      _drawLine(canvas, line, ghost);
    }
    // Revealed strokes (animation/step), current highlighted
    final revealed = animProgress.ceil().clamp(0, polylines.length);
    for (var s = 0; s < revealed; s++) {
      final isCurrent = s == revealed - 1 && animProgress < polylines.length;
      final paint = Paint()
        ..color = isCurrent ? colors.primary : colors.onSurface
        ..strokeWidth = size.width / 109 * 4.2
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      var line = polylines[s];
      if (isCurrent && animProgress % 1 != 0) {
        final keep = (line.length * (animProgress % 1)).ceil().clamp(
          2,
          line.length,
        );
        line = line.sublist(0, keep);
      }
      _drawLine(canvas, line, paint);
      // Start dot + number for current stroke
      if (isCurrent && line.isNotEmpty) {
        canvas.drawCircle(
          toLocal(line.first),
          6,
          Paint()..color = colors.error,
        );
      }
      if (s < data.numbers.length) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${s + 1}',
            style: TextStyle(
              color: colors.primary,
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, toLocal(data.numbers[s]));
      }
    }
    // User drawing
    final userPaint = Paint()
      ..color = colors.tertiary
      ..strokeWidth = size.width / 109 * 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final line in drawn) {
      _drawLine(canvas, line, userPaint);
    }
  }

  void _drawLine(Canvas canvas, List<Offset> line, Paint paint) {
    if (line.length < 2) return;
    final path = Path()..moveTo(toLocal(line.first).dx, toLocal(line.first).dy);
    for (final p in line.skip(1)) {
      final l = toLocal(p);
      path.lineTo(l.dx, l.dy);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _StrokePainter old) => true;
}
