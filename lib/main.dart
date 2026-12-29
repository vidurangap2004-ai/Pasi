import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import 'core/app_state.dart';
import 'core/notifications.dart';
import 'features/ai_settings.dart';
import 'features/dashboard.dart';
import 'features/extras.dart' show GlobalSearchScreen;
import 'features/feed_screen.dart' show FeedScreen;
import 'features/games.dart' show GamesScreen;
import 'features/tour.dart' show GuidedTour, LanguageSwitcher, MiraMascot;
import 'features/finance.dart';
import 'features/modules.dart';
import 'features/planner.dart';
import 'features/study.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Global error handling: never crash on an uncaught async error;
  // show a friendly retry screen instead of a red error box.
  FlutterError.onError = (details) {
    debugPrint('Flutter error: ${details.exception}');
  };
  ErrorWidget.builder = (details) => Material(
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'යමක් වැරදුණා. ඇප් එක නැවත අරින්න — ඔබේ දත්ත ආරක්ෂිතයි.\n'
          'Something went wrong. Reopen the app; your data is safe.',
          textAlign: TextAlign.center,
        ),
      ),
    ),
  );
  runZonedGuarded(
    () => runApp(const ProviderScope(child: MyLifeApp())),
    (error, stack) => debugPrint('Uncaught error: $error'),
  );
}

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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final appState = ref.read(appStateProvider);
      await appState.init();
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
    final seed = const Color(0xFF00695C);
    return MaterialApp(
      title: 'MyLife OS',
      debugShowCheckedModeBanner: false,
      themeMode: app.themeMode,
      theme: _iosTheme(seed, Brightness.light),
      darkTheme: _iosTheme(seed, Brightness.dark),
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
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.warning_amber, size: 56),
                      const SizedBox(height: 16),
                      const Text(
                        'දත්ත විවෘත කිරීමේදී ගැටලුවක් ආවා. ඔබේ දත්ත ආරක්ෂිතයි.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 17),
                      ),
                      const SizedBox(height: 8),
                      Text('${app.error}', textAlign: TextAlign.center),
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: () async {
                          app.error = null;
                          app.ready = false;
                          app.bump();
                          await app.init();
                        },
                        child: const Text('නැවත උත්සාහ කරන්න Retry'),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () => setState(() => _continued = true),
                        child: const Text('ඉදිරියට යන්න Continue'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : const Shell(),
    );
  }
}

ThemeData _iosTheme(Color seed, Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  final dark = brightness == Brightness.dark;
  final groupedBg = dark ? const Color(0xFF000000) : const Color(0xFFF2F2F7);
  final cardBg = dark ? const Color(0xFF1C1C1E) : Colors.white;
  final radius = BorderRadius.circular(18);
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: groupedBg,
    visualDensity: VisualDensity.standard,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: groupedBg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      ),
    ),
    cardTheme: CardThemeData(
      color: cardBg,
      elevation: 0,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    listTileTheme: const ListTileThemeData(
      minTileHeight: 56,
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cardBg,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      backgroundColor: cardBg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      showDragHandle: true,
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
  );
}

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> with WidgetsBindingObserver {
  int _index = 0;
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
        if (DateTime.now().difference(_backgroundAt!).inMinutes >= minutes) {
          setState(() => _unlocked = null);
        }
      }
      _backgroundAt = null;
    }
  }

  Future<void> _checkLock(AppState app) async {
    if (app.settings['app_lock'] != 'true') {
      if (_unlocked != true && mounted) setState(() => _unlocked = true);
      return;
    }
    if (_unlocked != null) return;
    try {
      final auth = LocalAuthentication();
      final ok = await auth.authenticate(
        localizedReason: 'MyLife OS අගුළු ඇරීමට තහවුරු කරන්න Unlock MyLife OS',
      );
      if (mounted) setState(() => _unlocked = ok);
    } catch (_) {
      if (mounted) setState(() => _unlocked = false);
    }
  }

  // Bottom navigation primary destinations; the rest live under "More".
  static const _primary = [0, 1, 2, 3];

  void _go(int i) => setState(() => _index = i);

  bool _onboardingShown = false;
  Future<void> _showOnboarding(AppState app) async {
    if (_onboardingShown || !mounted) return;
    _onboardingShown = true;
    final nameCtrl = TextEditingController(text: app.profileName);
    var language = app.settings['language'] ?? 'si';
    var currency = app.currency;
    var sample = false;
    final done = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('MyLife OS වෙත සාදරයෙන් පිළිගනිමු'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'එක ඇප් එකක්. එක ජීවිතයක්. සම්පූර්ණ පාලනය.\n'
                  'අවසර ඉල්ලන්නේ අවශ්‍ය විට පමණි; දත්ත දුරකථනයේ තැබේ.',
                ),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'ඔබේ නම Name'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: language,
                  decoration: const InputDecoration(
                    labelText: 'භාෂාව Language',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'si', child: Text('සිංහල')),
                    DropdownMenuItem(value: 'en', child: Text('English')),
                    DropdownMenuItem(value: 'ja', child: Text('日本語')),
                  ],
                  onChanged: (v) => setS(() => language = v ?? 'si'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: currency,
                  decoration: const InputDecoration(
                    labelText: 'මුදල් Currency',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'JPY', child: Text('JPY ¥')),
                    DropdownMenuItem(value: 'LKR', child: Text('LKR Rs')),
                    DropdownMenuItem(value: 'USD', child: Text('USD \$')),
                  ],
                  onChanged: (v) => setS(() => currency = v ?? 'JPY'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('උදාහරණ දත්ත Sample data'),
                  value: sample,
                  onChanged: (v) => setS(() => sample = v),
                ),
              ],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('ආරම්භ කරන්න Start'),
            ),
          ],
        ),
      ),
    );
    if (done != true) return;
    await app.setSetting('profile_name', nameCtrl.text.trim());
    await app.setSetting('language', language);
    await app.setSetting('currency', currency);
    await app.setSetting('onboarding_done', 'true');
    if (sample) {
      final today = DateTime.now();
      final d =
          '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
      await app.db!.insert('tasks', {
        'kind': 'task',
        'title': 'ජපන් වචන 10ක් පුනරීක්ෂණය',
        'category': 'Study',
        'priority': 'medium',
        'status': 'pending',
        'due_at': d,
        'recurrence': 'daily',
        'reminder_offsets': '[]',
      });
      await app.db!.insert('transactions', {
        'type': 'expense',
        'category': 'Food',
        'title': 'උදාහරණ: දිවා ආහාරය',
        'amount': 800,
        'date': d,
        'account': 'Cash',
      });
      await app.db!.insert('budgets', {
        'title': 'Food budget',
        'category': 'Food',
        'amount': 40000,
        'extra': '{}',
      });
    }
    app.bump();
    if (mounted && app.settings['tour_done'] != 'true') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const GuidedTour()),
      );
    }
  }

  Future<void> _quickAdd(BuildContext context, AppState app) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.task),
              title: Text(app.l.t('task')),
              onTap: () => Navigator.pop(ctx, 'task'),
            ),
            ListTile(
              leading: const Icon(Icons.payments),
              title: Text(app.l.t('expense')),
              onTap: () => Navigator.pop(ctx, 'expense'),
            ),
            ListTile(
              leading: const Icon(Icons.work),
              title: Text(app.l.tr('වැඩ මුරය', 'Work shift', '仕事のシフト')),
              onTap: () => Navigator.pop(ctx, 'shift'),
            ),
            ListTile(
              leading: const Icon(Icons.school),
              title: Text(app.l.t('study')),
              onTap: () => Navigator.pop(ctx, 'study'),
            ),
          ],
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
    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          choice == 'task'
              ? app.l.tr('නව කාර්යය', 'New task', '新しいタスク')
              : app.l.tr('නව වියදම', 'New expense', '新しい支出'),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              autofocus: true,
              decoration: InputDecoration(labelText: app.l.t('title')),
            ),
            if (choice == 'expense')
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'ප්‍රමාණය (${app.currency})',
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(app.l.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(app.l.t('save')),
          ),
        ],
      ),
    );
    if (saved != true || titleCtrl.text.trim().isEmpty) return;
    final now = DateTime.now();
    if (choice == 'task') {
      await app.db!.insert('tasks', {
        'kind': 'task',
        'title': titleCtrl.text.trim(),
        'category': 'General',
        'priority': 'medium',
        'status': 'pending',
        'due_at':
            '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
        'recurrence': 'none',
        'reminder_offsets': '[]',
      });
      _go(1);
    } else {
      await app.db!.insert('transactions', {
        'type': 'expense',
        'category': 'Other',
        'title': titleCtrl.text.trim(),
        'amount': double.tryParse(amountCtrl.text.trim()) ?? 0,
        'date':
            '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
        'account': 'Cash',
      });
      _go(2);
    }
    app.bump();
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (_unlocked == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkLock(app));
    }
    if (app.settings['app_lock'] == 'true' && _unlocked != true) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock, size: 64),
              const Text('MyLife OS අගුළු දමා ඇත Locked'),
              FilledButton(
                onPressed: () {
                  setState(() => _unlocked = null);
                  _checkLock(app);
                },
                child: const Text('අගුළු අරින්න Unlock'),
              ),
            ],
          ),
        ),
      );
    }
    if (app.settings['onboarding_done'] != 'true') {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showOnboarding(app));
    }
    final bottomIndex = _primary.contains(_index)
        ? _primary.indexOf(_index)
        : _primary.length; // More
    return Scaffold(
      appBar: AppBar(
        actions: [
          const LanguageSwitcher(compact: true),
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: app.l.t('search'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => GlobalSearchScreen(goTo: _go)),
            ),
          ),
        ],
        title: Text(app.l.t(_index == -1 ? 'more' : modules[_index].key)),
      ),
      drawer: Drawer(
        child: ListView(
          children: [
            DrawerHeader(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const MiraMascot(size: 64),
                  const Text(
                    'MyLife OS',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  Text(app.l.t('slogan')),
                  Text(app.profileName),
                ],
              ),
            ),
            for (var i = 0; i < modules.length; i++)
              ListTile(
                leading: Icon(modules[i].icon),
                title: Text(app.l.t(modules[i].key)),
                selected: _index == i,
                onTap: () {
                  _go(i);
                  Navigator.pop(context);
                },
              ),
          ],
        ),
      ),
      body: _index == -1 ? _MoreGrid(goTo: _go) : modules[_index].builder(_go),
      floatingActionButton: FloatingActionButton(
        tooltip: app.l.t('quickAdd'),
        onPressed: () => _quickAdd(context, app),
        child: const Icon(Icons.add),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: bottomIndex,
        onDestinationSelected: (i) {
          if (i < _primary.length) {
            _go(_primary[i]);
          } else {
            setState(() => _index = -1);
          }
        },
        destinations: [
          for (final i in _primary)
            NavigationDestination(
              icon: Icon(modules[i].icon),
              label: app.l.t(modules[i].key),
            ),
          NavigationDestination(
            icon: const Icon(Icons.grid_view),
            label: app.l.t('more'),
          ),
        ],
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
        child: ListTile(
          minTileHeight: 64,
          leading: CircleAvatar(
            radius: 22,
            backgroundColor: scheme.primaryContainer,
            child: Icon(icon, color: scheme.onPrimaryContainer),
          ),
          title: Text(
            title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(app.l.t('tapToOpen')),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (pinnedRow) const Icon(Icons.push_pin, size: 18),
              const Icon(Icons.chevron_right),
            ],
          ),
          onTap: onTap,
          onLongPress: onLongPress,
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(top: 8, bottom: 96),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
          child: Text(
            app.l.t('allModules'),
            style: Theme.of(context).textTheme.headlineMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        row(
          icon: Icons.dynamic_feed,
          title: app.l.t('feed'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => FeedScreen(goTo: goTo)),
          ),
        ),
        for (final entry in order)
          row(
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
            },
          ),
      ],
    );
  }
}
