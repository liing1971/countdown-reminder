import 'package:countdown_reminder/core/core.dart';
import 'package:flutter_test/flutter_test.dart';

List<GroupMap> sample() => normalizeGroups([
      {
        'id': 'g1',
        'name': '白介素四',
        'open': false,
        'items': [
          {'id': 'i1', 'name': '加样', 'duration': 1200},
          {'id': 'i2', 'name': '加稀释液', 'duration': 1200},
          {'id': 'i3', 'name': '加抗体', 'duration': 1200},
        ],
      }
    ]);

List<GroupMap> editSample() => normalizeGroups([
      {
        'id': 'g1',
        'name': '白介素四',
        'open': true,
        'items': [
          {'id': 'i1', 'name': '加样', 'duration': 1200},
          {'id': 'i2', 'name': '加抗体', 'duration': 600},
        ],
      },
      {
        'id': 'g2',
        'name': '白介素六',
        'open': true,
        'items': [
          {'id': 'i3', 'name': '孵育', 'duration': 300},
        ],
      }
    ]);

void main() {
  group('时长解析与格式化', () {
    test('常见格式', () {
      expect(parseDuration('05:00'), 300);
      expect(parseDuration('1:05:30'), 3930);
      expect(parseDuration('90'), 90);
      expect(parseDuration('5m'), 300);
      expect(parseDuration('1h30m10s'), 5410);
      expect(parseDuration(' 1：30 '), 90);
    });

    test('非法输入抛异常', () {
      for (final bad in ['', 'abc', '1:60', '0', '-5', '5x', '1:2:3:4']) {
        expect(() => parseDuration(bad), throwsA(isA<DurationFormatException>()),
            reason: bad);
      }
    });

    test('向上取整与零值', () {
      expect(formatDuration(300), '00:05:00');
      expect(formatDuration(0.2), '00:00:01');
      expect(formatDuration(0), '00:00:00');
      expect(formatDuration(3661), '01:01:01');
    });
  });

  group('朗读次数', () {
    test('收敛到 1-10 且坏值回退默认', () {
      expect(clampRepeat(1), minRepeat);
      expect(clampRepeat(5), 5);
      expect(clampRepeat('7'), 7);
      expect(clampRepeat(0), minRepeat);
      expect(clampRepeat(999), maxRepeat);
      expect(clampRepeat(2.9), 2);
      for (final bad in [null, 'abc', '', Object()]) {
        expect(clampRepeat(bad), defaultRepeat);
      }
    });
  });

  group('单个倒计时', () {
    test('开始 / 暂停 / 恢复', () {
      final c = Countdown(name: '泡面', duration: 100);
      c.start(0);
      expect(c.state, running);
      expect(c.remainingAt(40), 60);
      c.pause(40);
      expect(c.state, paused);
      expect(c.remaining, 60);
      expect(c.remainingAt(999), 60);
      c.start(1000);
      expect(c.remainingAt(1050), 10);
    });

    test('完成后 start 自动重置', () {
      final c = Countdown(name: '测试', duration: 10);
      c.start(0);
      c.pause(10);
      expect(c.state, done);
      c.start(100);
      expect(c.state, running);
      expect(c.remainingAt(100), 10);
      c.reset();
      expect(c.state, paused);
      expect(c.remaining, 10);
    });

    test('边界收敛与默认名称', () {
      final c = Countdown(name: '  ', duration: 10, remaining: 99);
      expect(c.name, '未命名计时');
      expect(c.remaining, 10);
      final d = Countdown(name: 'X', duration: 10, state: 'bad');
      expect(d.state, paused);
    });
  });

  group('多倒计时管理', () {
    test('并行且到点只触发一次', () {
      final m = TimerManager();
      final a = m.add('鸡蛋', 10);
      final b = m.add('咖啡', 100);
      a.start(0);
      b.start(0);
      expect(m.tick(5), isEmpty);
      expect(m.tick(10).map((x) => x.name), ['鸡蛋']);
      expect(m.tick(11), isEmpty);
      expect(m.tick(100).map((x) => x.name), ['咖啡']);
      expect(a.state, done);
      expect(b.state, done);
      expect(m.items.length, 2);
    });

    test('快照保留绝对到期时间戳，冷启动按到期时间校准', () {
      final m = TimerManager();
      m.add('A', 60).start(0);
      m.add('B', 200).start(0);
      final snap = m.snapshot(20);
      expect(snap[0]['deadline'], 60);
      expect(snap[0]['remaining'], 40);

      final m2 = TimerManager();
      m2.restore(snap, 1000);
      expect(m2.items.length, 2);
      expect(m2.items[0].state, running);
      expect(m2.tick(1000).map((x) => x.name), ['A', 'B']);
    });

    test('旧格式无 deadline 时按剩余时间继续', () {
      final m = TimerManager();
      m.restore([
        {'id': 'x', 'name': 'X', 'duration': 60, 'remaining': 40, 'state': 'running'}
      ], 1000);
      expect(m.items.single.remainingAt(1000), 40);
      expect(m.tick(1040).length, 1);
      expect(m.tick(1041), isEmpty);
    });

    test('恢复时容忍坏数据', () {
      final m = TimerManager();
      m.restore([
        {'name': 'x', 'duration': 0},
        'junk',
        {'name': 'y', 'duration': 30},
      ]);
      expect(m.items.length, 1);
      expect(m.items[0].name, 'y');
    });

    test('删除与清空已完成', () {
      final m = TimerManager();
      final c = m.add('A', 10);
      m.remove(c.id);
      expect(m.items, isEmpty);
      final d = m.add('B', 10)..start(0);
      m.tick(10);
      expect(m.clearDone().single.id, d.id);
      expect(m.items, isEmpty);
    });
  });

  group('扁平预设兼容', () {
    test('规范化与去重', () {
      final out = normalizePresets([
        {'id': 'p1', 'name': '泡面', 'duration': 180},
        {'id': 'p2', 'name': '泡面', 'duration': 300},
        {'name': ' 咖啡 ', 'duration': '60'},
        {'name': '', 'duration': 60},
        {'name': '坏数据', 'duration': 'abc'},
        {'name': '零', 'duration': 0},
        'junk',
        null,
      ]);
      expect(out.map((p) => p['name']).toList(), ['泡面', '咖啡']);
      expect(out[0]['id'], 'p1');
      expect(out[0]['duration'], 300);
      expect(out[1]['duration'], 60.0);
      expect(out.every((p) => (p['id'] as String).isNotEmpty), isTrue);
    });

    test('坏输入返回空', () {
      expect(normalizePresets(null), isEmpty);
      expect(normalizePresets('abc'), isEmpty);
      expect(normalizePresets([]), isEmpty);
    });

    test('合并时本机优先', () {
      final out = mergePresets(
        [
          {'id': 'a', 'name': '共用', 'duration': 100}
        ],
        [
          {'id': 'x', 'name': '共用', 'duration': 999},
          {'id': 'b', 'name': '便携专属', 'duration': 200},
        ],
      );
      expect(out.map((p) => p['name']).toList(), ['共用', '便携专属']);
      expect(out[0]['duration'], 100);
      expect(out[0]['id'], 'a');
    });
  });

  group('预设类别分组', () {
    test('规范化与折叠状态', () {
      final g = sample();
      expect(g.length, 1);
      expect(g[0]['name'], '白介素四');
      expect(g[0]['open'], isFalse);
      expect((g[0]['items'] as List).map((i) => i['name']).toList(),
          ['加样', '加稀释液', '加抗体']);
      expect(countGroupItems(g), 3);
    });

    test('旧扁平数据迁移到未分类', () {
      final g = normalizeGroups([
        {'id': 'a', 'name': '泡面', 'duration': 180},
        {'name': '咖啡', 'duration': 60},
      ]);
      expect(g.length, 1);
      expect(g[0]['name'], defaultGroup);
      expect(countGroupItems(g), 2);
    });

    test('同名类别合并、同名条目覆盖时长但保留 id、坏数据过滤', () {
      final g = normalizeGroups([
        ...sample(),
        {
          'id': 'gX',
          'name': '白介素四',
          'items': [
            {'name': '加样', 'duration': 999},
            {'name': '洗板', 'duration': 300},
            {'name': '坏', 'duration': 'x'},
          ],
        },
        {'name': '', 'items': []},
        'junk',
        null,
      ]);
      expect(g.length, 1);
      final items = {
        for (final i in (g[0]['items'] as List).cast<ItemMap>()) i['name']: i
      };
      expect(items['加样']!['id'], 'i1');
      expect(items['加样']!['duration'], 999);
      expect(items.containsKey('洗板'), isTrue);
      expect(items.containsKey('坏'), isFalse);
    });

    test('合并类别时本机优先且条目取并集', () {
      final g = mergeGroups(sample(), [
        {
          'id': 'g9',
          'name': '白介素四',
          'items': [
            {'name': '加样', 'duration': 1},
            {'name': '洗板', 'duration': 300},
          ],
        },
        {
          'id': 'g8',
          'name': '新类别',
          'items': [
            {'name': '孵育', 'duration': 600},
          ],
        },
      ]);
      expect(g.map((x) => x['name']).toList(), ['白介素四', '新类别']);
      expect(g[0]['id'], 'g1');
      final items = {
        for (final i in (g[0]['items'] as List).cast<ItemMap>())
          i['name']: i['duration']
      };
      expect(items['加样'], 1200);
      expect(items['洗板'], 300);
      expect(countGroupItems(g), 5);
    });

    test('整类选择 / 单项选择 / 去重', () {
      final g = sample();
      expect(collectGroupItems(g, ['g1']).length, 3);
      expect(collectGroupItems(g, ['i2']).map((i) => i['name']).toList(), ['加稀释液']);
      expect(collectGroupItems(g, ['g1', 'i2']).length, 3);
      expect(collectGroupItems(g, ['nope']), isEmpty);
      expect(countGroupItems(null), 0);
    });
  });

  group('合计与就地编辑', () {
    test('类别合计与全局合计', () {
      final groups = editSample();
      expect(sumGroupDuration(groups[0]), 1800);
      expect(formatDuration(sumGroupDuration(groups[0])), '00:30:00');
      expect(sumGroupDuration(groups[1]), 300);
      expect(sumAllGroupDurations(groups), 2100);
      expect(sumGroupDuration(null), 0);
      expect(sumGroupDuration({'items': 'bad'}), 0);
    });

    test('改类别名保持 id', () {
      final out = updatePresetEntry(editSample(), 'g1', name: ' 白介素四A ');
      expect(out.error, '');
      expect(out.groups[0]['name'], '白介素四A');
      expect(out.groups[0]['id'], 'g1');
      expect(out.groups.length, 2);
    });

    test('同时改名称与时长，合计自动刷新', () {
      final out = updatePresetEntry(editSample(), 'i1',
          name: '加样（复核）', duration: 1500);
      expect(out.error, '');
      final it = (out.groups[0]['items'] as List).cast<ItemMap>().first;
      expect(it['id'], 'i1');
      expect(it['name'], '加样（复核）');
      expect(it['duration'], 1500);
      expect(sumGroupDuration(out.groups[0]), 2100);
    });

    test('可只改时长或只改名', () {
      final out = updatePresetEntry(editSample(), 'i2', duration: '25:00');
      expect(out.error, '');
      final items = (out.groups[0]['items'] as List).cast<ItemMap>();
      expect(items[1]['name'], '加抗体');
      expect(items[1]['duration'], 1500);
      final out2 = updatePresetEntry(out.groups, 'i2', name: '加二抗');
      expect(out2.error, '');
      expect((out2.groups[0]['items'] as List).cast<ItemMap>()[1]['duration'], 1500);
    });

    test('非法编辑不改动数据', () {
      final base = editSample();
      final cases = <(String, String?, Object?, String)>[
        ('g1', '', null, '名称不能为空'),
        ('g1', '白介素六', null, '已有同名类别'),
        ('g1', null, 100, ''), // 类别行忽略时长
        ('i1', '加抗体', null, '该类别下已有同名计时'),
        ('i1', '  ', null, '名称不能为空'),
        ('i1', null, 0, '时长必须大于 0 且不超过 999 小时'),
        ('i1', null, 'abc', '时长无效'),
        ('i1', null, 999 * 3600 + 1, '时长必须大于 0 且不超过 999 小时'),
        ('nope', '不存在', null, '未找到该预设项'),
      ];
      for (final c in cases) {
        final out = updatePresetEntry(base, c.$1, name: c.$2, duration: c.$3);
        expect(out.error, c.$4, reason: '${c.$1} ${c.$2} ${c.$3}');
        expect(sumGroupDuration(out.groups[0]), 1800);
      }
    });
  });

  group('导入导出', () {
    test('导入新类别与新条目，本机同名优先', () {
      final existing = normalizeGroups([
        {
          'id': 'g1',
          'name': '白介素四',
          'items': [
            {'name': '加样', 'duration': 1200},
          ],
        }
      ]);
      final incoming = normalizeGroups([
        {
          'name': '白介素四',
          'items': [
            {'name': '加样', 'duration': 999},
            {'name': '加抗体', 'duration': 600},
          ],
        },
        {
          'name': '白介素六',
          'items': [
            {'name': '孵育', 'duration': 300},
          ],
        },
      ]);
      final r = importGroups(existing, incoming);
      expect((r.newGroups, r.newItems), (1, 2));
      expect(r.groups.map((g) => g['name']).toList(), ['白介素四', '白介素六']);
      expect((r.groups[0]['items'] as List).first['duration'], 1200);
      expect(sumGroupDuration(r.groups[0]), 1800);
      expect(countGroupItems(r.groups), 3);
    });

    test('空现有数据与旧扁平格式', () {
      final r = importGroups([], [
        {'name': '泡面', 'duration': 180}
      ]);
      expect((r.newGroups, r.newItems), (1, 1));
      expect(r.groups[0]['name'], defaultGroup);
      final r2 = importGroups([], null);
      expect(r2.groups, isEmpty);
      expect((r2.newGroups, r2.newItems), (0, 0));
    });

    test('分组 JSON 与桌面版字段结构一致', () {
      final g = sample();
      expect(g.first.keys.toSet(), {'id', 'name', 'open', 'items'});
      expect((g.first['items'] as List).first.keys.toSet(), {'id', 'name', 'duration'});
    });
  });
}
