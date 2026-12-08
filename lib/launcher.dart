import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'l10n.dart';
import 'connections.dart';
import 'preferences.dart';

enum CommandGroup { island, windows, app }

const launcherTrayIcon = Icons.keyboard_arrow_up_rounded;

class LauncherEntry {
  LauncherEntry(this.id, this.title, this.icon, this.group, [String alias = ''])
    : _terms = alias.isEmpty ? null : '$title $alias'.toLowerCase(),
      name = title.toLowerCase();
  final String id, title, name;
  final String? _terms;
  String get terms => _terms ?? name;
  final IconData icon;
  final CommandGroup group;
  String get label => switch (group) {
    CommandGroup.app => tr('Приложение', 'Application', 'Програма'),
    CommandGroup.windows => 'Windows',
    CommandGroup.island => 'OMS',
  };
}

List<LauncherEntry> commands(String agent, bool hasTask) {
  final entries = <LauncherEntry>[];
  void add(
    String id,
    IconData icon,
    String en,
    String ru,
    String uk, [
    String alias = '',
  ]) {
    entries.add(
      LauncherEntry(
        id,
        tr(ru, en, uk),
        icon,
        CommandGroup.island,
        '$en $ru $uk $alias',
      ),
    );
  }

  void win(
    String id,
    IconData icon,
    String en,
    String ru,
    String uk, [
    String alias = '',
  ]) {
    entries.add(
      LauncherEntry(
        id,
        tr(ru, en, uk),
        icon,
        CommandGroup.windows,
        '$en $ru $uk $alias',
      ),
    );
  }

  add(
    'clipboard',
    Icons.content_paste_rounded,
    'Clipboard history',
    'История буфера обмена',
    'Історія буфера обміну',
    'paste вставить вставити',
  );
  add(
    'notes',
    Icons.edit_note_rounded,
    'Quick notes',
    'Заметки',
    'Нотатки',
    'замітки',
  );
  if (hasTask)
    add(
      'latest',
      Icons.open_in_new_rounded,
      'Latest session · $agent',
      'Последняя сессия · $agent',
      'Остання сесія · $agent',
    );
  add(
    'projects',
    Icons.workspaces_outline,
    'Projects',
    'Проекты',
    'Проєкти',
    'workspace project рабочее пространство',
  );
  add(
    'sessions',
    Icons.terminal_rounded,
    'Agent sessions',
    'Сессии агентов',
    'Сесії агентів',
    agent,
  );
  add(
    'files',
    Icons.folder_open_rounded,
    'File pocket',
    'Карман файлов',
    'Кишеня файлів',
    'drop',
  );
  add(
    'spotify',
    Icons.library_music_rounded,
    'Spotify library',
    'Библиотека Spotify',
    'Бібліотека Spotify',
    'music музыка музика',
  );
  add(
    'spotifyApp',
    Icons.open_in_new_rounded,
    'Open Spotify app',
    'Открыть приложение Spotify',
    'Відкрити застосунок Spotify',
    'desktop открыть спотифай відкрити спотіфай',
  );
  add(
    'widgets',
    Icons.dashboard_outlined,
    'Widgets',
    'Виджеты',
    'Віджети',
    'workspace',
  );
  add(
    'focus',
    Icons.timer_outlined,
    'Focus timer',
    'Таймер фокуса',
    'Таймер фокуса',
    'pomodoro',
  );
  add(
    'voice',
    Icons.mic_none_rounded,
    'Dictation settings',
    'Настройки диктовки',
    'Налаштування диктування',
    'voice tinyasr микрофон мікрофон',
  );
  add(
    'voiceReview',
    Icons.subject_rounded,
    'Review last dictation',
    'Последняя диктовка',
    'Останнє диктування',
    'transcript recovery tinyasr расшифровка відновлення',
  );
  add(
    'player',
    Icons.headphones_rounded,
    'Media player',
    'Плеер',
    'Програвач',
    'музыка музика',
  );
  add(
    'appearance',
    Icons.palette_outlined,
    'Appearance',
    'Оформление',
    'Оформлення',
    'theme тема',
  );
  add(
    'preferences',
    Icons.tune_rounded,
    'OMS Launcher settings',
    'Настройки OMS Launcher',
    'Налаштування OMS Launcher',
  );
  add(
    'shortcuts',
    Icons.keyboard_rounded,
    'Launcher shortcuts',
    'Клавиши лаунчера',
    'Клавіші запуску',
    'copilot win hotkey',
  );
  add(
    'updates',
    Icons.system_update_alt_rounded,
    'Check for updates',
    'Проверить обновления',
    'Перевірити оновлення',
  );
  for (final n in [5, 15, 25, 45]) {
    add(
      'timer$n',
      Icons.timelapse_rounded,
      'Start focus · $n min',
      'Начать фокус · $n мин',
      'Почати фокус · $n хв',
      'timer таймер',
    );
  }
  win(
    'tray',
    launcherTrayIcon,
    'System tray',
    'Системный трей',
    'Системний трей',
    'hidden icons notification area background apps скрытые значки фоновые приложения область уведомлений трей приховані піктограми фонові програми',
  );
  win(
    'traySettings',
    Icons.dock_rounded,
    'Taskbar settings',
    'Параметры панели задач',
    'Параметри панелі завдань',
    'tray icons значки трея піктограми',
  );
  win(
    'cameraSettings',
    Icons.videocam_outlined,
    'Camera privacy',
    'Доступ к камере',
    'Доступ до камери',
    'webcam вебкамера камера',
  );
  win(
    'touchpadSettings',
    Icons.touch_app_outlined,
    'Touchpad settings',
    'Настройки тачпада',
    'Параметри тачпада',
    'touchpad тачпад сенсорная панель сенсорна панель',
  );
  add(
    'switcher',
    Icons.view_carousel_outlined,
    'Open windows',
    'Открытые окна',
    'Відкриті вікна',
    'running apps открытые приложения задачи запущенные процессы вікна',
  );
  win(
    'phoneLink',
    Icons.smartphone_rounded,
    'Phone Link',
    'Связь с телефоном',
    'Зв’язок із телефоном',
    'phone mobile телефон',
  );
  win(
    'settings',
    Icons.settings_outlined,
    'Windows settings',
    'Настройки Windows',
    'Налаштування Windows',
    'параметры параметры windows параметри windows настройки налаштування settings control',
  );
  win(
    'sound',
    Icons.volume_up_outlined,
    'Sound settings',
    'Параметры звука',
    'Параметри звуку',
    'volume громкость гучність microphone',
  );
  win(
    'display',
    Icons.desktop_windows_outlined,
    'Display settings',
    'Настройки экрана',
    'Налаштування екрана',
    'monitor brightness яркость яскравість',
  );
  win(
    'network',
    Icons.wifi_rounded,
    'Network & internet',
    'Сеть и Интернет',
    'Мережа й Інтернет',
    'wifi wi-fi',
  );
  win(
    'bluetooth',
    Icons.bluetooth_rounded,
    'Bluetooth & devices',
    'Bluetooth и устройства',
    'Bluetooth і пристрої',
  );
  win(
    'appsSettings',
    Icons.apps_rounded,
    'Installed apps',
    'Установленные приложения',
    'Інстальовані програми',
  );
  win(
    'clipboardSettings',
    Icons.content_copy_rounded,
    'Windows clipboard settings',
    'Буфер обмена Windows',
    'Буфер обміну Windows',
  );
  win(
    'taskManager',
    Icons.monitor_heart_outlined,
    'Task Manager',
    'Диспетчер задач',
    'Диспетчер завдань',
    'taskmgr',
  );
  win(
    'explorer',
    Icons.folder_outlined,
    'File Explorer',
    'Проводник',
    'Провідник',
  );
  win(
    'calculator',
    Icons.calculate_outlined,
    'Calculator',
    'Калькулятор',
    'Калькулятор',
    'calc',
  );
  win('notepad', Icons.description_outlined, 'Notepad', 'Блокнот', 'Блокнот');
  win(
    'windowLeft',
    Icons.align_horizontal_left,
    'Move window left',
    'Окно слева',
    'Вікно ліворуч',
  );
  win(
    'windowRight',
    Icons.align_horizontal_right,
    'Move window right',
    'Окно справа',
    'Вікно праворуч',
  );
  win(
    'windowCenter',
    Icons.filter_center_focus,
    'Center window',
    'Окно по центру',
    'Вікно по центру',
  );
  win(
    'windowMaximize',
    Icons.open_in_full,
    'Maximize window',
    'Развернуть окно',
    'Розгорнути вікно',
  );
  win(
    'windowRestore',
    Icons.close_fullscreen,
    'Restore window',
    'Восстановить окно',
    'Відновити вікно',
  );
  win(
    'windowMinimize',
    Icons.minimize,
    'Minimize window',
    'Свернуть окно',
    'Згорнути вікно',
  );
  win(
    'desktopNew',
    Icons.add_to_queue,
    'New desktop',
    'Новый рабочий стол',
    'Новий робочий стіл',
  );
  win(
    'desktopLeft',
    Icons.arrow_back,
    'Previous desktop',
    'Предыдущий рабочий стол',
    'Попередній робочий стіл',
  );
  win(
    'desktopRight',
    Icons.arrow_forward,
    'Next desktop',
    'Следующий рабочий стол',
    'Наступний робочий стіл',
  );
  win(
    'taskView',
    Icons.view_carousel_outlined,
    'Task view',
    'Представление задач',
    'Перегляд завдань',
  );
  add(
    'connections',
    Icons.hub_outlined,
    'Connected services',
    'Сервисы',
    'Сервіси',
    'integrations accounts интеграции інтеграції',
  );
  for (final service in ConnectionService.values) {
    final keywords = switch (service) {
      ConnectionService.gmail => 'mail inbox email письма почта пошта листи',
      ConnectionService.drive => 'files облако диск хмара',
      ConnectionService.calendar => 'schedule events календарь календар',
      ConnectionService.telegram =>
        'messages чат сообщения повідомлення телеграм',
      ConnectionService.notion => 'notebook pages заметки нотатки ноушен',
      ConnectionService.chatgpt => 'openai чатгпт',
      _ => 'dot cloud дот дотс',
    };
    if ({
      ConnectionService.gmail,
      ConnectionService.drive,
      ConnectionService.calendar,
    }.contains(service)) {
      add(
        service.id,
        service.icon,
        'Search ${service.title}',
        'Поиск в ${service.title}',
        'Пошук у ${service.title}',
        keywords,
      );
      continue;
    }
    add(
      service.id,
      service.icon,
      'Open ${service.title}',
      'Открыть ${service.title}',
      'Відкрити ${service.title}',
      keywords,
    );
  }
  add(
    'power:off',
    Icons.power_settings_new,
    'Shut down',
    'Выключить компьютер',
    'Вимкнути комп’ютер',
    'shutdown shutdawn power off выключить ноут вимкнути ноутбук',
  );
  add(
    'power:restart',
    Icons.restart_alt,
    'Restart',
    'Перезагрузить',
    'Перезавантажити',
    'reboot перезагрузка',
  );
  add(
    'power:lock',
    Icons.lock_outline,
    'Lock',
    'Заблокировать',
    'Заблокувати',
    'lock screen блокировка',
  );
  add(
    'power:logout',
    Icons.logout,
    'Sign out of Windows',
    'Выйти из Windows',
    'Вийти з Windows',
    'logout logoff выход',
  );
  add(
    'power:sleep',
    Icons.bedtime_outlined,
    'Sleep',
    'Сон',
    'Сон',
    'спящий режим',
  );
  add(
    'power:hibernate',
    Icons.battery_saver_outlined,
    'Hibernate',
    'Гибернация',
    'Гібернація',
  );
  add(
    'power:cancel',
    Icons.timer_off_outlined,
    'Cancel shutdown',
    'Отменить выключение',
    'Скасувати вимкнення',
    'cancel timer отмена таймера',
  );
  entries.add(powerTimer(30));
  return entries;
}

LauncherEntry powerTimer(int m) => LauncherEntry(
  'power:timer:$m',
  tr('Выключить через $m мин', 'Shut down in $m min', 'Вимкнути через $m хв'),
  Icons.timer_outlined,
  CommandGroup.island,
  'shutdown timer таймер вимкнення',
);

int? shutdownMinutes(String query) {
  final match = RegExp(
    r'^(?:shut ?down|shutdawn|power off|выключить(?: ноут)?|вимкнути(?: ноутбук)?)\s+(?:(?:in|через)\s+)?([1-9]\d{0,3})\s*(m|min|minutes?|мин(?:ут[уы]?)?|хв(?:илин)?|h|ч|год)?$',
  ).firstMatch(query.trim().toLowerCase());
  if (match == null) return null;
  final minutes =
      int.parse(match[1]!) * ({'h', 'ч', 'год'}.contains(match[2]) ? 60 : 1);
  return minutes <= 1440 ? minutes : null;
}

List<LauncherEntry> rankCommands(
  List<LauncherEntry> entries,
  String input,
  List<String> recent,
) {
  final query = input.trim().toLowerCase();
  final minutes = shutdownMinutes(query);
  if (minutes != null && entries.any((e) => e.id == 'power:off'))
    return [powerTimer(minutes)];
  if (query.isEmpty && recent.isEmpty) return List.of(entries);
  final weights = <String, int>{
    for (int i = recent.length - 1; i >= 0; i--) recent[i]: 20 - i,
  };
  if (query.isEmpty && recent.length <= 20) {
    final first = List<List<LauncherEntry>?>.filled(recent.length, null);
    final rest = <LauncherEntry>[];
    for (final entry in entries) {
      final weight = weights[entry.id];
      if (weight == null) {
        rest.add(entry);
      } else {
        (first[20 - weight] ??= []).add(entry);
      }
    }
    return [for (final bucket in first) ...?bucket, ...rest];
  }
  return _rank(entries, query, weights, true);
}

final _wordBreak = RegExp(r'\s+');

List<LauncherEntry> _rank(
  List<LauncherEntry> entries,
  String query,
  Map<String, int> weights,
  bool retry,
) {
  final words = query.split(_wordBreak);
  final single = words.length == 1;
  final settingsQuery = const {
    'настройки',
    'параметры',
    'налаштування',
    'параметри',
    'settings',
    'windows settings',
    'настройки windows',
  }.contains(query);
  final shutdownQuery = const {
    'shutdown',
    'shut down',
    'shutdawn',
    'power off',
    'выключить',
    'вимкнути',
    'выключить ноут',
  }.contains(query);

  // Keep catalog order within each score. Sort only the distinct scores,
  // even when a single letter matches thousands of installed applications.
  final matches = <int, List<LauncherEntry>>{};
  for (final e in entries) {
    int score = 0;
    if (query.isNotEmpty) {
      final offset = e.name.indexOf(query);
      if (offset == 0) {
        score = e.name.length == query.length ? 120 : 95;
      } else if (offset > 0) {
        score = 70;
      } else {
        if (single && e._terms == null) continue;
        var found = true;
        for (final word in words) {
          if (!e.terms.contains(word)) {
            found = false;
            break;
          }
        }
        if (!found) continue;
        score = 45;
      }
    }
    if (settingsQuery && e.id == 'settings') score = 170;
    if (shutdownQuery && e.id == 'power:off') score = 150;
    if (weights.isNotEmpty) score += weights[e.id] ?? 0;
    (matches[score] ??= []).add(e);
  }
  // Retry a missed search on the same physical keys without changing the
  // keyboard layout, typed text or priority of genuine matches.
  if (retry && matches.isEmpty && query.length >= 2) {
    const en = "qwertyuiop[]asdfghjkl;'zxcvbnm,.";
    const ru = 'йцукенгшщзхъфывапролджэячсмитьбю';
    const uk = 'йцукенгшщзхїфівапролджєячсмитьбю';
    String convert(String from, String to) => query.split('').map((ch) {
      final i = from.indexOf(ch);
      return i < 0 ? ch : to[i];
    }).join();
    final candidates = {
      convert(ru, en),
      convert(uk, en),
      convert(en, ru),
      convert(en, uk),
    }..remove(query);
    for (final candidate in candidates) {
      final found = _rank(entries, candidate, weights, false);
      if (found.isNotEmpty) return found;
    }
  }
  if (matches.length == 1) return matches.values.first;
  final scores = matches.keys.toList()..sort((a, b) => b.compareTo(a));
  return [for (final score in scores) ...matches[score]!];
}

class LauncherController extends ChangeNotifier {
  static MethodChannel channel = const MethodChannel('island/launcher');
  List<LauncherEntry> apps = const [];
  final recent = <String>[];
  final _icons = <String, Future<Uint8List?>>{};
  bool hotkey = false,
      voiceAction = false,
      win = false,
      copilot = false,
      loading = false,
      unavailable = false,
      _closed = false;
  int _revision = 0;
  DateTime? _loaded;
  void start(
    IslandPreferences p,
    VoidCallback onOpen, {
    ValueChanged<String>? onVoiceAction,
    VoidCallback? onIsland,
  }) {
    channel.setMethodCallHandler((call) async {
      if (_closed) return;
      if (call.method == 'open') onOpen();
      if (call.method == 'island') onIsland?.call();
      if (call.method == 'voiceAction' && call.arguments is String)
        onVoiceAction?.call(call.arguments as String);
    });
    unawaited(configure(p));
    if (p.copilotApp.isNotEmpty) unawaited(refresh());
  }

  Future<void> configure(IslandPreferences p) async {
    final revision = ++_revision;
    List<bool>? result;
    try {
      result = await channel.invokeListMethod<bool>('configure', [
        p.launcherWin,
        p.copilotApp,
        p.islandHotkey,
      ]);
    } on Exception {
      result = null;
    }
    if (_closed || revision != _revision) return;
    hotkey = result?.elementAtOrNull(0) ?? false;
    win = result?.elementAtOrNull(1) ?? false;
    copilot = result?.elementAtOrNull(2) ?? false;
    voiceAction = result?.elementAtOrNull(3) ?? false;
    notifyListeners();
  }

  Future<void> refresh({bool force = false}) async {
    if (loading ||
        _closed ||
        (!force &&
            _loaded != null &&
            DateTime.now().difference(_loaded!) < const Duration(minutes: 5)))
      return;
    loading = true;
    try {
      final rows = await channel.invokeListMethod<Object?>('apps', force);
      if (_closed) return;
      apps = [
        for (final row in rows ?? const [])
          if (row case {'id': String id, 'name': String name})
            LauncherEntry(id, name, Icons.apps_rounded, CommandGroup.app),
      ];
      _icons.clear();
      _loaded = DateTime.now();
      unavailable = apps.isEmpty;
    } on Exception {
      unavailable = true;
    } finally {
      loading = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<Uint8List?> icon(String id) {
    if (_icons.length >= 96 && !_icons.containsKey(id))
      _icons.remove(_icons.keys.first);
    return _icons.putIfAbsent(id, () async {
      try {
        return await channel.invokeMethod<Uint8List>('icon', id);
      } on Exception {
        return null;
      }
    });
  }

  Future<bool> launch(String id) async {
    try {
      return await channel.invokeMethod<bool>('launch', id) ?? false;
    } on Exception {
      return false;
    }
  }

  void remember(String id) {
    recent.remove(id);
    recent.insert(0, id);
    if (recent.length > 12) recent.removeLast();
  }

  @override
  void dispose() {
    _closed = true;
    channel.setMethodCallHandler(null);
    super.dispose();
  }
}

class LauncherPanel extends StatefulWidget {
  const LauncherPanel({
    super.key,
    required this.controller,
    required this.colors,
    required this.agent,
    required this.hasTask,
    required this.onPick,
    required this.onClose,
    this.pickApp = false,
  });
  final LauncherController controller;
  final IslandColors colors;
  final String agent;
  final bool hasTask, pickApp;
  final Future<bool> Function(LauncherEntry) onPick;
  final VoidCallback onClose;
  @override
  State<LauncherPanel> createState() => _LauncherPanelState();
}

class _LauncherPanelState extends State<LauncherPanel> {
  final field = TextEditingController();
  final input = FocusNode();
  final scroll = ScrollController();
  late List<LauncherEntry> items;
  int selected = 0;
  bool failed = false, pending = false;
  LauncherController get host => widget.controller;
  IslandColors get c => widget.colors;
  @override
  void initState() {
    super.initState();
    host.addListener(changed);
    unawaited(host.refresh());
    update();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) input.requestFocus();
    });
  }

  void update() {
    items = rankCommands(
      [
        if (!widget.pickApp) ...commands(widget.agent, widget.hasTask),
        ...host.apps,
      ],
      field.text,
      widget.pickApp ? const [] : host.recent,
    );
    selected = 0;
    failed = false;
  }

  @override
  void didUpdateWidget(LauncherPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hasTask != widget.hasTask || oldWidget.agent != widget.agent)
      changed();
  }

  void changed() {
    final id = items.elementAtOrNull(selected)?.id;
    setState(() {
      update();
      if (id != null && scroll.hasClients && scroll.offset > 0) {
        final found = items.indexWhere((e) => e.id == id);
        if (found >= 0) selected = found;
      }
    });
  }

  void query(String _) {
    setState(update);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void move(int delta) {
    if (items.isEmpty) return;
    setState(() => selected = (selected + delta) % items.length);
    if (!scroll.hasClients) return;
    final pos = scroll.position;
    final offset = (selected * 52.0 + 52 - pos.viewportDimension).clamp(
      0.0,
      selected * 52.0,
    );
    scroll.jumpTo(
      pos.pixels.clamp(offset, selected * 52.0).clamp(0.0, pos.maxScrollExtent),
    );
  }

  Future<void> run(int i) async {
    if (pending || i < 0 || i >= items.length) return;
    final item = items[i];
    setState(() {
      pending = true;
      selected = i;
      failed = false;
    });
    final ok = await widget.onPick(item);
    if (!mounted) return;
    setState(() {
      pending = false;
      failed = !ok;
    });
    if (!ok) input.requestFocus();
  }

  @override
  void dispose() {
    host.removeListener(changed);
    field.dispose();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  Widget glyph(LauncherEntry e, bool active) {
    final fallback = Icon(e.icon, size: 20, color: active ? c.accent : c.muted);
    return SizedBox.square(
      dimension: 27,
      child: e.group != CommandGroup.app
          ? fallback
          : FutureBuilder<Uint8List?>(
              key: ValueKey(e.id),
              future: host.icon(e.id),
              builder: (_, s) => s.data == null
                  ? fallback
                  : Image.memory(
                      s.data!,
                      width: 26,
                      height: 26,
                      errorBuilder: (_, _, _) => fallback,
                    ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hint = widget.pickApp
        ? tr(
            'Выберите приложение для Copilot',
            'Choose an app for Copilot',
            'Виберіть програму для Copilot',
          )
        : tr(
            'Найти приложение или команду',
            'Search apps and commands',
            'Пошук програм і команд',
          );
    final divider = Divider(height: 1, color: c.muted.withValues(alpha: .16));
    return Material(
      color: c.background,
      textStyle: TextStyle(fontFamily: 'Segoe UI', color: c.text, fontSize: 14),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 10, 12, 10),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 25, color: c.accent),
                const SizedBox(width: 14),
                Expanded(
                  child: Focus(
                    onKeyEvent: (_, e) {
                      if (e is KeyUpEvent) return KeyEventResult.ignored;
                      if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
                        move(1);
                        return KeyEventResult.handled;
                      }
                      if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
                        move(-1);
                        return KeyEventResult.handled;
                      }
                      if (e.logicalKey == LogicalKeyboardKey.escape) {
                        widget.onClose();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: TextField(
                      controller: field,
                      focusNode: input,
                      autofocus: true,
                      onChanged: query,
                      onSubmitted: (_) => run(selected),
                      onEditingComplete: () {},
                      style: TextStyle(fontSize: 18, color: c.text),
                      cursorColor: c.accent,
                      decoration: InputDecoration(
                        hintText: hint,
                        hintStyle: TextStyle(
                          color: c.muted,
                          fontWeight: FontWeight.w400,
                        ),
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                ),
                if (field.text.isNotEmpty)
                  IconButton(
                    onPressed: () {
                      field.clear();
                      query('');
                      input.requestFocus();
                    },
                    tooltip: tr('Очистить', 'Clear', 'Очистити'),
                    icon: Icon(Icons.close_rounded, size: 18, color: c.muted),
                  ),
                TextButton(
                  onPressed: widget.onClose,
                  child: Text(
                    'Esc',
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          divider,
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      host.loading
                          ? tr(
                              'Загрузка приложений…',
                              'Loading apps…',
                              'Завантаження програм…',
                            )
                          : tr('Совпадений нет', 'No matches', 'Збігів немає'),
                      style: TextStyle(color: c.muted),
                    ),
                  )
                : ListView.builder(
                    controller: scroll,
                    itemExtent: 52,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final e = items[i];
                      final active = i == selected;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Material(
                          borderRadius: BorderRadius.circular(12),
                          color: active
                              ? Color.alphaBlend(
                                  c.accent.withValues(alpha: .1),
                                  c.panel,
                                )
                              : Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => run(i),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              child: Row(
                                children: [
                                  glyph(e, active),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Text(
                                      e.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: c.text,
                                        fontSize: 15,
                                        fontWeight: active
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    e.label,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: active ? c.accent : c.muted,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  SizedBox(
                                    width: 18,
                                    child: active
                                        ? Icon(
                                            Icons
                                                .subdirectory_arrow_left_rounded,
                                            size: 17,
                                            color: c.accent,
                                          )
                                        : null,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          divider,
          SizedBox(
            height: 46,
            child: Padding(
              padding: const EdgeInsets.only(left: 22, right: 8),
              child: Row(
                children: [
                  Icon(Icons.keyboard_rounded, size: 16, color: c.accent),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      failed
                          ? tr(
                              'Не удалось открыть',
                              'Could not open',
                              'Не вдалося відкрити',
                            )
                          : host.unavailable
                          ? tr(
                              'Список программ недоступен',
                              'App list unavailable',
                              'Список програм недоступний',
                            )
                          : widget.pickApp
                          ? 'Copilot'
                          : 'OMS Launcher',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: failed ? c.accent : c.muted,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  Flexible(
                    flex: 2,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '↑ ↓    ' +
                            tr('Выбор', 'Navigate', 'Вибір') +
                            '       Enter    ' +
                            (widget.pickApp
                                ? tr('Назначить', 'Assign', 'Призначити')
                                : tr('Открыть', 'Open', 'Відкрити')),
                        style: TextStyle(color: c.muted, fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: tr(
                      'Обновить приложения',
                      'Refresh apps',
                      'Оновити програми',
                    ),
                    icon: Icon(Icons.refresh_rounded, color: c.muted, size: 18),
                    onPressed: () {
                      unawaited(host.refresh(force: true));
                      input.requestFocus();
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
