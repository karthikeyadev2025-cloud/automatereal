import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'api.dart';

@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
}

/// Push notifications. Safe to call even when Firebase is not configured yet.
class Push {
  static final _local = FlutterLocalNotificationsPlugin();
  static const _channel = AndroidNotificationChannel(
    'ra_updates',
    'Account updates',
    description: 'Sales, earnings, team and payout updates',
    importance: Importance.high,
  );
  static bool _ready = false;
  static final _taps = StreamController<String>.broadcast();

  /// Routes from tapped notifications, e.g. "/earnings"
  static Stream<String> get taps => _taps.stream;

  static Future<void> init() async {
    try {
      await Firebase.initializeApp();
    } catch (e) {
      debugPrint('Push disabled: $e');
      return;
    }
    FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);

    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_notify'),
        iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      ),
      onDidReceiveNotificationResponse: (r) {
        if (r.payload != null && r.payload!.isNotEmpty) _taps.add(r.payload!);
      },
    );
    await _local
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(_channel);

    // Show pushes while the app is open
    FirebaseMessaging.onMessage.listen((m) {
      final n = m.notification;
      if (n == null) return;
      _local.show(
        id: m.hashCode,
        title: n.title,
        body: n.body,
        payload: m.data['route']?.toString(),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(_channel.id, _channel.name,
              channelDescription: _channel.description, icon: 'ic_stat_notify', importance: Importance.high, priority: Priority.high),
          iOS: const DarwinNotificationDetails(),
        ),
      );
    });

    FirebaseMessaging.onMessageOpenedApp.listen((m) {
      final r = m.data['route']?.toString();
      if (r != null) _taps.add(r);
    });
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    final r = initial?.data['route']?.toString();
    if (r != null) Future.delayed(const Duration(milliseconds: 800), () => _taps.add(r));

    _ready = true;
  }

  /// Call after sign in.
  static Future<void> register() async {
    if (!_ready) return;
    try {
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission(alert: true, badge: true, sound: true);
      await fm.setForegroundNotificationPresentationOptions(alert: false, badge: true, sound: true);
      if (Platform.isIOS) await fm.getAPNSToken();
      // token based delivery matches the send-push function (FCM HTTP v1 "token" target)
      // ignore: deprecated_member_use
      final token = await fm.getToken();
      if (token != null) await Api.registerDevice(token, Platform.isIOS ? 'ios' : 'android');
      await fm.subscribeToTopic('all');
      // ignore: deprecated_member_use
      fm.onTokenRefresh.listen((t) => Api.registerDevice(t, Platform.isIOS ? 'ios' : 'android'));
    } catch (e) {
      debugPrint('Push register failed: $e');
    }
  }

  static Future<void> unregister() async {
    if (!_ready) return;
    try {
      await FirebaseMessaging.instance.unsubscribeFromTopic('all');
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }
}
