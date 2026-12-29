import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/l10n.dart';
import '../core/notifications.dart';
import 'generic_module.dart' show confirmDialog;

const _channel = MethodChannel('com.viduranga.mylifeos/calls');

/// Trash / recycle bin: deleted items kept 30 days, restore or empty.
class TrashScreen extends ConsumerWidget {
  const TrashScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    final l = app.l;
    final items = app.trashItems;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.tr('කුණු බඳුන (දින 30)', 'Trash (30 days)', 'ゴミ箱（30日）')),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_forever),
            tooltip: l.tr('කුණු බඳුන හිස් කරන්න', 'Empty trash', 'ゴミ箱を空にする'),
            onPressed: items.isEmpty
                ? null
                : () async {
                    if (await confirmDialog(
                      context,
                      l.tr(
                        'කුණු බඳුන හිස් කරන්නද?',
                        'Empty the trash?',
                        'ゴミ箱を空にしますか？',
                      ),
                      l.tr(
                        'මෙය ආපසු ගත නොහැක.',
                        'This cannot be undone.',
                        '元に戻せません。',
                      ),
                    )) {
                      await app.emptyTrash();
                    }
                  },
          ),
        ],
      ),
      body: items.isEmpty
          ? Center(
              child: Text(
                l.tr('කුණු බඳුන හිස්ය.', 'Trash is empty.', 'ゴミ箱は空です。'),
              ),
            )
          : ListView.builder(
              itemCount: items.length,
              itemBuilder: (context, i) {
                final item = items[i];
                final rawRow = item['row'];
                final row = rawRow is Map
                    ? rawRow.cast<String, Object?>()
                    : const <String, Object?>{};
                return ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: Text(
                    '${row['title'] ?? item['table']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${item['table']} · '
                    '${l.tr('මැකුවේ', 'Deleted', '削除')} ${item['deleted_at']}',
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.restore_from_trash),
                    tooltip: l.t('restore'),
                    onPressed: () async {
                      try {
                        await app.restoreFromTrash(i);
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('${l.t('error')}: $e')),
                          );
                        }
                      }
                    },
                  ),
                );
              },
            ),
    );
  }
}

/// Alarm/reminder reliability setup wizard.
class ReliabilityWizard extends ConsumerStatefulWidget {
  const ReliabilityWizard({super.key});
  @override
  ConsumerState<ReliabilityWizard> createState() => _WizardState();
}

class _WizardState extends ConsumerState<ReliabilityWizard> {
  String _status = '';

  Future<void> _openSettings(String action) async {
    try {
      await _channel.invokeMethod('openSettings', {'action': action});
    } catch (e) {
      if (mounted) setState(() => _status = 'Settings ඇරිය නොහැක: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n(ref.watch(appStateProvider.select((a) => a.language)));
    return Scaffold(
      appBar: AppBar(
        title: Text(
          l.tr('එලාම් විශ්වාසනීයත්වය', 'Alarm reliability', 'アラームの信頼性'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'එලාම්/මතක් කිරීම් හරියට වැඩ කිරීමට මෙම පියවර සම්පූර්ණ කරන්න. '
                'Complete these steps so alarms/reminders fire on time.',
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.notifications),
            title: const Text('1. දැනුම්දීම් අවසරය Notification permission'),
            trailing: FilledButton(
              onPressed: () async {
                final ok = await NotificationService.requestPermission();
                if (mounted) {
                  setState(
                    () => _status = ok ? '✅ අවසරය ලැබුණා' : '⚠️ අවසරය නැත',
                  );
                }
              },
              child: Text(l.tr('ඉල්ලන්න', 'Request', 'リクエスト')),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.alarm),
            title: const Text('2. Exact alarm අවසරය'),
            subtitle: const Text(
              'Settings → Apps → MyLife OS → Alarms & reminders → Allow',
            ),
            trailing: FilledButton(
              onPressed: () => _openSettings(
                'android.settings.REQUEST_SCHEDULE_EXACT_ALARM',
              ),
              child: const Text('Settings'),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.battery_saver),
            title: const Text('3. Battery optimization නිදහස් කරන්න'),
            subtitle: const Text(
              'Battery → MyLife OS → Unrestricted (එලාම් පමා නොවීමට)',
            ),
            trailing: FilledButton(
              onPressed: () => _openSettings(
                'android.settings.IGNORE_BATTERY_OPTIMIZATION_SETTINGS',
              ),
              child: const Text('Settings'),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.play_arrow),
            title: const Text('4. පරීක්ෂණ එලාමය Test alarm (තත්පර 10)'),
            trailing: FilledButton(
              onPressed: () async {
                await NotificationService.requestPermission();
                final mode = await NotificationService.scheduleAlarm(
                  id: 899998,
                  title: 'පරීක්ෂණය Test',
                  when: DateTime.now().add(const Duration(seconds: 10)),
                  snoozeMinutes: 5,
                );
                if (mounted) {
                  setState(
                    () => _status = mode == null
                        ? '❌ සැකසීමට නොහැකි විය'
                        : '✅ සකසා ඇත ($mode) — තත්පර 10ක් රැඳෙන්න',
                  );
                }
              },
              child: const Text('Test'),
            ),
          ),
          if (_status.isNotEmpty)
            Padding(padding: const EdgeInsets.all(12), child: Text(_status)),
        ],
      ),
    );
  }
}
