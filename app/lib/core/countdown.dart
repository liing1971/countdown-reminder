import 'dart:math' as math;

import 'utils.dart';

const String running = 'running';
const String paused = 'paused';
const String done = 'done';
const List<String> validStates = [running, paused, done];

/// 绝对 Unix 秒（可注入便于单测）；移动端用 wall clock 而非进程内 monotonic，
/// 这样杀进程期间时间照走，冷启动可按到期时间戳校准（桌面版 F8 的移动端改进）。
typedef NowProvider = double Function();

double systemNow() => DateTime.now().microsecondsSinceEpoch / 1000000.0;

class Countdown {
  final String id;
  String name;
  double duration;
  double remaining;
  String state;
  double? deadline; // 绝对到期时间戳（秒），仅 running 时有效，可持久化

  Countdown({
    required String name,
    required double duration,
    double? remaining,
    String state = paused,
    String? id,
    this.deadline,
  })  : id = id ?? newId(),
        name = name.trim().isEmpty ? '未命名计时' : name.trim(),
        duration = duration,
        remaining = math.max(0.0, math.min(duration, (remaining ?? duration).toDouble())),
        state = validStates.contains(state) ? state : paused {
    if (this.state == done) {
      this.remaining = 0.0;
      deadline = null;
    }
  }

  double remainingAt([double? now]) {
    if (state == running && deadline != null) {
      return math.max(0.0, deadline! - (now ?? systemNow()));
    }
    return remaining;
  }

  void start([double? now]) {
    if (state == done) reset();
    if (state == running) return;
    if (remaining <= 0) throw StateError('剩余时间为 0，请先重置');
    deadline = (now ?? systemNow()) + remaining;
    state = running;
  }

  void pause([double? now]) {
    if (state != running) return;
    remaining = remainingAt(now);
    deadline = null;
    state = remaining <= 0 ? done : paused;
  }

  void reset() {
    remaining = duration;
    deadline = null;
    state = paused;
  }

  Map<String, dynamic> toJson([double? now]) => {
        'id': id,
        'name': name,
        'duration': duration,
        'remaining': remainingAt(now),
        'state': state,
        if (deadline != null) 'deadline': deadline,
      };

  static Countdown? fromJson(Object? raw) {
    final m = asMap(raw);
    if (m == null) return null;
    final duration = numFrom(m['duration']);
    if (duration == null || duration <= 0) return null;
    final st = m['state'];
    final state = (st is String && validStates.contains(st)) ? st : paused;
    final idValue = m['id'];
    return Countdown(
      name: (m['name'] ?? '').toString(),
      duration: duration,
      remaining: numFrom(m['remaining']),
      state: state,
      id: idValue is String && idValue.isNotEmpty ? idValue : null,
      deadline: state == running ? numFrom(m['deadline']) : null,
    );
  }
}

class TimerManager {
  final List<Countdown> items = [];

  Countdown add(String name, double duration) {
    final item = Countdown(name: name, duration: duration);
    items.add(item);
    return item;
  }

  Countdown? get(String id) {
    for (final c in items) {
      if (c.id == id) return c;
    }
    return null;
  }

  void remove(String id) => items.removeWhere((c) => c.id == id);

  /// 推进状态，返回本次刚结束的倒计时（每个只触发一次）。
  List<Countdown> tick([double? now]) {
    final finished = <Countdown>[];
    for (final c in items) {
      if (c.state == running && c.remainingAt(now) <= 0) {
        c.remaining = 0.0;
        c.deadline = null;
        c.state = done;
        finished.add(c);
      }
    }
    return finished;
  }

  List<Map<String, dynamic>> snapshot([double? now]) =>
      items.map((c) => c.toJson(now)).toList();

  /// 恢复持久化数据：有 deadline 就按绝对到期时间校准（含已过期立即到点）；
  /// 旧格式无 deadline 的 running 项按剩余时间重新计时。坏数据静默跳过。
  void restore(Object? data, [double? now]) {
    items.clear();
    if (data is! List) return;
    final n = now ?? systemNow();
    for (final raw in data) {
      final c = Countdown.fromJson(raw);
      if (c == null) continue;
      if (c.state == running && c.deadline == null) {
        // 旧格式无到期时间戳：先归一为 paused，再按剩余时间重新计时
        c.state = paused;
        try {
          c.start(n);
        } catch (_) {
          // remaining 为 0 时保持 paused，不丢数据
        }
      }
      items.add(c);
    }
  }

  List<Countdown> clearDone() {
    final removed = items.where((c) => c.state == done).toList();
    items.removeWhere((c) => c.state == done);
    return removed;
  }
}
