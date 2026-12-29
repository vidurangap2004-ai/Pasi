import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mylife_os/features/chat.dart';
import 'package:mylife_os/features/dashboard.dart';
import 'package:mylife_os/features/dictionary_screen.dart';
import 'package:mylife_os/features/feed_screen.dart';
import 'package:mylife_os/features/finance.dart';
import 'package:mylife_os/features/games.dart';
import 'package:mylife_os/features/modules.dart';
import 'package:mylife_os/features/planner.dart';
import 'package:mylife_os/features/shopping.dart';
import 'package:mylife_os/features/study.dart';

void main() {
  final screens = <String, Widget>{
    'Dashboard': DashboardScreen(goTo: (_) {}),
    'Planner': const PlannerScreen(),
    'Finance': const FinanceScreen(),
    'Study': const StudyScreen(),
    'Dictionary': const DictionaryScreen(),
    'Documents': const DocumentsScreen(),
    'Work': const WorkScreen(),
    'Transport': const TransportScreen(),
    'Food': const FoodScreen(),
    'Wellness': const WellnessScreen(),
    'Communication': const CommunicationScreen(),
    'Library': const LibraryScreen(),
    'Travel': const TravelScreen(),
    'Phone': const PhoneScreen(),
    'Analytics': const AnalyticsScreen(),
    'AI chat': const ChatScreen(),
    'Feed': FeedScreen(goTo: (_) {}),
    'Games': const GamesScreen(),
    'Shopping': const ShoppingScreen(),
  };
  for (final size in [const Size(320, 560), const Size(412, 915)]) {
    for (final e in screens.entries) {
      testWidgets('${e.key} no overflow at ${size.width.toInt()}dp',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(home: Scaffold(body: e.value)),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(seconds: 12));
        final ex = tester.takeException();
        expect(ex, isNull, reason: '${e.key} at $size threw: $ex');
      });
    }
  }
}
