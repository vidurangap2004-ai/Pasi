import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';

/// Mira, the MyLife OS mascot — a pure-Flutter animated character
/// (no photo): breathing/bouncing body, blinking eyes, waving arm,
/// smiling mouth, rosy cheeks and sparkles. Respects reduce-motion.
class MiraMascot extends ConsumerStatefulWidget {
  const MiraMascot({super.key, this.size = 160});
  final double size;
  @override
  ConsumerState<MiraMascot> createState() => _MiraState();
}

class _MiraState extends ConsumerState<MiraMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (app.settings['mascot_style'] == 'off') {
      return Icon(Icons.auto_awesome, size: widget.size * 0.5);
    }
    final reduceMotion =
        MediaQuery.disableAnimationsOf(context) ||
        app.settings['reduce_motion'] == 'true';
    if (reduceMotion) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
    final primary = Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = reduceMotion ? 0.25 : _controller.value;
          return CustomPaint(
            painter: _MiraPainter(t: t, primary: primary),
            size: Size.square(widget.size),
          );
        },
      ),
    );
  }
}

class _MiraPainter extends CustomPainter {
  _MiraPainter({required this.t, required this.primary});
  final double t; // 0..1 loop
  final Color primary;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final bounce = math.sin(t * math.pi * 2) * w * 0.02;
    final cx = w / 2;
    final headCy = w * 0.42 + bounce;
    final headR = w * 0.27;
    final skin = Paint()..color = const Color(0xFFFFDFC4);
    final hair = Paint()..color = const Color(0xFF5D4037);
    final dress = Paint()..color = primary;

    // Soft shadow.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, w * 0.94),
        width: w * 0.5,
        height: w * 0.07,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.15),
    );
    // Dress/body (rounded trapezoid via path).
    final body = Path()
      ..moveTo(cx - w * 0.13, headCy + headR * 0.85)
      ..lineTo(cx + w * 0.13, headCy + headR * 0.85)
      ..lineTo(cx + w * 0.24, w * 0.92 + bounce)
      ..quadraticBezierTo(
        cx,
        w * 0.98 + bounce,
        cx - w * 0.24,
        w * 0.92 + bounce,
      )
      ..close();
    canvas.drawPath(body, dress);
    // Waving arm (right), rotates back and forth.
    final wave = math.sin(t * math.pi * 4) * 0.5;
    final shoulder = Offset(cx + w * 0.14, headCy + headR * 0.95);
    final hand = Offset(
      shoulder.dx + w * 0.16 * math.cos(-0.9 + wave),
      shoulder.dy + w * 0.16 * math.sin(-0.9 + wave),
    );
    canvas.drawLine(
      shoulder,
      hand,
      Paint()
        ..color = const Color(0xFFFFDFC4)
        ..strokeWidth = w * 0.055
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(hand, w * 0.045, skin);
    // Left arm resting.
    canvas.drawLine(
      Offset(cx - w * 0.14, headCy + headR * 0.95),
      Offset(cx - w * 0.22, w * 0.78 + bounce),
      Paint()
        ..color = const Color(0xFFFFDFC4)
        ..strokeWidth = w * 0.055
        ..strokeCap = StrokeCap.round,
    );
    // Hair back + face.
    canvas.drawCircle(Offset(cx, headCy - headR * 0.08), headR * 1.12, hair);
    canvas.drawCircle(Offset(cx, headCy + headR * 0.12), headR * 0.92, skin);
    // Hair fringe.
    canvas.drawArc(
      Rect.fromCircle(
        center: Offset(cx, headCy - headR * 0.05),
        radius: headR * 0.95,
      ),
      math.pi,
      math.pi,
      true,
      hair,
    );
    // Flower hair clip.
    final clip = Offset(cx + headR * 0.72, headCy - headR * 0.62);
    for (var i = 0; i < 5; i++) {
      final a = i * math.pi * 2 / 5 + t * math.pi * 2;
      canvas.drawCircle(
        clip + Offset(math.cos(a), math.sin(a)) * w * 0.028,
        w * 0.026,
        Paint()..color = const Color(0xFFF48FB1),
      );
    }
    canvas.drawCircle(clip, w * 0.02, Paint()..color = Colors.amber);
    // Eyes (blink near end of each loop).
    final blink = (t > 0.92 && t < 0.98) ? 0.12 : 1.0;
    final eyeY = headCy + headR * 0.18;
    for (final dx in [-0.36, 0.36]) {
      final eye = Offset(cx + headR * dx, eyeY);
      canvas.drawOval(
        Rect.fromCenter(
          center: eye,
          width: w * 0.055,
          height: w * 0.075 * blink,
        ),
        Paint()..color = const Color(0xFF263238),
      );
      if (blink > 0.5) {
        canvas.drawCircle(
          eye + Offset(w * 0.012, -w * 0.014),
          w * 0.013,
          Paint()..color = Colors.white,
        );
      }
    }
    // Cheeks + smile.
    for (final dx in [-0.58, 0.58]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx + headR * dx, headCy + headR * 0.45),
          width: w * 0.09,
          height: w * 0.05,
        ),
        Paint()..color = const Color(0xFFF8BBD0).withValues(alpha: 0.8),
      );
    }
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(cx, headCy + headR * 0.38),
        width: w * 0.14,
        height: w * 0.11,
      ),
      0.15 * math.pi,
      0.7 * math.pi,
      false,
      Paint()
        ..color = const Color(0xFFAD1457)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.016
        ..strokeCap = StrokeCap.round,
    );
    // Sparkles.
    for (var i = 0; i < 4; i++) {
      final phase = (t + i * 0.25) % 1;
      final pos = Offset(
        w * (0.12 + 0.25 * i),
        w * 0.16 - phase * w * 0.08 + (i.isEven ? 0 : w * 0.1),
      );
      final r = w * 0.02 * (0.6 + phase);
      final star = Path()
        ..moveTo(pos.dx, pos.dy - r)
        ..lineTo(pos.dx + r * 0.35, pos.dy - r * 0.35)
        ..lineTo(pos.dx + r, pos.dy)
        ..lineTo(pos.dx + r * 0.35, pos.dy + r * 0.35)
        ..lineTo(pos.dx, pos.dy + r)
        ..lineTo(pos.dx - r * 0.35, pos.dy + r * 0.35)
        ..lineTo(pos.dx - r, pos.dy)
        ..lineTo(pos.dx - r * 0.35, pos.dy - r * 0.35)
        ..close();
      canvas.drawPath(
        star,
        Paint()..color = Colors.amber.withValues(alpha: 1 - phase),
      );
    }
  }

  @override
  bool shouldRepaint(_MiraPainter old) => old.t != t || old.primary != primary;
}

/// Typewriter speech-bubble text (instant when reduce-motion).
class TypewriterText extends StatefulWidget {
  const TypewriterText(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;
  @override
  State<TypewriterText> createState() => _TypewriterState();
}

class _TypewriterState extends State<TypewriterText> {
  int _shown = 0;
  @override
  void initState() {
    super.initState();
    _tick();
  }

  @override
  void didUpdateWidget(TypewriterText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _shown = 0;
      _tick();
    }
  }

  Future<void> _tick() async {
    while (mounted && _shown < widget.text.length) {
      await Future<void>.delayed(const Duration(milliseconds: 24));
      if (!mounted) return;
      setState(() => _shown++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Text(
      reduce ? widget.text : widget.text.substring(0, _shown),
      style: widget.style,
      textAlign: TextAlign.center,
    );
  }
}

/// Language switcher: සිංහල | English | 日本語, instant + persisted.
class LanguageSwitcher extends ConsumerWidget {
  const LanguageSwitcher({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    return SegmentedButton<String>(
      showSelectedIcon: false,
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.padded,
        minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 10),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      segments: [
        ButtonSegment(value: 'si', label: Text(compact ? 'සිං' : 'සිංහල')),
        const ButtonSegment(value: 'en', label: Text('EN')),
        ButtonSegment(value: 'ja', label: Text(compact ? '日本' : '日本語')),
      ],
      selected: {app.language},
      onSelectionChanged: (selection) =>
          app.setSetting('language', selection.first),
    );
  }
}

const _tourSteps = <Map<String, (String, String)>>[
  {
    'si': (
      'ආයුබෝවන්! මම Mira 🌸',
      'MyLife OS වෙත සාදරයෙන් පිළිගනිමු. එක ඇප් එකකින් ඔබේ මුළු ජීවිතයම කළමනාකරණය කරමු!',
    ),
    'en': (
      'Hello! I am Mira 🌸',
      'Welcome to MyLife OS. Manage your whole life in one app!',
    ),
    'ja': ('こんにちは！ミラです 🌸', 'MyLife OSへようこそ。ひとつのアプリで生活すべてを管理しましょう！'),
  },
  {
    'si': (
      'මුල් පිටුව Dashboard',
      'ලෝක ඔරලෝසුව, කාලගුණය, අද කාර්යයන්, මුදල් සහ මගේ යෝජනා මෙහි පෙනේ.',
    ),
    'en': (
      'Dashboard',
      'World clock, weather, today\'s tasks, money and my suggestions live here.',
    ),
    'ja': ('ダッシュボード', '世界時計、天気、今日のタスク、お金、私の提案がここにあります。'),
  },
  {
    'si': (
      'සැලසුම්කරු සහ එලාම්',
      'කාර්යයන්, මතක් කිරීම්, ලෝක ඔරලෝසුව සහ ශබ්දය තෝරන්න පුළුවන් එලාම් එක.',
    ),
    'en': (
      'Planner & Alarm',
      'Tasks, reminders, world clock and an alarm with your choice of sound.',
    ),
    'ja': ('プランナーとアラーム', 'タスク、リマインダー、世界時計、音を選べるアラーム。'),
  },
  {
    'si': (
      'මුදල් කළමනාකරු',
      'ආදායම්/වියදම්, අයවැය, ඉතිරි මුදල, මාසික PDF වාර්තාව — සියල්ල නොමිලේ, දුරකථනය තුළ.',
    ),
    'en': (
      'Money Manager',
      'Income/expenses, budgets, remaining amounts and a monthly PDF report — free, on-device.',
    ),
    'ja': ('お金マネージャー', '収入・支出、予算、残り金額、月次PDFレポート。無料で端末内保存。'),
  },
  {
    'si': (
      'ජපන් අධ්‍යාපනය',
      'ශබ්දකෝෂය, flashcards, අකුරු ලිවීමේ පුහුණුව සහ උච්චාරණය.',
    ),
    'en': (
      'Japanese Study',
      'Dictionary, flashcards, stroke-order writing practice and pronunciation.',
    ),
    'ja': ('日本語学習', '辞書、フラッシュカード、書き順練習、発音。'),
  },
  {
    'si': (
      'ප්‍රවාහනය සහ සිතියම',
      'සජීවී දුම්රිය තොරතුරු, සිතියම සහ ඔබ ඉන්න තැන.',
    ),
    'en': ('Transport & Map', 'Live train information, map and your location.'),
    'ja': ('交通と地図', 'リアルタイム電車情報、地図、現在地。'),
  },
  {
    'si': (
      'චැට් සහ AI',
      'Nostr චැට් එක ගිණුමක් නැතිව, encrypted. AI එකක් නැවතුණොත් ඊළඟ එක ස්වයංක්‍රීයව වැඩ කරයි.',
    ),
    'en': (
      'Chat & AI',
      'Nostr chat with no account, encrypted. If one AI stops, the next takes over automatically.',
    ),
    'ja': ('チャットとAI', 'アカウント不要の暗号化Nostrチャット。AIが止まれば次が自動で引き継ぎます。'),
  },
  {
    'si': (
      'සැකසුම් සහ අවසර',
      'භාෂාව, නොමිලේ සේවා, backup — අවසර ඉල්ලන්නේ අවශ්‍ය විට පමණි. සූදානම්ද? යමු! 🚀',
    ),
    'en': (
      'Settings & Permissions',
      'Language, free services, backup — permissions only when needed. Ready? Let\'s go! 🚀',
    ),
    'ja': ('設定と許可', '言語、無料サービス、バックアップ。許可は必要な時だけ。準備はいい？行きましょう！🚀'),
  },
];

class GuidedTour extends ConsumerStatefulWidget {
  const GuidedTour({super.key});
  @override
  ConsumerState<GuidedTour> createState() => _TourState();
}

class _TourState extends ConsumerState<GuidedTour> {
  int _step = 0;

  Future<void> _finish(AppState app) async {
    await app.setSetting('tour_done', 'true');
    if (mounted) Navigator.pop(context);
  }

  Future<void> _speak(String text, String lang) async {
    try {
      final tts = FlutterTts();
      await tts.setLanguage(
        lang == 'ja'
            ? 'ja-JP'
            : lang == 'si'
            ? 'si-LK'
            : 'en-US',
      );
      await tts.speak(text);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final lang = app.language;
    final (title, body) = _tourSteps[_step][lang] ?? _tourSteps[_step]['si']!;
    final last = _step == _tourSteps.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              const LanguageSwitcher(),
              const Spacer(),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0.08, 0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: Column(
                  key: ValueKey(_step),
                  children: [
                    const MiraMascot(size: 200),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        children: [
                          Text(
                            title,
                            style: Theme.of(context).textTheme.titleLarge,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 8),
                          TypewriterText(body),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _tourSteps.length; i++)
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == _step ? 22 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _step
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
              const Spacer(),
              Row(
                children: [
                  TextButton(
                    onPressed: () => _finish(app),
                    child: Text(
                      lang == 'ja'
                          ? 'スキップ'
                          : lang == 'en'
                          ? 'Skip'
                          : 'මඟහරින්න',
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.volume_up),
                    tooltip: 'Listen',
                    onPressed: () => _speak('$title. $body', lang),
                  ),
                  const Spacer(),
                  if (_step > 0)
                    OutlinedButton(
                      onPressed: () => setState(() => _step--),
                      child: Text(
                        lang == 'ja'
                            ? '戻る'
                            : lang == 'en'
                            ? 'Back'
                            : 'ආපසු',
                      ),
                    ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      if (last) {
                        _finish(app);
                      } else {
                        setState(() => _step++);
                      }
                    },
                    child: Text(
                      last
                          ? (lang == 'ja'
                                ? '始める'
                                : lang == 'en'
                                ? 'Start'
                                : 'ආරම්භ කරන්න')
                          : (lang == 'ja'
                                ? '次へ'
                                : lang == 'en'
                                ? 'Next'
                                : 'ඊළඟ'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
