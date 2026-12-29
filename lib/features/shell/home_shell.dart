import 'package:flutter/material.dart';

import '../../core/l10n/strings.dart';
import '../dashboard/dashboard_screen.dart';
import '../planner/planner_screen.dart';
import '../settings/settings_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _tabs = [
    ('dashboard', Icons.dashboard_outlined),
    ('planner', Icons.event_note_outlined),
    ('finance', Icons.account_balance_wallet_outlined),
    ('study', Icons.translate),
    ('more', Icons.apps),
  ];

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 600;
    final Widget body = switch (_index) {
      0 => const DashboardScreen(),
      1 => const PlannerScreen(),
      4 => const MoreScreen(),
      _ => ComingSoon(_tabs[_index].$1),
    };
    void select(int i) => setState(() => _index = i);

    return Scaffold(
      appBar: AppBar(title: Text(context.tr(_tabs[_index].$1))),
      body: SafeArea(
        child: wide
            ? Row(children: [
                NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: select,
                  labelType: NavigationRailLabelType.all,
                  scrollable: true,
                  destinations: [
                    for (final (key, icon) in _tabs)
                      NavigationRailDestination(
                          icon: Icon(icon), label: Text(context.tr(key))),
                  ],
                ),
                Expanded(child: body),
              ])
            : body,
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: select,
              destinations: [
                for (final (key, icon) in _tabs)
                  NavigationDestination(
                      icon: Icon(icon), label: context.tr(key)),
              ],
            ),
    );
  }
}

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  static const _modules = [
    ('documents', Icons.folder_outlined),
    ('work', Icons.work_outline),
    ('transport', Icons.train_outlined),
    ('food', Icons.restaurant_outlined),
    ('wellness', Icons.favorite_outline),
    ('phone', Icons.phone_android),
    ('communication', Icons.mail_outline),
    ('library', Icons.local_library_outlined),
    ('travel', Icons.flight_outlined),
    ('analytics', Icons.bar_chart),
    ('assistant', Icons.auto_awesome_outlined),
    ('settings', Icons.settings_outlined),
  ];

  @override
  Widget build(BuildContext context) => ListView(
        children: [
          for (final (key, icon) in _modules)
            ListTile(
              leading: Icon(icon),
              title: Text(context.tr(key)),
              subtitle:
                  key == 'settings' ? null : Text(context.tr('notBuilt')),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (context) => Scaffold(
                  appBar: AppBar(title: Text(context.tr(key))),
                  body: key == 'settings'
                      ? const SettingsScreen()
                      : ComingSoon(key),
                ),
              )),
            ),
        ],
      );
}

class ComingSoon extends StatelessWidget {
  const ComingSoon(this.moduleKey, {super.key});

  final String moduleKey;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.construction, size: 48),
          const SizedBox(height: 12),
          Text(context.tr(moduleKey),
              style: Theme.of(context).textTheme.titleLarge),
          Text(context.tr('notBuilt')),
        ]),
      );
}
