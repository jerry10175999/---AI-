import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class LocalNotificationService {
  LocalNotificationService._();

  static final LocalNotificationService instance =
  LocalNotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
  FlutterLocalNotificationsPlugin();

  Future<void> initialize() async {
    // 只給 iOS 使用，Android 不受影響
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }

    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const settings = InitializationSettings(
      iOS: iosSettings,
    );

    await _plugin.initialize(
      settings: settings,
    );

    final iosPlugin =
    _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();

    await iosPlugin?.requestPermissions(
      alert: true,
      badge: true,
      sound: true,
    );
  }

  Future<void> showFallNotification() async {
    // Android 不執行
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    const details = NotificationDetails(
      iOS: iosDetails,
    );

    await _plugin.show(
      id: DateTime.now().millisecondsSinceEpoch % 2147483647,
      title: '🚨 偵測到跌倒',
      body: '系統偵測到跌倒事件，請立即查看。',
      notificationDetails: details,
      payload: 'fall_alert',
    );
  }
}