import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_state.dart';
import '../core/database.dart';
import '../core/logic.dart';
import 'generic_module.dart';
import 'shopping.dart' show ShoppingScreen;
import 'call_manager.dart' show CallManagerScreen, TranslatorScreen;
import 'chat.dart' show ChatScreen;
import 'nostr_chat.dart' show NostrChatScreen;
import 'transport_map.dart' show OdptLiveTab, TransportMap;
import 'study_data.dart' show workplacePhrases;

// ---------- Documents ----------
class DocumentsScreen extends ConsumerWidget {
  const DocumentsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    return Scaffold(
      body: Column(
        children: [
          Card(
            margin: const EdgeInsets.all(12),
            color: Theme.of(context).colorScheme.errorContainer,
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Do NOT store passport / residence-card numbers in notes. '
                'Encryption & biometric lock are planned for the next phase — not yet active in v0.1. '
                '/ හැඳුනුම්පත් අංක සටහන් වල නොතබන්න.',
              ),
            ),
          ),
          Expanded(child: _DocumentsList(app: app)),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _editDoc(context, app, null),
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _DocumentsList extends StatelessWidget {
  const _DocumentsList({required this.app});
  final AppState app;
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return FutureBuilder<List<Map<String, Object?>>>(
      key: ValueKey(app.revision),
      future: app.db!.list('documents', orderBy: 'expiry_date ASC'),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final rows = snap.data!;
        if (rows.isEmpty) return Center(child: Text(app.l.t('noData')));
        return ListView.builder(
          itemCount: rows.length,
          itemBuilder: (context, i) {
            final r = rows[i];
            final exp = DateTime.tryParse('${r['expiry_date'] ?? ''}');
            final days = exp == null ? null : daysUntil(exp, now);
            final warn = days != null && days <= 90;
            return Card(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              color: warn && days < 0
                  ? Theme.of(context).colorScheme.errorContainer
                  : null,
              child: ListTile(
                leading: Icon(warn ? Icons.warning : Icons.folder),
                title: Text('${r['title']}'),
                subtitle: Text(
                  [
                    '${r['category'] ?? ''}',
                    if (r['issue_date'] != null) 'Issued: ${r['issue_date']}',
                    if (r['expiry_date'] != null)
                      'Expiry: ${r['expiry_date']}${days != null ? ' ($days days)' : ''}',
                    if ('${r['tags'] ?? ''}'.isNotEmpty) 'Tags: ${r['tags']}',
                    if (r['file_path'] != null)
                      'File: ${'${r['file_path']}'.split('/').last}',
                    if ('${r['note'] ?? ''}'.isNotEmpty) '${r['note']}',
                  ].join('\n'),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: () async {
                    if (await confirmDialog(
                      context,
                      app.l.t('delete'),
                      '${r['title']}',
                    )) {
                      await app.deleteWithTrash('documents', r);
                      app.bump();
                    }
                  },
                ),
                onTap: () => _editDoc(context, app, r),
              ),
            );
          },
        );
      },
    );
  }
}

Future<void> _editDoc(
  BuildContext context,
  AppState app,
  Map<String, Object?>? existing,
) async {
  // Reuse generic editor shape via a dedicated dialog (documents table has
  // dedicated columns, not the generic shape).
  final title = TextEditingController(text: '${existing?['title'] ?? ''}');
  final issue = TextEditingController(text: '${existing?['issue_date'] ?? ''}');
  final expiry = TextEditingController(
    text: '${existing?['expiry_date'] ?? ''}',
  );
  final tags = TextEditingController(text: '${existing?['tags'] ?? ''}');
  final note = TextEditingController(text: '${existing?['note'] ?? ''}');
  var category = '${existing?['category'] ?? 'Passport'}';
  const cats = [
    'Passport',
    'Residence card',
    'School',
    'Employment',
    'Insurance',
    'Tax',
    'Receipt',
    'Other',
  ];
  if (!cats.contains(category)) category = 'Other';
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(existing == null ? app.l.t('add') : app.l.t('edit')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                decoration: InputDecoration(labelText: app.l.t('title')),
              ),
              DropdownButtonFormField<String>(
                initialValue: category,
                decoration: InputDecoration(labelText: app.l.t('category')),
                items: cats
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: (v) => setS(() => category = v ?? 'Other'),
              ),
              TextField(
                controller: issue,
                decoration: const InputDecoration(
                  labelText: 'Issue date YYYY-MM-DD',
                ),
              ),
              TextField(
                controller: expiry,
                decoration: const InputDecoration(
                  labelText: 'Expiry date YYYY-MM-DD',
                ),
              ),
              TextField(
                controller: tags,
                decoration: const InputDecoration(labelText: 'Tags'),
              ),
              TextField(
                controller: note,
                maxLines: 2,
                decoration: InputDecoration(labelText: app.l.t('notes')),
              ),
            ],
          ),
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
    ),
  );
  if (saved != true || title.text.trim().isEmpty) return;
  final row = {
    'title': title.text.trim(),
    'category': category,
    'issue_date': issue.text.trim().isEmpty ? null : issue.text.trim(),
    'expiry_date': expiry.text.trim().isEmpty ? null : expiry.text.trim(),
    'tags': tags.text.trim(),
    'note': note.text.trim(),
    'file_path': existing?['file_path'],
  };
  if (existing == null) {
    await app.db!.insert('documents', row);
  } else {
    await app.db!.update('documents', existing['id'] as int, row);
  }
  app.bump();
}

// ---------- Work & Career ----------
class WorkScreen extends StatelessWidget {
  const WorkScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return TabbedModule(
      tabs: [
        ('Shifts / වැඩ මුර', const _Shifts()),
        (
          'Applications / අයදුම්පත්',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'job_applications',
              title: 'Job applications',
              icon: Icons.business_center,
              statuses: ['applied', 'interview', 'offer', 'rejected'],
              dateLabel: 'Interview / application date',
              extraFields: ['company', 'position', 'contact'],
            ),
          ),
        ),
        ('Phrases / වාක්‍ය', const _Phrases()),
      ],
    );
  }
}

class _Phrases extends StatelessWidget {
  const _Phrases();
  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: workplacePhrases.length,
      itemBuilder: (context, i) {
        final p = workplacePhrases[i];
        return Card(
          child: ListTile(
            title: Text(p.$1),
            subtitle: Text('${p.$2}\n${p.$3}'),
            trailing: IconButton(
              icon: const Icon(Icons.copy),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: p.$1));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Copied / පිටපත් කළා')),
                  );
                }
              },
            ),
          ),
        );
      },
    );
  }
}

class _Shifts extends ConsumerWidget {
  const _Shifts();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    return Scaffold(
      body: FutureBuilder<List<Map<String, Object?>>>(
        key: ValueKey(app.revision),
        future: app.db!.list('work_shifts', orderBy: 'start_at ASC'),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snap.data!;
          if (rows.isEmpty) return Center(child: Text(app.l.t('noData')));
          var totalHours = 0.0, totalPay = 0.0;
          for (final r in rows) {
            final h = _shiftHours(r);
            totalHours += h;
            totalPay += h * ((r['hourly_wage'] as num?)?.toDouble() ?? 0);
          }
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Total: ${totalHours.toStringAsFixed(1)}h · Estimated pay / ඇස්තමේන්තු ගෙවීම: ${formatMoney(totalPay, app.currency)} (estimate, not payroll)',
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final r = rows[i];
                    final h = _shiftHours(r);
                    final pay =
                        h * ((r['hourly_wage'] as num?)?.toDouble() ?? 0);
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ListTile(
                        leading: const Icon(Icons.schedule),
                        title: Text('${r['employer'] ?? 'Shift'}'),
                        subtitle: Text(
                          '${r['start_at']} → ${r['end_at']}\n'
                          '${h.toStringAsFixed(1)}h · est. ${formatMoney(pay, app.currency)}'
                          '${r['overtime'] == 1 ? ' · overtime' : ''}'
                          '${r['night'] == 1 ? ' · night' : ''}',
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete),
                          onPressed: () async {
                            if (await confirmDialog(
                              context,
                              app.l.t('delete'),
                              '${r['employer']}',
                            )) {
                              await app.db!.delete(
                                'work_shifts',
                                r['id'] as int,
                              );
                              app.bump();
                            }
                          },
                        ),
                        onTap: () => _editShift(context, app, r),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _editShift(context, app, null),
        child: const Icon(Icons.add),
      ),
    );
  }

  double _shiftHours(Map<String, Object?> r) {
    final s = DateTime.tryParse('${r['start_at'] ?? ''}');
    final e = DateTime.tryParse('${r['end_at'] ?? ''}');
    if (s == null || e == null) return 0;
    final mins =
        e.difference(s).inMinutes -
        ((r['break_minutes'] as num?)?.toInt() ?? 0);
    return mins <= 0 ? 0 : mins / 60;
  }

  Future<void> _editShift(
    BuildContext context,
    AppState app,
    Map<String, Object?>? existing,
  ) async {
    final employer = TextEditingController(
      text: '${existing?['employer'] ?? ''}',
    );
    final start = TextEditingController(
      text:
          '${existing?['start_at'] ?? '${fmtDate(DateTime.now().add(const Duration(days: 1)))} 09:00'}',
    );
    final end = TextEditingController(
      text:
          '${existing?['end_at'] ?? '${fmtDate(DateTime.now().add(const Duration(days: 1)))} 17:00'}',
    );
    final wage = TextEditingController(
      text: '${existing?['hourly_wage'] ?? '1100'}',
    );
    final breakM = TextEditingController(
      text: '${existing?['break_minutes'] ?? '60'}',
    );
    var overtime = existing?['overtime'] == 1;
    var night = existing?['night'] == 1;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(existing == null ? app.l.t('add') : app.l.t('edit')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: employer,
                  decoration: const InputDecoration(
                    labelText: 'Employer / සේවායෝජකයා',
                  ),
                ),
                TextField(
                  controller: start,
                  decoration: const InputDecoration(
                    labelText: 'Start YYYY-MM-DD HH:MM',
                  ),
                ),
                TextField(
                  controller: end,
                  decoration: const InputDecoration(
                    labelText: 'End YYYY-MM-DD HH:MM',
                  ),
                ),
                TextField(
                  controller: wage,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Hourly wage (${app.currency})',
                  ),
                ),
                TextField(
                  controller: breakM,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Break minutes'),
                ),
                CheckboxListTile(
                  title: const Text('Overtime / අතිකාල'),
                  value: overtime,
                  onChanged: (v) => setS(() => overtime = v ?? false),
                ),
                CheckboxListTile(
                  title: const Text('Night shift / රාත්‍රී මුරය'),
                  value: night,
                  onChanged: (v) => setS(() => night = v ?? false),
                ),
              ],
            ),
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
      ),
    );
    if (saved != true) return;
    final row = {
      'employer': employer.text.trim(),
      'start_at': start.text.trim(),
      'end_at': end.text.trim(),
      'hourly_wage': double.tryParse(wage.text.trim()) ?? 0,
      'break_minutes': int.tryParse(breakM.text.trim()) ?? 0,
      'overtime': overtime ? 1 : 0,
      'night': night ? 1 : 0,
    };
    if (existing == null) {
      await app.db!.insert('work_shifts', row);
    } else {
      await app.db!.update('work_shifts', existing['id'] as int, row);
    }
    app.bump();
  }
}

// ---------- Simple tabbed generic modules ----------
class TransportScreen extends StatelessWidget {
  const TransportScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return TabbedModule(
      tabs: [
        (
          'Routes / මාර්ග',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'transport_routes',
              title: 'Saved routes',
              icon: Icons.train,
              categories: ['Train', 'Bus', 'Walk', 'Other'],
              showAmount: true,
              dateLabel: 'Date',
              extraFields: [
                'from_station',
                'to_station',
                'duration',
                'transfers',
              ],
              notice:
                  'ඔබේම වාර්තා. සජීවී තොරතුරු සඳහා Live tab එකේ ODPT (නොමිලේ යතුරක් අවශ්‍යයි) භාවිතා කරන්න. '
                  'Manual records; live info via ODPT with your free key in the Live tab.',
            ),
          ),
        ),
        ('සිතියම Map', const TransportMap()),
        ('Live / සජීවී (ODPT)', const OdptLiveTab()),
        (
          'History / ඉතිහාසය',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'travel_history',
              title: 'Travel history',
              icon: Icons.history,
              categories: ['Train', 'Bus', 'Other'],
              showAmount: true,
              extraFields: ['from_station', 'to_station'],
            ),
          ),
        ),
      ],
    );
  }
}

class FoodScreen extends StatelessWidget {
  const FoodScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return TabbedModule(
      tabs: [
        (
          'Meal plan / ආහාර සැලසුම',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'meal_plans',
              title: 'Meal plans',
              icon: Icons.restaurant_menu,
              categories: ['Breakfast', 'Lunch', 'Dinner', 'Snack'],
              extraFields: ['ingredients'],
            ),
          ),
        ),
        (
          'Recipes / වට්ටෝරු',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'recipes',
              title: 'Recipes',
              icon: Icons.menu_book,
              categories: ['Sri Lankan', 'Japanese', 'Other'],
              extraFields: ['ingredients', 'steps'],
            ),
          ),
        ),
        ('Shopping / සාප්පු ලැයිස්තුව', const ShoppingScreen()),
        (
          'Pantry / ගබඩාව',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'pantry_items',
              title: 'Pantry',
              icon: Icons.kitchen,
              categories: ['Dry', 'Fridge', 'Frozen', 'Other'],
              dateLabel: 'Expiry / කල් ඉකුත්වන දිනය',
              extraFields: ['quantity'],
            ),
          ),
        ),
        (
          'Purchases / මිලදී ගැනීම්',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'purchases',
              title: 'Purchases',
              icon: Icons.shopping_bag,
              categories: ['Electronics', 'Clothes', 'Food', 'Other'],
              showAmount: true,
              dateLabel: 'Purchase date',
              extraFields: ['warranty_until', 'return_deadline', 'store'],
            ),
          ),
        ),
      ],
    );
  }
}

class WellnessScreen extends StatelessWidget {
  const WellnessScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return TabbedModule(
      tabs: [
        (
          'Habits / පුරුදු',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'habits',
              title: 'Habits',
              icon: Icons.check_circle,
              statuses: ['pending', 'done'],
              extraFields: ['target', 'streak'],
            ),
          ),
        ),
        (
          'Records / වාර්තා',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'wellness_records',
              title: 'Wellness records',
              icon: Icons.favorite,
              categories: [
                'Sleep',
                'Water',
                'Exercise',
                'Medication',
                'Appointment',
                'Note',
              ],
              extraFields: ['value', 'unit'],
              notice:
                  'Personal records only — not medical advice or diagnosis. '
                  'Health Connect integration needs your explicit permission and is planned, not active in v0.1. '
                  '/ මෙය වෛද්‍ය උපදෙස් නොවේ.',
            ),
          ),
        ),
      ],
    );
  }
}

class CommunicationScreen extends StatelessWidget {
  const CommunicationScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return TabbedModule(
      tabs: [
        ('MyLife Chat / චැට්', const NostrChatScreen()),
        ('Share & Telegram', const ChatScreen()),
        (
          'Templates / ආකෘති',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'communication_items',
              title: 'Message templates',
              icon: Icons.message,
              categories: ['Email', 'Message', 'Work', 'School'],
              extraFields: ['recipient'],
              notice:
                  'MyLife OS never sends messages silently. Sending requires a connected provider and your explicit confirmation — not connected in v0.1; copy templates manually. '
                  '/ ඔබේ තහවුරු කිරීමකින් තොරව කිසිවක් නොයවයි.',
            ),
          ),
        ),
        (
          'Contacts / සම්බන්ධතා',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'contacts',
              title: 'Contact references',
              icon: Icons.contacts,
              extraFields: ['phone_or_email', 'relationship'],
            ),
          ),
        ),
        (
          'Reply reminders / පිළිතුරු',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'communication_items',
              title: 'Reply reminders',
              icon: Icons.reply,
              categories: ['Reply'],
              statuses: ['pending', 'done'],
              extraFields: ['recipient'],
            ),
          ),
        ),
      ],
    );
  }
}

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return GenericModuleScreen(
      config: ModuleConfig(
        table: 'library_items',
        title: 'Library',
        icon: Icons.library_books,
        categories: ['Book', 'PDF', 'Note', 'Link', 'Learning'],
        statuses: ['to read', 'reading', 'done'],
        extraFields: ['author_or_url', 'progress'],
        filePicker: true,
      ),
    );
  }
}

class TravelScreen extends StatelessWidget {
  const TravelScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return GenericModuleScreen(
      config: ModuleConfig(
        table: 'travel_plans',
        title: 'Travel',
        icon: Icons.flight,
        categories: [
          'Trip',
          'Itinerary',
          'Packing',
          'Accommodation',
          'Transport',
        ],
        statuses: ['planned', 'booked', 'done'],
        showAmount: true,
        dateLabel: 'Travel date / ගමන් දිනය',
        extraFields: ['destination', 'details'],
      ),
    );
  }
}

// ---------- Phone Manager ----------
class PhoneScreen extends ConsumerWidget {
  const PhoneScreen({super.key});

  static const _integrations = <(String, String, String)>[
    (
      'Notifications / දැනුම්දීම්',
      'Task & document reminders',
      'Requested just-in-time when you save a reminder. Manual alternative: in-app reminder list.',
    ),
    (
      'File / Photo picker',
      'Attach documents & library files',
      'Uses Android system picker; no broad storage permission. Manual alternative: type notes.',
    ),
    (
      'Calendar',
      'Sync events (planned)',
      'Needs READ/WRITE_CALENDAR permission + your approval. Manual alternative: Planner module.',
    ),
    (
      'Contacts',
      'Contact references (planned)',
      'Needs READ_CONTACTS. Manual alternative: Communication → Contacts.',
    ),
    (
      'Camera / Microphone',
      'Scanning & voice (planned)',
      'Requested only when used. Manual alternative: file picker / typing.',
    ),
    (
      'Location',
      'Transport help (planned)',
      'Foreground only, with explanation. Manual alternative: type station names.',
    ),
    (
      'Health Connect',
      'Wellness sync (planned)',
      'Explicit Health Connect consent. Manual alternative: Wellness records.',
    ),
    (
      'Call history',
      'Not requested',
      'Restricted by Google Play policy; MyLife OS uses manual call records instead.',
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TabbedModule(
      tabs: [
        (
          'Integrations / ඒකාබද්ධතා',
          ListView(
            padding: const EdgeInsets.all(12),
            children: [
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'Permissions are requested just-in-time, never secretly. '
                    'Nothing is uploaded without your explicit consent. '
                    'Export/delete controls are in Settings. / අවසර ඉල්ලන්නේ අවශ්‍ය විට පමණි.',
                  ),
                ),
              ),
              for (final i in _integrations)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.phone_android),
                    title: Text(i.$1),
                    subtitle: Text('${i.$2}\n${i.$3}'),
                  ),
                ),
            ],
          ),
        ),
        ('Call manager / ඇමතුම් කළමනාකරණය', const CallManagerScreen()),
        ('Translator / පරිවර්තකය', const TranslatorScreen()),
        (
          'Call records / ඇමතුම් වාර්තා',
          const GenericModuleScreen(
            config: ModuleConfig(
              table: 'call_records',
              title: 'Manual call records',
              icon: Icons.call,
              categories: ['Incoming', 'Outgoing', 'Missed'],
              extraFields: ['person', 'duration'],
              notice: 'Manual records. Call log is read only with your permission in Call manager tab.',
            ),
          ),
        ),
      ],
    );
  }
}

// ---------- Analytics ----------
class AnalyticsScreen extends ConsumerWidget {
  const AnalyticsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    final db = app.db!;
    final now = DateTime.now();
    return FutureBuilder<Map<String, List<Map<String, Object?>>>>(
      key: ValueKey(app.revision),
      future: () async {
        return {
          'tasks': await db.list('tasks'),
          'tx': await db.list('transactions'),
          'shifts': await db.list('work_shifts'),
          'progress': await db.list('study_progress'),
          'habits': await db.list('habits'),
        };
      }(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final d = snap.data!;
        final tasks = d['tasks']!;
        final done = tasks.where((t) => t['status'] == 'done').length;
        final month = summarizeFinance(
          d['tx']!,
          from: monthStart(now),
          to: monthEnd(now),
        );
        final cats = expenseByCategory(
          d['tx']!.where((r) {
            final dt = DateTime.tryParse('${r['date']}');
            return dt != null &&
                !dt.isBefore(monthStart(now)) &&
                !dt.isAfter(monthEnd(now));
          }).toList(),
        );
        var workHours = 0.0;
        for (final s in d['shifts']!) {
          final st = DateTime.tryParse('${s['start_at'] ?? ''}');
          final en = DateTime.tryParse('${s['end_at'] ?? ''}');
          if (st != null && en != null) {
            workHours +=
                (en.difference(st).inMinutes -
                    ((s['break_minutes'] as num?)?.toInt() ?? 0)) /
                60;
          }
        }
        final habits = d['habits']!;
        final habitsDone = habits.where((h) => h['status'] == 'done').length;
        Widget section(String title, String body) => Card(
          margin: const EdgeInsets.symmetric(vertical: 6),
          child: ListTile(
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(body),
          ),
        );
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Report range / වාර්තා කාලය: ${fmtDate(monthStart(now))} → ${fmtDate(monthEnd(now))} (finance) · all-time (tasks/work/study)',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            section(
              'Productivity / ඵලදායිතාව',
              'Tasks done: $done/${tasks.length} (${(completionRate(done, tasks.length) * 100).round()}%)',
            ),
            section(
              'Finance / මුදල්',
              'Income ${formatMoney(month.income, app.currency)} · '
                  'Expense ${formatMoney(month.expense, app.currency)} · '
                  'Balance ${formatMoney(month.balance, app.currency)}',
            ),
            section(
              'Spending by category / වර්ගය අනුව',
              cats.isEmpty
                  ? '—'
                  : cats.entries
                        .map(
                          (e) =>
                              '${e.key}: ${formatMoney(e.value, app.currency)}',
                        )
                        .join('\n'),
            ),
            section(
              'Work / රැකියාව',
              'Recorded shift hours: ${workHours.toStringAsFixed(1)}h',
            ),
            section(
              'Japanese study / ජපන් අධ්‍යාපනය',
              'Items studied: ${d['progress']!.length}',
            ),
            section('Habits / පුරුදු', 'Done: $habitsDone/${habits.length}'),
            const Text(
              'All figures are calculated transparently from your local records. / සියල්ල ඔබේ දත්ත වලින් ගණනය කෙරේ.',
            ),
          ],
        );
      },
    );
  }
}

/// Helper for audit/debug: counts per table.
Future<Map<String, int>> tableCounts(AppDb db) async {
  final out = <String, int>{};
  for (final t in AppDb.allTables) {
    out[t] = (await db.list(t)).length;
  }
  return out;
}
