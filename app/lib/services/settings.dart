import 'package:shared_preferences/shared_preferences.dart';

import '../core/core.dart' show clampRepeat, numFrom;

/// 语音与提醒设置（对齐桌面版 F5 / F7），存到本机 SharedPreferences / UserDefaults。
class AppSettings {
  AppSettings({
    this.repeat = 3,
    this.rate = 0.5,
    this.volume = 1.0,
    this.sound = true,
    this.autoStart = true,
    this.voiceLang = 'auto',
    this.voiceRingtone = true,
    this.ringtoneTimes = 3,
  });

  int repeat;
  double rate;
  double volume;
  bool sound;
  bool autoStart;

  /// auto = 优先中文（设备有中文语音就用中文读名称）；zh / en 为强制指定。
  String voiceLang;

  /// 是否把名称预先合成语音，作为该计时的通知铃声（仅 iOS 生效）。
  bool voiceRingtone;

  /// 锁屏/后台时重复提醒次数：1 = 只响一次，最多 10（受 iOS 64 条通知上限约束）。
  int ringtoneTimes;

  static const String keyRepeat = 'settings.repeat';
  static const String keyRate = 'settings.rate';
  static const String keyVolume = 'settings.volume';
  static const String keySound = 'settings.sound';
  static const String keyAutoStart = 'settings.autoStart';
  static const String keyVoiceLang = 'settings.voiceLang';
  static const String keyVoiceRingtone = 'settings.voiceRingtone';
  static const String keyRingtoneTimes = 'settings.ringtoneTimes';

  double _unit(Object? raw, double fallback, double low, double high) {
    final v = numFrom(raw);
    return v == null ? fallback : v.clamp(low, high);
  }

  static const List<String> voiceLangs = ['auto', 'zh', 'en'];

  static int clampRingtoneTimes(Object? raw) {
    final v = numFrom(raw);
    return v == null ? 3 : v.round().clamp(1, 10);
  }

  static Future<AppSettings> load() async {
    final p = await SharedPreferences.getInstance();
    final s = AppSettings();
    final vl = p.get(keyVoiceLang);
    return AppSettings(
      repeat: clampRepeat(p.get(keyRepeat)),
      rate: s._unit(p.get(keyRate), 0.5, 0.1, 1.0),
      volume: s._unit(p.get(keyVolume), 1.0, 0.0, 1.0),
      sound: p.get(keySound) is bool ? p.get(keySound) as bool : true,
      autoStart: p.get(keyAutoStart) is bool ? p.get(keyAutoStart) as bool : true,
      voiceLang: vl is String && voiceLangs.contains(vl) ? vl : 'auto',
      voiceRingtone: p.get(keyVoiceRingtone) is bool
          ? p.get(keyVoiceRingtone) as bool
          : true,
      ringtoneTimes: clampRingtoneTimes(p.get(keyRingtoneTimes)),
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    repeat = clampRepeat(repeat);
    rate = _unit(rate, 0.5, 0.1, 1.0);
    volume = _unit(volume, 1.0, 0.0, 1.0);
    if (!voiceLangs.contains(voiceLang)) voiceLang = 'auto';
    ringtoneTimes = clampRingtoneTimes(ringtoneTimes);
    await p.setInt(keyRepeat, repeat);
    await p.setDouble(keyRate, rate);
    await p.setDouble(keyVolume, volume);
    await p.setBool(keySound, sound);
    await p.setBool(keyAutoStart, autoStart);
    await p.setString(keyVoiceLang, voiceLang);
    await p.setBool(keyVoiceRingtone, voiceRingtone);
    await p.setInt(keyRingtoneTimes, ringtoneTimes);
  }
}
