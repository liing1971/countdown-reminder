import 'dart:math';

const int minRepeat = 1;
const int maxRepeat = 10;
const int defaultRepeat = 3;

/// 朗读次数收敛到 1–10；非法值回退默认值（对齐桌面版 clamp_repeat）。
int clampRepeat(Object? value) {
  if (value is int) return value.clamp(minRepeat, maxRepeat);
  if (value is double) {
    return value.isFinite
        ? value.floor().clamp(minRepeat, maxRepeat)
        : defaultRepeat;
  }
  if (value is String) {
    final t = value.trim();
    final v = int.tryParse(t) ?? double.tryParse(t)?.floor();
    if (v != null) return v.clamp(minRepeat, maxRepeat);
  }
  return defaultRepeat;
}

/// 宽松数值转换，坏数据返回 null（对齐桌面版 float(x or 0) 的容错）。
double? numFrom(Object? value) {
  if (value is num) return value.isFinite ? value.toDouble() : null;
  if (value is String) return double.tryParse(value.trim());
  return null;
}

/// 不依赖第三方 uuid 包的稳定唯一 id。
String newId() {
  final r = Random();
  return '${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}-'
      '${r.nextInt(1 << 32).toRadixString(16)}';
}

/// 把任意 Map 规范成 `Map<String, dynamic>`，兼容 jsonDecode 与字面量。
Map<String, dynamic>? asMap(Object? raw) {
  if (raw is! Map) return null;
  return raw.map((k, v) => MapEntry(k.toString(), v));
}
