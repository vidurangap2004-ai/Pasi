import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/l10n.dart';
import '../core/integrations.dart' show IntegrationException;
import '../core/logic.dart' show fmtDate;
import '../core/stroke_data.dart';
import 'study_data.dart';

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

  @override
  void initState() {
    super.initState();
    _char = widget.initialChar ?? _char;
    _load(_char);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  int _loadGeneration = 0;

  Future<void> _load(String char) async {
    final generation = ++_loadGeneration;
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
      _drawn.clear();
      _feedback = null;
      _step = 0;
      _animProgress = 0;
      _playing = false;
    });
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
        Wrap(
          spacing: 6,
          children: [
            for (final k in kanjiData)
              ChoiceChip(
                label: Text(k.char, style: const TextStyle(fontSize: 18)),
                selected: _char == k.char,
                onSelected: (_) => _load(k.char),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: [
            for (final k in kanaChart.take(15))
              ChoiceChip(
                label: Text(k.hiragana),
                selected: _char == k.hiragana,
                onSelected: (_) => _load(k.hiragana),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _search,
                decoration: const InputDecoration(
                  hintText: 'ඕනෑම අකුරක් Any character (online fetch + cache)',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (v) {
                  final t = v.trim();
                  if (t.isNotEmpty) _load(String.fromCharCode(t.runes.first));
                },
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () {
                final t = _search.text.trim();
                if (t.isNotEmpty) _load(String.fromCharCode(t.runes.first));
              },
              child: Text(l.tr('ගන්න', 'Load', '取得')),
            ),
          ],
        ),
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
            '${_step.clamp(0, data.strokeCount)}/${data.strokeCount}',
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
                  Offset fromLocal(Offset p) => p / size * 109;
                  return GestureDetector(
                    onPanStart: (d) => setState(
                      () => _currentStroke = [fromLocal(d.localPosition)],
                    ),
                    onPanUpdate: (d) => setState(
                      () => _currentStroke?.add(fromLocal(d.localPosition)),
                    ),
                    onPanEnd: (_) => setState(() {
                      if (_currentStroke != null &&
                          _currentStroke!.length > 1) {
                        _drawn.add(_currentStroke!);
                      }
                      _currentStroke = null;
                    }),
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
                label: Text(l.t('delete')),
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
