// 界面文字表：中文 / 英文一键切换，不依赖系统语言。
// 用法：S.t('add')；切换语言后 setState 重建即可全界面生效。

import 'package:shared_preferences/shared_preferences.dart';

enum AppLang { zh, en }

class S {
  static AppLang lang = AppLang.zh;
  static bool get zh => lang == AppLang.zh;
  static const String _key = 'settings.lang';

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      lang = p.getString(_key) == 'en' ? AppLang.en : AppLang.zh;
    } catch (_) {
      // 插件不可用时保持中文
    }
  }

  /// 立即生效；持久化放后台，不阻塞界面（也不受平台通道不可用影响）。
  static void set(AppLang value) {
    lang = value;
    SharedPreferences.getInstance()
        .then((p) => p.setString(_key, value == AppLang.en ? 'en' : 'zh'))
        .catchError((Object _) => false);
  }

  static String t(String key) {
    final v = _table[key];
    if (v == null) return key;
    return zh ? v[0] : v[1];
  }

  /// 语音播报用的语言标签（跟随界面语言，自动模式下优先中文）。
  static String speechLocale() => zh ? 'zh-CN' : 'en-US';

  static const Map<String, List<String>> _table = {
    'appTitle': ['多任务倒计时提醒', 'Multi Countdown Reminder'],
    'settings': ['提醒设置', 'Alert settings'],
    'language': ['界面语言', 'Language'],
    'chinese': ['中文', 'Chinese'],
    'english': ['English', 'English'],
    'newTimer': ['新建倒计时', 'New countdown'],
    'name': ['名称', 'Name'],
    'nameHint': ['例如：加样', 'e.g. Add sample'],
    'category': ['类别', 'Category'],
    'noCategory': ['不分类', 'No category'],
    'duration': ['时长', 'Duration'],
    'add': ['添加', 'Add'],
    'savePreset': ['存为预设', 'Save preset'],
    'quick': ['快捷时长', 'Quick'],
    'autoStart': ['添加后立即开始', 'Start immediately'],
    'durationHelp': ['时长支持 05:00 / 1:05:30 / 90 / 5m / 1h30m',
        'Formats: 05:00 / 1:05:30 / 90 / 5m / 1h30m'],
    'timerList': ['倒计时列表', 'Countdowns'],
    'colName': ['名称', 'Name'],
    'colTotal': ['总时长', 'Total'],
    'colRemaining': ['剩余', 'Remaining'],
    'colStatus': ['状态', 'Status'],
    'running': ['运行中', 'Running'],
    'paused': ['已暂停', 'Paused'],
    'done': ['已完成', 'Done'],
    'start': ['开始', 'Start'],
    'pause': ['暂停', 'Pause'],
    'reset': ['重置', 'Reset'],
    'rename': ['重命名', 'Rename'],
    'delete': ['删除', 'Delete'],
    'clearDone': ['清空已完成', 'Clear done'],
    'presets': ['预设计时（类别可折叠，可多选）', 'Presets (collapsible, multi-select)'],
    'batchAdd': ['批量添加所选', 'Add selected'],
    'selectAll': ['全选', 'Select all'],
    'deselectAll': ['取消全选', 'Clear selection'],
    'collapseExpand': ['折叠 / 展开', 'Fold / unfold'],
    'edit': ['编辑', 'Edit'],
    'export': ['导出预设', 'Export'],
    'import': ['导入预设', 'Import'],
    'jsonFile': ['JSON 文件', 'JSON file'],
    'uncategorized': ['未分类', 'Uncategorized'],
    'voiceSettings': ['语音提醒设置', 'Voice alert settings'],
    'voiceLang': ['语音', 'Voice'],
    'autoChinese': ['自动（优先中文）', 'Auto (Chinese first)'],
    'rate': ['语速', 'Rate'],
    'volume': ['音量', 'Volume'],
    'repeat': ['朗读次数', 'Repeat'],
    'beep': ['到点提示音', 'Alert sound'],
    'preview': ['试听', 'Preview'],
    'previewText': ['试听语音', 'Preview voice'],
    'repeatHelp': ['朗读次数 = 到点后把计时名称读出的遍数（1-10）',
        'Repeat = how many times the name is spoken (1-10)'],
    'lockNote': ['锁屏 / 后台由系统播放该计时的名称语音铃声，同时显示文字通知',
        'Locked / background: the system plays this countdown voice ringtone with a text alert'],
    'statusTimers': ['共 {n} 个倒计时', '{n} countdowns'],
    'statusRunning': ['运行中 {n} 个', '{n} running'],
    'statusGroups': ['已存 {g} 个类别 / {p} 个预设', '{g} groups / {p} presets'],
    'statusTotal': ['时长合计 {d}', 'total {d}'],
    'statusVoiceOk': ['已检测到中文语音', 'Chinese voice available'],
    'statusVoiceNo': ['中文语音不可用', 'Chinese voice unavailable'],
    'statusWillSpeak': ['计时结束将朗读名称', 'name will be spoken at finish'],
    'statusNotifierOff': ['通知服务未开启', 'Notifications unavailable'],
    'emptyTimers': ['还没有倒计时，填好名称和时长后点「添加」',
        'No countdowns yet. Enter a name and duration, then tap Add.'],
    'emptyPresets': ['还没有预设，点「存为预设」保存当前名称与时长',
        'No presets yet. Tap "Save preset" to store the current name and duration.'],
    'timeUp': ['时间到', 'Time is up'],
    'gotIt': ['知道了', 'OK'],
    'cancel': ['取消', 'Cancel'],
    'save': ['保存', 'Save'],
    'hintAdded': ['已添加', 'Added'],
    'hintNoDone': ['没有已完成的计时', 'No finished countdowns'],
    'hintCleared': ['已清除 {n} 个已完成计时', 'Cleared {n} finished'],
    'hintSavedPreset': ['已存入预设', 'Saved to presets'],
    'hintBatchAdded': ['已批量添加 {n} 个计时', 'Added {n} countdowns'],
    'hintImported': ['导入完成：新增 {g} 个类别、{i} 个预设',
        'Imported: {g} new groups, {i} new presets'],
    'hintExport': ['预设已导出，请用系统分享保存', 'Presets exported — share/save via the system sheet'],
    'hintImportCancel': ['未选择文件', 'No file selected'],
    'hintImportFailed': ['导入失败：文件格式不正确', 'Import failed: invalid file'],
    'hintNoSelection': ['请先勾选预设', 'Select presets first'],
    'hintDeleted': ['已删除', 'Deleted'],
    'hintNameEmpty': ['请先填写名称', 'Please enter a name'],
    'hintNeedCategory': ['请填写类别名，或从下拉里选一个',
        'Enter a category name, or pick one from the list'],
    'hintSelectOne': ['请先选中一条预设再编辑', 'Select one preset to edit'],
    'timeUpMsg': ['{name}，时间到', '{name}, time is up'],
    'notificationTitle': ['时间到', 'Time is up'],
    'editPreset': ['编辑预设', 'Edit preset'],
    'newDuration': ['新时长', 'New duration'],
    'newName': ['新名称', 'New name'],
    'invalidName': ['名称不能为空', 'Name cannot be empty'],
    'duplicateGroup': ['已有同名类别', 'A group with this name exists'],
    'duplicateItem': ['该类别下已有同名计时', 'A preset with this name exists in this group'],
    'invalidDuration': ['时长无效', 'Invalid duration'],
    'tooLong': ['时长必须大于 0 且不超过 999 小时', 'Duration must be > 0 and <= 999 hours'],
    'notFound': ['未找到该预设项', 'Preset not found'],
    'totalLabel': ['合计', 'Total'],
    'importTitle': ['导入预设 JSON', 'Import presets JSON'],
    'importHelp': ['可粘贴 JSON 文本，或选择 .json 文件',
        'Paste JSON text, or pick a .json file'],
    'pasteJson': ['粘贴 JSON', 'Paste JSON'],
    'pickFile': ['选择文件', 'Pick file'],
    'copyJson': ['复制 JSON', 'Copy JSON'],
    'copied': ['已复制', 'Copied'],
    'exportTitle': ['导出预设', 'Export presets'],
    'exportHelp': ['复制下面的内容保存为 .json 文件，或分享给其他设备',
        'Copy the text below into a .json file, or share it to another device'],
    'share': ['分享文件', 'Share file'],
    'deleteConfirm': ['确定删除所选 {n} 项？', 'Delete {n} selected item(s)?'],
    'renameTimerTitle': ['重命名计时', 'Rename countdown'],
    'addCategoryTitle': ['新类别', 'New category'],
    'foldAll': ['全部折叠', 'Fold all'],
    'unfoldAll': ['全部展开', 'Unfold all'],
    'voiceUnavailable': ['语音播报：中文语音不可用，已用通知文字 + 提示音',
        'Voice unavailable; falling back to notification text + sound'],
    'voiceReady': ['语音播报：已开启（{n} 次）· 到点通知：已开启',
        'Voice on ({n} times) · notifications on'],
    'ringtoneEnable': ['把名称做成该计时的铃声', 'Use name as this countdown ringtone'],
    'ringtoneTimes': ['重复提醒次数', 'Repeat alerts'],
    'ringtoneHelp': ['提前把「名称，时间到」合成一小段语音存进手机，到点时由系统当铃声播放；退出 App、锁屏、划掉进程都照常响。',
        'The app records a short "name, time is up" clip in advance. The system plays it as the alert sound even when the app is closed or the phone is locked.'],
    'ringtoneLimit': ['苹果限制：铃声须短于 30 秒、每次只播一遍、不能像系统倒计时那样无限循环；静音键和专注模式可能压掉声音。已用「重复提醒」近似多响几次（间隔 8 秒）。',
        'iOS limits: sound must be under 30s, plays once, cannot loop like the Clock timer, and may be muted by the ring switch or Focus. Repeat alerts (8s apart) approximate a longer ring.'],
    'makeRingtone': ['生成铃声', 'Make ringtone'],
    'rebuildRingtones': ['重建全部铃声', 'Rebuild all ringtones'],
    'hintRingtoneOk': ['铃声已生成', 'Ringtone ready'],
    'hintRingtoneFail': ['铃声生成失败，仍用默认提示音', 'Could not make ringtone; default sound kept'],
    'hintRingtoneMade': ['已把「{name}」做成这个计时的铃声', 'Ringtone set for {name}'],
    'ringtoneUnsupported': ['语音铃声目前只在 iPhone 上可用', 'Voice ringtones are currently iOS only'],
    'statusRingtone': ['语音铃声 {n} 个', '{n} voice ringtone(s)'],
  };

  /// 简单的 {占位符} 替换。
  static String f(String key, Map<String, String> args) {
    var s = t(key);
    args.forEach((k, v) => s = s.replaceAll('{$k}', v));
    return s;
  }
}
