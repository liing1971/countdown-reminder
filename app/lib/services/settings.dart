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
  });

  int repeat;
  double rate;
  double volume;
  bool sound;
  bool autoStart;

  /// auto = 优先中文（设备有中文语音就用中文读名称）；zh / en 为强制指定。
  String voiceLang;

  static const String keyRepeat = 'settings.repeat';
  static const String keyRate = 'settings.rate';
  static const String keyVolume = 'settings.volume';
  static const String keySound = 'settings.sound';
  static const String keyAutoStart = 'settings.autoStart';
  static const String keyVoiceLang = 'settings.voiceLang';

  double _unit(Object? raw, double fallback, double low, double high) {
    final v = numFrom(raw);
    return v == null ? fallback : v.clamp(low, high);
  }

  static const List<String> voiceLangs = ['auto', 'zh', 'en'];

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
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    repeat = clampRepeat(repeat);
    rate = _unit(rate, 0.5, 0.1, 1.0);
    volume = _unit(volume, 1.0, 0.0, 1.0);
    if (!voiceLangs.contains(voiceLang)) voiceLang = 'auto';
    await p.setInt(keyRepeat, repeat);
    await p.setDouble(keyRate, rate);
    await p.setDouble(keyVolume, volume);
    await p.setBool(keySound, sound);
    await p.setBool(keyAutoStart, autoStart);
    await p.setString(keyVoiceLang, voiceLang);
  }
}
