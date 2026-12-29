import 'dart:async';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/services.dart' show HapticFeedback, SystemNavigator;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import 'core/app_state.dart';
import 'core/l10n.dart';
import 'core/notifications.dart';
import 'features/ai_settings.dart';
import 'features/dashboard.dart';
import 'features/extras.dart' show GlobalSearchScreen;
import 'features/feed_screen.dart' show FeedScreen;
import 'features/games.dart' show GamesScreen;
import 'features/tour.dart' show GuidedTour, MiraMascot;
import 'features/finance.dart';
import 'features/generic_module.dart'
    show disposeControllersLater, parseAmount;
import 'features/modules.dart';
import 'features/planner.dart';
import 'features/study.dart';

/// Incremented by the error screen's Retry button; MyLifeApp rebuilds
/// the Shell with a fresh key so a build crash is never a dead end
/// (user saw a black "Something went wrong" screen with no way out
/// when pressing back / after adding an item).
final shellReset = ValueNotifier<int>(0);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Global error handling: never crash on an uncaught async error;
  // show a friendly retry screen instead of a red error box.
  FlutterError.onError = (details) {
    debugPrint('Flutter error: ${details.exception}');
  };
  ErrorWidget.builder = recoverableErrorWidget;
  runZonedGuarded(
    () => runApp(const ProviderScope(child: MyLifeApp())),
    (error, stack) => debugPrint('Uncaught error: $error'),
  );
}

Widget recoverableErrorWidget(FlutterErrorDetails details) => Material(
    color: const Color(0xFF0B0F0B),
    // Full-width always: an error inside a Row/PageView/grid cell must
    // never render as a narrow squeezed column (user screenshot).
    child: SizedBox.expand(
      child: LayoutBuilder(
        builder: (context, c) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: c.maxWidth.isFinite ? c.maxWidth : 320,
              minHeight: c.maxHeight.isFinite ? c.maxHeight : 0,
            ),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.warning_amber, size: 48, color: Color(0xFFB6F09C)),
                    const SizedBox(height: 16),
                    const Text('Something went wrong. Your data is safe.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white, fontSize: 17)),
                    const SizedBox(height: 20),
                    FilledButton(onPressed: () => shellReset.value++, child: const Text('Retry')),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

class ModuleDef {
  const ModuleDef(this.key, this.icon, this.builder);
  final String key;
  final IconData icon;
  final Widget Function(void Function(int) goTo) builder;
}

final modules = <ModuleDef>[
  ModuleDef('dashboard', Icons.dashboard, (go) => DashboardScreen(goTo: go)),
  ModuleDef('planner', Icons.event_note, (_) => const PlannerScreen()),
  ModuleDef(
    'finance',
    Icons.account_balance_wallet,
    (_) => const FinanceScreen(),
  ),
  ModuleDef('study', Icons.school, (_) => const StudyScreen()),
  ModuleDef('documents', Icons.folder, (_) => const DocumentsScreen()),
  ModuleDef('work', Icons.work, (_) => const WorkScreen()),
  ModuleDef('transport', Icons.train, (_) => const TransportScreen()),
  ModuleDef('food', Icons.restaurant, (_) => const FoodScreen()),
  ModuleDef('wellness', Icons.favorite, (_) => const WellnessScreen()),
  ModuleDef('phone', Icons.phone_android, (_) => const PhoneScreen()),
  ModuleDef('communication', Icons.message, (_) => const CommunicationScreen()),
  ModuleDef('library', Icons.library_books, (_) => const LibraryScreen()),
  ModuleDef('travel', Icons.flight, (_) => const TravelScreen()),
  ModuleDef('analytics', Icons.analytics, (_) => const AnalyticsScreen()),
  ModuleDef('ai', Icons.auto_awesome, (_) => const AiScreen()),
  ModuleDef('settings', Icons.settings, (_) => const SettingsScreen()),
  ModuleDef('games', Icons.sports_esports, (_) => const GamesScreen()),
];

class MyLifeApp extends ConsumerStatefulWidget {
  const MyLifeApp({super.key});
  @override
  ConsumerState<MyLifeApp> createState() => _AppState();
}

class _AppState extends ConsumerState<MyLifeApp> {
  bool _continued = false;
  bool _retrying = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final appState = ref.read(appStateProvider);
      await appState.init();
      if (!mounted) return;
      NotificationService.reminderSound =
          appState.settings['reminder_sound'] != 'false';
      NotificationService.reminderVibration =
          appState.settings['reminder_vibration'] != 'false';
      // Fire-and-forget: notifications must never block startup.
      unawaited(
        NotificationService.init().timeout(
          const Duration(seconds: 5),
          onTimeout: () => false,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    return MaterialApp(
      title: 'MyLife OS',
      debugShowCheckedModeBanner: false,
      themeMode: app.themeMode,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      builder: (context, child) {
        final scale = app.settings['large_font'] == 'true' ? 1.25 : 1.0;
        return MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: !app.ready
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : app.error != null && !_continued
          ? Scaffold(
              body: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.warning_amber, size: 56),
                      const SizedBox(height: 16),
                      Text(
                        app.l.tr(
                          'දත්ත විවෘත කිරීමේදී ගැටලුවක් ආවා. ඔබේ දත්ත ආරක්ෂිතයි.',
                          'There was a problem opening your data. Your data is safe.',
                          'データを開く際に問題が発生しました。データは安全です。',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 17),
                      ),
                      const SizedBox(height: 8),
                      Text('${app.error}', textAlign: TextAlign.center),
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: _retrying
                            ? null
                            : () async {
                                setState(() => _retrying = true);
                                app.error = null;
                                app.ready = false;
                                app.bump();
                                await app.init();
                                if (mounted) {
                                  setState(() => _retrying = false);
                                }
                              },
                        child: Text(
                          app.l.tr('නැවත උත්සාහ කරන්න', 'Retry', '再試行'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () => setState(() => _continued = true),
                        child: Text(
                          app.l.tr('ඉදිරියට යන්න', 'Continue', '続ける'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : ValueListenableBuilder<int>(
              valueListenable: shellReset,
              builder: (_, reset, _) => Shell(key: ValueKey(reset)),
            ),
    );
  }
}

// Premium palette: deep forest surfaces with a lime accent. The same
// accent anchors both themes so light mode feels like the same app.
const _lime = Color(0xFFB6F09C);
const _limeGreen = Color(0xFF8FE388);
const _onLime = Color(0xFF142B0E);
const _deepGreen = Color(0xFF2E7D1F);

ThemeData appTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final base = ColorScheme.fromSeed(
    seedColor: const Color(0xFF5FAE4A),
    brightness: brightness,
  );
  final scheme = dark
      ? base.copyWith(
          primary: _lime,
          onPrimary: _onLime,
          primaryContainer: const Color(0xFF274A1C),
          onPrimaryContainer: const Color(0xFFD9F7C6),
          secondary: _limeGreen,
          onSecondary: _onLime,
          secondaryContainer: const Color(0xFF1F3D26),
          onSecondaryContainer: const Color(0xFFCDF0D2),
          tertiary: const Color(0xFFF0C987),
          onTertiary: const Color(0xFF3A2A0E),
          tertiaryContainer: const Color(0xFF4A3818),
          onTertiaryContainer: const Color(0xFFF7DFB2),
          surface: const Color(0xFF121712),
          onSurface: const Color(0xFFF1F5EC),
          onSurfaceVariant: const Color(0xFFAAB6A2),
          surfaceContainerLowest: const Color(0xFF0B0F0B),
          surfaceContainerLow: const Color(0xFF151B15),
          surfaceContainer: const Color(0xFF1A211A),
          surfaceContainerHigh: const Color(0xFF222B22),
          surfaceContainerHighest: const Color(0xFF2B352B),
          outline: const Color(0xFF46543F),
          outlineVariant: const Color(0xFF2A332A),
          inverseSurface: const Color(0xFFE4F2D8),
          onInverseSurface: const Color(0xFF182512),
          inversePrimary: _deepGreen,
          surfaceTint: _lime,
          shadow: Colors.black,
        )
      : base.copyWith(
          primary: _deepGreen,
          onPrimary: Colors.white,
          primaryContainer: const Color(0xFFD8F2C2),
          onPrimaryContainer: const Color(0xFF1B3D0E),
          secondary: const Color(0xFF4C9440),
          onSecondary: Colors.white,
          secondaryContainer: const Color(0xFFE1F3D5),
          onSecondaryContainer: const Color(0xFF234A1A),
          tertiary: const Color(0xFF8A5A12),
          onTertiary: Colors.white,
          tertiaryContainer: const Color(0xFFF7E3BC),
          onTertiaryContainer: const Color(0xFF4A3205),
          surface: const Color(0xFFFBFDF7),
          onSurface: const Color(0xFF182114),
          onSurfaceVariant: const Color(0xFF5B6854),
          surfaceContainerLowest: Colors.white,
          surfaceContainerLow: const Color(0xFFF3F7EC),
          surfaceContainer: const Color(0xFFEDF3E4),
          surfaceContainerHigh: const Color(0xFFE4EDD8),
          surfaceContainerHighest: const Color(0xFFDCE7CC),
          outline: const Color(0xFF7C8A72),
          outlineVariant: const Color(0xFFD9E3CF),
          inverseSurface: const Color(0xFF22301C),
          onInverseSurface: const Color(0xFFF0F7E6),
          inversePrimary: _lime,
          surfaceTint: _deepGreen,
          shadow: const Color(0xFF22301C),
        );
  final bg = dark ? const Color(0xFF0B0F0B) : const Color(0xFFE9F5DE);
  final cardBg = dark ? const Color(0xFF171E17) : Colors.white;
  final cardRadius = BorderRadius.circular(28);
  final pill = RoundedRectangleBorder(borderRadius: BorderRadius.circular(999));
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: bg,
    visualDensity: VisualDensity.standard,
    splashFactory: InkSparkle.splashFactory,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        fontSize: 30,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        height: 1.15,
      ),
      headlineMedium: TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
        height: 1.2,
      ),
      headlineSmall: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        height: 1.25,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        height: 1.3,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        height: 1.35,
      ),
      titleSmall: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        height: 1.35,
      ),
      bodyLarge: TextStyle(fontSize: 16, height: 1.5),
      bodyMedium: TextStyle(fontSize: 14, height: 1.45),
      bodySmall: TextStyle(fontSize: 12.5, height: 1.4),
      labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 60,
      iconTheme: IconThemeData(color: scheme.onSurface),
      actionsIconTheme: IconThemeData(color: scheme.onSurface),
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 21,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
      ),
    ),
    cardTheme: CardThemeData(
      color: cardBg,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: cardRadius,
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: dark ? 0.55 : 0.8),
        ),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    listTileTheme: ListTileThemeData(
      minTileHeight: 56,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      iconColor: scheme.onSurfaceVariant,
      selectedColor: scheme.primary,
      selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.55),
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.35,
      ),
      subtitleTextStyle: TextStyle(
        color: scheme.onSurfaceVariant,
        fontSize: 13.5,
        height: 1.4,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        elevation: 0,
        shape: pill,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: cardBg,
        foregroundColor: scheme.primary,
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        elevation: 1,
        shadowColor: scheme.shadow.withValues(alpha: 0.18),
        shape: pill,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.primary,
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        side: BorderSide(color: scheme.outline),
        shape: pill,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: scheme.primary,
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: pill,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: cardBg,
      selectedColor: scheme.primaryContainer,
      checkmarkColor: scheme.onPrimaryContainer,
      side: BorderSide(color: scheme.outlineVariant),
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      labelStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      secondaryLabelStyle: TextStyle(
        color: scheme.onPrimaryContainer,
        fontSize: 13,
        fontWeight: FontWeight.w700,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: scheme.primaryContainer,
        selectedForegroundColor: scheme.onPrimaryContainer,
        shape: pill,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? (dark ? _onLime : Colors.white)
            : scheme.onSurfaceVariant,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? (dark ? _lime : _deepGreen)
            : scheme.surfaceContainerHighest,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.surfaceContainerHigh,
      circularTrackColor: scheme.surfaceContainerHigh,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cardBg,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
      labelStyle: TextStyle(color: scheme.onSurfaceVariant),
      floatingLabelStyle: TextStyle(
        color: scheme.primary,
        fontWeight: FontWeight.w700,
      ),
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
      prefixIconColor: scheme.onSurfaceVariant,
      suffixIconColor: scheme.onSurfaceVariant,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: _lime,
      indicatorShape: const StadiumBorder(),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected)
              ? _onLime
              : scheme.onSurfaceVariant,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11,
          height: 1.2,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w600,
          color: states.contains(WidgetState.selected)
              ? (dark ? _lime : _deepGreen)
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: _lime,
      foregroundColor: _onLime,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: cardBg,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: cardBg,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 20,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
      ),
      contentTextStyle: TextStyle(
        color: scheme.onSurfaceVariant,
        fontSize: 15,
        height: 1.45,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: cardBg,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: cardBg,
      dragHandleColor: scheme.outline,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      showDragHandle: true,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: scheme.inverseSurface,
      contentTextStyle: TextStyle(
        color: scheme.onInverseSurface,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
      actionTextColor: dark ? _deepGreen : _lime,
      behavior: SnackBarBehavior.floating,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: cardBg,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant.withValues(alpha: 0.7),
      thickness: 1,
      space: 1,
    ),
  );
}

/// Lime-tinted rounded-square icon badge used by quick-add and More.
Widget _iconBadge(BuildContext context, IconData icon, {double size = 44}) {
  final scheme = Theme.of(context).colorScheme;
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: scheme.primaryContainer,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Icon(icon, size: 22, color: scheme.onPrimaryContainer),
  );
}

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> with WidgetsBindingObserver {
  int _index = 0;
  // Primary tabs + More are built once and kept alive (offstage), so
  // switching tabs is instant instead of destroying the screen and
  // re-running its DB queries every time — the main "freeze" feel.
  final Set<int> _visited = {0};
  // Navigation history for system back: module switches are not
  // Navigator routes, so without this back exited the app (or did
  // nothing) instead of returning to the previous screen.
  final List<int> _history = [];
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  DateTime? _lastBackAt;
  bool? _unlocked;
  DateTime? _backgroundAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final app = ref.read(appStateProvider);
    if (state == AppLifecycleState.paused) {
      _backgroundAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed &&
        app.settings['app_lock'] == 'true' &&
        _backgroundAt != null) {
      final timeout = app.settings['lock_timeout_min'] ?? '5';
      if (timeout != 'never') {
        final minutes = int.tryParse(timeout) ?? 5;
        if (DateTime.now().difference(_backgroundAt!).inMinutes >= minutes &&
            mounted) {
          setState(() => _unlocked = null);
        }
      }
      _backgroundAt = null;
    }
  }

  bool _lockChecking = false;
  Future<void> _checkLock(AppState app) async {
    if (_lockChecking) return;
    if (app.settings['app_lock'] != 'true') {
      if (_unlocked != true && mounted) setState(() => _unlocked = true);
      return;
    }
    if (_unlocked != null) return;
    _lockChecking = true;
    try {
      final auth = LocalAuthentication();
      final ok = await auth.authenticate(
        localizedReason: app.l.tr(
          'MyLife OS අගුළු ඇරීමට තහවුරු කරන්න',
          'Unlock MyLife OS',
          'MyLife OSのロックを解除',
        ),
      );
      if (mounted) setState(() => _unlocked = ok);
    } catch (_) {
      if (mounted) setState(() => _unlocked = false);
    } finally {
      _lockChecking = false;
    }
  }

  // Bottom navigation primary destinations; the rest live under "More".
  static const _primary = [0, 1, 2, 3];

  void _go(int i, {bool record = true}) {
    // -1 is the More grid; anything else out of range would crash on
    // modules[_index], so clamp unknown destinations to the dashboard.
    final target = (i == -1 || (i >= 0 && i < modules.length)) ? i : 0;
    if (mounted && target != _index) {
      setState(() {
        if (record && (_history.isEmpty || _history.last != _index)) {
          _history.add(_index);
          if (_history.length > 50) _history.removeAt(0);
        }
        _index = target;
        _visited.add(target);
      });
    }
  }

  /// System back, in order: close drawer → previous screen in history
  /// → dashboard → double-back to exit. Pushed routes/dialogs/sheets
  /// sit above the Shell route, so Navigator pops those first and
  /// this only runs when the Shell itself is on top. Keep-alive
  /// offstage tabs add no PopScopes of their own, so nothing traps.
  void _handleBack(AppState app) {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
      return;
    }
    HapticFeedback.selectionClick();
    while (_history.isNotEmpty && _history.last == _index) {
      _history.removeLast();
    }
    if (_history.isNotEmpty) {
      var target = _history.removeLast();
      // Never land on an invalid module index (would crash the Shell
      // build into the black error screen).
      if (target != -1 && (target < 0 || target >= modules.length)) {
        target = 0;
      }
      if (!mounted) return;
      setState(() {
        _index = target;
        _visited.add(target);
      });
      return;
    }
    if (_index != 0) {
      _go(0, record: false);
      return;
    }
    final now = DateTime.now();
    if (_lastBackAt != null &&
        now.difference(_lastBackAt!) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBackAt = now;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          app.l.tr(
            'ඉවත් වීමට නැවත back ඔබන්න',
            'Press back again to exit',
            'もう一度戻るを押すと終了します',
          ),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  bool _onboardingShown = false;
  // Double-tapping quick-add/search/feed used to stack two sheets or
  // two pushed routes (back then landed on the same screen again).
  bool _quickAddOpen = false;
  bool _pushing = false;

  Future<void> _pushOnce(Widget screen) async {
    if (_pushing || !mounted) return;
    _pushing = true;
    try {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => screen),
      );
    } finally {
      _pushing = false;
    }
  }

  Future<void> _showOnboarding(AppState app) async {
    if (_onboardingShown || !mounted) return;
    _onboardingShown = true;
    final nameCtrl = TextEditingController(text: app.profileName);
    var language = 'en'; // English-only interface
    // A currency outside the dropdown items (imported settings)
    // asserts in DropdownButtonFormField and crashes onboarding.
    var currency = ['JPY', 'LKR', 'USD'].contains(app.currency)
        ? app.currency
        : 'JPY';
    var sample = false;
    final done = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final l = L10n(language);
          return PopScope(
            canPop: false,
            child: AlertDialog(
            insetPadding: EdgeInsets.fromLTRB(
              16,
              24,
              16,
              24 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            title: Text(
              l.tr(
                'MyLife OS වෙත සාදරයෙන් පිළිගනිමු',
                'Welcome to MyLife OS',
                'MyLife OSへようこそ',
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${l.t('slogan')}\n'
                    '${l.tr('අවසර ඉල්ලන්නේ අවශ්‍ය විට පමණි; දත්ත දුරකථනයේ තැබේ.', 'Permissions are asked only when needed; data stays on your phone.', '権限は必要なときだけ求めます。データは端末内に保存されます。')}',
                  ),
                  TextField(
                    controller: nameCtrl,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(labelText: l.t('profileName')),
                  ),
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.language),
                    title: Text('Interface: English'),
                    subtitle: Text(
                      'AI chat replies in your language (Sinhala too).',
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: currency,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: l.t('currency')),
                    items: const [
                      DropdownMenuItem(value: 'JPY', child: Text('JPY ¥')),
                      DropdownMenuItem(value: 'LKR', child: Text('LKR Rs')),
                      DropdownMenuItem(value: 'USD', child: Text('USD \$')),
                    ],
                    onChanged: (v) => setS(() => currency = v ?? 'JPY'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l.tr('උදාහරණ දත්ත', 'Sample data', 'サンプルデータ')),
                    value: sample,
                    onChanged: (v) => setS(() => sample = v),
                  ),
                ],
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l.tr('ආරම්භ කරන්න', 'Start', '開始')),
              ),
            ],
            ),
          );
        },
      ),
    );
    final name = nameCtrl.text.trim();
    disposeControllersLater([nameCtrl]);
    if (done != true) {
      _onboardingShown = false;
      return;
    }
    // Keep the existing/default name instead of saving an empty one.
    await app.setSetting('profile_name', name.isEmpty ? app.profileName : name);
    await app.setSetting('language', language);
    await app.setSetting('currency', currency);
    await app.setSetting('onboarding_done', 'true');
    final db = app.db;
    // Sample data is optional: a DB failure here must not become an
    // unhandled exception or block the tour after onboarding saved.
    try {
      if (sample && db != null) {
        final today = DateTime.now();
        final d =
            '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
        await db.insert('tasks', {
          'kind': 'task',
          'title': 'Review 10 Japanese words',
          'category': 'Study',
          'priority': 'medium',
          'status': 'pending',
          'due_at': d,
          'recurrence': 'daily',
          'reminder_offsets': '[]',
        });
        await db.insert('transactions', {
          'type': 'expense',
          'category': 'Food',
          'title': 'Example: lunch',
          'amount': 800,
          'date': d,
          'account': 'Cash',
        });
        await db.insert('budgets', {
          'title': 'Food budget',
          'category': 'Food',
          'amount': 40000,
          'extra': '{}',
        });
      }
    } catch (_) {}
    app.bump();
    if (mounted && app.settings['tour_done'] != 'true') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const GuidedTour()),
      );
    }
  }

  Future<void> _quickAdd(BuildContext context, AppState app) async {
    if (_quickAddOpen) return;
    _quickAddOpen = true;
    try {
      await _quickAddInner(context, app);
    } finally {
      _quickAddOpen = false;
    }
  }

  Future<void> _quickAddInner(BuildContext context, AppState app) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Text(
                  app.l.t('quickAdd'),
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
              ),
              ListTile(
                leading: _iconBadge(ctx, Icons.task),
                title: Text(app.l.t('task')),
                onTap: () => Navigator.pop(ctx, 'task'),
              ),
              ListTile(
                leading: _iconBadge(ctx, Icons.payments),
                title: Text(app.l.t('expense')),
                onTap: () => Navigator.pop(ctx, 'expense'),
              ),
              ListTile(
                leading: _iconBadge(ctx, Icons.work),
                title: Text(app.l.tr('වැඩ මුරය', 'Work shift', '仕事のシフト')),
                onTap: () => Navigator.pop(ctx, 'shift'),
              ),
              ListTile(
                leading: _iconBadge(ctx, Icons.school),
                title: Text(app.l.t('study')),
                onTap: () => Navigator.pop(ctx, 'study'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice == 'shift') {
      _go(5);
      return;
    }
    if (choice == 'study') {
      _go(3);
      return;
    }
    final db = app.db;
    if (db == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            app.l.tr(
              'දත්ත ගබඩාව විවෘත වී නැත; සුරැකිය නොහැක.',
              'Database is not open; cannot save.',
              'データベースが開いていないため保存できません。',
            ),
          ),
        ),
      );
      return;
    }
    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: EdgeInsets.fromLTRB(
            16,
            24,
            16,
            24 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          title: Text(
            choice == 'task'
                ? app.l.tr('නව කාර්යය', 'New task', '新しいタスク')
                : app.l.tr('නව වියදම', 'New expense', '新しい支出'),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  autofocus: true,
                  textInputAction: choice == 'expense'
                      ? TextInputAction.next
                      : TextInputAction.done,
                  decoration: InputDecoration(labelText: app.l.t('title')),
                ),
                if (choice == 'expense')
                  TextField(
                    controller: amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: '${app.l.t('amount')} (${app.currency})',
                    ),
                  ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    error!,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(app.l.t('cancel')),
            ),
            FilledButton(
              onPressed: () {
                // parseAmount rejects NaN/Infinity, which used to pass
                // the `amount <= 0` check and get stored.
                final amount = parseAmount(amountCtrl.text);
                if (titleCtrl.text.trim().isEmpty) {
                  setS(
                    () => error = app.l.tr(
                      'මාතෘකාව ඇතුළත් කරන්න.',
                      'Please enter a title.',
                      'タイトルを入力してください。',
                    ),
                  );
                } else if (choice == 'expense' &&
                    (amount == null || amount <= 0)) {
                  setS(
                    () => error = app.l.tr(
                      '0 ට වැඩි නිවැරදි මුදලක් ඇතුළත් කරන්න.',
                      'Enter a valid amount greater than 0.',
                      '0より大きい正しい金額を入力してください。',
                    ),
                  );
                } else {
                  Navigator.pop(ctx, true);
                }
              },
              child: Text(app.l.t('save')),
            ),
          ],
        ),
      ),
    );
    final title = titleCtrl.text.trim();
    final amount = parseAmount(amountCtrl.text) ?? 0;
    disposeControllersLater([titleCtrl, amountCtrl]);
    if (saved != true || title.isEmpty) return;
    final now = DateTime.now();
    final date =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    try {
    if (choice == 'task') {
      await db.insert('tasks', {
        'kind': 'task',
        'title': title,
        'category': 'General',
        'priority': 'medium',
        'status': 'pending',
        'due_at': date,
        'recurrence': 'none',
        'reminder_offsets': '[]',
      });
      if (mounted) _go(1);
    } else {
      await db.insert('transactions', {
        'type': 'expense',
        'category': 'Other',
        'title': title,
        'amount': amount,
        'date': date,
        'account': 'Cash',
      });
      if (mounted) _go(2);
    }
    app.bump();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(app.l.tr('සුරකින ලදී ✓', 'Saved ✓', '保存しました ✓')),
        ),
      );
    }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${app.l.tr('සුරකින්න බැරි වුණා', 'Could not save', '保存できませんでした')}: $e',
            ),
          ),
        );
      }
    }
  }

  Widget _body(AppState app) {
    // New-gen screen transitions: fade + slide + slight scale,
    // 300ms physics curve. Keep-alive tabs stay mounted (state and
    // scroll preserved); only opacity/transform animate, so it is
    // cheap and never re-runs DB queries. Reduce-motion = instant.
    final reduce =
        app.settings['reduce_motion'] == 'true' ||
        MediaQuery.disableAnimationsOf(context);
    final duration = reduce
        ? Duration.zero
        : const Duration(milliseconds: 300);
    Widget animated(bool active, Widget child) => AnimatedOpacity(
      opacity: active ? 1 : 0,
      duration: duration,
      curve: Curves.easeOutCubic,
      child: AnimatedSlide(
        offset: active ? Offset.zero : const Offset(0.04, 0.02),
        duration: duration,
        curve: Curves.easeOutCubic,
        child: AnimatedScale(
          scale: active ? 1 : 0.98,
          duration: duration,
          curve: Curves.easeOutCubic,
          child: child,
        ),
      ),
    );
    // Non-primary modules build fresh (cheap, rarely used); primary
    // tabs and More stay alive offstage with tickers muted.
    if (_index != -1 && !_primary.contains(_index)) {
      return TweenAnimationBuilder<double>(
        key: ValueKey('module-$_index'),
        tween: Tween(begin: 0, end: 1),
        duration: duration,
        curve: Curves.easeOutCubic,
        builder: (_, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(24 * (1 - t), 10 * (1 - t)),
            child: Transform.scale(scale: 0.98 + 0.02 * t, child: child),
          ),
        ),
        child: modules[_index].builder(_go),
      );
    }
    final keep = <int>[-1, ..._primary];
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final i in keep)
          if (_visited.contains(i))
            Offstage(
              offstage: _index != i,
              child: TickerMode(
                enabled: _index == i,
                child: animated(
                  _index == i,
                  i == -1 ? _MoreGrid(goTo: _go) : modules[i].builder(_go),
                ),
              ),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (_unlocked == null && !_lockChecking) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _checkLock(app);
      });
    }
    if (app.settings['app_lock'] == 'true' && _unlocked != true) {
      return Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 96,
                  height: 96,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF16301A), Color(0xFF3E7A2E)],
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.lock, size: 44, color: _lime),
                ),
                const SizedBox(height: 20),
                Text(
                  app.l.tr(
                    'MyLife OS අගුළු දමා ඇත',
                    'MyLife OS is locked',
                    'MyLife OSはロックされています',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _lockChecking
                      ? null
                      : () {
                          setState(() => _unlocked = null);
                          _checkLock(app);
                        },
                  child: Text(app.l.tr('අගුළු අරින්න', 'Unlock', 'ロック解除')),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (app.settings['onboarding_done'] != 'true' && !_onboardingShown) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showOnboarding(app);
      });
    }
    final bottomIndex = _primary.contains(_index)
        ? _primary.indexOf(_index)
        : _primary.length; // More
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack(app);
      },
      child: Scaffold(
      key: _scaffoldKey,
      // Typing first: body resizes above the keyboard, and the
      // bottom nav / FAB hide while typing so nothing covers the
      // field being edited.
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        leading: _index == 0
            ? IconButton(
                icon: const Icon(Icons.menu),
                tooltip: app.l.t('more'),
                onPressed: () => _scaffoldKey.currentState?.openDrawer(),
              )
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: app.l.tr('ආපසු', 'Back', '戻る'),
                onPressed: () => _handleBack(app),
              ),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: app.l.t('search'),
            onPressed: () => _pushOnce(GlobalSearchScreen(goTo: _go)),
          ),
        ],
        title: Text(
          app.l.t(_index == -1 ? 'more' : modules[_index].key),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      drawer: Drawer(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
          children: [
            // Gradient header echoes the dashboard hero in both themes.
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 12),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                color: const Color(0xFF16301A),
                image: DecorationImage(
                  image: const AssetImage('assets/images/hero_mountain.webp'),
                  fit: BoxFit.cover,
                  onError: (_, _) {},
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: _lime,
                    child: Text(
                      app.profileName.isEmpty
                          ? 'P'
                          : app.profileName.characters.first.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: _onLime,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'MyLife OS',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
                  ),
                  Text(
                    app.l.t('slogan'),
                    style: const TextStyle(color: Color(0xFFD9F7C6)),
                  ),
                  Text(
                    app.profileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.dynamic_feed),
              title: Text(app.l.t('feed')),
              onTap: () {
                Navigator.pop(context);
                _pushOnce(FeedScreen(goTo: _go));
              },
            ),
            for (var i = 0; i < modules.length; i++)
              ListTile(
                leading: Icon(modules[i].icon),
                title: Text(
                  app.l.t(modules[i].key),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                selected: _index == i,
                onTap: () {
                  _go(i);
                  Navigator.pop(context);
                },
              ),
          ],
        ),
      ),
      body: Stack(
        children: [
          _body(app),
          // Floating "Ask Mira" pill: always visible above the nav
          // (hidden on the AI screen itself and while typing), one
          // tap opens the chat instantly. Honest label: answers come
          // from App AI; Muse itself has no API to connect to.
          if (_index != modules.indexWhere((m) => m.key == 'ai') &&
              MediaQuery.viewInsetsOf(context).bottom == 0)
            Positioned(
              left: 16,
              bottom: 18,
              child: Material(
                color: Theme.of(context).colorScheme.primaryContainer,
                elevation: 4,
                borderRadius: BorderRadius.circular(28),
                child: InkWell(
                  borderRadius: BorderRadius.circular(28),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    _go(modules.indexWhere((m) => m.key == 'ai'));
                  },
                  child: const Padding(
                    padding: EdgeInsets.fromLTRB(6, 4, 14, 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MiraMascot(size: 38, alive: true),
                        SizedBox(width: 6),
                        Text(
                          'Ask Mira',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      // Quick-add only on the dashboard: a shell FAB on every screen
      // sat exactly on top of each module's own + button (Planner add
      // plan, Work add shift, Finance...), so those could never be tapped.
      floatingActionButton: _index == 0 &&
              MediaQuery.viewInsetsOf(context).bottom == 0
          ? FloatingActionButton.extended(
        heroTag: null,
              tooltip: app.l.t('quickAdd'),
              onPressed: () => _quickAdd(context, app),
              icon: const Icon(Icons.add),
              label: Text(app.l.t('quickAdd')),
            )
          : null,
      // Floating pill navigation: rounded container lifted off the
      // screen edges, lime indicator behind the selected destination.
      // Scaffold still reserves its space, so module content (and the
      // quick-add FAB above it) can never hide underneath.
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow
                  .withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(32),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant
                    .withValues(alpha: 0.7),
              ),
              boxShadow: [
                BoxShadow(
                  color: Theme.of(context).colorScheme.shadow
                      .withValues(alpha: 0.22),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: BackdropFilter(
                // Glassmorphism nav like premium iOS apps. One small
                // blurred strip only — cheap, and content scrolls
                // underneath it.
                filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: NavigationBar(
                  selectedIndex: bottomIndex,
                  onDestinationSelected: (i) {
                    HapticFeedback.selectionClick();
                    _go(i < _primary.length ? _primary[i] : -1);
                  },
                  destinations: [
                    for (final i in _primary)
                      NavigationDestination(
                        icon: Icon(modules[i].icon),
                        // Animated tab indicator: selected icon springs
                        // in with a small scale pop (NavigationBar
                        // animates the pill behind it).
                        selectedIcon: TweenAnimationBuilder<double>(
                          key: ValueKey('tab-$i-$_index'),
                          tween: Tween(begin: 0.7, end: 1),
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutBack,
                          builder: (_, t, child) =>
                              Transform.scale(scale: t, child: child),
                          child: Icon(modules[i].icon),
                        ),
                        label: app.l.t(modules[i].key),
                      ),
                    NavigationDestination(
                      icon: const Icon(Icons.grid_view),
                      selectedIcon: TweenAnimationBuilder<double>(
                        key: ValueKey('tab-more-$_index'),
                        tween: Tween(begin: 0.7, end: 1),
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutBack,
                        builder: (_, t, child) =>
                            Transform.scale(scale: t, child: child),
                        child: const Icon(Icons.grid_view),
                      ),
                      label: app.l.t('more'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}

class _MoreGrid extends ConsumerWidget {
  const _MoreGrid({required this.goTo});
  final void Function(int) goTo;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    final pinned = (app.settings['pinned_modules'] ?? '')
        .split(',')
        .where((e) => e.isNotEmpty)
        .toSet();
    final order = [
      ...modules.asMap().entries.where((e) => pinned.contains(e.value.key)),
      ...modules.asMap().entries.where((e) => !pinned.contains(e.value.key)),
    ];
    final scheme = Theme.of(context).colorScheme;

    Widget row({
      required IconData icon,
      required String title,
      required VoidCallback onTap,
      VoidCallback? onLongPress,
      bool pinnedRow = false,
    }) {
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          minTileHeight: 72,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 6,
          ),
          leading: _iconBadge(context, icon, size: 48),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          subtitle: Text(app.l.t('tapToOpen')),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (pinnedRow)
                Icon(Icons.push_pin, size: 18, color: scheme.primary),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          onLongPress: onLongPress,
        ),
      );
    }

    // Lazy builder: header + feed + modules; only visible rows build.
    return ListView.builder(
      scrollCacheExtent: const ScrollCacheExtent.pixels(600),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
      itemCount: order.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 16),
            child: Text(
              app.l.t('allModules'),
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          );
        }
        if (index == 1) {
          return row(
            icon: Icons.dynamic_feed,
            title: app.l.t('feed'),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => FeedScreen(goTo: goTo)),
            ),
          );
        }
        final entry = order[index - 2];
        return row(
          icon: entry.value.icon,
          title: app.l.t(entry.value.key),
          pinnedRow: pinned.contains(entry.value.key),
          onTap: () => goTo(entry.key),
          onLongPress: () async {
            final next = {...pinned};
            if (pinned.contains(entry.value.key)) {
              next.remove(entry.value.key);
            } else {
              next.add(entry.value.key);
            }
            await app.setSetting('pinned_modules', next.join(','));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    next.contains(entry.value.key)
                        ? app.l.tr(
                            'උඩට අමුණන ලදී',
                            'Pinned to top',
                            '上部に固定しました',
                          )
                        : app.l.tr(
                            'අමුණීම ඉවත් කරන ලදී',
                            'Unpinned',
                            '固定を解除しました',
                          ),
                  ),
                ),
              );
            }
          },
        );
      },
    );
  }
}
