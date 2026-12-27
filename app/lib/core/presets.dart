import 'duration.dart';
import 'utils.dart';

typedef GroupMap = Map<String, dynamic>;
typedef ItemMap = Map<String, dynamic>;

const String defaultGroup = '未分类';

class _Builder {
  final String id;
  String name;
  bool open;
  final Map<String, ItemMap> items = {};
  _Builder(this.id, this.name, this.open);

  GroupMap toMap() => {
        'id': id,
        'name': name,
        'open': open,
        'items': items.values.toList(),
      };
}

ItemMap? _normGroupItem(Object? raw) {
  final m = asMap(raw);
  if (m == null) return null;
  final name = (m['name'] ?? '').toString().trim();
  final duration = numFrom(m['duration']);
  if (name.isEmpty || duration == null || duration <= 0 || duration > maxDurationSeconds) {
    return null;
  }
  final id = m['id'];
  return {
    'id': id != null && id.toString().isNotEmpty ? id.toString() : newId(),
    'name': name,
    'duration': duration,
  };
}

/// 规范化类别数据：[{id, name, open, items:[{id,name,duration}]}]。
/// 兼容旧版扁平预设（自动归入「未分类」）；同名类别合并、同名条目后者覆盖时长但保留原 id。
List<GroupMap> normalizeGroups(Object? data) {
  if (data is! List) return [];
  final groups = <String, _Builder>{};

  _Builder ensure(String name, Object? gid, bool opened) {
    return groups.putIfAbsent(
      name,
      () => _Builder(
        gid != null && gid.toString().isNotEmpty ? gid.toString() : newId(),
        name,
        opened,
      ),
    );
  }

  void put(_Builder g, ItemMap item) {
    final old = g.items[item['name']];
    if (old != null) item['id'] = old['id'];
    g.items[item['name'] as String] = item;
  }

  for (final raw in data) {
    final m = asMap(raw);
    if (m == null) continue;
    if (m.containsKey('items')) {
      final name = (m['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      final g = ensure(name, m['id'], m['open'] != false);
      final items = m['items'];
      if (items is List) {
        for (final it in items) {
          final ni = _normGroupItem(it);
          if (ni != null) put(g, ni);
        }
      }
    } else {
      final ni = _normGroupItem(m);
      if (ni != null) put(ensure(defaultGroup, null, true), ni);
    }
  }
  return groups.values.map((b) => b.toMap()).toList();
}

/// 扁平预设规范化（兼容桌面版早期 presets.json）。
List<ItemMap> normalizePresets(Object? data) {
  if (data is! List) return [];
  final result = <String, ItemMap>{};
  for (final raw in data) {
    final m = asMap(raw);
    if (m == null) continue;
    final name = (m['name'] ?? '').toString().trim();
    final duration = numFrom(m['duration']);
    if (name.isEmpty || duration == null || duration <= 0 || duration > maxDurationSeconds) {
      continue;
    }
    final id = m['id'];
    result[name] = {
      'id': result[name]?['id'] ?? (id != null ? id.toString() : newId()),
      'name': name,
      'duration': duration,
    };
  }
  return result.values.toList();
}

List<ItemMap> mergePresets(Object? primary, Object? extra) {
  final merged = <String, ItemMap>{};
  for (final p in [...normalizePresets(primary), ...normalizePresets(extra)]) {
    merged.putIfAbsent(p['name'] as String, () => p);
  }
  return merged.values.toList();
}

/// 合并两组类别，primary 优先；同名类别的条目取并集。
List<GroupMap> mergeGroups(Object? primary, Object? extra) {
  final result = <String, _Builder>{};
  for (final g in [...normalizeGroups(primary), ...normalizeGroups(extra)]) {
    final name = g['name'] as String;
    final cur = result.putIfAbsent(
      name,
      () => _Builder(g['id'] as String, name, g['open'] as bool),
    );
    for (final it in (g['items'] as List).cast<ItemMap>()) {
      cur.items.putIfAbsent(it['name'] as String, () => it);
    }
  }
  return result.values.map((b) => b.toMap()).toList();
}

/// 按选中的 id（类别或条目）收集待添加条目，按条目 id 去重；选中类别＝全选其下。
List<ItemMap> collectGroupItems(Object? groups, Iterable<Object?> selectedIds) {
  final ids = selectedIds.map((e) => e.toString()).toSet();
  final out = <String, ItemMap>{};
  for (final g in normalizeGroups(groups)) {
    final groupSelected = ids.contains(g['id']);
    for (final it in (g['items'] as List).cast<ItemMap>()) {
      if (groupSelected || ids.contains(it['id'])) {
        out[it['id'] as String] = it;
      }
    }
  }
  return out.values.toList();
}

int countGroupItems(Object? groups) =>
    normalizeGroups(groups).fold<int>(0, (n, g) => n + (g['items'] as List).length);

/// 类别内全部计时的时长合计（秒）。
double sumGroupDuration(Object? group) {
  final m = asMap(group);
  if (m == null) return 0.0;
  final items = m['items'];
  if (items is! List) return 0.0;
  var total = 0.0;
  for (final it in items) {
    final ni = _normGroupItem(it);
    if (ni != null) total += ni['duration'] as double;
  }
  return total;
}

double sumAllGroupDurations(Object? groups) =>
    normalizeGroups(groups).fold<double>(0.0, (n, g) => n + sumGroupDuration(g));

class ImportResult {
  final List<GroupMap> groups;
  final int newGroups;
  final int newItems;
  const ImportResult(this.groups, this.newGroups, this.newItems);
}

Set<String> _pairs(List<GroupMap> gs) => gs
    .expand((g) => (g['items'] as List)
        .cast<ItemMap>()
        .map((i) => '${g['name']}\u0000${i['name']}'))
    .toSet();

/// 导入预设文件：合并进现有数据（本机同名优先），返回新增数量。
ImportResult importGroups(Object? existing, Object? incoming) {
  final before = normalizeGroups(existing);
  final beforeG = before.map((g) => g['name'] as String).toSet();
  final beforeI = _pairs(before);
  final merged = mergeGroups(existing, incoming);
  final afterG = merged.map((g) => g['name'] as String).toSet();
  final afterI = _pairs(merged);
  return ImportResult(
    merged,
    afterG.difference(beforeG).length,
    afterI.difference(beforeI).length,
  );
}

class EditResult {
  final List<GroupMap> groups;
  final String error;
  const EditResult(this.groups, this.error);
  bool get ok => error.isEmpty;
}

/// 按 id 编辑类别名或条目名称/时长；失败时返回未改动的数据与错误信息，成功保持 id 稳定。
EditResult updatePresetEntry(
  Object? groups,
  String iid, {
  String? name,
  Object? duration,
}) {
  final data = normalizeGroups(groups);

  for (final g in data) {
    if (g['id'] != iid) continue;
    if (name == null) return EditResult(data, ''); // 类别行忽略时长
    final newName = name.trim();
    if (newName.isEmpty) return EditResult(data, '名称不能为空');
    if (data.any((x) => x['name'] == newName && x['id'] != g['id'])) {
      return EditResult(data, '已有同名类别');
    }
    g['name'] = newName;
    return EditResult(normalizeGroups(data), '');
  }

  for (final g in data) {
    for (final it in (g['items'] as List).cast<ItemMap>()) {
      if (it['id'] != iid) continue;
      final newName = name == null ? it['name'] as String : name.trim();
      if (newName.isEmpty) return EditResult(data, '名称不能为空');
      if ((g['items'] as List)
          .cast<ItemMap>()
          .any((i) => i['name'] == newName && i['id'] != it['id'])) {
        return EditResult(data, '该类别下已有同名计时');
      }
      final double secs;
      if (duration == null) {
        secs = it['duration'] as double;
      } else if (duration is String) {
        try {
          secs = parseDuration(duration);
        } catch (_) {
          return EditResult(data, '时长无效');
        }
      } else {
        final v = numFrom(duration);
        if (v == null) return EditResult(data, '时长无效');
        secs = v;
      }
      if (!(secs > 0 && secs <= maxDurationSeconds)) {
        return EditResult(data, '时长必须大于 0 且不超过 999 小时');
      }
      it['name'] = newName;
      it['duration'] = secs;
      return EditResult(normalizeGroups(data), '');
    }
  }
  return EditResult(data, '未找到该预设项');
}
