import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 本机持久化：倒计时快照与预设库 JSON（对齐桌面版 F8 / F12 的移动端做法）。
class LocalStore {
  LocalStore._();

  static const String keyTimers = 'timers.snapshot';
  static const String keyPresets = 'presets.json';

  static Future<List<dynamic>?> loadTimers() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(keyTimers);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveTimers(List<Map<String, dynamic>> snapshot) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(keyTimers, jsonEncode(snapshot));
  }

  static Future<String?> loadPresets() async {
    final p = await SharedPreferences.getInstance();
    return p.getString(keyPresets);
  }

  static Future<void> savePresets(String raw) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(keyPresets, raw);
  }
}
