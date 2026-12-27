import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'core/core.dart';

void main() => runApp(const MyApp());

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

class _HomePageState extends State<HomePage> {
  final TimerManager _manager = TimerManager();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _durationCtrl = TextEditingController(text: '05:00');
  final List<Countdown> _alertQueue = [];
  Timer? _ticker;
  bool _autoStart = true;
  bool _alertShowing = false;
  String _hint = '';

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) => _onTick());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _nameCtrl.dispose();
    _durationCtrl.dispose();
    super.dispose();
  }

  void _onTick() {
    final finished = _manager.tick();
    if (finished.isNotEmpty) {
      _alertQueue.addAll(finished);
      _showNextAlert();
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
    if (_autoStart) c.start();
    _nameCtrl.clear();
    setState(() => _hint = '已添加「${c.name}」 ${formatDuration(secs)}');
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
  }

  void _clearDone() {
    final n = _manager.clearDone().length;
    setState(() => _hint = n == 0 ? '没有已完成的计时' : '已清除 $n 个已完成计时');
  }

  @override
  Widget build(BuildContext context) {
    final runningCount = _manager.items.where((c) => c.state == running).length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('多任务倒计时提醒'),
        actions: [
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
                  value: _autoStart,
                  onChanged: (v) => setState(() => _autoStart = v),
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
                  },
                  icon: const Icon(Icons.restart_alt, size: 18),
                  label: const Text('重置'),
                ),
                IconButton(
                  tooltip: '删除',
                  onPressed: () {
                    _manager.remove(c.id);
                    setState(() {});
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
        '共 ${_manager.items.length} 个倒计时，运行中 $runningCount 个'
        '  |  语音播报 / 后台通知 / 预设库：后续阶段接入',
        style: const TextStyle(fontSize: 11, color: Color(0xFF555555)),
      ),
    );
  }
}
