import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:remah/data/db/app_database.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Manages Android local daily notifications for Meal, Water, and Weigh-in reminders.
class ReminderNotificationService {
  ReminderNotificationService._();

  static final ReminderNotificationService instance =
      ReminderNotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized || kIsWeb || !Platform.isAndroid) return;
    try {
      tzdata.initializeTimeZones();
      final offset = DateTime.now().timeZoneOffset;
      tz.setLocalLocation(_locationForOffset(offset));

      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      await _plugin.initialize(
        const InitializationSettings(android: androidInit),
      );
      _initialized = true;
    } catch (_) {
      // Safe fallback in headless/test environments
    }
  }

  tz.Location _locationForOffset(Duration offset) {
    final hours = offset.inHours;
    if (hours == 7) return tz.getLocation('Asia/Jakarta');
    if (hours == 8) return tz.getLocation('Asia/Makassar');
    if (hours == 9) return tz.getLocation('Asia/Jayapura');
    // Fallback to Etc/GMT±N (note Etc/GMT sign is inverted)
    final sign = hours >= 0 ? '-' : '+';
    final name = hours == 0 ? 'UTC' : 'Etc/GMT$sign${hours.abs()}';
    try {
      return tz.getLocation(name);
    } catch (_) {
      return tz.UTC;
    }
  }

  Future<bool> requestPermission() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    await init();
    try {
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final granted = await androidImpl?.requestNotificationsPermission();
      return granted ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<void> syncReminder(Reminder reminder) async {
    if (kIsWeb || !Platform.isAndroid) return;
    await init();
    if (!_initialized) return;

    try {
      if (!reminder.enabled) {
        await _plugin.cancel(reminder.id);
        return;
      }

      final now = tz.TZDateTime.now(tz.local);
      var scheduled = tz.TZDateTime(
        tz.local,
        now.year,
        now.month,
        now.day,
        reminder.hour,
        reminder.minute,
      );
      if (scheduled.isBefore(now)) {
        scheduled = scheduled.add(const Duration(days: 1));
      }

      final body = switch (reminder.kind) {
        'water' => 'Time to drink a glass of water and log it in Vertigo.',
        'weight' => 'Step on the scale and log your morning weigh-in.',
        _ => 'Remember to log your ${reminder.label.toLowerCase()} in Vertigo.',
      };

      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'vertigo_reminders',
          'Vertigo Reminders',
          channelDescription: 'Daily meal, water, and weigh-in reminders',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
      );

      await _plugin.zonedSchedule(
        reminder.id,
        'Vertigo · ${reminder.label}',
        body,
        scheduled,
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    } catch (_) {
      // Never crash UI if OS denies or test environment lacks platform channels
    }
  }

  Future<void> syncAll(List<Reminder> reminders) async {
    for (final r in reminders) {
      await syncReminder(r);
    }
  }
}
