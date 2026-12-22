// A notification when a backup finishes ("12 photos backed up"). Local only: nothing goes through a server.
// Works from the background backup too (it runs in its own isolate, so each side sets the plugin up itself).

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

final _plugin = FlutterLocalNotificationsPlugin();
bool _ready = false;

const _channel = AndroidNotificationDetails(
  'backups',
  'Backups',
  channelDescription: 'When photos have been backed up to your PC',
  importance: Importance.defaultImportance,
  priority: Priority.defaultPriority,
  icon: '@mipmap/ic_launcher',
);
const _details = NotificationDetails(
  android: _channel,
  iOS: DarwinNotificationDetails(presentAlert: true, presentBanner: true, presentList: true, presentSound: false),
);

Future<void> _init() async {
  if (_ready) return;
  await _plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    ),
  );
  _ready = true;
}

/// Asks once (when a backup first starts, or automatic backup is turned on). Saying no just means no notifications.
Future<void> askForNotifications() async {
  try {
    await _init();
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    await _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(
      alert: true,
      badge: false,
      sound: false,
    );
  } catch (_) {}
}

Future<void> notifyBackedUp({required int sent, required String pcName, int failed = 0}) async {
  if (sent <= 0) return;
  try {
    await _init();
    final where = pcName.isEmpty ? 'your PC' : pcName;
    await _plugin.show(
      id: 1,
      title: sent == 1 ? '📸 1 photo backed up' : '📸 $sent photos backed up',
      body: failed > 0
          ? "Safe on $where. $failed couldn't be sent; they'll be tried again next time."
          : 'Safe on $where.',
      notificationDetails: _details,
    );
  } catch (_) {}
}
