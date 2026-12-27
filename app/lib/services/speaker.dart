import 'package:flutter_tts/flutter_tts.dart';

import '../core/core.dart' show clampRepeat;
import '../i18n/strings.dart' show S;

/// 前台语音朗读（对齐桌面版 F4 / F5）：读「名称，时间到」若干次，串行不打断。
/// 语音按设置选择中文 / 英文 / 自动优先中文；播报文案跟随界面语言。
/// 后台 / 锁屏不依赖本类，由 Notifier 发通知文字 + 提示音。
class Speaker {
  final FlutterTts _tts = FlutterTts();
  bool _ready = false;
  bool chineseAvailable = false;
  String? lastError;
  String _locale = 'zh-CN';
  Future<void> _chain = Future<void>.value();

  bool get ready => _ready;
  String get locale => _locale;

  Future<void> init({
    required double rate,
    required double volume,
    String voiceLang = 'auto',
  }) async {
    try {
      await _tts.setSpeechRate(rate.clamp(0.1, 1.0));
      await _tts.setVolume(volume.clamp(0.0, 1.0));
      await _tts.awaitSpeakCompletion(true);
      final zhOk = await _isAvailable('zh-CN');
      chineseAvailable = zhOk;
      final locale = switch (voiceLang) {
        'zh' => 'zh-CN',
        'en' => 'en-US',
        _ => zhOk ? 'zh-CN' : (await _isAvailable('en-US') ? 'en-US' : 'zh-CN'),
      };
      await _tts.setLanguage(locale);
      _locale = locale;
      _ready = true;
    } catch (e) {
      lastError = '$e';
    }
  }

  Future<bool> _isAvailable(String locale) async {
    try {
      final ok = await _tts.isLanguageAvailable(locale);
      return ok == true || ok == 1;
    } catch (_) {
      return false;
    }
  }

  Future<void> apply({
    required double rate,
    required double volume,
    String voiceLang = 'auto',
  }) async {
    if (!_ready) return;
    try {
      await _tts.setSpeechRate(rate.clamp(0.1, 1.0));
      await _tts.setVolume(volume.clamp(0.0, 1.0));
      final zhOk = await _isAvailable('zh-CN');
      chineseAvailable = zhOk;
      final locale = switch (voiceLang) {
        'zh' => 'zh-CN',
        'en' => 'en-US',
        _ => zhOk ? 'zh-CN' : (await _isAvailable('en-US') ? 'en-US' : 'zh-CN'),
      };
      await _tts.setLanguage(locale);
      _locale = locale;
    } catch (e) {
      lastError = '$e';
    }
  }

  Future<void> announce(String name, {required int repeat}) {
    if (!ready) return Future<void>.value();
    final times = clampRepeat(repeat);
    _chain = _chain.then((_) => _speakLoop(name, times));
    return _chain;
  }

  Future<void> _speakLoop(String name, int times) async {
    final text = S.f('timeUpMsg', {'name': name});
    for (var i = 0; i < times; i++) {
      try {
        await _tts.speak(text);
      } catch (_) {
        return;
      }
    }
  }
}
