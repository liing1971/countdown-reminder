import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'core/core.dart';
import 'services/notifier.dart';
import 'services/settings.dart';
import 'services/speaker.dart';
import 'services/store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Notifier.init();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '多任务倒计时提醒',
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
  final List<Countdown> _alertQueue = [];
  Timer? _ticker;
  AppSettings _settings = AppSettings();
  bool _ready = false;
  bool _alertShowing = false;
  AppLifecycleState? _lifecycle;
  String _hint = '';
  String _serviceHint = '语音播报：正在准备…';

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
    super.dispose();
  }

  Future<void> _init() async {
    try {
      _settings = await AppSettings.load();
    } catch (_) {
      // 插件不可用时（如单测环境）保留默认设置
    }
    try {
      await _speaker.init(rate: _settings.rate, volume: _settings.volume);
    } catch (_) {
      // 语音不可用则降级为通知文字 + 提示音
    }
    try {
      _manager.restore(await LocalStore.loadTimers());
    } catch (_) {
      // 无历史数据或读取失败时从空列表开始
    }
    _alertQueue.addAll(_manager.tick()); // 冷启动按到期时间校准
    await _persist();
    if (!mounted) return;
    setState(() {
      _ready = true;
      _lifecycle = WidgetsBinding.instance.lifecycleState;
      _serviceHint = _hintForServices();
    });
    if (_alertQueue.isNotEmpty) _showNextAlert();
  }

  String _hintForServices() {
    if (!Notifier.ready) return '语音播报：通知服务未开启';
    if (!_speaker.ready) return '语音播报：中文语音不可用，已用通知文字 + 提示音';
    return '语音播报：已开启（${_settings.repeat} 次）· 到点通知：已开启';
  }

  Future<void> _persist() async {
    try {
      await LocalStore.saveTimers(_manager.snapshot());
    } catch (_) {
      // 存储不可用时不影响当前会话使用
    }
    await Notifier.syncAll(_manager.items, sound: _settings.sound);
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
        title: const Text('时间到'),
        content: Text('${c.name}，时间到'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
    _alertShowing = false;
    if (mounted && _alertQueue.isNotEmpty) _showNextAlert();
  }

  void _add() {
    final double secs;
    try {
      secs = parseDuration(_durationCtrl.text);
    } catch (e) {
      setState(() => _hint = e.toString());
      return;
    }
    final c = _manager.add(_nameCtrl.text, secs);
    if (_settings.autoStart) c.start();
    _nameCtrl.clear();
    setState(() => _hint = '已添加「${c.name}」 ${formatDuration(secs)}');
    _persist();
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

  void _clearDone() {
    final n = _manager.clearDone().length;
    setState(() => _hint = n == 0 ? '没有已完成的计时' : '已清除 $n 个已完成计时');
    _persist();
  }

  Future<void> _openSettings() async {
    final draft = await showDialog<AppSettings>(
      context: context,
      builder: (_) => SettingsDialog(initial: _settings, speaker: _speaker),
    );
    if (draft == null) return;
    _settings = draft;
    await _settings.save();
    await _speaker.apply(rate: _settings.rate, volume: _settings.volume);
    await _persist();
    if (mounted) setState(() => _serviceHint = _hintForServices());
  }

  @override
  Widget build(BuildContext context) {
    final runningCount = _manager.items.where((c) => c.state == running).length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('多任务倒计时提醒'),
        actions: [
          IconButton(
            tooltip: '提醒设置',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
          IconButton(
            tooltip: '清空已完成',
            onPressed: _clearDone,
            icon: const Icon(Icons.delete_sweep),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildInputCard(),
          Expanded(child: _buildList()),
          _buildStatusBar(runningCount),
        ],
      ),
    );
  }

  Widget _buildInputCard() {
    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: '计时名称',
                      hintText: '例如：加样',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _add(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _durationCtrl,
                    decoration: const InputDecoration(
                      labelText: '时长',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _add(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final m in [1, 5, 10, 30])
                  ActionChip(
                    label: Text('$m分'),
                    onPressed: () {
                      _durationCtrl.text = '$m:00';
                      setState(() {});
                    },
                  ),
                const SizedBox(width: 4),
                FilledButton.icon(
                  onPressed: _add,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('添加'),
                ),
              ],
            ),
            Row(
              children: [
                const Text('添加后立即开始'),
                Switch(
                  value: _settings.autoStart,
                  onChanged: (v) {
                    setState(() => _settings.autoStart = v);
                    _settings.save();
                  },
                ),
              ],
            ),
            if (_hint.isNotEmpty)
              Text(_hint, style: const TextStyle(color: Color(0xFF666666), fontSize: 12)),
            const Text(
              '时长支持 05:00 / 1:05:30 / 90 / 5m / 1h30m',
              style: TextStyle(color: Color(0xFF666666), fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList() {
    if (_manager.items.isEmpty) {
      return const Center(
        child: Text('还没有倒计时，填好名称和时长后点「添加」'),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: _manager.items.length,
      itemBuilder: (context, i) => _buildCard(_manager.items[i]),
    );
  }

  Widget _buildCard(Countdown c) {
    final left = c.remainingAt();
    final ratio = c.duration <= 0 ? 0.0 : (1.0 - left / c.duration).clamp(0.0, 1.0);
    final stateLabel = c.state == running
        ? '运行中'
        : c.state == done
            ? '已完成'
            : '已暂停';
    final stateColor = c.state == running
        ? Colors.indigo
        : c.state == done
            ? Colors.red
            : Colors.grey;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(c.name,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                ),
                Text(stateLabel, style: TextStyle(color: stateColor, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  formatDuration(left),
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text('总时长 ${formatDuration(c.duration)}',
                    style: const TextStyle(color: Color(0xFF666666), fontSize: 12)),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: ratio),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: () => _toggle(c),
                  icon: Icon(c.state == running ? Icons.pause : Icons.play_arrow, size: 18),
                  label: Text(c.state == running ? '暂停' : '开始'),
                ),
                TextButton.icon(
                  onPressed: () {
                    c.reset();
                    setState(() {});
                    _persist();
                  },
                  icon: const Icon(Icons.restart_alt, size: 18),
                  label: const Text('重置'),
                ),
                IconButton(
                  tooltip: '删除',
                  onPressed: () {
                    _manager.remove(c.id);
                    setState(() {});
                    _persist();
                  },
                  icon: const Icon(Icons.delete_outline, size: 20),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusBar(int runningCount) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: const Color(0xFFF2F4F8),
      child: Text(
        '共 ${_manager.items.length} 个倒计时，运行中 $runningCount 个  |  $_serviceHint',
        style: const TextStyle(fontSize: 11, color: Color(0xFF555555)),
      ),
    );
  }
}

/// 提醒设置弹窗：朗读次数、语速、音量、提示音、试听（对齐桌面版 F5 / F7）。
class SettingsDialog extends StatefulWidget {
  const SettingsDialog({super.key, required this.initial, required this.speaker});

  final AppSettings initial;
  final Speaker speaker;

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  late int _repeat;
  late double _rate;
  late double _volume;
  late bool _sound;

  @override
  void initState() {
    super.initState();
    _repeat = widget.initial.repeat;
    _rate = widget.initial.rate;
    _volume = widget.initial.volume;
    _sound = widget.initial.sound;
  }

  AppSettings _draft() => AppSettings(
        repeat: _repeat,
        rate: _rate,
        volume: _volume,
        sound: _sound,
        autoStart: widget.initial.autoStart,
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('提醒设置'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text('朗读次数'),
                const SizedBox(width: 12),
                DropdownButton<int>(
                  value: _repeat,
                  items: [
                    for (var i = 1; i <= 10; i++)
                      DropdownMenuItem<int>(value: i, child: Text('$i 次')),
                  ],
                  onChanged: (v) => setState(() => _repeat = v ?? _repeat),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text('语速'),
            Slider(
              value: _rate,
              min: 0.1,
              max: 1.0,
              onChanged: (v) => setState(() => _rate = v),
            ),
            const Text('音量'),
            Slider(
              value: _volume,
              min: 0.0,
              max: 1.0,
              onChanged: (v) => setState(() => _volume = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('到点提示音'),
              value: _sound,
              onChanged: (v) => setState(() => _sound = v),
            ),
            TextButton.icon(
              onPressed: () => widget.speaker.announce('试听', repeat: 1),
              icon: const Icon(Icons.volume_up, size: 18),
              label: const Text('试听语音'),
            ),
            const Text(
              '锁屏 / 后台由系统通知提醒（文字 + 提示音）',
              style: TextStyle(fontSize: 11, color: Color(0xFF666666)),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_draft()),
          child: const Text('保存'),
        ),
      ],
    );
  }
}
