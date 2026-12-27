import 'package:flutter_tts/flutter_tts.dart';

import '../core/core.dart' show clampRepeat;

/// 前台中文语音朗读（对齐桌面版 F4 / F5）：读「名称，时间到」若干次，串行不打断。
/// 后台 / 锁屏不依赖本类，由 Notifier 发通知文字 + 提示音。
class Speaker {
  final FlutterTts _tts = FlutterTts();
  bool _ready = false;
  bool chineseAvailable = false;
  String? lastError;
  Future<void> _chain = Future<void>.value();

  bool get ready => _ready && chineseAvailable;

  Future<void> init({required double rate, required double volume}) async {
    try {
      await _tts.setLanguage('zh-CN');
      await _tts.setSpeechRate(rate.clamp(0.1, 1.0));
      await _tts.setVolume(volume.clamp(0.0, 1.0));
      await _tts.awaitSpeakCompletion(true);
      final ok = await _tts.isLanguageAvailable('zh-CN');
      chineseAvailable = ok == true || ok == 1;
      _ready = true;
    } catch (e) {
      lastError = '$e';
    }
  }

  Future<void> apply({required double rate, required double volume}) async {
    if (!_ready) return;
    try {
      await _tts.setSpeechRate(rate.clamp(0.1, 1.0));
      await _tts.setVolume(volume.clamp(0.0, 1.0));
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
    for (var i = 0; i < times; i++) {
      try {
        await _tts.speak('$name，时间到');
      } catch (_) {
        return;
      }
    }
  }
}
