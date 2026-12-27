import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core/core.dart';
import 'i18n/strings.dart';
import 'services/notifier.dart';
import 'services/ringtone.dart';
import 'services/settings.dart';
import 'services/speaker.dart';
import 'services/store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await S.load();
  await Notifier.init();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: S.t('appTitle'),
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final TimerManager _manager = TimerManager();
  final Speaker _speaker = Speaker();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _durationCtrl = TextEditingController(text: '05:00');
  final TextEditingController _categoryCtrl = TextEditingController();
  final List<Countdown> _alertQueue = [];
  final Set<String> _selected = {};
  Timer? _ticker;
  AppSettings _settings = AppSettings();
  List<GroupMap> _groups = [];
  String? _selectedTimerId;
  bool _ready = false;
  bool _alertShowing = false;
  bool _allOpen = true;
  AppLifecycleState? _lifecycle;
  String _hint = '';
  final Map<String, String> _ringtoneSig = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) => _onTick());
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _nameCtrl.dispose();
    _durationCtrl.dispose();
    _categoryCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      _settings = await AppSettings.load();
    } catch (_) {
      // 插件不可用时（如单测环境）保留默认设置
    }
    try {
      await _speaker.init(
        rate: _settings.rate,
        volume: _settings.volume,
        voiceLang: _settings.voiceLang,
      );
    } catch (_) {
      // 语音不可用则降级为通知文字 + 提示音
    }
    try {
      _manager.restore(await LocalStore.loadTimers());
    } catch (_) {
      // 无历史数据或读取失败时从空列表开始
    }
    await _loadGroups();
    _alertQueue.addAll(_manager.tick()); // 冷启动按到期时间校准
    await _persist();
    if (!mounted) return;
    setState(() {
      _ready = true;
      _lifecycle = WidgetsBinding.instance.lifecycleState;
    });
    if (_alertQueue.isNotEmpty) _showNextAlert();
  }

  Future<void> _loadGroups() async {
    try {
      final raw = await LocalStore.loadPresets();
      if (raw != null && raw.isNotEmpty) {
        _groups = normalizeGroups(jsonDecode(raw));
      }
    } catch (_) {
      _groups = [];
    }
  }

  Future<void> _persistGroups() async {
    try {
      await LocalStore.savePresets(jsonEncode(_groups));
    } catch (_) {
      // 存储失败不影响当前会话
    }
  }

  Future<void> _persist() async {
    try {
      await LocalStore.saveTimers(_manager.snapshot());
    } catch (_) {
      // 存储不可用时不影响当前会话使用
    }
    await _rebuildRingtones();
    await Notifier.syncAll(
      _manager.items,
      sound: _settings.sound,
      ringtone: _settings.voiceRingtone,
      ringtoneTimes: _settings.ringtoneTimes,
    );
  }

  /// 名称、界面语言或语音设置变化后，重新合成这个计时专属的通知铃声。
  /// 用签名比对避免重复合成；合成失败时 Notifier 会自动回退默认提示音。
  String _ringtoneSignature(Countdown c) =>
      '${VoiceRingtone.textFor(c.name)}|${_speaker.locale}|'
      '${_settings.rate.toStringAsFixed(2)}|${_settings.volume.toStringAsFixed(2)}';

  Future<void> _rebuildRingtones({bool force = false}) async {
    if (!_settings.voiceRingtone || !VoiceRingtone.supported) return;
    final alive = <String>{};
    for (final c in _manager.items) {
      alive.add(c.id);
      final sig = _ringtoneSignature(c);
      if (!force && _ringtoneSig[c.id] == sig && VoiceRingtone.has(c.id)) {
        continue;
      }
      final ok = await VoiceRingtone.build(
        c.id,
        c.name,
        locale: _speaker.locale,
        rate: _settings.rate,
        volume: _settings.volume,
      );
      if (ok != null) _ringtoneSig[c.id] = sig;
    }
    final stale = _ringtoneSig.keys.where((id) => !alive.contains(id)).toList();
    for (final id in stale) {
      await VoiceRingtone.remove(id);
      _ringtoneSig.remove(id);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    if (!_ready) return;
    if (state == AppLifecycleState.resumed) {
      _onTick(); // 从后台回来立即按绝对时间校准
    } else if (state == AppLifecycleState.paused) {
      _persist();
    }
  }

  void _onTick() {
    if (!_ready) return;
    final finished = _manager.tick();
    if (finished.isNotEmpty) {
      _alertQueue.addAll(finished);
      _showNextAlert();
      final foreground =
          _lifecycle == null || _lifecycle == AppLifecycleState.resumed;
      if (foreground) {
        for (final c in finished) {
          _speaker.announce(c.name, repeat: _settings.repeat);
        }
      }
      _persist();
    }
    if (mounted) setState(() {});
  }

  Future<void> _showNextAlert() async {
    if (_alertShowing || _alertQueue.isEmpty || !mounted) return;
    _alertShowing = true;
    final c = _alertQueue.removeAt(0);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.t('timeUp')),
        content: Text(S.f('timeUpMsg', {'name': c.name})),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(S.t('gotIt')),
          ),
        ],
      ),
    );
    _alertShowing = false;
    if (mounted && _alertQueue.isNotEmpty) _showNextAlert();
  }

  void _say(String key, [Map<String, String>? args]) {
    if (!mounted) return;
    setState(() => _hint = args == null ? S.t(key) : S.f(key, args));
  }

  double? _currentDuration() {
    try {
      return parseDuration(_durationCtrl.text);
    } catch (e) {
      _say('invalidDuration');
      return null;
    }
  }

  void _add() {
    final secs = _currentDuration();
    if (secs == null) return;
    final c = _manager.add(_nameCtrl.text, secs);
    if (_settings.autoStart) c.start();
    _nameCtrl.clear();
    _say('hintAdded');
    _hint = '${S.t('hintAdded')} ${c.name} ${formatDuration(secs)}';
    setState(() {});
    _persist();
  }

  String _categoryName() {
    final t = _categoryCtrl.text.trim();
    return t.isEmpty ? defaultGroup : t;
  }

  void _savePreset() {
    final secs = _currentDuration();
    if (secs == null) return;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _say('hintNameEmpty');
      return;
    }
    final incoming = <GroupMap>[
      {
        'name': _categoryName(),
        'open': true,
        'items': [
          {'name': name, 'duration': secs},
        ],
      },
    ];
    _groups = mergeGroups(_groups, incoming);
    _say('hintSavedPreset');
    _persistGroups();
  }

  void _toggle(Countdown c) {
    if (c.state == running) {
      c.pause();
    } else {
      try {
        c.start();
      } catch (_) {
        c.reset();
        c.start();
      }
    }
    setState(() {});
    _persist();
  }

  void _resetTimer(Countdown c) {
    c.reset();
    setState(() {});
    _persist();
  }

  void _removeTimer(Countdown c) {
    _manager.remove(c.id);
    if (_selectedTimerId == c.id) _selectedTimerId = null;
    setState(() {});
    _persist();
  }

  Future<void> _renameTimer(Countdown c) async {
    final ctrl = TextEditingController(text: c.name);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.t('renameTimerTitle')),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(S.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: Text(S.t('save')),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (value == null || value.isEmpty || !mounted) return;
    c.name = value;
    setState(() {});
    _persist();
  }

  void _clearDone() {
    final n = _manager.clearDone().length;
    _say(n == 0 ? 'hintNoDone' : 'hintCleared', {'n': '$n'});
    _persist();
  }

  // ---------- 预设库 ----------

  List<ItemMap> _itemsOf(GroupMap g) => (g['items'] as List).cast<ItemMap>();

  bool _groupSelected(GroupMap g) => _selected.contains(g['id']);

  void _toggleGroupSelection(GroupMap g) {
    final id = g['id'] as String;
    if (_groupSelected(g)) {
      _selected.remove(id);
    } else {
      _selected.add(id);
    }
    setState(() {});
  }

  void _toggleItemSelection(GroupMap g, ItemMap it) {
    final id = it['id'] as String;
    if (_selected.contains(id)) {
      _selected.remove(id);
    } else {
      _selected.add(id);
    }
    setState(() {});
  }

  void _selectAll() {
    final all = _selected.length >= _groups.length && _groups.isNotEmpty;
    _selected.clear();
    if (!all) {
      for (final g in _groups) {
        _selected.add(g['id'] as String);
      }
    }
    setState(() {});
  }

  void _foldAll() {
    _allOpen = !_allOpen;
    for (final g in _groups) {
      g['open'] = _allOpen;
    }
    setState(() {});
    _persistGroups();
  }

  void _batchAdd() {
    final items = collectGroupItems(_groups, _selected);
    if (items.isEmpty) {
      _say('hintNoSelection');
      return;
    }
    for (final it in items) {
      final c = _manager.add(it['name'] as String, it['duration'] as double);
      if (_settings.autoStart) c.start();
    }
    _selected.clear();
    _say('hintBatchAdded', {'n': '${items.length}'});
    _persist();
  }

  String _localError(String raw) {
    return switch (raw) {
      '名称不能为空' => S.t('invalidName'),
      '已有同名类别' => S.t('duplicateGroup'),
      '该类别下已有同名计时' => S.t('duplicateItem'),
      '时长无效' => S.t('invalidDuration'),
      '时长必须大于 0 且不超过 999 小时' => S.t('tooLong'),
      '未找到该预设项' => S.t('notFound'),
      _ => raw,
    };
  }

  Future<void> _editSelected() async {
    if (_selected.length != 1) {
      _say('hintSelectOne');
      return;
    }
    final id = _selected.first;
    GroupMap? owner;
    ItemMap? item;
    bool isGroup = false;
    for (final g in _groups) {
      if (g['id'] == id) {
        isGroup = true;
        owner = g;
        break;
      }
      for (final it in _itemsOf(g)) {
        if (it['id'] == id) {
          owner = g;
          item = it;
          break;
        }
      }
      if (item != null) break;
    }
    if (owner == null) return;
    final nameCtrl = TextEditingController(
      text: (isGroup ? owner['name'] : item!['name']) as String,
    );
    final durCtrl = TextEditingController(
      text: isGroup ? '' : formatDuration(item!['duration'] as double),
    );
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.t('editPreset')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(labelText: S.t('newName')),
              ),
              if (!isGroup)
                TextField(
                  controller: durCtrl,
                  decoration: InputDecoration(labelText: S.t('newDuration')),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(S.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop({
              'name': nameCtrl.text.trim(),
              'duration': durCtrl.text.trim(),
            }),
            child: Text(S.t('save')),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    durCtrl.dispose();
    if (result == null || !mounted) return;
    final res = updatePresetEntry(
      _groups,
      id,
      name: result['name'],
      duration: isGroup ? null : result['duration'],
    );
    if (!res.ok) {
      _hint = _localError(res.error);
      setState(() {});
      return;
    }
    _groups = res.groups;
    _selected.clear();
    _hint = S.t('save');
    setState(() {});
    _persistGroups();
  }

  Future<void> _deleteSelected() async {
    if (_selected.isEmpty) {
      _say('hintNoSelection');
      return;
    }
    final count = _selected.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.t('delete')),
        content: Text(S.f('deleteConfirm', {'n': '$count'})),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(S.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(S.t('delete')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final next = <GroupMap>[];
    for (final g in _groups) {
      if (_selected.contains(g['id'])) continue;
      final items = _itemsOf(g)
          .where((it) => !_selected.contains(it['id']))
          .toList();
      next.add({
        'id': g['id'],
        'name': g['name'],
        'open': g['open'],
        'items': items,
      });
    }
    _groups = normalizeGroups(next);
    _selected.clear();
    _say('hintDeleted');
    _persistGroups();
  }

  // ---------- 导入 / 导出 ----------

  String _prettyJson() =>
      const JsonEncoder.withIndent('  ').convert(_groups);

  Future<void> _exportPresets() async {
    final text = _prettyJson();
    final ctrl = TextEditingController(text: text);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.t('exportTitle')),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(S.t('exportHelp'), style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 8),
                TextField(
                  controller: ctrl,
                  readOnly: true,
                  maxLines: 6,
                  style: const TextStyle(fontSize: 11),
                  decoration: const InputDecoration(border: OutlineInputBorder()),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (ctx.mounted) Navigator.of(ctx).pop();
              _say('copied');
            },
            child: Text(S.t('copyJson')),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              try {
                await FilePicker.saveFile(
                  fileName: 'presets.json',
                  bytes: Uint8List.fromList(utf8.encode(text)),
                  mimeType: 'application/json',
                );
                _say('hintExport');
              } catch (_) {
                _say('hintImportFailed');
              }
            },
            child: Text(S.t('jsonFile')),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _importFromText(String raw) async {
    try {
      final decoded = jsonDecode(raw);
      final res = importGroups(_groups, decoded);
      _groups = res.groups;
      _selected.clear();
      _say('hintImported', {'g': '${res.newGroups}', 'i': '${res.newItems}'});
      _persistGroups();
    } catch (_) {
      _say('hintImportFailed');
    }
  }

  Future<void> _importPresets() async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.t('importTitle')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(S.t('importHelp'), style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                maxLines: 5,
                style: const TextStyle(fontSize: 11),
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  try {
                    final f = await FilePicker.pickFile(
                      type: FileType.custom,
                      allowedExtensions: ['json'],
                    );
                    if (f == null) return;
                    final bytes = await f.readAsBytes();
                    ctrl.text = utf8.decode(bytes);
                    if (ctx.mounted) setState(() {});
                  } catch (_) {
                    // 取消或读取失败时保持文本框
                  }
                },
                icon: const Icon(Icons.attach_file, size: 18),
                label: Text(S.t('pickFile')),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(S.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: Text(S.t('import')),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (text == null || text.trim().isEmpty || !mounted) return;
    await _importFromText(text);
  }

  // ---------- 设置 ----------

  /// 手动强制重建全部铃声（设置页「重建全部铃声」用）。
  Future<void> _forceRebuild() async {
    _settings.voiceRingtone = true;
    await _settings.save();
    await _rebuildRingtones(force: true);
    await _persist();
    _say(VoiceRingtone.lastError == null ? 'hintRingtoneOk' : 'hintRingtoneFail');
  }

  /// 给单个计时重新生成铃声（列表下方「生成铃声」按钮）。
  Future<void> _remakeRingtone(Countdown c) async {
    if (!VoiceRingtone.supported) {
      _say('ringtoneUnsupported');
      return;
    }
    _settings.voiceRingtone = true;
    await _settings.save();
    _ringtoneSig.remove(c.id);
    await _persist();
    if (!mounted) return;
    final ok = VoiceRingtone.has(c.id) && VoiceRingtone.lastError == null;
    _say(ok ? 'hintRingtoneOk' : 'hintRingtoneFail');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(
            ok ? S.f('hintRingtoneMade', {'name': c.name}) : S.t('hintRingtoneFail')),
      ),
    );
  }

  Future<void> _openSettings() async {
    final draft = await showDialog<AppSettings>(
      context: context,
      builder: (_) => SettingsDialog(
        initial: _settings,
        speaker: _speaker,
        onRebuild: _forceRebuild,
      ),
    );
    if (draft == null || !mounted) return;
    _settings = draft;
    await _settings.save();
    await _speaker.apply(
      rate: _settings.rate,
      volume: _settings.volume,
      voiceLang: _settings.voiceLang,
    );
    await _persist();
    setState(() {});
  }

  void _switchLanguage() {
    S.set(S.zh ? AppLang.en : AppLang.zh);
    _persist(); // 用新语言重排通知文案（后台执行，不阻塞切换）
    if (mounted) setState(() {});
  }

  // ---------- 界面 ----------

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(S.t('appTitle')),
          actions: [
            TextButton(
              onPressed: _switchLanguage,
              child: Text(
                S.zh ? 'EN' : '中',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              tooltip: S.t('settings'),
              onPressed: _openSettings,
              icon: const Icon(Icons.settings_outlined),
            ),
          ],
        ),
        body: Column(
          children: [
            _buildInputCard(),
            TabBar(
              labelColor: Theme.of(context).colorScheme.primary,
              tabs: [Tab(text: S.t('timerList')), Tab(text: S.t('presets'))],
            ),
            Expanded(
              child: TabBarView(
                children: [_buildTimerTab(), _buildPresetTab()],
              ),
            ),
            _buildStatusBar(),
          ],
        ),
      ),
    );
  }

  Widget _buildInputCard() {
    final categories = _groups.map((g) => g['name'] as String).toSet().toList();
    return Card(
      margin: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _nameCtrl,
                    decoration: InputDecoration(
                      labelText: S.t('name'),
                      hintText: S.t('nameHint'),
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _add(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _durationCtrl,
                    decoration: InputDecoration(
                      labelText: S.t('duration'),
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _add(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _categoryCtrl,
                    decoration: InputDecoration(
                      labelText: S.t('category'),
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                if (categories.isNotEmpty)
                  SizedBox(
                    width: 40,
                    child: DropdownButton<String>(
                      isExpanded: true,
                      underline: const SizedBox.shrink(),
                      icon: const Icon(Icons.arrow_drop_down),
                      items: [
                        DropdownMenuItem<String>(
                          value: '',
                          child: Text(S.t('noCategory'), style: const TextStyle(fontSize: 10)),
                        ),
                        for (final c in categories)
                          DropdownMenuItem<String>(
                            value: c,
                            child: Text(c, style: const TextStyle(fontSize: 10)),
                          ),
                      ],
                      onChanged: (v) => setState(() => _categoryCtrl.text = v ?? ''),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 5,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final m in [1, 5, 10, 30])
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(S.zh ? '$m分' : '${m}m'),
                    onPressed: () {
                      _durationCtrl.text = '$m:00';
                      setState(() {});
                    },
                  ),
                FilledButton(
                  onPressed: _add,
                  child: Text(S.t('add')),
                ),
                const SizedBox(width: 4),
                OutlinedButton(
                  onPressed: _savePreset,
                  child: Text(S.t('savePreset')),
                ),
              ],
            ),
            Row(
              children: [
                Text(S.t('autoStart'), style: const TextStyle(fontSize: 12)),
                Switch(
                  value: _settings.autoStart,
                  onChanged: (v) {
                    setState(() => _settings.autoStart = v);
                    _settings.save();
                  },
                ),
              ],
            ),
            Text(S.t('durationHelp'),
                style: const TextStyle(color: Color(0xFF666666), fontSize: 11)),
            if (_hint.isNotEmpty)
              Text(_hint,
                  style: const TextStyle(color: Colors.indigo, fontSize: 11)),
          ],
        ),
      ),
    );
  }

  Widget _buildTimerTab() {
    return Column(
      children: [
        _tableHeader([
          S.t('colName'),
          S.t('colTotal'),
          S.t('colRemaining'),
          S.t('colStatus'),
        ]),
        Expanded(
          child: _manager.items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(S.t('emptyTimers'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFF777777))),
                  ),
                )
              : ListView.builder(
                  itemCount: _manager.items.length,
                  itemBuilder: (context, i) => _buildTimerRow(_manager.items[i]),
                ),
        ),
        _timerActions(),
      ],
    );
  }

  Widget _tableHeader(List<String> labels) {
    return Container(
      color: const Color(0xFFEDF0F7),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              flex: i == 0 ? 3 : 2,
              child: Text(labels[i],
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            ),
        ],
      ),
    );
  }

  String _stateLabel(String state) => S.t(state);

  Widget _buildTimerRow(Countdown c) {
    final selected = _selectedTimerId == c.id;
    final left = c.remainingAt();
    final color = c.state == done
        ? Colors.red
        : c.state == running
            ? Colors.indigo
            : const Color(0xFF666666);
    return Column(
      children: [
        InkWell(
          onTap: () => setState(() => _selectedTimerId = selected ? null : c.id),
          child: Container(
            color: selected ? const Color(0xFFE8ECFA) : null,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(c.name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: color)),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 26, minHeight: 26),
                        iconSize: 17,
                        tooltip: _ringtoneSig.containsKey(c.id)
                            ? S.t('rebuildRingtones')
                            : S.t('makeRingtone'),
                        icon: Icon(
                          _ringtoneSig.containsKey(c.id)
                              ? Icons.music_note
                              : Icons.music_note_outlined,
                          color: _ringtoneSig.containsKey(c.id)
                              ? Colors.indigo
                              : Colors.grey,
                        ),
                        onPressed: () => _remakeRingtone(c),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(formatDuration(c.duration),
                      style: TextStyle(fontSize: 12, color: color)),
                ),
                Expanded(
                  flex: 2,
                  child: Text(formatDuration(left),
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: color)),
                ),
                Expanded(
                  flex: 2,
                  child: Text(_stateLabel(c.state),
                      style: TextStyle(fontSize: 12, color: color)),
                ),
              ],
            ),
          ),
        ),
        if (selected && c.duration > 0)
          LinearProgressIndicator(
            value: (1.0 - left / c.duration).clamp(0.0, 1.0),
            minHeight: 3,
          ),
        const Divider(height: 1),
      ],
    );
  }

  Widget _timerActions() {
    final c = _selectedTimerId == null ? null : _manager.get(_selectedTimerId!);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Wrap(
        spacing: 4,
        runSpacing: 2,
        children: [
          _smallBtn(
            S.t(c != null && c.state == running ? 'pause' : 'start'),
            c == null ? null : () => _toggle(c),
          ),
          _smallBtn(S.t('reset'), c == null ? null : () => _resetTimer(c)),
          _smallBtn(S.t('rename'), c == null ? null : () => _renameTimer(c)),
          _smallBtn(S.t('delete'), c == null ? null : () => _removeTimer(c)),
          _smallBtn(S.t('makeRingtone'),
              c == null ? null : () => _remakeRingtone(c)),
          _smallBtn(S.t('clearDone'), _clearDone),
        ],
      ),
    );
  }

  Widget _smallBtn(String label, VoidCallback? onPressed) => OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          minimumSize: const Size(0, 30),
          visualDensity: VisualDensity.compact,
          textStyle: const TextStyle(fontSize: 11),
        ),
        onPressed: onPressed,
        child: Text(label),
      );

  Widget _buildPresetTab() {
    return Column(
      children: [
        _tableHeader([S.t('presets'), '', S.t('duration'), S.t('totalLabel')]),
        Expanded(
          child: _groups.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(S.t('emptyPresets'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFF777777))),
                  ),
                )
              : ListView.builder(
                  itemCount: _groups.length,
                  itemBuilder: (context, i) => _buildGroupTile(_groups[i]),
                ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Wrap(
            spacing: 4,
            runSpacing: 2,
            children: [
              _smallBtn(S.t('batchAdd'), _batchAdd),
              _smallBtn(
                  _selected.length >= _groups.length && _groups.isNotEmpty
                      ? S.t('deselectAll')
                      : S.t('selectAll'),
                  _selectAll),
              _smallBtn(_allOpen ? S.t('foldAll') : S.t('unfoldAll'), _foldAll),
              _smallBtn(S.t('edit'), _editSelected),
              _smallBtn(S.t('delete'), _deleteSelected),
              _smallBtn(S.t('export'), _exportPresets),
              _smallBtn(S.t('import'), _importPresets),
            ],
          ),
        ),
      ],
    );
  }

  String _groupTitle(GroupMap g) {
    final name = g['name'] as String;
    final label = name == defaultGroup ? S.t('uncategorized') : name;
    return '$label (${_itemsOf(g).length})';
  }

  Widget _buildGroupTile(GroupMap g) {
    final open = g['open'] != false;
    final items = _itemsOf(g);
    return Column(
      children: [
        InkWell(
          onTap: () => _toggleGroupSelection(g),
          child: Container(
            color: const Color(0xFFF5F7FC),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              children: [
                Checkbox(
                  value: _groupSelected(g),
                  visualDensity: VisualDensity.compact,
                  onChanged: (_) => _toggleGroupSelection(g),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    g['open'] = !open;
                    for (final x in _groups) {
                      if (x['open'] == g['open']) _allOpen = g['open'] as bool;
                    }
                    setState(() {});
                    _persistGroups();
                  },
                  icon: Icon(open ? Icons.expand_more : Icons.chevron_right,
                      size: 20),
                ),
                Expanded(
                  flex: 3,
                  child: Text(_groupTitle(g),
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                ),
                Expanded(
                  flex: 2,
                  child: Text(formatDuration(sumGroupDuration(g)),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                          fontSize: 13,
                          color: Colors.blue,
                          fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 6),
              ],
            ),
          ),
        ),
        if (open)
          for (final it in items)
            InkWell(
              onTap: () => _toggleItemSelection(g, it),
              child: Padding(
                padding: const EdgeInsets.only(left: 34, right: 8, top: 5, bottom: 5),
                child: Row(
                  children: [
                    SizedBox(
                      width: 30,
                      child: Checkbox(
                        value: _selected.contains(it['id']) || _groupSelected(g),
                        visualDensity: VisualDensity.compact,
                        onChanged: (_) => _toggleItemSelection(g, it),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(it['name'] as String,
                          style: const TextStyle(fontSize: 13)),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(formatDuration(it['duration'] as double),
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                              fontSize: 12, color: Color(0xFF555555))),
                    ),
                  ],
                ),
              ),
            ),
        const Divider(height: 1),
      ],
    );
  }

  Widget _buildStatusBar() {
    final runningCount = _manager.items.where((c) => c.state == running).length;
    final groupCount = _groups.length;
    final itemCount = countGroupItems(_groups);
    final total = formatDuration(sumAllGroupDurations(_groups));
    final voice = _speaker.ready ? S.t('statusVoiceOk') : S.t('statusVoiceNo');
    final timersTxt = S.f('statusTimers', {'n': '${_manager.items.length}'});
    final runningTxt = S.f('statusRunning', {'n': '$runningCount'});
    final groupsTxt = S.f('statusGroups', {'g': '$groupCount', 'p': '$itemCount'});
    final totalTxt = S.f('statusTotal', {'d': total});
    final willSpeak = S.t('statusWillSpeak');
    final ringtoneTxt = S.f('statusRingtone', {'n': '${_ringtoneSig.length}'});
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: const Color(0xFFF2F4F8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$timersTxt，$runningTxt  |  $groupsTxt',
            style: const TextStyle(fontSize: 11, color: Color(0xFF555555)),
          ),
          Text(
            '$totalTxt  |  $voice  |  $willSpeak  |  $ringtoneTxt',
            style: const TextStyle(fontSize: 11, color: Color(0xFF555555)),
          ),
        ],
      ),
    );
  }
}

/// 提醒设置弹窗：语音、朗读次数、语速、音量、提示音、试听。
class SettingsDialog extends StatefulWidget {
  const SettingsDialog({
    super.key,
    required this.initial,
    required this.speaker,
    required this.onRebuild,
  });

  final AppSettings initial;
  final Speaker speaker;
  final VoidCallback onRebuild;

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  late int _repeat;
  late double _rate;
  late double _volume;
  late bool _sound;
  late String _voiceLang;
  late bool _voiceRingtone;
  late int _ringtoneTimes;

  @override
  void initState() {
    super.initState();
    _repeat = widget.initial.repeat;
    _rate = widget.initial.rate;
    _volume = widget.initial.volume;
    _sound = widget.initial.sound;
    _voiceLang = widget.initial.voiceLang;
    _voiceRingtone = widget.initial.voiceRingtone;
    _ringtoneTimes = widget.initial.ringtoneTimes;
  }

  AppSettings _draft() => AppSettings(
        repeat: _repeat,
        rate: _rate,
        volume: _volume,
        sound: _sound,
        autoStart: widget.initial.autoStart,
        voiceLang: _voiceLang,
        voiceRingtone: _voiceRingtone,
        ringtoneTimes: _ringtoneTimes,
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(S.t('settings')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(S.t('voiceLang')),
                const SizedBox(width: 12),
                DropdownButton<String>(
                  value: _voiceLang,
                  items: [
                    DropdownMenuItem(value: 'auto', child: Text(S.t('autoChinese'))),
                    DropdownMenuItem(value: 'zh', child: Text(S.t('chinese'))),
                    DropdownMenuItem(value: 'en', child: Text(S.t('english'))),
                  ],
                  onChanged: (v) => setState(() => _voiceLang = v ?? 'auto'),
                ),
              ],
            ),
            Row(
              children: [
                Text(S.t('repeat')),
                const SizedBox(width: 12),
                DropdownButton<int>(
                  value: _repeat,
                  items: [
                    for (var i = 1; i <= 10; i++)
                      DropdownMenuItem<int>(
                          value: i, child: Text(S.zh ? '$i 次' : '$i x')),
                  ],
                  onChanged: (v) => setState(() => _repeat = v ?? _repeat),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(S.t('rate')),
            Slider(
              value: _rate,
              min: 0.1,
              max: 1.0,
              onChanged: (v) => setState(() => _rate = v),
            ),
            Text(S.t('volume')),
            Slider(
              value: _volume,
              min: 0.0,
              max: 1.0,
              onChanged: (v) => setState(() => _volume = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(S.t('beep')),
              value: _sound,
              onChanged: (v) => setState(() => _sound = v),
            ),
            const Divider(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(S.t('ringtoneEnable')),
              value: _voiceRingtone,
              onChanged: (v) => setState(() => _voiceRingtone = v),
            ),
            Row(
              children: [
                Text(S.t('ringtoneTimes')),
                const SizedBox(width: 12),
                DropdownButton<int>(
                  value: _ringtoneTimes,
                  items: [
                    for (var i = 1; i <= 10; i++)
                      DropdownMenuItem<int>(
                          value: i, child: Text(S.zh ? '$i 次' : '$i x')),
                  ],
                  onChanged: (v) =>
                      setState(() => _ringtoneTimes = v ?? _ringtoneTimes),
                ),
              ],
            ),
            TextButton.icon(
              onPressed: widget.onRebuild,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(S.t('rebuildRingtones')),
            ),
            Text(S.t('ringtoneHelp'),
                style: const TextStyle(fontSize: 11, color: Color(0xFF666666))),
            const SizedBox(height: 4),
            Text(S.t('ringtoneLimit'),
                style: const TextStyle(fontSize: 11, color: Color(0xFF666666))),
            const Divider(height: 12),
            TextButton.icon(
              onPressed: () => widget.speaker.announce(
                  S.zh ? '试听' : 'Preview',
                  repeat: 1),
              icon: const Icon(Icons.volume_up, size: 18),
              label: Text(S.t('previewText')),
            ),
            Text(S.t('repeatHelp'),
                style: const TextStyle(fontSize: 11, color: Color(0xFF666666))),
            Text(S.t('lockNote'),
                style: const TextStyle(fontSize: 11, color: Color(0xFF666666))),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(S.t('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_draft()),
          child: Text(S.t('save')),
        ),
      ],
    );
  }
}
