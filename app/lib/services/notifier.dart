import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/core.dart' show Countdown, running;
import '../i18n/strings.dart' show S;

/// 系统级定时通知：App 退到后台、锁屏甚至被杀掉，仍由系统在到点弹出提醒。
/// 锁屏中文语音按用户确认口径降级为「通知文字 + 提示音」。
class Notifier {
  Notifier._();

  static final FlutterLocalNotificationsPlugin plugin =
      FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static String? lastError;

  static bool get ready => _ready;

  /// 由字符串 id 生成跨进程稳定的整数通知 id。
  static int idOf(String id) {
    var h = 0;
    for (final unit in id.codeUnits) {
      h = (h * 31 + unit) & 0x3fffffff;
    }
    return h == 0 ? 1 : h;
  }

  static Future<void> init() async {
    if (_ready) return;
    try {
      tzdata.initializeTimeZones();
      final info = await FlutterTimezone.getLocalTimezone();
      try {
        tz.setLocalLocation(tz.getLocation(info.identifier));
      } catch (_) {
        tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
      }
      await plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestSoundPermission: false,
            requestBadgePermission: false,
          ),
        ),
      );
      if (defaultTargetPlatform == TargetPlatform.android) {
        await plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        await plugin
            .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(alert: true, sound: true, badge: false);
      }
      _ready = true;
    } catch (e) {
      lastError = '$e';
    }
  }

  /// 全量重排：状态变化后把所有运行中的计时按绝对到期时间挂到系统闹钟上。
  static Future<void> syncAll(List<Countdown> items, {bool sound = true}) async {
    if (!_ready) return;
    try {
      await plugin.cancelAll();
      for (final c in items) {
        if (c.state == running) await schedule(c, sound: sound);
      }
    } catch (e) {
      lastError = '$e';
    }
  }

  static Future<void> schedule(Countdown c, {bool sound = true}) async {
    if (!_ready) return;
    final d = c.deadline;
    if (d == null || c.state != running) return;
    final ms = (d * 1000).round();
    if (ms <= DateTime.now().millisecondsSinceEpoch) return;
    try {
      await plugin.zonedSchedule(
        id: idOf(c.id),
        title: S.t('notificationTitle'),
        body: S.f('timeUpMsg', {'name': c.name}),
        scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(tz.local, ms),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'countdown_channel',
            '倒计时提醒',
            channelDescription: '计时完成提醒',
            importance: Importance.max,
            priority: Priority.high,
            playSound: sound,
          ),
          iOS: DarwinNotificationDetails(presentAlert: true, presentSound: sound),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: c.id,
      );
    } catch (e) {
      lastError = '$e';
    }
  }
}
