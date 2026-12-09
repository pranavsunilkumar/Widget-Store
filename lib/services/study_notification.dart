import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/study_session.dart';

/// The ongoing "Study Mode is on" notification. It is the guarantee that
/// capture is never silent without a visible sign, even when the overlay is
/// off. Works from any isolate (the capture sheet updates the count).
class StudyNotification {
  StudyNotification._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static const _id = 7400;
  static const _channel = 'study_mode';

  static Future<void> _init() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_study')),
    );
    _ready = true;
  }

  /// Shows or updates the notification for a running session.
  static Future<void> show(StudySession session, String notebookName, int clips) async {
    try {
      await _init();
      final title = session.isPaused ? 'Study Mode paused' : 'Study Mode on';
      final body = '$notebookName · $clips clip${clips == 1 ? '' : 's'}'
          '${session.captureMode == CaptureMode.confirm ? ' · asking each time' : ''}';
      await _plugin.show(
        id: _id,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _channel,
            'Study Mode',
            channelDescription: 'Shown while Study Mode is saving clips to a notebook',
            importance: Importance.low,
            priority: Priority.low,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            showWhen: false,
            icon: 'ic_stat_study',
            color: const Color(0xFF2E7D32),
            category: AndroidNotificationCategory.status,
          ),
        ),
      );
    } catch (e) {
      // A missing notification permission must never break capture.
      debugPrint('Study notification failed: $e');
    }
  }

  static Future<void> cancel() async {
    try {
      await _init();
      await _plugin.cancel(id: _id);
    } catch (e) {
      debugPrint('Study notification cancel failed: $e');
    }
  }
}
