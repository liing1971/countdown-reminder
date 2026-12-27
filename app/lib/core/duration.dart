import 'dart:math' as math;

const double maxDurationSeconds = 999 * 3600;

class DurationFormatException implements Exception {
  final String message;
  const DurationFormatException(this.message);
  @override
  String toString() => message;
}

final RegExp _digits = RegExp(r'^\d+$');
final RegExp _plainNumber = RegExp(r'^\d+(?:\.\d+)?$');
final RegExp _unitToken = RegExp(r'(\d+(?:\.\d+)?)([hms])');

/// 解析时长为秒：05:00 / 1:05:30 / 90 / 5m / 1h30m10s，语义对齐桌面版 parse_duration。
double parseDuration(String text) {
  final t = text.trim().toLowerCase().replaceAll('：', ':').replaceAll(' ', '');
  if (t.isEmpty) throw const DurationFormatException('时长不能为空');

  double secs;
  if (t.contains(':')) {
    final parts = t.split(':');
    if (parts.length > 3 || parts.any((p) => !_digits.hasMatch(p))) {
      throw const DurationFormatException('时长格式应为 HH:MM:SS 或 MM:SS');
    }
    final nums = parts.map(int.parse).toList();
    if (nums.length == 2) nums.insert(0, 0);
    if (nums[1] >= 60 || nums[2] >= 60) {
      throw const DurationFormatException('分钟和秒数需在 0-59 之间');
    }
    secs = nums[0] * 3600.0 + nums[1] * 60.0 + nums[2];
  } else if (_plainNumber.hasMatch(t)) {
    secs = double.parse(t);
  } else {
    final matches = _unitToken.allMatches(t).toList();
    if (matches.isEmpty || matches.map((m) => m.group(0)!).join() != t) {
      throw const DurationFormatException('时长格式无效，示例：05:00 / 90 / 5m / 1h30m');
    }
    secs = 0;
    for (final m in matches) {
      final v = double.parse(m.group(1)!);
      final unit = m.group(2)!;
      secs += v * (unit == 'h' ? 3600.0 : unit == 'm' ? 60.0 : 1.0);
    }
  }
  if (secs <= 0) throw const DurationFormatException('时长必须大于 0');
  if (secs > maxDurationSeconds) {
    throw const DurationFormatException('时长过长（上限 999 小时）');
  }
  return secs;
}

/// HH:MM:SS 显示，向上取整到整秒，避免未到点就显示 00:00:00。
String formatDuration(num seconds) {
  final total = math.max(0, (seconds.toDouble() + 0.9999).floor());
  final h = total ~/ 3600;
  final rem = total % 3600;
  final m = rem ~/ 60;
  final s = rem % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(h)}:${two(m)}:${two(s)}';
}
