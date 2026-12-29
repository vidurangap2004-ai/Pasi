// v1.4 deep overflow audit (part A: screens).
//
// Pumps every screen / tab / dialog that can be instantiated with
// empty data at 320x568 and 412x915, text scale 1.0 and 1.6, in the
// real app theme (dark + light), scrolls the content, visits every
// tab, taps view-switcher chips/segments on the first tab and opens
// the add dialog/sheet behind the FAB (or add icon) where present.
//
// Empty data = a real open database with zero rows: the sqflite
// method channel is mocked to answer every query with no rows, so
// screens render their true empty states (search bars, FABs, empty
// lists) instead of the "database is not open" placeholder.
//
// Render/overflow exceptions fail the test. Exceptions that only
// happen because a platform plugin / network / asset is absent in
// the test environment are logged and ignored (see [_ignored]).
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mylife_os/core/app_state.dart';
import 'package:mylife_os/features/ai_settings.dart';
import 'package:mylife_os/features/call_manager.dart';
import 'package:mylife_os/features/chat.dart';
import 'package:mylife_os/features/clock_alarm.dart';
import 'package:mylife_os/features/dashboard.dart';
import 'package:mylife_os/features/dictionary_screen.dart';
import 'package:mylife_os/features/essentials.dart';
import 'package:mylife_os/features/extras.dart';
import 'package:mylife_os/features/feed_screen.dart';
import 'package:mylife_os/features/finance.dart';
import 'package:mylife_os/features/free_services.dart';
import 'package:mylife_os/features/games.dart';
import 'package:mylife_os/features/generic_module.dart';
import 'package:mylife_os/features/integrations_screen.dart';
import 'package:mylife_os/features/kana_keyboard.dart';
import 'package:mylife_os/features/modules.dart';
import 'package:mylife_os/features/nostr_chat.dart';
import 'package:mylife_os/features/planner.dart';
import 'package:mylife_os/features/report_problem.dart';
import 'package:mylife_os/features/shopping.dart';
import 'package:mylife_os/features/stickers.dart';
import 'package:mylife_os/features/stroke_practice.dart';
import 'package:mylife_os/features/study.dart';
import 'package:mylife_os/features/tour.dart';
import 'package:mylife_os/features/transport_map.dart';
import 'package:mylife_os/main.dart';
import 'package:sqflite/sqflite.dart'
    show databaseFactory, databaseFactorySqflitePlugin;

late AppState _app;

const _sizes = [Size(320, 568), Size(412, 915)];
const _scales = [1.0, 1.6];
const _brightnesses = [Brightness.dark, Brightness.light];

/// Non-render noise from the test environment only.
bool _ignored(Object e) {
  final s = '$e';
  return s.contains('MissingPluginException') ||
      s.contains('PlatformException') ||
      s.contains('Unable to load asset') ||
      s.contains('HTTP request failed') ||
      s.contains('SocketException') ||
      s.contains('HandshakeException') ||
      s.contains('Connection closed') ||
      s.contains('NetworkImage') ||
      s.contains('Failed to load network image') ||
      s.contains('TileProvider') ||
      s.contains('tile') && s.contains('400');
}

class _Audit {
  _Audit(this.tester, this.name);
  final WidgetTester tester;
  final String name;
  final failures = <String>[];
  final _flutterErrors = <FlutterErrorDetails>[];
  var combo = '';
  var phase = 'pump';

  void drain() {
    for (final details in _flutterErrors) {
      final e = details.exception;
      if (_ignored(e)) {
        debugPrint('v14 ignored [$name $combo $phase]: $e');
      } else {
        // Full diagnostics name the error-causing widget + source line.
        final lines = details.toString().split('\n');
        final keep = <String>[];
        for (var i = 0; i < lines.length; i++) {
          final l = lines[i];
          if (l.trimLeft().startsWith('#') ||
              l.contains('When the exception')) {
            continue;
          }
          if (l.contains('overflowed by') ||
              l.contains('was thrown') ||
              l.contains('error-causing') ||
              l.contains('constraints:') ||
              l.contains('size: Size') ||
              l.contains('Unable to') ||
              l.contains('hasSize') ||
              l.contains('not laid out') ||
              l.contains('unbounded') ||
              l.contains('Incorrect use') ||
              l.contains('failed assertion') ||
              l.contains('.dart:')) {
            keep.add(l.trim());
          }
        }
        final detail = keep.isEmpty ? '$e' : keep.toSet().take(12).join(' | ');
        failures.add('[$combo $phase] $detail');
      }
    }
    _flutterErrors.clear();
    Object? e;
    while ((e = tester.takeException()) != null) {
      if (_ignored(e!)) {
        debugPrint('v14 ignored [$name $combo $phase]: $e');
      } else {
        failures.add('[$combo $phase] $e');
      }
    }
  }

  Future<void> pump([Duration d = const Duration(milliseconds: 350)]) async {
    await tester.pump(d);
    drain();
  }

  /// Advance fake time in frame-sized steps. A single large pump
  /// fires timers (e.g. delayed controller disposal) before drawing
  /// the frame that removes a closing dialog, which real 60fps
  /// rendering never does.
  Future<void> pumpStepped(Duration total) async {
    var left = total;
    while (left > Duration.zero) {
      final step = left > const Duration(milliseconds: 150)
          ? const Duration(milliseconds: 150)
          : left;
      await tester.pump(step);
      left -= step;
    }
    drain();
  }

  /// Let real async work (asset loads, mocked channels) complete.
  Future<void> settleReal() async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await pump(const Duration(milliseconds: 120));
  }

  Future<void> scrollContent({int times = 2, double dy = -520}) async {
    for (var i = 0; i < times; i++) {
      phase = 'scroll$i';
      Finder? target;
      for (final el in find.byType(Scrollable).evaluate()) {
        final w = el.widget as Scrollable;
        if (w.axisDirection != AxisDirection.down) continue;
        final size = tester.getSize(find.byWidget(w));
        if (size.height < 160 || size.width < 160) continue;
        target = find.byWidget(w);
        break;
      }
      if (target == null) return;
      await tester.drag(target, Offset(0, dy), warnIfMissed: false);
      await pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> tapFinder(Finder f, String what) async {
    phase = what;
    try {
      final visible = tester.ensureVisible(f);
      await tester.pump(const Duration(milliseconds: 250));
      await visible;
    } catch (_) {
      // Not inside a scrollable; tap directly below.
    }
    drain();
    await tester.tap(f, warnIfMissed: false);
    await pumpStepped(const Duration(milliseconds: 450));
  }

  Future<void> visitTabs() async {
    final tabBars = find.byType(TabBar);
    if (tabBars.evaluate().isEmpty) return;
    final tabs = find.descendant(of: tabBars.first, matching: find.byType(Tab));
    final count = tabs.evaluate().length;
    for (var i = 1; i < count; i++) {
      await tapFinder(tabs.at(i), 'tab$i');
      await settleReal();
      await scrollContent(times: 1);
    }
    if (count > 1) await tapFinder(tabs.first, 'tab0-return');
  }

  Future<void> visitChipsAndSegments() async {
    // View-switcher chips on the first tab (level/period/filter).
    final labels = <String>{};
    for (final type in [ChoiceChip, FilterChip]) {
      for (final el in find.byType(type).evaluate()) {
        final texts = find
            .descendant(
              of: find.byWidget(el.widget),
              matching: find.byType(Text),
            )
            .evaluate();
        for (final t in texts) {
          final data = (t.widget as Text).data;
          if (data != null && data.isNotEmpty) labels.add(data);
        }
      }
    }
    for (final label in labels.take(16)) {
      final chip = find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate(
          (w) => w is ChoiceChip || w is FilterChip,
        ),
      );
      if (chip.evaluate().isEmpty) continue;
      await tapFinder(chip.first, 'chip:$label');
      await scrollContent(times: 1);
    }
    // Segmented view switchers.
    final segLabels = <String>{};
    for (final el in find.byType(SegmentedButton).evaluate()) {
      final texts = find
          .descendant(of: find.byWidget(el.widget), matching: find.byType(Text))
          .evaluate();
      for (final t in texts) {
        final data = (t.widget as Text).data;
        if (data != null && data.isNotEmpty) segLabels.add(data);
      }
    }
    for (final label in segLabels.take(8)) {
      final text = find.descendant(
        of: find.byType(SegmentedButton),
        matching: find.text(label),
      );
      if (text.evaluate().isEmpty) continue;
      await tapFinder(text.first, 'segment:$label');
      await scrollContent(times: 1);
    }
  }

  Future<void> openAddDialog() async {
    phase = 'add-dialog';
    var opener = find.byType(FloatingActionButton);
    if (opener.evaluate().isEmpty) {
      opener = find.ancestor(
        of: find.byIcon(Icons.add),
        matching: find.byType(IconButton),
      );
    }
    if (opener.evaluate().isEmpty) return;
    await tester.tap(opener.first, warnIfMissed: false);
    await pump(const Duration(milliseconds: 550));
    await settleReal();
    phase = 'add-dialog-open';
    await scrollContent(times: 2);
    // Close whatever opened: dialog / sheet / pushed route.
    phase = 'add-dialog-close';
    for (final label in ['Cancel', 'Close', 'Done']) {
      final btn = find.widgetWithText(TextButton, label);
      if (btn.evaluate().isNotEmpty) {
        await tester.tap(btn.first, warnIfMissed: false);
        await pumpStepped(const Duration(milliseconds: 750));
        break;
      }
    }
    if (find.byType(AlertDialog).evaluate().isNotEmpty ||
        find.byType(BottomSheet).evaluate().isNotEmpty) {
      await tester.tapAt(const Offset(4, 4));
      await pumpStepped(const Duration(milliseconds: 750));
    }
    if (find.byType(AlertDialog).evaluate().isNotEmpty ||
        find.byType(BottomSheet).evaluate().isNotEmpty) {
      final ctx = tester.element(
        find.byType(AlertDialog).evaluate().isNotEmpty
            ? find.byType(AlertDialog).first
            : find.byType(BottomSheet).first,
      );
      Navigator.of(ctx).pop();
      await pumpStepped(const Duration(milliseconds: 750));
    }
  }

  /// Scroll until [finder] is built, tap it, and record a failure
  /// if no dialog/sheet actually opened (no silent skips).
  Future<void> openDialogVia(
    Finder finder,
    String what, {
    bool searchFromTop = true,
  }) async {
    // The audit already scrolled down; go back to the top first so
    // lazy lists rebuild their early items, then search downwards.
    if (searchFromTop) await scrollContent(times: 4, dy: 600);
    for (var i = 0; i < 14 && finder.evaluate().isEmpty; i++) {
      await scrollContent(times: 1, dy: -380);
    }
    if (finder.evaluate().isEmpty) {
      failures.add('[$combo $what] opener not found');
      return;
    }
    await tapFinder(finder.first, what);
    await settleReal();
    if (find.byType(AlertDialog).evaluate().isEmpty &&
        find.byType(BottomSheet).evaluate().isEmpty) {
      failures.add('[$combo $what] dialog did not open');
    }
    await scrollContent(times: 1);
    await closeAnyDialog();
  }

  Future<void> closeAnyDialog() async {
    phase = 'close-dialog';
    for (final label in ['Cancel', 'Close']) {
      final btn = find.widgetWithText(TextButton, label);
      if (btn.evaluate().isNotEmpty) {
        await tester.tap(btn.first, warnIfMissed: false);
        await pumpStepped(const Duration(milliseconds: 750));
        return;
      }
    }
    await tester.tapAt(const Offset(4, 4));
    await pumpStepped(const Duration(milliseconds: 750));
  }

  Future<void> run(
    Widget Function() build, {
    bool tabs = true,
    bool chips = true,
    bool addDialog = true,
    Future<void> Function(_Audit audit)? extra,
  }) async {
    final previousOnError = FlutterError.onError;
    FlutterError.onError = _flutterErrors.add;
    try {
      for (final size in _sizes) {
        for (final scale in _scales) {
          for (final brightness in _brightnesses) {
            combo =
                '${size.width.toInt()}x${size.height.toInt()} '
                'scale$scale ${brightness.name}';
            phase = 'pump';
            // Fresh AppState per combo (Riverpod disposes the
            // ChangeNotifier with the scope); the empty DB is shared.
            final app = AppState()
              ..db = _app.db
              ..settings = {
                'language': 'en',
                'currency': 'JPY',
                'theme': brightness.name,
                'profile_name': 'Viduranga',
              }
              ..ready = true;
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            await tester.pumpWidget(
              ProviderScope(
                overrides: [appStateProvider.overrideWith((ref) => app)],
                child: MaterialApp(
                  theme: appTheme(brightness),
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: child ?? const SizedBox.shrink(),
                  ),
                  home: Scaffold(
                    body: KeyedSubtree(key: UniqueKey(), child: build()),
                  ),
                ),
              ),
            );
            await pump(const Duration(milliseconds: 350));
            await settleReal();
            await pump(const Duration(milliseconds: 900));
            await scrollContent();
            if (chips) await visitChipsAndSegments();
            if (tabs) await visitTabs();
            if (addDialog) await openAddDialog();
            if (extra != null) await extra(this);
            phase = 'dispose';
            // Let tab/page/dialog animations finish and drop focus
            // before unmounting, or the framework reports deactivated-
            // element assertions that are harness artefacts, not bugs.
            FocusManager.instance.primaryFocus?.unfocus();
            await pump(const Duration(milliseconds: 900));
            await tester.pumpWidget(const SizedBox.shrink());
            await pump(const Duration(milliseconds: 400));
          }
        }
      }
    } finally {
      FlutterError.onError = previousOnError;
    }
    tester.view.reset();
    expect(
      failures,
      isEmpty,
      reason: '$name overflow/render failures:\n${failures.join('\n---\n')}',
    );
  }
}

void _mockEmptyDb() {
  databaseFactory = databaseFactorySqflitePlugin;
  // flutter_map's tile cache asks path_provider for a cache dir;
  // without a mock that async error escapes the test zone.
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  // Secure storage: unmocked, its 5s timeout timers stay pending.
  messenger.setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (call) async => null,
  );
  // TTS / speech / biometrics: absent in tests, answer benignly.
  messenger.setMockMethodCallHandler(
    const MethodChannel('flutter_tts'),
    (call) async =>
        call.method.startsWith('get') &&
            call.method != 'getMaxSpeechInputLength'
        ? <Object?>[]
        : 1,
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('plugin.csdcorp.com/speech_to_text'),
    (call) async => false,
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/local_auth'),
    (call) async =>
        call.method == 'getAvailableBiometrics' ? <Object?>[] : false,
  );
  final cacheDir = Directory.systemTemp.createTempSync('mylife_v14_');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => cacheDir.path,
      );
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('com.tekartik.sqflite'), (
        call,
      ) async {
        switch (call.method) {
          case 'getDatabasesPath':
            return '/tmp/mylife_v14_nope';
          case 'openDatabase':
            return <String, Object?>{'id': 1};
          case 'query':
            final sql = '${(call.arguments as Map)['sql']}';
            if (sql.contains('user_version')) {
              return [
                {'user_version': 5},
              ];
            }
            if (sql.contains('table_info')) {
              return [
                for (final c in const [
                  'id',
                  'key',
                  'value',
                  'title',
                  'category',
                  'status',
                  'amount',
                  'date',
                  'note',
                  'extra',
                  'created_at',
                  'updated_at',
                  'type',
                  'account',
                  'subcategory',
                  'receipt_path',
                  'kind',
                  'priority',
                  'start_at',
                  'end_at',
                  'due_at',
                  'recurrence',
                  'reminder_offsets',
                  'employer',
                  'hourly_wage',
                  'break_minutes',
                  'overtime',
                  'night',
                  'issue_date',
                  'expiry_date',
                  'tags',
                  'file_path',
                  'item_key',
                  'item_type',
                  'level',
                  'interval_days',
                  'ease',
                  'repetitions',
                  'correct',
                  'wrong',
                  'next_review',
                  'task_id',
                  'remind_at',
                  'offset_label',
                  'scheduled',
                  'role',
                  'message',
                  'name',
                  'email',
                  'detail',
                ])
                  {'name': c},
              ];
            }
            return <Object?>[];
          case 'insert':
            return 1;
          case 'update':
          case 'delete':
            return 1;
          case 'batch':
            final ops =
                ((call.arguments as Map)['operations'] as List?) ?? const [];
            return List<Object?>.filled(ops.length, null);
          default:
            return null;
        }
      });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    _mockEmptyDb();
    _app = AppState();
    await _app.init();
    expect(
      _app.db,
      isNotNull,
      reason: 'empty-DB mock must open: ${_app.error}',
    );
  });

  final screens = <String, Widget Function()>{
    // Main modules (shell destinations + More).
    'Dashboard': () => DashboardScreen(goTo: (_) {}),
    'Planner': () => const PlannerScreen(),
    'Finance': () => const FinanceScreen(),
    'Study': () => const StudyScreen(),
    'Documents': () => const DocumentsScreen(),
    'Work': () => const WorkScreen(),
    'Transport': () => const TransportScreen(),
    'Food': () => const FoodScreen(),
    'Wellness': () => const WellnessScreen(),
    'Phone': () => const PhoneScreen(),
    'Communication': () => const CommunicationScreen(),
    'Library': () => const LibraryScreen(),
    'Travel': () => const TravelScreen(),
    'Analytics': () => const AnalyticsScreen(),
    'Ai': () => const AiScreen(),
    'Settings': () => const SettingsScreen(),
    'Games': () => const GamesScreen(),
    // Secondary screens.
    'Dictionary': () => const DictionaryScreen(),
    'Chat': () => const ChatScreen(),
    'Feed': () => FeedScreen(goTo: (_) {}),
    'Shopping': () => const ShoppingScreen(),
    'Integrations': () => const IntegrationsScreen(),
    'Pomodoro': () => const PomodoroScreen(),
    'GlobalSearch': () => GlobalSearchScreen(goTo: (_) {}),
    'Clock': () => const ClockScreen(),
    'CallManager': () => const CallManagerScreen(),
    'Translator': () => const TranslatorScreen(),
    'NostrChat': () => const NostrChatScreen(),
    'FreeServices': () => const FreeServicesScreen(),
    'Trash': () => const TrashScreen(),
    'ReliabilityWizard': () => const ReliabilityWizard(),
    'GuidedTour': () => const GuidedTour(),
    'TransportMap': () => const TransportMap(),
    'OdptLiveTab': () => const OdptLiveTab(),
    'StrokePractice': () => const StrokePractice(initialChar: '漢'),
    'Shell': () => const Shell(),
    // Individual games.
    'Game2048': () => const Game2048(),
    'SnakeGame': () => const SnakeGame(),
    'MemoryGame': () => const MemoryGame(),
    'SudokuGame': () => const SudokuGame(),
    'MinesweeperGame': () => const MinesweeperGame(),
    'TicTacToeGame': () => const TicTacToeGame(),
    'KanjiQuizGame': () => const KanjiQuizGame(),
    'KanaTypingGame': () => const KanaTypingGame(),
    'MastermindGame': () => const MastermindGame(),
    // Standalone cards / widgets.
    'WeatherCard': () => const WeatherCard(),
    'CurrencyConverter': () => const CurrencyConverter(),
    'OnlineLookup': () => const OnlineLookup(),
    'WorldClockCard': () => const WorldClockCard(),
    'AnalogClock': () => AnalogClock(time: DateTime(2026, 12, 30, 9, 41)),
    'MiraMascotAlive': () =>
        const MiraMascot(size: 200, alive: true, thinking: true),
    'TypewriterText': () => const TypewriterText(
      'A very long typewriter sentence that must wrap safely on a '
      'narrow phone even at a large text scale, without overflowing.',
    ),
    'StickerImage': () => const StickerImage(id: 'hello', size: 180),
    'StickerPicker': () => StickerPicker(onPick: (_) {}),
    'KanaKeyboard': () =>
        KanaKeyboard(controller: TextEditingController(text: 'こんにちは')),
    'ReportProblemButton': () => const ReportProblemButton(filled: true),
    'GenericModuleMaximal': () => const GenericModuleScreen(
      config: ModuleConfig(
        table: 'library_items',
        title: 'A very long module title for overflow checking',
        icon: Icons.library_books,
        categories: [
          'A very long category name',
          'Another extremely long category',
          'Short',
        ],
        statuses: ['to read', 'reading', 'done'],
        showAmount: true,
        extraFields: ['author_or_url', 'progress', 'details'],
        notice:
            'A long notice that explains this module in detail and must '
            'wrap safely at any size and text scale without pushing the '
            'list or the add button off the screen.',
        filePicker: true,
      ),
    ),
    'TabbedModuleLongTabs': () => TabbedModule(
      tabs: [
        for (var i = 0; i < 8; i++)
          ('Very long tab label $i', Center(child: Text('Tab body $i'))),
      ],
    ),
  };

  for (final entry in screens.entries) {
    testWidgets(
      '${entry.key}: no overflow at 320/412, scale 1.0/1.6, dark/light',
      (tester) async {
        await _Audit(tester, entry.key).run(entry.value);
      },
      timeout: const Timeout(Duration(minutes: 6)),
    );
  }

  testWidgets('confirmDialog: long title/body, all combos', (tester) async {
    await _Audit(tester, 'confirmDialog').run(
      () => Builder(
        builder: (context) => Center(
          child: FilledButton(
            onPressed: () => confirmDialog(
              context,
              'Delete this very long record title permanently?',
              'This action cannot be undone. The record, its notes and '
                  'its history will be removed from this phone. '
                  'Are you completely sure you want to continue?',
            ),
            child: const Text('Open'),
          ),
        ),
      ),
      tabs: false,
      chips: false,
      addDialog: false,
      extra: (audit) async {
        await audit.tapFinder(find.text('Open'), 'open-confirm');
        await audit.scrollContent(times: 1);
        final cancel = find.widgetWithText(TextButton, 'Cancel');
        if (cancel.evaluate().isNotEmpty) {
          await audit.tapFinder(cancel.first, 'close-confirm');
        }
      },
    );
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('reportProblem dialog: all combos', (tester) async {
    await _Audit(tester, 'reportProblem').run(
      () => const ReportProblemButton(filled: true),
      tabs: false,
      chips: false,
      addDialog: false,
      extra: (audit) async {
        await audit.tapFinder(find.text('Report a problem'), 'open-report');
        await audit.scrollContent(times: 2);
        final cancel = find.widgetWithText(TextButton, 'Cancel');
        if (cancel.evaluate().isNotEmpty) {
          await audit.tapFinder(cancel.first, 'close-report');
        }
      },
    );
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('sticker picker sheet: all combos', (tester) async {
    await _Audit(tester, 'stickerSheet').run(
      () => Builder(
        builder: (context) => Center(
          child: FilledButton(
            onPressed: () => showStickerPicker(context, (_) {}),
            child: const Text('Open stickers'),
          ),
        ),
      ),
      tabs: false,
      chips: false,
      addDialog: false,
      extra: (audit) async {
        await audit.tapFinder(find.text('Open stickers'), 'open-stickers');
        await audit.scrollContent(times: 2);
        await tester.tapAt(const Offset(4, 4));
        await audit.pump(const Duration(milliseconds: 400));
      },
    );
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('guided tour: every step, all combos', (tester) async {
    await _Audit(tester, 'guidedTourSteps').run(
      () => const GuidedTour(),
      tabs: false,
      chips: false,
      addDialog: false,
      extra: (audit) async {
        for (var i = 0; i < 12; i++) {
          final next = find.text('Next');
          if (next.evaluate().isEmpty) break;
          await audit.tapFinder(next.first, 'tour-next$i');
          await audit.scrollContent(times: 1);
        }
      },
    );
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('study kana + kanji dialogs: all combos', (tester) async {
    await _Audit(tester, 'studyDialogs').run(
      () => const StudyScreen(),
      tabs: false,
      chips: false,
      addDialog: false,
      extra: (audit) async {
        await audit.tapFinder(find.text('Kana').first, 'tab-kana');
        await audit.tapFinder(find.text('あ').first, 'open-kana-dialog');
        await audit.scrollContent(times: 1);
        await audit.closeAnyDialog();
        await audit.tapFinder(find.text('Kanji').first, 'tab-kanji');
        final cell = find.descendant(
          of: find.byType(GridView),
          matching: find.byType(InkWell),
        );
        if (cell.evaluate().isNotEmpty) {
          await audit.tapFinder(cell.first, 'open-kanji-dialog');
          await audit.scrollContent(times: 1);
          await audit.closeAnyDialog();
        }
      },
    );
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('nostr import dialog: all combos', (tester) async {
    await _Audit(tester, 'nostrImportDialog').run(
      () => const NostrChatScreen(),
      tabs: false,
      chips: false,
      addDialog: false,
      extra: (audit) async {
        await audit.settleReal();
        await audit.openDialogVia(
          find.text('nsec එකක් import කරන්න'),
          'open-import',
        );
      },
    );
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('ai memory dialog: all combos', (tester) async {
    await _Audit(tester, 'aiMemoryDialog').run(
      () => const AiScreen(),
      tabs: false,
      chips: false,
      addDialog: false,
      extra: (audit) async {
        await audit.openDialogVia(
          find.byIcon(Icons.psychology_outlined),
          'open-memory',
        );
      },
    );
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('settings restore dialog: all combos', (tester) async {
    await _Audit(tester, 'restoreDialog').run(
      () => const SettingsScreen(),
      tabs: false,
      chips: false,
      addDialog: false,
      extra: (audit) async {
        await audit.openDialogVia(
          find.widgetWithText(OutlinedButton, 'Restore'),
          'open-restore',
        );
      },
    );
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('integrations key dialog: all combos', (tester) async {
    await _Audit(tester, 'keyDialog').run(
      () => const IntegrationsScreen(),
      tabs: false,
      chips: false,
      addDialog: false,
      extra: (audit) async {
        // Provider key buttons live inside collapsed ExpansionTiles.
        await audit.scrollContent(times: 4, dy: 600);
        final tile = find.ancestor(
          of: find.textContaining('Gemini'),
          matching: find.byType(ExpansionTile),
        );
        for (var i = 0; i < 14 && tile.evaluate().isEmpty; i++) {
          await audit.scrollContent(times: 1, dy: -380);
        }
        if (tile.evaluate().isNotEmpty) {
          await audit.tapFinder(tile.first, 'expand-provider');
        }
        await audit.openDialogVia(
          find.text('යතුර ඇතුළත් කරන්න'),
          'open-key',
          searchFromTop: false,
        );
      },
    );
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('chat new conversation dialog: all combos', (tester) async {
    await _Audit(tester, 'newChatDialog').run(
      () => const ChatScreen(),
      tabs: false,
      chips: false,
      addDialog: false,
      extra: (audit) async {
        await audit.openDialogVia(find.text('New chat'), 'open-new-chat');
      },
    );
  }, timeout: const Timeout(Duration(minutes: 6)));

  testWidgets('shell: every bottom destination + More grid', (tester) async {
    await _Audit(tester, 'shellDestinations').run(
      () => const Shell(),
      tabs: false,
      chips: false,
      addDialog: false,
      extra: (audit) async {
        final dests = find.byType(NavigationDestination);
        final count = dests.evaluate().length;
        for (var i = 1; i < count; i++) {
          await audit.tapFinder(dests.at(i), 'destination$i');
          await audit.settleReal();
          await audit.scrollContent(times: 2);
        }
      },
    );
  }, timeout: const Timeout(Duration(minutes: 6)));
}
