import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class FcmService {
  FcmService._();

  static final FcmService instance = FcmService._();

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;

  final FlutterLocalNotificationsPlugin _localNotifications =
  FlutterLocalNotificationsPlugin();

  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundMessageSubscription;
  StreamSubscription<RemoteMessage>? _messageOpenedSubscription;

  static const String _channelId = 'fall_alerts_v2';
  static const String _channelName = '跌倒警報';
  static const String _channelDescription =
      '校園跌倒偵測系統的重要跌倒警報通知';

  static const AndroidNotificationChannel _fallAlertChannel =
  AndroidNotificationChannel(
    _channelId,
    _channelName,
    description: _channelDescription,
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
    showBadge: true,
  );

  Future<void> initialize() async {
    print('==============================================');
    print('[FCM] 開始初始化 Firebase Cloud Messaging');

    await _initializeLocalNotifications();
    await _requestPermission();
    await _getToken();

    _listenTokenRefresh();
    _listenForegroundMessages();
    _listenNotificationTap();

    final RemoteMessage? initialMessage =
    await _messaging.getInitialMessage();

    if (initialMessage != null) {
      print('[FCM] App 是由通知啟動');
      _printMessage(initialMessage);
    }

    print('[FCM] 初始化完成');
    print('==============================================');
  }

  Future<void> _initializeLocalNotifications() async {
    print('[FCM] 初始化 Android 本機通知');

    const AndroidInitializationSettings androidSettings =
    AndroidInitializationSettings('@mipmap/ic_launcher');

    const DarwinInitializationSettings iosSettings =
    DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const InitializationSettings initializationSettings =
    InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _localNotifications.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (
          NotificationResponse response,
          ) {
        print('[通知] 使用者點擊本機通知');
        print('[通知] payload = ${response.payload}');
      },
    );

    final AndroidFlutterLocalNotificationsPlugin? androidPlugin =
    _localNotifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    if (androidPlugin != null) {
      await androidPlugin.createNotificationChannel(
        _fallAlertChannel,
      );

      final bool? granted =
      await androidPlugin.requestNotificationsPermission();

      print('[通知] Android 本機通知權限：$granted');
      print('[通知] High Importance channel 已建立：$_channelId');
    }
  }

  Future<void> _requestPermission() async {
    print('[FCM] 要求通知權限');

    final NotificationSettings settings =
    await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    print(
      '[FCM] 通知權限狀態：'
          '${settings.authorizationStatus}',
    );
  }

  Future<void> _getToken() async {
    try {
      final String? token = await _messaging.getToken();

      if (token == null) {
        print('[FCM] 尚未取得 Token');
        return;
      }

      print('');
      print('================ FCM TOKEN =================');
      print(token);
      print('============================================');
      print('');
    } catch (error) {
      print('[FCM] Token 取得失敗：$error');
    }
  }

  void _listenTokenRefresh() {
    _tokenRefreshSubscription?.cancel();

    _tokenRefreshSubscription =
        _messaging.onTokenRefresh.listen(
              (String token) {
            print('');
            print('============= FCM TOKEN 更新 =============');
            print(token);
            print('===========================================');
            print('');
          },
          onError: (Object error) {
            print('[FCM] Token 更新監聽錯誤：$error');
          },
        );
  }

  void _listenForegroundMessages() {
    _foregroundMessageSubscription?.cancel();

    _foregroundMessageSubscription =
        FirebaseMessaging.onMessage.listen(
              (RemoteMessage message) async {
            print('');
            print('[FCM] App 前景收到 FCM 訊息');
            _printMessage(message);

            await _showForegroundNotification(message);
          },
          onError: (Object error) {
            print('[FCM] 前景訊息監聽錯誤：$error');
          },
        );
  }

  Future<void> _showForegroundNotification(
      RemoteMessage message,
      ) async {
    try {
      final RemoteNotification? remoteNotification =
          message.notification;

      final String title = (
          remoteNotification?.title ??
              message.data['title']?.toString() ??
              '🚨 偵測到跌倒'
      ).trim();

      final String body = (
          remoteNotification?.body ??
              message.data['body']?.toString() ??
              '系統偵測到跌倒事件，請立即查看現場畫面並前往確認。'
      ).trim();

      const AndroidNotificationDetails androidDetails =
      AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.alarm,
        ticker: '跌倒警報',
      );

      const DarwinNotificationDetails iosDetails =
      DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );

      const NotificationDetails details =
      NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      final int notificationId =
          DateTime.now().millisecondsSinceEpoch %
              2147483647;

      await _localNotifications.show(
        id: notificationId,
        title: title.isEmpty ? '🚨 偵測到跌倒' : title,
        body: body.isEmpty
            ? '系統偵測到跌倒事件，請立即查看。'
            : body,
        notificationDetails: details,
        payload: message.messageId ?? 'fall_alert',
      );

      print('[FCM] 前景通知欄已顯示');
    } catch (error) {
      print('[FCM] 前景通知顯示失敗：$error');
    }
  }

  void _listenNotificationTap() {
    _messageOpenedSubscription?.cancel();

    _messageOpenedSubscription =
        FirebaseMessaging.onMessageOpenedApp.listen(
              (RemoteMessage message) {
            print('');
            print('[FCM] 使用者點擊通知並回到 App');
            _printMessage(message);
          },
          onError: (Object error) {
            print('[FCM] 通知點擊監聽錯誤：$error');
          },
        );
  }

  void _printMessage(RemoteMessage message) {
    print('----------------------------------------------');
    print('[FCM] messageId = ${message.messageId}');
    print('[FCM] title = ${message.notification?.title}');
    print('[FCM] body = ${message.notification?.body}');
    print('[FCM] data = ${message.data}');
    print('----------------------------------------------');
  }

  Future<void> dispose() async {
    await _tokenRefreshSubscription?.cancel();
    await _foregroundMessageSubscription?.cancel();
    await _messageOpenedSubscription?.cancel();
  }
}
