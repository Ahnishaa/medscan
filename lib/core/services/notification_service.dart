import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Manages all local notification scheduling for MedScan.
///
/// All reminders are strictly on-device — no cloud, no internet calls.
/// Uses [FlutterLocalNotificationsPlugin] with timezone-aware daily scheduling
/// so reminders fire reliably even when the device crosses DST boundaries.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const _channelId = 'medscan_reminders';
  static const _channelName = 'Medication Reminders';
  static const _channelDescription =
      'Daily reminders to take your medication on time.';

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _initialised = false;

  // ── Initialisation ─────────────────────────────────────────────────────────

  /// Initialises the notification plugin and the timezone database.
  ///
  /// Must be called before any scheduling methods (typically from [main]).
  Future<void> init() async {
    if (_initialised) return;

    // Initialise the IANA timezone database bundled with the timezone package.
    tz_data.initializeTimeZones();

    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
    );

    await _plugin.initialize(initSettings);
    _initialised = true;

    // Request Android POST_NOTIFICATIONS permission proactively here,
    // NOT inside scheduleDailyReminder, to prevent a UI-thread deadlock
    // when the permission dialog fires from inside an async save flow.
    await requestPermission();
  }

  // ── Permission request ─────────────────────────────────────────────────────

  /// Requests the Android POST_NOTIFICATIONS runtime permission (API 33+).
  ///
  /// Safe to call on older APIs — returns true silently when not required.
  Future<bool> requestPermission() async {
    final android =
        _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return true; // iOS/macOS handle via init settings
    final granted = await android.requestNotificationsPermission();
    return granted ?? false;
  }

  // ── Scheduling ─────────────────────────────────────────────────────────────

  /// Schedules (or reschedules) a **daily** recurring local notification.
  ///
  /// - [id] — unique notification ID; reusing the same ID replaces the old one.
  /// - [title] — notification title shown in the system tray.
  /// - [body] — notification body text.
  /// - [hour] — 24-hour clock hour (0–23).
  /// - [minute] — minute (0–59).
  ///
  /// If the chosen time has already passed today, the first fire is tomorrow.
  Future<void> scheduleDailyReminder({
    required int id,
    required String title,
    required String body,
    required int hour,
    required int minute,
  }) async {
    assert(_initialised,
        'NotificationService.init() must be called before scheduling.');

    const androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDescription,
      importance: Importance.max,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
      playSound: true,
      enableVibration: true,
    );
    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
      macOS: iosDetails,
    );

    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );

    // If the target time already passed today, fire tomorrow instead.
    if (scheduled.isBefore(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }

    await _plugin.zonedSchedule(
      id,
      title,
      body,
      scheduled,
      details,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      // Required for iOS — interprets the scheduled time as wall-clock time.
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      // Repeat every day at the same clock time (respects DST changes).
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  // ── Cancellation ───────────────────────────────────────────────────────────

  /// Cancels a previously scheduled reminder by its [id].
  Future<void> cancelReminder(int id) => _plugin.cancel(id);

  /// Cancels every scheduled notification for this app.
  Future<void> cancelAll() => _plugin.cancelAll();
}
