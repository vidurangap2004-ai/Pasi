import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Local reminder scheduling. A reminder is only reported as scheduled when
/// the plugin call completes without error; permission is requested
/// just-in-time and denial is handled gracefully (in-app reminder records
/// still exist).
class NotificationService {
  static final _plugin = FlutterLocalNotificationsPlugin();

  /// Set from Settings at app start.
  static bool reminderSound = true;
  static bool reminderVibration = true;
  static bool _initialized = false;

  static Future<bool> init() async {
    if (_initialized) return true;
    try {
      tzdata.initializeTimeZones();
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      );
      final ok = await _plugin.initialize(settings: settings) ?? false;
      _initialized = ok;
      return ok;
    } catch (e) {
      debugPrint('Notification init failed: $e');
      return false;
    }
  }

  /// Returns true only if permission was granted (or not required).
  static Future<bool> requestPermission() async {
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android == null) return false;
      return await android.requestNotificationsPermission() ?? false;
    } catch (e) {
      debugPrint('Notification permission failed: $e');
      return false;
    }
  }

  /// Schedules one reminder. Returns true only on plugin confirmation.
  static Future<bool> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime when,
  }) async {
    if (when.isBefore(DateTime.now())) return false;
    try {
      if (!await init()) return false;
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: tz.TZDateTime.from(when, tz.local),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            reminderSound
                ? 'mylife_reminders_sound'
                : 'mylife_reminders_silent',
            'MyLife OS reminders',
            channelDescription: 'Task, event and document reminders',
            importance: Importance.high,
            priority: Priority.high,
            playSound: reminderSound,
            enableVibration: reminderVibration,
            vibrationPattern: reminderVibration
                ? Int64List.fromList([0, 250, 150, 250])
                : null,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
      return true;
    } catch (e) {
      debugPrint('Schedule failed: $e');
      return false;
    }
  }

  /// Immediate notification (e.g. budget threshold alert).
  static Future<bool> showNow({
    required int id,
    required String title,
    required String body,
  }) async {
    try {
      if (!await init()) return false;
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            reminderSound
                ? 'mylife_reminders_sound'
                : 'mylife_reminders_silent',
            'MyLife OS reminders',
            channelDescription: 'Task, event and document reminders',
            importance: Importance.high,
            priority: Priority.high,
            playSound: reminderSound,
            enableVibration: reminderVibration,
            vibrationPattern: reminderVibration
                ? Int64List.fromList([0, 250, 150, 250])
                : null,
          ),
        ),
      );
      return true;
    } catch (e) {
      debugPrint('Show failed: $e');
      return false;
    }
  }

  /// Alarm scheduling: tries exact alarm, falls back to inexact.
  /// Returns 'exact', 'inexact', or null on failure.
  static Future<String?> scheduleAlarm({
    required int id,
    required String title,
    required DateTime when,
    required int snoozeMinutes,
    String sound = 'default',
    bool vibration = true,
  }) async {
    if (when.isBefore(DateTime.now())) return null;
    try {
      if (!await init()) return null;
      // Separate channel per sound (Android locks channel sound after
      // creation). 'default' = phone alarm sound; bundled tones are
      // res/raw WAVs generated for this app; custom = user-picked file.
      final channelId = 'mylife_alarms_$sound'.replaceAll(
        RegExp(r'[^a-z0-9_]'),
        '_',
      );
      final AndroidNotificationSound? androidSound = switch (sound) {
        'beep' => const RawResourceAndroidNotificationSound('alarm_beep'),
        'chime' => const RawResourceAndroidNotificationSound('alarm_chime'),
        'bell' => const RawResourceAndroidNotificationSound('alarm_bell'),
        _ when sound.startsWith('file:') => UriAndroidNotificationSound(
          sound.substring(5),
        ),
        _ => null, // phone default alarm sound
      };
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          'MyLife OS alarms ($sound)',
          channelDescription: 'Alarm clock notifications',
          sound: androidSound,
          enableVibration: vibration,
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          fullScreenIntent: true,
          actions: [
            AndroidNotificationAction(
              'snooze_$snoozeMinutes',
              'Snooze $snoozeMinutes min',
            ),
            const AndroidNotificationAction('dismiss', 'Dismiss'),
          ],
        ),
      );
      try {
        await _plugin.zonedSchedule(
          id: id,
          title: '⏰ $title',
          body: 'Alarm / එලාම්',
          scheduledDate: tz.TZDateTime.from(when, tz.local),
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        );
        return 'exact';
      } catch (_) {
        await _plugin.zonedSchedule(
          id: id,
          title: '⏰ $title',
          body: 'Alarm / එලාම්',
          scheduledDate: tz.TZDateTime.from(when, tz.local),
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
        return 'inexact';
      }
    } catch (e) {
      debugPrint('Alarm schedule failed: $e');
      return null;
    }
  }

  static Future<void> cancel(int id) async {
    try {
      await _plugin.cancel(id: id);
    } catch (_) {}
  }
}
