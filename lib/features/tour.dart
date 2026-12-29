import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';

/// Mira, the MyLife OS mascot — a pure-Flutter animated character
/// (no photo): breathing/bouncing body, blinking eyes, waving arm,
/// smiling mouth, rosy cheeks and sparkles. Respects reduce-motion.
class MiraMascot extends ConsumerStatefulWidget {
  const MiraMascot({
    super.key,
    this.size = 160,
    this.alive = false,
    this.thinking = false,
    this.celebrate = false,
  });
  final double size;

  /// Always-alive mode (chat header, Ask Mira pill): gentle endless
  /// bounce/blink/wave. Cheap: painter-only repaint inside a
  /// RepaintBoundary, pauses offstage (TickerMode) and honours
  /// reduce-motion. Default off keeps small avatars still.
  final bool alive;

  /// Thinking mode: faster bounce + thought bubbles.
  final bool thinking;

  /// Brief happy bounce after an answer arrives.
  final bool celebrate;
  @override
  ConsumerState<MiraMascot> createState() => _MiraState();
}

class _MiraState extends ConsumerState<MiraMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  bool _played = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(MiraMascot old) {
    super.didUpdateWidget(old);
    if (old.thinking != widget.thinking ||
        old.celebrate != widget.celebrate ||
        old.alive != widget.alive) {
      _controller.duration = Duration(
        milliseconds: widget.thinking ? 1300 : (widget.celebrate ? 900 : 2400),
      );
      if (widget.alive || widget.thinking || widget.celebrate) {
        _controller.repeat();
      }
    }
  }

  void _playOnce() {
    if (_played || _controller.isAnimating) return;
    _played = true;
    // Three gentle cycles, then rest. An endless 60fps repaint (in the
    // drawer, AI header and feed) made the whole app feel frozen on a
    // low-end phone and prevented the UI from ever settling.
    _controller.repeat(count: 3).whenCompleteOrCancel(() {
      if (mounted) _controller.value = 0.25;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Only the two settings Mira needs — watching the whole AppState
    // rebuilt every mascot on every data change anywhere in the app.
    final mascotOff = ref.watch(
      appStateProvider.select((a) => a.settings['mascot_style'] == 'off'),
    );
    final reduceSetting = ref.watch(
      appStateProvider.select((a) => a.settings['reduce_motion'] == 'true'),
    );
    if (mascotOff) {
      return Icon(Icons.auto_awesome, size: widget.size * 0.5);
    }
    final reduceMotion =
        MediaQuery.disableAnimationsOf(context) || reduceSetting;
    // Small avatars stay perfectly still; only the big tour Mira moves,
    // and only while its ticker is enabled (visible route).
    final tickerOn = TickerMode.valuesOf(context).enabled;
    final animate =
        !reduceMotion &&
        tickerOn &&
        (widget.size >= 100 || widget.alive || widget.thinking);
    if (!reduceMotion && tickerOn && (widget.alive || widget.thinking)) {
      // Always alive, but only while visible: TickerMode mutes the
      // controller automatically when the tab goes offstage.
      if (!_controller.isAnimating) _controller.repeat();
    } else if (animate) {
      _playOnce();
    } else if (_controller.isAnimating) {
      _controller.stop();
    }
    final primary = Theme.of(context).colorScheme.primary;
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          // Painter listens to the controller directly: repaints stay
          // inside this boundary, no widget rebuilds per frame.
          painter: _MiraPainter(
            animation: _controller,
            still: !animate,
            primary: primary,
            thinking: widget.thinking,
            celebrate: widget.celebrate,
          ),
          size: Size.square(widget.size),
        ),
      ),
    );
  }
}

class _MiraPainter extends CustomPainter {
  _MiraPainter({
    required this.animation,
    required this.still,
    required this.primary,
    this.thinking = false,
    this.celebrate = false,
  }) : super(repaint: animation);
  final Animation<double> animation;
  final bool still;
  final Color primary;
  final bool thinking;
  final bool celebrate;
  double get t => still ? 0.25 : animation.value; // 0..1 loop

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final bounce = math.sin(t * math.pi * 2) * w * (celebrate ? 0.055 : 0.02);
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
    // Thought bubbles while thinking.
    if (thinking) {
      for (var i = 0; i < 3; i++) {
        final phase = (t * 2 + i * 0.33) % 1;
        canvas.drawCircle(
          Offset(cx + headR * (0.9 + i * 0.42), headCy - headR * (0.75 + i * 0.4)),
          w * (0.022 + i * 0.016) * (0.7 + phase * 0.5),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.55 + phase * 0.4),
        );
      }
    }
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
  bool shouldRepaint(_MiraPainter old) =>
      old.still != still ||
      old.primary != primary ||
      old.thinking != thinking ||
      old.celebrate != celebrate;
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
  int _generation = 0;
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
      _generation++;
      _tick();
    }
  }

  Future<void> _tick() async {
    final generation = _generation;
    while (mounted &&
        generation == _generation &&
        _shown < widget.text.length) {
      await Future<void>.delayed(const Duration(milliseconds: 24));
      if (!mounted || generation != _generation) return;
      setState(() {
        if (_shown < widget.text.length) _shown++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Text(
      reduce
          ? widget.text
          : widget.text.substring(0, _shown.clamp(0, widget.text.length)),
      style: widget.style,
      textAlign: TextAlign.center,
    );
  }
}

/// Language switcher removed: the interface is always English
/// (user decision 2026-12-29). Kept as a no-op so old call sites
/// stay harmless. AI chat still replies in the user's language.
class LanguageSwitcher extends StatelessWidget {
  const LanguageSwitcher({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

// ---------------------------------------------------------------------------
// Guided tour — English ONLY, like the whole interface.
// ---------------------------------------------------------------------------
const _tourLime = Color(0xFFB8F135);
const _tourLimeDeep = Color(0xFF4D7C0F);
const _tourOnLime = Color(0xFF1E2B06);

class _TourStep {
  const _TourStep(this.icon, this.title, this.body);
  final IconData icon;
  final String title;
  final String body;
}

const _tourSteps = <_TourStep>[
  _TourStep(
    Icons.waving_hand,
    'Hello! I am Mira',
    'Welcome to MyLife OS. Manage your whole life in one app — '
        'let me show you around in a few quick steps.',
  ),
  _TourStep(
    Icons.dashboard,
    'Dashboard',
    'World clock, weather, today\'s tasks, your money and my '
        'suggestions all live here, at a glance.',
  ),
  _TourStep(
    Icons.alarm,
    'Planner & Alarm',
    'Tasks, reminders, a world clock and an alarm with your '
        'choice of sound.',
  ),
  _TourStep(
    Icons.account_balance_wallet,
    'Money Manager',
    'Income and expenses, budgets with what is remaining, and a '
        'monthly PDF report — free, and stored on your phone.',
  ),
  _TourStep(
    Icons.school,
    'Japanese Study',
    'Dictionary, flashcards, stroke-order writing practice and '
        'pronunciation, from N5 to N1.',
  ),
  _TourStep(
    Icons.directions_transit,
    'Transport & Map',
    'Live train information, a map and your current location.',
  ),
  _TourStep(
    Icons.chat_bubble,
    'Chat & AI',
    'Private Nostr chat with no account and no server, encrypted. '
        'If one AI stops, the next takes over automatically.',
  ),
  _TourStep(
    Icons.settings,
    'Settings & Permissions',
    'Free services, backup and Report a problem — permissions are only '
        'asked when they are needed. Ready? Let\'s go!',
  ),
];

class GuidedTour extends ConsumerStatefulWidget {
  const GuidedTour({super.key});
  @override
  ConsumerState<GuidedTour> createState() => _TourState();
}

class _TourState extends ConsumerState<GuidedTour> {
  int _step = 0;
  bool _finishing = false;

  bool get _last => _step == _tourSteps.length - 1;

  void _markDone(AppState app) {
    // setSetting updates the in-memory map synchronously before the
    // async DB write, so the tour will not re-show even if we pop now.
    app.setSetting('tour_done', 'true');
  }

  Future<void> _finish(AppState app) async {
    if (_finishing) return;
    _finishing = true;
    _markDone(app);
    if (mounted && Navigator.canPop(context)) Navigator.pop(context);
  }

  void _next(AppState app) {
    if (_last) {
      _finish(app);
    } else {
      setState(() => _step = (_step + 1).clamp(0, _tourSteps.length - 1));
    }
  }

  void _back() =>
      setState(() => _step = (_step - 1).clamp(0, _tourSteps.length - 1));

  Future<void> _speak(String text) async {
    try {
      final tts = FlutterTts();
      await tts.setLanguage('en-US');
      await tts.speak(text);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final step = _tourSteps[_step];
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final size = MediaQuery.sizeOf(context);
    final mascotSize = size.height < 640 ? 128.0 : 196.0;
    final accent = dark ? _tourLime : _tourLimeDeep;
    return PopScope(
      // System back / swipe must also count as "seen" — otherwise the
      // tour reappears on every launch.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _markDone(app);
      },
      child: Scaffold(
        body: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: dark
                  ? const [Color(0xFF141A10), Color(0xFF0B0D0B)]
                  : const [Color(0xFFF4FBE3), Color(0xFFF2F2F7)],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'Step ${_step + 1} of ${_tourSteps.length}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.volume_up),
                        tooltip: 'Listen',
                        onPressed: () => _speak('${step.title}. ${step.body}'),
                      ),
                      TextButton(
                        onPressed: () => _finish(app),
                        child: const Text('Skip'),
                      ),
                    ],
                  ),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragEnd: (details) {
                        final v = details.primaryVelocity ?? 0;
                        if (v < -240) _next(app);
                        if (v > 240 && _step > 0) _back();
                      },
                      child: LayoutBuilder(
                        builder: (context, constraints) =>
                            SingleChildScrollView(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight: constraints.maxHeight,
                                ),
                                child: Center(
                                  child: AnimatedSwitcher(
                                    duration: reduceMotion
                                        ? Duration.zero
                                        : const Duration(milliseconds: 320),
                                    transitionBuilder: (child, animation) =>
                                        FadeTransition(
                                          opacity: animation,
                                          child: SlideTransition(
                                            position: Tween(
                                              begin: const Offset(0.06, 0),
                                              end: Offset.zero,
                                            ).animate(animation),
                                            child: child,
                                          ),
                                        ),
                                    child: Column(
                                      key: ValueKey(_step),
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        MiraMascot(size: mascotSize),
                                        const SizedBox(height: 16),
                                        Container(
                                          width: double.infinity,
                                          constraints: const BoxConstraints(
                                            maxWidth: 520,
                                          ),
                                          padding: const EdgeInsets.all(22),
                                          decoration: BoxDecoration(
                                            color: dark
                                                ? const Color(0xFF1B1E1B)
                                                : Colors.white,
                                            borderRadius: BorderRadius.circular(
                                              24,
                                            ),
                                            border: Border.all(
                                              color: theme
                                                  .colorScheme
                                                  .outlineVariant
                                                  .withValues(
                                                    alpha: dark ? 0.35 : 0.55,
                                                  ),
                                            ),
                                          ),
                                          child: Column(
                                            children: [
                                              Container(
                                                width: 46,
                                                height: 46,
                                                decoration: BoxDecoration(
                                                  color: accent.withValues(
                                                    alpha: 0.16,
                                                  ),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: Icon(
                                                  step.icon,
                                                  size: 23,
                                                  color: accent,
                                                ),
                                              ),
                                              const SizedBox(height: 14),
                                              Text(
                                                step.title,
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                  fontSize: 23,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: -0.4,
                                                ),
                                              ),
                                              const SizedBox(height: 10),
                                              TypewriterText(
                                                step.body,
                                                key: ValueKey('body-$_step'),
                                                style: TextStyle(
                                                  fontSize: 15.5,
                                                  height: 1.5,
                                                  color: theme
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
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
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < _tourSteps.length; i++)
                        AnimatedContainer(
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 240),
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: i == _step ? 24 : 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: i == _step
                                ? accent
                                : theme.colorScheme.outlineVariant,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(64, 54),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          onPressed: _step == 0 ? null : _back,
                          icon: const Icon(Icons.arrow_back, size: 19),
                          label: const Text('Back'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: _tourLime,
                            foregroundColor: _tourOnLime,
                            minimumSize: const Size(64, 54),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          onPressed: () => _next(app),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  _last ? 'Start' : 'Next',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                _last
                                    ? Icons.rocket_launch
                                    : Icons.arrow_forward,
                                size: 19,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
