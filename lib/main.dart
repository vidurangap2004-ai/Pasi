import 'dart:async';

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
      await NotificationService.init();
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
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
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
          : app.error != null
          ? Scaffold(body: Center(child: Text('Database error: ${app.error}')))
          : const Shell(),
    );
  }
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
              title: const Text('කාර්යයක් Task'),
              onTap: () => Navigator.pop(ctx, 'task'),
            ),
            ListTile(
              leading: const Icon(Icons.payments),
              title: const Text('වියදමක් Expense'),
              onTap: () => Navigator.pop(ctx, 'expense'),
            ),
            ListTile(
              leading: const Icon(Icons.work),
              title: const Text('වැඩ මුරය Shift (Work module)'),
              onTap: () => Navigator.pop(ctx, 'shift'),
            ),
            ListTile(
              leading: const Icon(Icons.school),
              title: const Text('ජපන් අධ්‍යාපනය Study'),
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
        title: Text(choice == 'task' ? 'නව කාර්යය' : 'නව වියදම'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'මාතෘකාව Title'),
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
            child: const Text('අවලංගු කරන්න'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('සුරකින්න'),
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
          const LanguageSwitcher(),
          IconButton(
            icon: const Icon(Icons.dynamic_feed),
            tooltip: 'MyLife Feed',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => FeedScreen(goTo: _go)),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: 'සියල්ල සොයන්න Global search',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => GlobalSearchScreen(goTo: _go)),
            ),
          ),
        ],
        title: Text(
          'MyLife OS · ${app.l.t(_index == -1 ? 'more' : modules[_index].key)}',
        ),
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
        tooltip: 'ඉක්මන් එකතු කිරීම Quick add',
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
    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.all(8),
          child: Text(
            'දිගු වේලාවක් ඔබා pin කරන්න Long-press to pin favorites',
            style: TextStyle(fontSize: 12),
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
            ),
            itemCount: order.length,
            itemBuilder: (context, idx) {
              final i = order[idx].key;
              final isPinned = pinned.contains(modules[i].key);
              return Card(
                child: InkWell(
                  onTap: () => goTo(i),
                  onLongPress: () async {
                    final next = {...pinned};
                    if (isPinned) {
                      next.remove(modules[i].key);
                    } else {
                      next.add(modules[i].key);
                    }
                    await app.setSetting('pinned_modules', next.join(','));
                  },
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        isPinned ? Icons.push_pin : modules[i].icon,
                        size: 36,
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          app.l.t(modules[i].key),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12),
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
