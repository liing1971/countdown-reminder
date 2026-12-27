import 'dart:io';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';

import '../i18n/strings.dart' show S;

/// 把「计时名称」提前合成一小段语音，存成这个计时专属的通知铃声。
///
/// Apple 官方规则（UNNotificationSound init(named:) / Prepare Sound Resources）：
/// 自定义通知声音会优先在 App 容器的 `Library/Sounds` 里按文件名查找；
/// 音频须是 aiff / wav / caf 容器里的线性 PCM、MA4、µLaw 或 aLaw，
/// 且时长必须小于 30 秒，超长系统会改播默认声音。
/// flutter_tts 在 iOS 用 AVSpeechSynthesizer.write 输出 .caf（Float32 线性 PCM），
/// 正好落在允许范围内，所以运行时生成的文件也能当铃声用。
///
/// 只在 iOS 生效；Android 仍走默认提示音（那边自定义铃声必须是打包时固定的 raw 资源）。
class VoiceRingtone {
  VoiceRingtone._();

  static final FlutterTts _tts = FlutterTts();
  static Future<String?> _chain = Future<String?>.value();
  static bool _configured = false;
  static String? lastError;

  /// 由计时 id 推导稳定文件名，通知调度时无需再存一份映射表。
  static String fileNameFor(String id) {
    var h = 0;
    for (final unit in id.codeUnits) {
      h = (h * 31 + unit) & 0x3fffffff;
    }
    return 'cd_$h.caf';
  }

  static bool get supported => Platform.isIOS;

  /// 合成用文本，跟随界面语言；顺便限制长度，确保音频远短于 30 秒上限。
  static String textFor(String name) {
    final trimmed = name.trim();
    final clipped = trimmed.length > 30 ? '${trimmed.substring(0, 30)}…' : trimmed;
    return S.f('timeUpMsg', {'name': clipped});
  }

  static Future<Directory?> _soundsDir() async {
    if (!Platform.isIOS) return null;
    final lib = await getLibraryDirectory();
    final dir = Directory('${lib.path}${Platform.pathSeparator}Sounds');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<String> _pathFor(String id) async {
    final dir = await _soundsDir();
    return '${dir!.path}${Platform.pathSeparator}${fileNameFor(id)}';
  }

  static bool has(String id) {
    if (!Platform.isIOS) return false;
    try {
      // 路径由 getLibraryDirectory 推导，避免每次调度都走一次平台通道拿异步目录。
      if (_cachedDir == null) return false;
      final f = File('$_cachedDir${Platform.pathSeparator}${fileNameFor(id)}');
      return f.existsSync() && f.lengthSync() > 1000;
    } catch (_) {
      return false;
    }
  }

  static String? _cachedDir;

  /// 生成一个计时的专属语音铃声；失败返回 null，调用方自动回退默认提示音。
  static Future<String?> build(
    String id,
    String name, {
    required String locale,
    required double rate,
    required double volume,
  }) {
    _chain = _chain.then((_) => _build(id, name,
        locale: locale, rate: rate, volume: volume));
    return _chain;
  }

  static Future<String?> _build(
    String id,
    String name, {
    required String locale,
    required double rate,
    required double volume,
  }) async {
    if (!Platform.isIOS) return null;
    try {
      final dir = await _soundsDir();
      if (dir == null) return null;
      _cachedDir = dir.path;
      if (!_configured) {
        await _tts.awaitSynthCompletion(true);
        _configured = true;
      }
      await _tts.setLanguage(locale);
      await _tts.setSpeechRate(rate.clamp(0.1, 1.0));
      await _tts.setVolume(volume.clamp(0.0, 1.0));

      final path = '${dir.path}${Platform.pathSeparator}${fileNameFor(id)}';
      final old = File(path);
      if (await old.exists()) await old.delete();

      final result = await _tts.synthesizeToFile(textFor(name), path, true);
      if (result == 0 || result == 'Unsupported iOS version') {
        lastError = 'synthesizeToFile failed: $result';
        return null;
      }
      final file = File(path);
      if (!await file.exists()) {
        lastError = 'no audio file produced';
        return null;
      }
      final bytes = await file.length();
      if (bytes < 1000) {
        lastError = 'audio file too small ($bytes bytes)';
        await file.delete();
        return null;
      }
      // Float32 单声道，按最保守的 16kHz 估算时长；超过 28 秒就放弃，
      // 免得系统静默改播默认铃声。
      final estSeconds = bytes / (16000 * 4);
      if (estSeconds > 28) {
        lastError = 'audio too long (~${estSeconds.round()}s), fallback';
        await file.delete();
        return null;
      }
      lastError = null;
      return fileNameFor(id);
    } catch (e) {
      lastError = '$e';
      return null;
    }
  }

  static Future<void> remove(String id) async {
    if (!Platform.isIOS) return;
    try {
      final path = await _pathFor(id);
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {
      // 清理失败不影响主流程
    }
  }

  /// 载入时把缓存目录准备好，让同步的 has() 可用。
  static Future<void> warmUp() async {
    if (!Platform.isIOS) return;
    try {
      _cachedDir = (await _soundsDir())?.path;
    } catch (e) {
      lastError = '$e';
    }
  }
}
