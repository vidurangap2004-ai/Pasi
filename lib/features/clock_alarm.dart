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
  @override
  void initState() {
    super.initState();
    tzdata.initializeTimeZones();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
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
            const Text(
              '🌍 ලෝක ඔරලෝසුව World clock',
              style: TextStyle(fontWeight: FontWeight.bold),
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
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                z.split('/').last,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text('$hh:$mm:$ss'),
                              Text(
                                '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}'
                                '${diffH == 0 ? '' : ' (${diffH > 0 ? '+' : ''}${diffH.toStringAsFixed(diffH % 1 == 0 ? 0 : 1)}h)'}',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ],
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
  Future<void> _scheduleAlarm(AppState app, Map<String, Object?> alarm) async {
    final extra = _extra(alarm);
    final parts = '${alarm['date']}'.split(':');
    if (parts.length != 2) return;
    final hour = int.tryParse(parts[0]) ?? 7;
    final minute = int.tryParse(parts[1]) ?? 0;
    final days = (extra['days'] as List?)?.cast<int>() ?? const <int>[];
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
        id: 800000 + (alarm['id'] as int) * 10 + candidate.weekday,
        title: '${alarm['title']}',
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
                ? 'එලාමය සකසා ඇත ($mode, $scheduled) Alarm scheduled'
                : 'එලාමය සැකසීමට නොහැකි විය — අවසර පරීක්ෂා කරන්න',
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
    final extra = existing == null ? <String, Object?>{} : _extra(existing);
    final label = TextEditingController(
      text: '${existing?['title'] ?? 'Wake up'}',
    );
    var time = const TimeOfDay(hour: 7, minute: 0);
    final parts = '${existing?['date'] ?? ''}'.split(':');
    if (parts.length == 2) {
      time = TimeOfDay(
        hour: int.tryParse(parts[0]) ?? 7,
        minute: int.tryParse(parts[1]) ?? 0,
      );
    }
    var days = <int>{...((extra['days'] as List?)?.cast<int>() ?? const [])};
    var snooze = (extra['snooze'] as num?)?.toInt() ?? 10;
    var sound = '${extra['sound'] ?? 'default'}';
    var vibration = extra['vibration'] != false;
    var voice = extra['voice'] == true;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('එලාමය Alarm'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: label,
                  decoration: const InputDecoration(labelText: 'නම Label'),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('වේලාව ${time.format(ctx)}'),
                  trailing: const Icon(Icons.schedule),
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: ctx,
                      initialTime: time,
                    );
                    if (picked != null) setS(() => time = picked);
                  },
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (var d = 1; d <= 7; d++)
                      FilterChip(
                        label: Text(
                          ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d -
                              1],
                        ),
                        selected: days.contains(d),
                        onSelected: (v) =>
                            setS(() => v ? days.add(d) : days.remove(d)),
                      ),
                  ],
                ),
                DropdownButtonFormField<int>(
                  initialValue: snooze,
                  decoration: const InputDecoration(labelText: 'Snooze (min)'),
                  items: [
                    for (final m in [5, 10, 15, 30])
                      DropdownMenuItem(value: m, child: Text('$m')),
                  ],
                  onChanged: (v) => setS(() => snooze = v ?? 10),
                ),
                DropdownButtonFormField<String>(
                  initialValue: sound.startsWith('file:') ? 'file' : sound,
                  decoration: const InputDecoration(labelText: 'ශබ්දය Sound'),
                  items: const [
                    DropdownMenuItem(
                      value: 'default',
                      child: Text('දුරකථනයේ එලාම් ශබ්දය Phone default'),
                    ),
                    DropdownMenuItem(value: 'beep', child: Text('Beep (app)')),
                    DropdownMenuItem(
                      value: 'chime',
                      child: Text('Chime (app)'),
                    ),
                    DropdownMenuItem(value: 'bell', child: Text('Bell (app)')),
                    DropdownMenuItem(
                      value: 'file',
                      child: Text('මගේ audio ගොනුව My file…'),
                    ),
                  ],
                  onChanged: (v) async {
                    if (v == 'file') {
                      final f = await FilePicker.pickFile(type: FileType.audio);
                      if (f?.path != null) {
                        setS(() => sound = 'file:${f!.path}');
                      }
                    } else {
                      setS(() => sound = v ?? 'default');
                    }
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('කම්පනය Vibration'),
                  value: vibration,
                  onChanged: (v) => setS(() => vibration = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('හඬ එලාමය Voice alarm (TTS)'),
                  subtitle: const Text(
                    'ඇප් එක විවෘතව තිබෙන විට නම කතා කරයි; පසුබිමේ Android සීමා ඇත.',
                  ),
                  value: voice,
                  onChanged: (v) => setS(() => voice = v),
                ),
                Row(
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('අහන්න Preview'),
                      onPressed: () async {
                        if (voice) {
                          final tts = FlutterTts();
                          await tts.setLanguage('si-LK');
                          await tts.speak(label.text);
                        } else {
                          await NotificationService.scheduleAlarm(
                            id: 899999,
                            title: 'Preview: ${label.text}',
                            when: DateTime.now().add(
                              const Duration(seconds: 2),
                            ),
                            snoozeMinutes: snooze,
                            sound: sound,
                            vibration: vibration,
                          );
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('අවලංගු කරන්න'),
            ),
            FilledButton(
              onPressed: () async {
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
                if (existing == null) {
                  id = await app.db!.insert('alarms', row);
                } else {
                  id = existing['id'] as int;
                  await app.db!.update('alarms', id, row);
                }
                await NotificationService.requestPermission();
                await _scheduleAlarm(app, {...row, 'id': id});
                app.bump();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('සුරකින්න'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final zones = worldZones(app);
    return ListView(
      padding: const EdgeInsets.all(12),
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
                  final next = [...zones];
                  if (v) {
                    next.add(z);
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
            const Expanded(
              child: Text(
                '⏰ එලාම් Alarms',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.alarm_add),
              label: const Text('එකතු කරන්න'),
              onPressed: () => _editAlarm(app),
            ),
          ],
        ),
        FutureBuilder<List<Map<String, Object?>>>(
          key: ValueKey(app.revision),
          future: app.db!.list('alarms'),
          builder: (context, snap) {
            if (!snap.hasData) return const LinearProgressIndicator();
            if (snap.data!.isEmpty) {
              return const Text('එලාම් නැත. No alarms yet.');
            }
            return Column(
              children: [
                for (final a in snap.data!)
                  ListTile(
                    leading: const Icon(Icons.alarm),
                    title: Text('${a['date']} · ${a['title']}'),
                    subtitle: Text(
                      'Sound: ${_extra(a)['sound'] ?? 'default'} · '
                      'Snooze: ${_extra(a)['snooze'] ?? 10} min',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch(
                          value: a['status'] == 'enabled',
                          onChanged: (v) async {
                            await app.db!.update('alarms', a['id'] as int, {
                              'status': v ? 'enabled' : 'disabled',
                            });
                            if (v) {
                              await _scheduleAlarm(app, a);
                            } else {
                              for (var d = 1; d <= 7; d++) {
                                await NotificationService.cancel(
                                  800000 + (a['id'] as int) * 10 + d,
                                );
                              }
                            }
                            app.bump();
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete),
                          onPressed: () async {
                            await app.db!.delete('alarms', a['id'] as int);
                            app.bump();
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
        const Text(
          'සටහන: Android හි exact alarm අවසරය නැත්නම් inexact ලෙස '
          'සැකසේ. ශබ්දය notification channel එකෙන් එයි; channel '
          'ශබ්දය පසුව වෙනස් කළ නොහැකි නිසා ශබ්දයක් සඳහා වෙනම '
          'channel එකක් භාවිතා කරයි.',
          style: TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}
