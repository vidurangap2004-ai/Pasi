import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/app_state.dart';
import '../core/notifications.dart';
import 'generic_module.dart' show confirmDialog, disposeControllersLater;

const _zoneChoices = [
  'Asia/Tokyo',
  'Asia/Colombo',
  'Asia/Kolkata',
  'Asia/Singapore',
  'Asia/Seoul',
  'Asia/Shanghai',
  'Asia/Dubai',
  'Europe/London',
  'Europe/Paris',
  'America/New_York',
  'America/Los_Angeles',
  'Australia/Sydney',
  'Pacific/Auckland',
  'UTC',
];

List<String> worldZones(AppState app) {
  final raw = app.settings['world_clock_zones'];
  if (raw == null || raw.isEmpty) return ['Asia/Tokyo', 'Asia/Colombo'];
  return raw.split(',').where((e) => e.isNotEmpty).toList();
}

class AnalogClock extends StatelessWidget {
  const AnalogClock({super.key, required this.time, this.size = 72});
  final DateTime time;
  final double size;
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _ClockPainter(time, Theme.of(context).colorScheme),
      ),
    );
  }
}

class _ClockPainter extends CustomPainter {
  _ClockPainter(this.time, this.scheme);
  final DateTime time;
  final ColorScheme scheme;
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    canvas.drawCircle(
      center,
      r - 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = scheme.primary,
    );
    void hand(double turns, double len, double width, Color color) {
      final a = turns * 2 * math.pi - math.pi / 2;
      canvas.drawLine(
        center,
        center + Offset(math.cos(a) * len, math.sin(a) * len),
        Paint()
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }

    hand(
      ((time.hour % 12) + time.minute / 60) / 12,
      r * 0.5,
      4,
      scheme.onSurface,
    );
    hand((time.minute + time.second / 60) / 60, r * 0.75, 3, scheme.onSurface);
    hand(time.second / 60, r * 0.85, 1.5, scheme.error);
  }

  @override
  bool shouldRepaint(_ClockPainter old) => old.time != time;
}

class WorldClockCard extends ConsumerStatefulWidget {
  const WorldClockCard({super.key});
  @override
  ConsumerState<WorldClockCard> createState() => _WorldClockCardState();
}

class _WorldClockCardState extends ConsumerState<WorldClockCard> {
  Timer? _timer;
  static bool _tzReady = false;
  @override
  void initState() {
    super.initState();
    if (!_tzReady) {
      tzdata.initializeTimeZones();
      _tzReady = true;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      // Kept-alive offstage tabs must not rebuild every second.
      if (mounted && TickerMode.valuesOf(context).enabled) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final zones = worldZones(app);
    final nowUtc = DateTime.now().toUtc();
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              app.l.tr('🌍 ලෝක ඔරලෝසුව', '🌍 World clock', '🌍 世界時計'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                for (final z in zones)
                  Builder(
                    builder: (context) {
                      tz.Location loc;
                      try {
                        loc = tz.getLocation(z);
                      } catch (_) {
                        return const SizedBox.shrink();
                      }
                      final t = tz.TZDateTime.from(nowUtc, loc);
                      final local = DateTime.now();
                      final diffH =
                          (t.timeZoneOffset - local.timeZoneOffset).inMinutes /
                          60;
                      final hh = t.hour.toString().padLeft(2, '0');
                      final mm = t.minute.toString().padLeft(2, '0');
                      final ss = t.second.toString().padLeft(2, '0');
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnalogClock(time: t, size: 56),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  z.split('/').last,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  '$hh:$mm:$ss',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}'
                                '${diffH == 0 ? '' : ' (${diffH > 0 ? '+' : ''}${diffH.toStringAsFixed(diffH % 1 == 0 ? 0 : 1)}h)'}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Clock screen: world clock management + alarm clock CRUD.
class ClockScreen extends ConsumerStatefulWidget {
  const ClockScreen({super.key});
  @override
  ConsumerState<ClockScreen> createState() => _ClockScreenState();
}

class _ClockScreenState extends ConsumerState<ClockScreen> {
  Future<List<Map<String, Object?>>>? _future;
  int _loadedRevision = -1;

  List<int> _daysOf(Map<String, Object?> extra) {
    final raw = extra['days'];
    if (raw is! List) return const [];
    return raw
        .map((e) => e is num ? e.toInt() : int.tryParse('$e'))
        .whereType<int>()
        .where((d) => d >= 1 && d <= 7)
        .toList();
  }

  Future<void> _cancelAlarm(int id) async {
    for (var d = 1; d <= 7; d++) {
      await NotificationService.cancel(800000 + id * 10 + d);
    }
  }

  Future<void> _scheduleAlarm(AppState app, Map<String, Object?> alarm) async {
    final alarmId = alarm['id'];
    if (alarmId is! int) return;
    final extra = _extra(alarm);
    final parts = '${alarm['date']}'.split(':');
    if (parts.length != 2) return;
    final hour = (int.tryParse(parts[0]) ?? 7).clamp(0, 23);
    final minute = (int.tryParse(parts[1]) ?? 0).clamp(0, 59);
    final days = _daysOf(extra);
    final snooze = (extra['snooze'] as num?)?.toInt() ?? 10;
    final sound = '${extra['sound'] ?? 'default'}';
    final vibration = extra['vibration'] != false;
    final now = DateTime.now();
    var scheduled = 0;
    var mode = '';
    for (
      var add = 0;
      add < 8 && scheduled < (days.isEmpty ? 1 : days.length);
      add++
    ) {
      final candidate = DateTime(
        now.year,
        now.month,
        now.day + add,
        hour,
        minute,
      );
      if (!candidate.isAfter(now)) continue;
      if (days.isNotEmpty && !days.contains(candidate.weekday)) continue;
      final result = await NotificationService.scheduleAlarm(
        id: 800000 + alarmId * 10 + candidate.weekday,
        title: '${alarm['title'] ?? 'Alarm'}',
        when: candidate,
        snoozeMinutes: snooze,
        sound: sound,
        vibration: vibration,
      );
      if (result != null) {
        scheduled++;
        mode = result;
      }
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            scheduled > 0
                ? app.l.tr(
                    'එලාමය සකසා ඇත ($mode, $scheduled)',
                    'Alarm scheduled ($mode, $scheduled)',
                    'アラームを設定しました（$mode、$scheduled件）',
                  )
                : app.l.tr(
                    'එලාමය සැකසීමට නොහැකි විය — අවසර පරීක්ෂා කරන්න',
                    'Could not schedule the alarm — check permissions',
                    'アラームを設定できませんでした。権限を確認してください',
                  ),
          ),
        ),
      );
    }
  }

  Map<String, Object?> _extra(Map<String, Object?> row) {
    try {
      return (jsonDecode('${row['extra'] ?? '{}'}') as Map)
          .cast<String, Object?>();
    } catch (_) {
      return {};
    }
  }

  Future<void> _editAlarm(
    AppState app, [
    Map<String, Object?>? existing,
  ]) async {
    if (app.db == null) return;
    final extra = existing == null ? <String, Object?>{} : _extra(existing);
    final label = TextEditingController(
      text: '${existing?['title'] ?? 'Wake up'}',
    );
    var time = const TimeOfDay(hour: 7, minute: 0);
    final parts = '${existing?['date'] ?? ''}'.split(':');
    if (parts.length == 2) {
      time = TimeOfDay(
        hour: (int.tryParse(parts[0]) ?? 7).clamp(0, 23),
        minute: (int.tryParse(parts[1]) ?? 0).clamp(0, 59),
      );
    }
    var days = <int>{..._daysOf(extra)};
    var snooze = (extra['snooze'] as num?)?.toInt() ?? 10;
    if (![5, 10, 15, 30].contains(snooze)) snooze = 10;
    var sound = '${extra['sound'] ?? 'default'}';
    if (!sound.startsWith('file:') &&
        !['default', 'beep', 'chime', 'bell'].contains(sound)) {
      sound = 'default';
    }
    var vibration = extra['vibration'] != false;
    var voice = extra['voice'] == true;
    var saving = false;
    final dayNames = [
      app.l.tr('සඳු', 'Mon', '月'),
      app.l.tr('අඟ', 'Tue', '火'),
      app.l.tr('බදා', 'Wed', '水'),
      app.l.tr('බ්‍රහ', 'Thu', '木'),
      app.l.tr('සිකු', 'Fri', '金'),
      app.l.tr('සෙන', 'Sat', '土'),
      app.l.tr('ඉරි', 'Sun', '日'),
    ];
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          insetPadding: EdgeInsets.fromLTRB(
            16,
            24,
            16,
            24 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          title: Text(app.l.tr('එලාමය', 'Alarm', 'アラーム')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: label,
                  decoration: InputDecoration(
                    labelText: app.l.tr('නම', 'Label', '名前'),
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${app.l.tr('වේලාව', 'Time', '時刻')} ${time.format(ctx)}',
                  ),
                  trailing: const Icon(Icons.schedule),
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: ctx,
                      initialTime: time,
                    );
                    if (picked != null && ctx.mounted) {
                      setS(() => time = picked);
                    }
                  },
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (var d = 1; d <= 7; d++)
                      FilterChip(
                        label: Text(dayNames[d - 1]),
                        selected: days.contains(d),
                        onSelected: (v) =>
                            setS(() => v ? days.add(d) : days.remove(d)),
                      ),
                  ],
                ),
                DropdownButtonFormField<int>(
                  initialValue: snooze,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: app.l.tr(
                      'Snooze (මිනිත්තු)',
                      'Snooze (min)',
                      'スヌーズ（分）',
                    ),
                  ),
                  items: [
                    for (final m in [5, 10, 15, 30])
                      DropdownMenuItem(value: m, child: Text('$m')),
                  ],
                  onChanged: (v) => setS(() => snooze = v ?? 10),
                ),
                DropdownButtonFormField<String>(
                  initialValue: sound.startsWith('file:') ? 'file' : sound,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: app.l.tr('ශබ්දය', 'Sound', '音'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'default',
                      child: Text(
                        app.l.tr(
                          'දුරකථනයේ එලාම් ශබ්දය',
                          'Phone default',
                          '端末のデフォルト',
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'beep',
                      child: Text(app.l.tr('Beep (ඇප්)', 'Beep (app)', 'ビープ')),
                    ),
                    DropdownMenuItem(
                      value: 'chime',
                      child: Text(
                        app.l.tr('Chime (ඇප්)', 'Chime (app)', 'チャイム'),
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'bell',
                      child: Text(app.l.tr('Bell (ඇප්)', 'Bell (app)', 'ベル')),
                    ),
                    DropdownMenuItem(
                      value: 'file',
                      child: Text(
                        app.l.tr(
                          'මගේ audio ගොනුව…',
                          'My audio file…',
                          '自分の音声ファイル…',
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: (v) async {
                    if (v == 'file') {
                      final f = await FilePicker.pickFile(type: FileType.audio);
                      if (f?.path != null && ctx.mounted) {
                        setS(() => sound = 'file:${f!.path}');
                      }
                    } else if (ctx.mounted) {
                      setS(() => sound = v ?? 'default');
                    }
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(app.l.tr('කම්පනය', 'Vibration', 'バイブレーション')),
                  value: vibration,
                  onChanged: (v) => setS(() => vibration = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    app.l.tr(
                      'හඬ එලාමය (TTS)',
                      'Voice alarm (TTS)',
                      '音声アラーム（TTS）',
                    ),
                  ),
                  subtitle: Text(
                    app.l.tr(
                      'ඇප් එක විවෘතව තිබෙන විට නම කතා කරයි; පසුබිමේ Android සීමා ඇත.',
                      'Speaks the label while the app is open; Android limits apply in the background.',
                      'アプリを開いているときに名前を読み上げます。バックグラウンドではAndroidの制限があります。',
                    ),
                  ),
                  value: voice,
                  onChanged: (v) => setS(() => voice = v),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.play_arrow),
                    label: Text(app.l.tr('අහන්න', 'Preview', 'プレビュー')),
                    onPressed: () async {
                      if (voice) {
                        final tts = FlutterTts();
                        await tts.setLanguage(
                          app.language == 'ja'
                              ? 'ja-JP'
                              : app.language == 'en'
                              ? 'en-US'
                              : 'si-LK',
                        );
                        await tts.speak(label.text);
                      } else {
                        await NotificationService.scheduleAlarm(
                          id: 899999,
                          title: 'Preview: ${label.text}',
                          when: DateTime.now().add(const Duration(seconds: 2)),
                          snoozeMinutes: snooze,
                          sound: sound,
                          vibration: vibration,
                        );
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: Text(app.l.t('cancel')),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      // Guard against double-tap inserting twice.
                      setS(() => saving = true);
                      try {
                        final row = <String, Object?>{
                          'title': label.text.trim().isEmpty
                              ? 'Alarm'
                              : label.text.trim(),
                          'date':
                              '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                          'status': 'enabled',
                          'extra': jsonEncode({
                            'days': days.toList()..sort(),
                            'snooze': snooze,
                            'sound': sound,
                            'vibration': vibration,
                            'voice': voice,
                          }),
                        };
                        int id;
                        final existingId = existing?['id'];
                        if (existing == null || existingId is! int) {
                          id = await app.db!.insert('alarms', row);
                        } else {
                          id = existingId;
                          await app.db!.update('alarms', id, row);
                          await _cancelAlarm(id);
                        }
                        await NotificationService.requestPermission();
                        await _scheduleAlarm(app, {...row, 'id': id});
                        app.bump();
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        if (ctx.mounted) {
                          setS(() => saving = false);
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                              content: Text(
                                app.l.tr(
                                  'සුරැකීමට නොහැකි විය: $e',
                                  'Could not save: $e',
                                  '保存できませんでした: $e',
                                ),
                              ),
                            ),
                          );
                        }
                      }
                    },
              child: Text(app.l.t('save')),
            ),
          ],
        ),
      ),
    );
    disposeControllersLater([label]);
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final zones = worldZones(app);
    if (app.db == null) {
      return Center(
        child: Text(
          app.l.tr(
            'දත්ත ගබඩාව විවෘත වී නැත.',
            'Database is not open.',
            'データベースが開いていません。',
          ),
        ),
      );
    }
    if (_future == null || _loadedRevision != app.revision) {
      _loadedRevision = app.revision;
      _future = app.db!.list('alarms');
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        const WorldClockCard(),
        Wrap(
          spacing: 8,
          children: [
            for (final z in _zoneChoices)
              FilterChip(
                label: Text(z.split('/').last),
                selected: zones.contains(z),
                onSelected: (v) async {
                  // Read fresh zones: rapid toggles must not overwrite
                  // each other from a stale build-time list.
                  final next = [...worldZones(app)];
                  if (v) {
                    if (!next.contains(z)) next.add(z);
                  } else {
                    next.remove(z);
                  }
                  await app.setSetting('world_clock_zones', next.join(','));
                },
              ),
          ],
        ),
        const Divider(),
        Row(
          children: [
            Expanded(
              child: Text(
                app.l.tr('⏰ එලාම්', '⏰ Alarms', '⏰ アラーム'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.alarm_add),
              label: Text(app.l.t('add')),
              onPressed: () => _editAlarm(app),
            ),
          ],
        ),
        FutureBuilder<List<Map<String, Object?>>>(
          future: _future,
          builder: (context, snap) {
            if (snap.hasError) {
              return FilledButton(
                onPressed: () => setState(() {
                  _future = null;
                  _loadedRevision = -1;
                }),
                child: Text(app.l.tr('නැවත උත්සාහ කරන්න', 'Retry', '再試行')),
              );
            }
            if (!snap.hasData) return const LinearProgressIndicator();
            if (snap.data!.isEmpty) {
              return Text(
                app.l.tr('එලාම් නැත.', 'No alarms yet.', 'アラームはまだありません。'),
              );
            }
            return Column(
              children: [
                for (final a in snap.data!)
                  ListTile(
                    leading: const Icon(Icons.alarm),
                    title: Text('${a['date'] ?? ''} · ${a['title'] ?? ''}'),
                    subtitle: Text(
                      '${app.l.tr('ශබ්දය', 'Sound', '音')}: ${_extra(a)['sound'] ?? 'default'} · '
                      'Snooze: ${_extra(a)['snooze'] ?? 10} ${app.l.tr('මිනි', 'min', '分')}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch(
                          value: a['status'] == 'enabled',
                          onChanged: (v) async {
                            final id = a['id'];
                            if (id is! int) return;
                            await app.db!.update('alarms', id, {
                              'status': v ? 'enabled' : 'disabled',
                            });
                            if (v) {
                              await _scheduleAlarm(app, a);
                            } else {
                              await _cancelAlarm(id);
                            }
                            app.bump();
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete),
                          onPressed: () async {
                            final id = a['id'];
                            if (id is! int) return;
                            if (await confirmDialog(
                                  context,
                                  app.l.t('delete'),
                                  '${a['date'] ?? ''} · ${a['title'] ?? ''}',
                                ) &&
                                context.mounted) {
                              // Cancel first so a deleted alarm never fires.
                              await _cancelAlarm(id);
                              await app.deleteWithTrash('alarms', a);
                            }
                          },
                        ),
                      ],
                    ),
                    onTap: () => _editAlarm(app, a),
                  ),
              ],
            );
          },
        ),
        Text(
          app.l.tr(
            'සටහන: Android හි exact alarm අවසරය නැත්නම් inexact ලෙස සැකසේ. ශබ්දය notification channel එකෙන් එයි; channel ශබ්දය පසුව වෙනස් කළ නොහැකි නිසා ශබ්දයක් සඳහා වෙනම channel එකක් භාවිතා කරයි.',
            'Note: without Android exact-alarm permission, alarms are scheduled inexact. Sound comes from the notification channel; a separate channel is used per sound because channel sound cannot be changed later.',
            '注：Androidの正確なアラーム権限がない場合、不正確なスケジュールになります。音は通知チャンネルから再生され、後から変更できないため音ごとに別チャンネルを使います。',
          ),
          style: const TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}
