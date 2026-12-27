import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/core.dart' show Countdown, running;
import '../i18n/strings.dart' show S;
import 'ringtone.dart' show VoiceRingtone;

/// 系统级定时通知：App 退到后台、锁屏甚至被杀掉，仍由系统在到点弹出提醒。
/// 若该计时已生成「名称语音铃声」，iOS 会播这段语音代替默认提示音；
/// 未生成 / 生成失败时自动回退为通知文字 + 默认提示音。
class Notifier {
  Notifier._();

  static final FlutterLocalNotificationsPlugin plugin =
      FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static String? lastError;

  /// iOS 最多允许 64 条待发通知，留点余量给系统。
  static const int _maxPending = 60;

  /// 重复提醒的间隔秒数（语音铃声一般 2~4 秒）。
  static const int repeatGapSeconds = 8;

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
      await VoiceRingtone.warmUp();
      _ready = true;
    } catch (e) {
      lastError = '$e';
    }
  }

  /// 全量重排：状态变化后把所有运行中的计时按绝对到期时间挂到系统闹钟上。
  /// [ringtone] 为 true 时，已生成语音铃声的计时会用该铃声；
  /// [ringtoneTimes] 控制重复提醒次数，用多条间隔通知近似「多响几次」。
  static Future<void> syncAll(
    List<Countdown> items, {
    bool sound = true,
    bool ringtone = false,
    int ringtoneTimes = 1,
  }) async {
    if (!_ready) return;
    try {
      await plugin.cancelAll();
      final active = items.where((c) => c.state == running).toList();
      if (active.isEmpty) return;
      final perTimer =
          (ringtoneTimes.clamp(1, 10) > (_maxPending ~/ active.length))
              ? (_maxPending ~/ active.length)
              : ringtoneTimes.clamp(1, 10);
      final times = perTimer < 1 ? 1 : perTimer;
      for (final c in active) {
        final ring = (ringtone && sound && VoiceRingtone.has(c.id))
            ? VoiceRingtone.fileNameFor(c.id)
            : null;
        for (var k = 0; k < times; k++) {
          await schedule(
            c,
            sound: sound,
            ringName: ring,
            delaySeconds: k * repeatGapSeconds,
            id: k == 0 ? idOf(c.id) : idOf('${c.id}~$k'),
          );
        }
      }
    } catch (e) {
      lastError = '$e';
    }
  }

  static Future<void> schedule(
    Countdown c, {
    bool sound = true,
    String? ringName,
    int delaySeconds = 0,
    int? id,
  }) async {
    if (!_ready) return;
    final d = c.deadline;
    if (d == null || c.state != running) return;
    final ms = (d * 1000).round() + delaySeconds * 1000;
    if (ms <= DateTime.now().millisecondsSinceEpoch) return;
    try {
      await plugin.zonedSchedule(
        id: id ?? idOf(c.id),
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
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentSound: sound,
            sound: sound ? ringName : null,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: c.id,
      );
    } catch (e) {
      lastError = '$e';
    }
  }
}
