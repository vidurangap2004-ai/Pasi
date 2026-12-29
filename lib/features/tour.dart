import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';

/// Mira, the MyLife OS mascot (original character).
/// Style from Settings: realistic (default) / cute / off.
/// Lifelike pure-Flutter animation: breathing scale, gentle float/sway,
/// Ken Burns pan-zoom, parallax sparkles, soft shadow. Respects
/// reduce-motion (system accessibility + in-app setting).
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
    duration: const Duration(milliseconds: 4200),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final style = app.settings['mascot_style'] ?? 'realistic';
    if (style == 'off') {
      return Icon(Icons.auto_awesome, size: widget.size * 0.5);
    }
    final reduceMotion =
        MediaQuery.disableAnimationsOf(context) ||
        app.settings['reduce_motion'] == 'true';
    if (reduceMotion) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
    final asset = style == 'cute'
        ? 'assets/images/mascot_mira.webp'
        : 'assets/images/mascot_mira_realistic.webp';
    final image = Image.asset(
      asset,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) =>
          Icon(Icons.auto_awesome, size: widget.size * 0.6),
    );
    if (reduceMotion) return image;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_controller.value);
        final breathing = 1.0 + 0.018 * t; // slow breathing
        final kenBurns = 1.04 + 0.05 * t; // pan-zoom
        return Stack(
          alignment: Alignment.center,
          children: [
            // Soft shadow that breathes with her.
            Positioned(
              bottom: 2,
              child: Container(
                width: widget.size * (0.55 - 0.06 * t),
                height: widget.size * 0.07,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.18 - 0.05 * t),
                  borderRadius: BorderRadius.circular(100),
                ),
              ),
            ),
            // Parallax sparkles.
            for (var i = 0; i < 6; i++)
              Positioned(
                left:
                    widget.size *
                    (0.08 + 0.16 * i) *
                    (1 + 0.03 * math.sin(t * math.pi + i)),
                top:
                    widget.size * (0.12 + 0.11 * (i % 3)) -
                    14 * ((t + i * 0.17) % 1),
                child: Opacity(
                  opacity: 0.25 + 0.55 * ((t + i * 0.23) % 1),
                  child: Icon(
                    Icons.star,
                    size: 10 + (i % 3) * 4,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            Transform.translate(
              offset: Offset(3 * math.sin(t * math.pi), -9 * t),
              child: Transform.rotate(
                angle: 0.015 * math.sin(t * math.pi),
                child: Transform.scale(
                  scale: breathing,
                  child: ClipRect(
                    child: Transform.scale(
                      scale: kenBurns,
                      alignment: Alignment(-0.25 + 0.5 * t, -0.15 + 0.3 * t),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      child: image,
    );
  }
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
  const LanguageSwitcher({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    return SegmentedButton<String>(
      showSelectedIcon: false,
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      segments: const [
        ButtonSegment(value: 'si', label: Text('සිංහල')),
        ButtonSegment(value: 'en', label: Text('English')),
        ButtonSegment(value: 'ja', label: Text('日本語')),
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
