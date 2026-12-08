import 'window_switcher.dart';
import 'command_studio.dart';
import 'ai_actions.dart';
import 'telegram_panel.dart';
import 'ai_panel.dart';
import 'context_actions.dart';
import 'google_search.dart';
import 'google_api.dart';

import 'dart:async';

import 'phone_status.dart';
import 'focus_timer.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'launcher.dart';
import 'palette_process.dart';
import 'launcher_math.dart';
import 'launcher_custom.dart';
import 'launcher_home_editor.dart';
import 'launcher_layout.dart';
import 'launcher_tray.dart';
import 'system_events.dart';
import 'codex_thread.dart';
import 'preferences.dart';
import 'oms_theme.dart';
import 'l10n.dart';

const _window = MethodChannel('oms/palette');
MethodChannel get _api => LauncherController.channel;

void startPalette() {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache
    ..maximumSizeBytes = 6 * 1024 * 1024
    ..maximumSize = 128;
  runApp(const _Host());
}

class _Host extends StatefulWidget {
  const _Host();
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  final controller = LauncherController();
  final custom = LauncherCustom();
  final calculator = CalculatorService();
  // Keep this object stable when the warm process hides or presents a window.
  late final theme = const OmsTheme(IslandColors()).build();
  ThemeData? presentTheme;
  Map<String, int>? previousColors;
  // Only replace the ephemeral search page. Keep the navigator, theme and
  // locale delegates intact, but discard the query on every dismissal.
  final page = ValueNotifier<Widget?>(null);
  int version = 0;
  @override
  void initState() {
    super.initState();
    _window.setMethodCallHandler((call) async {
      if (call.method == 'activate') {
        await _api.invokeMethod<bool>('activate');
        return;
      }
      final token = ++version;
      if (call.method == 'dismiss') {
        unawaited(_api.invokeMethod<Object?>('dismissed', controller.recent));
        unawaited(_api.invokeMethod<Object?>('files', ''));
        page.value = null;
        return;
      }
      if (call.method != 'present') return;
      final args = call.arguments as List;
      unawaited(_api.invokeMethod<Object?>('presented'));
      if (args.length > 4 && controller.recent.isEmpty)
        controller.recent.addAll((args.last as List).cast<String>());
      final language = args[0] as String;
      if (uiLanguage != language) setState(() => uiLanguage = language);
      final colors =
          IslandColors.fromJson(Map<String, dynamic>.from(args[3] as Map)) ??
          const IslandColors();
      final serialized = colors.toJson();
      if (previousColors == null ||
          serialized.entries.any((e) => previousColors![e.key] != e.value)) {
        previousColors = serialized;
        presentTheme = OmsTheme(colors).build();
      }
      unawaited(custom.load());
      final options = args.length > 14 && args[13] is Map
          ? args[13] as Map
          : const {};
      page.value = Theme(
        data: presentTheme ?? theme,
        child: PaletteScreen(
          key: ValueKey(token),
          attached: args.length > 8 && args[7] == true,
          edgeSize: options['edgeSize'] as int? ?? 0,
          initialTray: options['tray'] == true,
          controller: controller,
          custom: custom,
          calculator: calculator,
          colors: colors,
          agent: args[1],
          favorites: args.length > 6
              ? (args[5] as List).cast<String>()
              : const [],
          phoneCard: args.length > 6 && args[6] == true,
          focusDeadline: args.length > 10 ? args[8] as int? : null,
          focusStatus: args.length > 10 ? args[9] as String : '',
          layout: LauncherLayout.read(args.length > 11 ? args[10] : null),
          voiceSelection: args.length > 13 ? args[12] as String? : null,
          hasTask: args[2],
          close: () => _window.invokeMethod<void>('hide'),
        ),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && token == version) _window.invokeMethod<void>('painted');
      });
    });
    connectPalette(_window);
    OmsAi.remote = LauncherController.channel;
    // Populate the catalogue while the optional warm host is still hidden.
    unawaited(controller.refresh());
  }

  @override
  void dispose() {
    _window.setMethodCallHandler(null);
    page.dispose();
    controller.dispose();
    custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: Locale(uiLanguage),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const [Locale('en'), Locale('uk'), Locale('ru')],
    theme: theme,
    home: ValueListenableBuilder<Widget?>(
      valueListenable: page,
      builder: (_, child, _) => child ?? const SizedBox.shrink(),
    ),
  );
}

class PaletteScreen extends StatefulWidget {
  const PaletteScreen({
    super.key,
    this.attached = false,
    this.edgeSize = 0,
    this.initialTray = false,
    required this.controller,
    required this.custom,
    required this.calculator,
    required this.agent,
    required this.hasTask,
    this.favorites = const [],
    this.layout = const LauncherLayout(),
    this.phoneCard = false,
    this.phoneReader = readLinkedPhones,
    this.focusDeadline,
    this.focusStatus = '',
    this.voiceSelection,
    required this.colors,
    required this.close,
  });
  final bool attached;
  final int edgeSize;
  final bool initialTray;
  final String? voiceSelection;
  final LauncherController controller;
  final LauncherCustom custom;
  final CalculatorService calculator;
  final String agent;
  final bool hasTask, phoneCard;
  final Future<List<LinkedPhone>> Function() phoneReader;
  final int? focusDeadline;
  final String focusStatus;
  final List<String> favorites;
  final LauncherLayout layout;
  final IslandColors colors;
  final Future<void> Function() close;
  @override
  State<PaletteScreen> createState() => _PaletteState();
}

class _PaletteState extends State<PaletteScreen> {
  final input = FocusNode();
  final text = TextEditingController();
  final scroll = ScrollController();
  final detail = <String, String>{};
  final files = <LauncherEntry>[], personal = <LauncherEntry>[];
  final revealOnly = <String>{};
  late List<LauncherEntry> items;
  late LauncherLayout layout = widget.layout;
  final homeHeadings = <int, LauncherSection>{};
  static const headingHeight = 26.0;
  double topOf(int index) =>
      rowHeight * index +
      headingHeight * homeHeadings.keys.where((i) => i < index).length;
  double rowExtent(int index) =>
      rowHeight + (homeHeadings.containsKey(index) ? headingHeight : 0);
  bool get home => q.isEmpty && !fileMode && filter == 'all';
  bool homeEditor = false, savingPins = false;
  late bool tray = widget.initialTray;
  late final host = widget.controller;
  late final custom = widget.custom;
  late final math = widget.calculator;
  late final builtins = commands(widget.agent, widget.hasTask);
  Timer? delay, progressDelay;
  bool showProgress = false, filesOnly = false;
  late bool attached = widget.attached;
  bool get compact => attached && widget.edgeSize == 0;
  double get rowHeight => compact ? 37 : 44;
  final activeAction = GlobalKey();
  bool listening = false, returnToEdge = false;
  String get focusStatus {
    final until = widget.focusDeadline;
    if (until == null) return widget.focusStatus;
    final remaining = ((until - DateTime.now().millisecondsSinceEpoch) / 1000)
        .ceil();
    return remaining <= 0
        ? tr('Готово', 'Done', 'Готово')
        : clockLabel(remaining ~/ 60, remaining % 60);
  }

  Timer? focusTick;
  void changeMode(bool value) {
    if (!mounted || value == attached) return;
    setState(() {
      attached = value;
      if (compact) preview = false;
    });
    unawaited(_window.invokeMethod<void>('attach', value));
    focus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final top = topOf(selected);
      scroll.jumpTo(
        scroll.offset
            .clamp(
              (top +
                      rowExtent(selected) +
                      4 -
                      scroll.position.viewportDimension)
                  .clamp(0.0, top),
              top,
            )
            .clamp(0.0, scroll.position.maxScrollExtent),
      );
    });
  }

  Future<void> goToIsland() async {
    await widget.close();
    await _api.invokeMethod<bool>('openIsland');
  }

  Future<void> dictate() async {
    if (listening) {
      await _api.invokeMethod('stopQuery');
      return;
    }
    setState(() => listening = true);
    try {
      final phrase = await _api.invokeMethod<String>('voiceQuery');
      if (!mounted) return;
      if (phrase != null && phrase.trim().isNotEmpty) {
        restore(phrase.trim(), 'all');
      } else if (phrase == null) {
        setState(() => failed = true);
      }
    } on Exception {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) {
        setState(() => listening = false);
        focus();
      }
    }
  }

  int? activeFiles;
  bool navigating = false;
  static final prefix = RegExp(
    r'^(file|files|файл|файлы|файли)\s+',
    caseSensitive: false,
  );
  int selected = 0, action = 0, generation = 0;
  bool menu = false,
      managing = false,
      pending = false,
      busy = false,
      failed = false;
  String filter = 'all';
  bool tg = false, switcher = false;
  String bluetooth = '';
  bool phoneLoaded = false;
  List<LinkedPhone> phones = [];
  String get phone => phones.isNotEmpty
      ? phones.first.name
      : bluetooth.isNotEmpty
      ? bluetooth
      : tr('Телефон', 'Phone', 'Телефон');
  String get phoneDetail => !phoneLoaded
      ? '…'
      : bluetooth.isNotEmpty &&
            (phones.isEmpty || bluetooth.toLowerCase() == phone.toLowerCase())
      ? tr('Bluetooth подключён', 'Bluetooth connected', 'Bluetooth підключено')
      : phones.isNotEmpty
      ? lastContact(phones.first.seen)
      : tr(
          'Нет данных · Phone Link',
          'No data · Phone Link',
          'Немає даних · Phone Link',
        );
  String get phoneHint => [
    'Phone Link',
    if (bluetooth.isNotEmpty) 'Bluetooth · $bluetooth',
    for (final item in phones) '${item.name} · ${lastContact(item.seen)}',
    if (phones.isEmpty && bluetooth.isEmpty) phoneDetail,
  ].join('\n');
  late final favorites = [...widget.favorites];
  Future<void> loadPhone() async {
    if (!widget.phoneCard) return;
    final linked = await widget.phoneReader();
    String bt = '';
    try {
      bt = await _api.invokeMethod<String>('phoneStatus') ?? '';
    } on Exception {
      /* The last contact remains useful without a radio. */
    }
    if (mounted)
      setState(() {
        phones = linked;
        bluetooth = bt;
        phoneLoaded = true;
      });
  }

  bool canPin(LauncherEntry e) =>
      !file(e) &&
      !private(e) &&
      e.id != 'calc' &&
      !e.id.startsWith('power:') &&
      e.id != 'asideSearch';
  Future<void> pin(LauncherEntry e) async {
    if (!canPin(e) || savingPins) return;
    final next = [...favorites];
    if (!next.remove(e.id)) {
      if (next.length >= 24) {
        setState(() => failed = true);
        return;
      }
      next.insert(0, e.id);
    }
    await savePins(next);
  }

  Future<void> reorderPin(String from, String target) async {
    if (savingPins || from == target) return;
    final fromIndex = favorites.indexOf(from);
    final toIndex = favorites.indexOf(target);
    if (fromIndex < 0 || toIndex < 0) return;
    final next = [...favorites]..removeAt(fromIndex);
    next.insert(toIndex, from);
    await savePins(next, keep: from);
    if (mounted) revealSelection();
  }

  Future<void> savePins(List<String> next, {String? keep}) async {
    setState(() => savingPins = true);
    try {
      if (await _api.invokeMethod<bool>('favorites', next) != true)
        throw StateError('save');
      if (!mounted) return;
      setState(() {
        favorites
          ..clear()
          ..addAll(next);
        menu = false;
        navigating = false;
        selected = 0;
        updateItems();
        if (keep != null) {
          final index = items.indexWhere((e) => e.id == keep);
          if (index >= 0) selected = index;
        }
      });
      focus();
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => savingPins = false);
    }
  }

  Future<bool> saveHome(LauncherLayout next) async {
    try {
      if (await _api.invokeMethod<bool>('launcherLayout', next.toJson()) !=
              true ||
          !mounted)
        return false;
      setState(() {
        layout = next;
        updateItems();
      });
      return true;
    } on Exception {
      return false;
    }
  }

  String recipeId = '';
  List<LauncherEntry> recipes = [];
  Future<void> reloadRecipes() async {
    try {
      final prefs = SearchPrefs(custom.directory);
      await prefs.read();
      if (!mounted) return;
      recipes = [
        for (final r in Recipe.read(prefs.data))
          LauncherEntry(
            'recipe:${r.id}',
            r.name,
            Icons.auto_awesome_outlined,
            CommandGroup.island,
            'AI',
          ),
      ];
      updated();
    } catch (_) {
      /* Built-in actions remain available if local preferences are unavailable. */
    }
  }

  void studio([String id = '', String? value]) {
    recipeId = id;
    openPanel('studio', value);
  }

  GooglePart? google;
  bool preview = false;
  String? panel, source;
  bool startContextMic = false;
  void openPanel(String kind, [String? value]) => setState(() {
    menu = false;
    panel = kind;
    source = value;
  });
  void restore(String value, String mode) {
    panel = null;
    source = null;
    filter = mode == 'files' ? 'all' : mode;
    filesOnly = mode == 'files';
    text.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    query(value);
    focus();
  }

  String get q => text.text.trim();
  String get fileQuery => q.replaceFirst(prefix, '');
  bool get fileMode => filesOnly || fileQuery != q;
  void scope(bool onlyFiles) {
    if (fileMode == onlyFiles && filter == 'all') {
      focus();
      return;
    }
    if (!onlyFiles && fileQuery != q) {
      final stripped = fileQuery;
      text.value = TextEditingValue(
        text: stripped,
        selection: TextSelection.collapsed(offset: stripped.length),
      );
    }
    filter = 'all';
    filesOnly = onlyFiles;
    query(q);
    focus();
  }

  IslandColors get c => widget.colors;
  LauncherEntry? get current => items.elementAtOrNull(selected);
  @override
  void initState() {
    super.initState();
    if (widget.voiceSelection != null) {
      panel = 'context';
      source = widget.voiceSelection;
      startContextMic = widget.voiceSelection!.trim().isNotEmpty;
    }
    items = [];
    if (widget.focusDeadline != null) {
      focusTick = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (DateTime.now().millisecondsSinceEpoch >= widget.focusDeadline!)
          timer.cancel();
        if (mounted) setState(() {});
      });
    }
    unawaited(reloadRecipes());
    if (widget.phoneCard)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(loadPhone());
      });
    host.addListener(updated);
    custom.addListener(updated);
    unawaited(host.refresh());
    updateItems();
    focus();
  }

  void focus() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && !tg && !managing && panel == null && google == null)
      input.requestFocus();
  });
  @override
  void dispose() {
    delay?.cancel();
    progressDelay?.cancel();
    host.removeListener(updated);
    custom.removeListener(updated);
    focusTick?.cancel();
    text.dispose();
    scroll.dispose();
    input.dispose();
    super.dispose();
  }

  List<LauncherEntry>? _catalog, _ranking;
  void updated() {
    _catalog = _ranking = null;
    if (!mounted) return;
    personal.removeWhere(
      (e) => e.id.startsWith('clip:') ? !custom.clipboard : !custom.notes,
    );
    setState(updateItems);
  }

  bool private(LauncherEntry e) =>
      e.id.startsWith('note:') || e.id.startsWith('clip:');
  bool file(LauncherEntry e) => e.id.startsWith('file:');
  bool copyable(LauncherEntry e) => private(e) || e.id == 'calc';
  void updateItems() {
    final old = (navigating || menu) ? current?.id : null;
    final result = fileMode ? null : math.evaluate(q);
    if (result != null)
      detail['calc'] = math.ratesDate == null
          ? q
          : '${math.ratesSource} · ${math.ratesDate}';
    final ranked = fileMode
        ? <LauncherEntry>[]
        : _ranking ??= rankCommands(
            _catalog ??= [
              ...custom.entries,
              ...builtins,
              LauncherEntry(
                'aiActions',
                'AI Actions',
                Icons.auto_awesome_outlined,
                CommandGroup.island,
                'ai actions chatgpt gpt ии действия с текстом перевод спросить ші дії переклад',
              ),
              LauncherEntry(
                'contextActions',
                tr(
                  'Команда над текстом',
                  'Context action',
                  'Команда над текстом',
                ),
                Icons.record_voice_over_outlined,
                CommandGroup.island,
                'voice selection aside history диктовка выделение голос виділення',
              ),
              ...recipes,
              LauncherEntry(
                'studio',
                tr(
                  'Конструктор ИИ-команд',
                  'AI command builder',
                  'Конструктор ШІ-команд',
                ),
                Icons.tune_rounded,
                CommandGroup.island,
                'AI commands recipes команды команди',
              ),
              ...host.apps,
            ],
            q,
            host.recent,
          );
    homeHeadings.clear();
    if (home) {
      final byId = {for (final e in ranked) e.id: e};
      final reservePins = !layout.hidden.contains(LauncherSection.pinned);
      final used = <String>{};
      items = [];
      for (final section in layout.order) {
        if (layout.hidden.contains(section)) continue;
        final candidates = switch (section) {
          LauncherSection.pinned => favorites.map((id) => byId[id]).nonNulls,
          LauncherSection.recent =>
            host.recent.map((id) => byId[id]).nonNulls.take(12),
          LauncherSection.quick =>
            ranked.where((e) => e.group != CommandGroup.app).take(16),
          LauncherSection.apps => host.apps,
        };
        final rows = candidates
            .where(
              (e) =>
                  (!reservePins ||
                      section == LauncherSection.pinned ||
                      !favorites.contains(e.id)) &&
                  used.add(e.id),
            )
            .toList();
        if (rows.isEmpty) continue;
        homeHeadings[items.length] = section;
        items.addAll(rows);
      }
    } else {
      items = [
        if (result != null)
          LauncherEntry(
            'calc',
            result,
            Icons.calculate_outlined,
            CommandGroup.island,
          ),
        ...ranked.take(5),
        ...personal,
        ...files,
        ...ranked.skip(5),
      ];
    }
    if (!fileMode && filter != 'all')
      items.removeWhere(
        (e) => switch (filter) {
          'note' || 'clip' => !e.id.startsWith('$filter:'),
          'app' => e.group != CommandGroup.app,
          'commands' => file(e) || private(e) || e.group == CommandGroup.app,
          _ => false,
        },
      );
    final keep = items.indexWhere((e) => e.id == old);
    if (keep < 0) menu = false;
    selected = keep < 0 ? 0 : keep;
  }

  void query(String _) {
    _ranking = null;
    final token = ++generation;
    delay?.cancel();
    progressDelay?.cancel();
    showProgress = false;
    navigating = false;
    if (activeFiles != null) {
      activeFiles = null;
      unawaited(
        _api.invokeMethod<Object?>('files', '').catchError((Object _) => null),
      );
    }
    menu = false;
    failed = false;
    selected = 0;
    files.clear();
    personal.clear();
    detail.clear();
    revealOnly.clear();
    items = [];
    setState(updateItems);
    final rates = !fileMode && math.needsRates(q);
    final lookup =
        fileQuery.length >= 2 &&
        fileQuery.length <= 120 &&
        (fileMode || (!rates && current?.id != 'calc'));
    busy = lookup || rates;
    if (scroll.hasClients) scroll.jumpTo(0);
    if (!busy) return;
    progressDelay = Timer(const Duration(milliseconds: 270), () {
      if (mounted && token == generation && busy)
        setState(() => showProgress = true);
    });
    delay = Timer(
      Duration(
        milliseconds: rates
            ? 230
            : fileMode
            ? 75
            : 140,
      ),
      () async {
        try {
          if (rates) {
            await math.ensureRates();
          } else {
            activeFiles = token;
            await Future.wait([
              request('files', fileQuery, token),
              if (!fileMode && (custom.notes || custom.clipboard))
                request('private', q, token),
            ]);
          }
        } finally {
          if (mounted && token == generation)
            setState(() {
              progressDelay?.cancel();
              busy = false;
              if (rates) updateItems();
            });
        }
      },
    );
  }

  Future<void> request(String method, String value, int token) async {
    try {
      final rows = await _api.invokeListMethod<dynamic>(method, value);
      if (!mounted || generation != token || rows == null) return;
      for (final row in rows) {
        if (row is Map) {
          final id = row['id'] as String;
          files.add(
            LauncherEntry(
              id,
              row['name'],
              row['folder'] == true
                  ? Icons.folder_rounded
                  : Icons.insert_drive_file_outlined,
              CommandGroup.windows,
            ),
          );
          detail[id] = row['path'];
          if (row['openable'] == false) revealOnly.add(id);
        } else if (row is List) {
          if ((row[0] as String).startsWith('clip:')
              ? !custom.clipboard
              : !custom.notes)
            continue;
          personal.add(
            LauncherEntry(
              row[0],
              row[1],
              row[0].startsWith('note:')
                  ? Icons.edit_note
                  : Icons.content_paste,
              CommandGroup.island,
            ),
          );
          detail[row[0]] = row[2];
        }
      }
      setState(updateItems);
    } on Exception {
      if (mounted && token == generation) setState(() => failed = true);
    } finally {
      if (method == 'files' && activeFiles == token) activeFiles = null;
    }
  }

  String primary(LauncherEntry e) => copyable(e)
      ? tr('Копировать', 'Copy', 'Копіювати')
      : revealOnly.contains(e.id)
      ? tr('Показать в папке', 'Show in folder', 'Показати в папці')
      : tr('Открыть', 'Open', 'Відкрити');
  List<(String, String, IconData)> actions(LauncherEntry e) => [
    (
      'run',
      primary(e),
      copyable(e) ? Icons.copy : Icons.subdirectory_arrow_left,
    ),
    if (canPin(e))
      (
        'pin',
        favorites.contains(e.id)
            ? tr('Открепить', 'Unpin', 'Відкріпити')
            : tr('Закрепить вверху', 'Pin to top', 'Закріпити вгорі'),
        Icons.push_pin_outlined,
      ),
    if (favorites.indexOf(e.id) > 0)
      (
        'pinUp',
        tr('Переместить выше', 'Move up', 'Перемістити вище'),
        Icons.arrow_upward,
      ),
    if (favorites.contains(e.id) &&
        favorites.indexOf(e.id) + 1 < favorites.length)
      (
        'pinDown',
        tr('Переместить ниже', 'Move down', 'Перемістити нижче'),
        Icons.arrow_downward,
      ),
    if (file(e) && !revealOnly.contains(e.id))
      (
        'reveal',
        tr('Показать в папке', 'Show in folder', 'Показати в папці'),
        Icons.folder_open,
      ),
    if (private(e))
      (
        'module',
        tr('Открыть раздел', 'Open section', 'Відкрити розділ'),
        Icons.launch,
      ),
    if (!copyable(e))
      (
        'copy',
        file(e)
            ? tr('Копировать путь', 'Copy path', 'Скопіювати шлях')
            : tr('Копировать название', 'Copy name', 'Скопіювати назву'),
        Icons.copy,
      ),
    ('ai', 'AI Actions', Icons.auto_awesome_outlined),
    (
      'builder',
      tr('Мои команды', 'My commands', 'Мої команди'),
      Icons.tune_rounded,
    ),
    (
      'manage',
      tr('Настроить поиск', 'Customize Launcher', 'Налаштувати пошук'),
      Icons.tune,
    ),
  ];
  void toggleMenu() {
    if (current == null) return;
    setState(() {
      menu = !menu;
      action = 0;
    });
    focus();
  }

  void manage(bool value) {
    setState(() {
      menu = false;
      managing = value;
    });
    if (!value) {
      query(q);
      focus();
    }
  }

  Future<void> execute(LauncherEntry e, [String mode = 'run']) async {
    if (pending) return;
    if (mode == 'pin') {
      await pin(e);
      return;
    }
    if (mode == 'pinUp' || mode == 'pinDown') {
      final index = favorites.indexOf(e.id);
      final next = index + (mode == 'pinUp' ? -1 : 1);
      if (index >= 0 && next >= 0 && next < favorites.length) {
        await reorderPin(e.id, favorites[next]);
      }
      return;
    }
    if (mode == 'run' && e.id == 'tray') {
      setState(() {
        menu = false;
        tray = true;
      });
      return;
    }
    if (mode == 'run' && e.id == 'contextActions') {
      openPanel('context', '');
      return;
    }
    if (mode == 'run' && e.id == 'aiActions') {
      openPanel('ai', '');
      return;
    }
    if (mode == 'run' && e.id == 'switcher') {
      setState(() {
        menu = false;
        switcher = true;
      });
      return;
    }
    if (mode == 'run' && (e.id == 'studio' || e.id.startsWith('recipe:'))) {
      studio(e.id == 'studio' ? '' : e.id.substring(7), '');
      return;
    }
    if (mode == 'builder') {
      studio('', detail[e.id] ?? e.title);
      return;
    }
    if (mode == 'ai') {
      openPanel('ai', detail[e.id] ?? e.title);
      return;
    }
    if (mode == 'manage') {
      manage(true);
      return;
    }
    pending = true;
    bool ok = false;
    final id = e.id;
    try {
      final target = custom.target(id) ?? id;
      if (mode == 'run' && target == 'service:telegram') {
        ok = true;
        host.remember(id);
        setState(() {
          menu = false;
          tg = true;
        });
        return;
      }
      if (mode == 'run' && googleCommand(target) != null) {
        ok = true;
        host.remember(id);
        setState(() {
          menu = false;
          google = googleCommand(target);
        });
        return;
      }
      if (mode == 'run' &&
          (target == 'spotifyApp' ||
              e.group == CommandGroup.app && e.name == 'spotify')) {
        try {
          await _window.invokeMethod<void>('allowParentForeground');
        } on MissingPluginException {
          // Embedded Launcher already shares the process doing the handoff.
        }
        ok = await host.launch('spotifyDesktop');
      } else if (id == 'asideSearch' && mode == 'run') {
        ok = await _api.invokeMethod<bool>('asideSearch', q) ?? false;
      } else if (mode == 'copy' || id == 'calc') {
        await Clipboard.setData(
          ClipboardData(text: file(e) ? detail[id]! : e.title),
        );
        ok = true;
      } else if (target.startsWith('power:') ||
          mode == 'module' ||
          builtins.any(
            (b) => b.id == target && b.group == CommandGroup.island,
          )) {
        if (mode != 'module' && !target.startsWith('power:')) host.remember(id);
        await widget.close();
        ok =
            await _api.invokeMethod<bool>(
              'command',
              mode == 'module'
                  ? (id.startsWith('note:') ? 'notes' : 'clipboard')
                  : target,
            ) ??
            false;
        return;
      } else if (private(e)) {
        ok = await _api.invokeMethod<bool>('copyPrivate', id) ?? false;
      } else if (target.startsWith('https://') ||
          target.startsWith('http://')) {
        await openCodexWebLink(Uri.parse(target));
        ok = true;
      } else if (mode == 'reveal' || revealOnly.contains(id)) {
        ok = await _api.invokeMethod<bool>('reveal', id) ?? false;
      } else {
        ok = await host.launch(target);
      }
      if (ok) {
        if (!file(e) && !copyable(e)) host.remember(id);
        if (mounted) await widget.close();
      }
    } on Exception {
      ok = false;
    } finally {
      pending = false;
      if (!ok && mounted) {
        setState(() {
          failed = true;
          menu = false;
        });
        focus();
      }
    }
  }

  void move(int d) {
    final e = current;
    if (e == null) return;
    if (menu) {
      setState(() => action = (action + d) % actions(e).length);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = activeAction.currentContext;
        if (ctx != null) Scrollable.ensureVisible(ctx, alignment: .5);
      });
      return;
    }
    navigating = true;
    setState(() => selected = (selected + d) % items.length);
    revealSelection();
  }

  void revealSelection() {
    if (!scroll.hasClients) return;
    final p = scroll.position;
    final top = topOf(selected);
    scroll.jumpTo(
      p.pixels
          .clamp(
            (top + rowExtent(selected) + 4 - p.viewportDimension).clamp(
              0.0,
              top,
            ),
            top,
          )
          .clamp(0.0, p.maxScrollExtent),
    );
  }

  void submit() {
    final e = current;
    if (e != null) unawaited(execute(e, menu ? actions(e)[action].$1 : 'run'));
  }

  KeyEventResult key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (text.value.composing.isValid && !text.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    if (k == LogicalKeyboardKey.escape && listening) {
      if (e is KeyDownEvent) unawaited(_api.invokeMethod('cancelQuery'));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.f6) {
      if (e is KeyDownEvent) changeMode(!attached);
      return KeyEventResult.handled;
    }
    // Route physical deletion through EditableText even when Windows has
    // not delivered the shortcut modifier key-up to the newly focused host.
    if ((k == LogicalKeyboardKey.backspace || k == LogicalKeyboardKey.delete) &&
        input.hasPrimaryFocus) {
      final editable = input.context;
      if (editable != null) {
        final forward = k == LogicalKeyboardKey.delete;
        final keyboard = HardwareKeyboard.instance;
        final Intent intent =
            keyboard.isControlPressed && !keyboard.isAltPressed
            ? DeleteToNextWordBoundaryIntent(forward: forward)
            : DeleteCharacterIntent(forward: forward);
        Actions.invoke(editable, intent);
        return KeyEventResult.handled;
      }
    }
    if (e is KeyRepeatEvent &&
        (k == LogicalKeyboardKey.enter ||
            k == LogicalKeyboardKey.numpadEnter ||
            k == LogicalKeyboardKey.escape ||
            (HardwareKeyboard.instance.isControlPressed &&
                k == LogicalKeyboardKey.keyK))) {
      return KeyEventResult.handled;
    }
    if (!menu &&
        HardwareKeyboard.instance.isControlPressed &&
        k == LogicalKeyboardKey.keyG) {
      if (e is KeyDownEvent && q.isNotEmpty && !fileMode && q.length <= 400)
        execute(
          LauncherEntry(
            'asideSearch',
            'Google',
            Icons.travel_explore,
            CommandGroup.windows,
          ),
        );
      return KeyEventResult.handled;
    }
    if (!menu &&
        HardwareKeyboard.instance.isControlPressed &&
        [
          LogicalKeyboardKey.keyP,
          LogicalKeyboardKey.keyD,
          LogicalKeyboardKey.keyJ,
          LogicalKeyboardKey.keyB,
        ].contains(k)) {
      if (e is KeyDownEvent) {
        if (k == LogicalKeyboardKey.keyB) {
          studio();
        } else if (k == LogicalKeyboardKey.keyP) {
          setState(() => preview = !preview);
        } else {
          openPanel(k == LogicalKeyboardKey.keyD ? 'saved' : 'ai');
        }
      }
      return KeyEventResult.handled;
    }
    if (!menu &&
        HardwareKeyboard.instance.isControlPressed &&
        HardwareKeyboard.instance.isShiftPressed &&
        k == LogicalKeyboardKey.keyF) {
      if (e is! KeyRepeatEvent) scope(!fileMode);
    } else if (k == LogicalKeyboardKey.escape) {
      if (menu) {
        toggleMenu();
      } else if (preview) {
        setState(() => preview = false);
      } else {
        widget.close();
      }
    } else if (HardwareKeyboard.instance.isControlPressed &&
        k == LogicalKeyboardKey.keyK) {
      toggleMenu();
    } else if (HardwareKeyboard.instance.isControlPressed &&
        k == LogicalKeyboardKey.comma) {
      manage(true);
    } else if (!menu &&
        (k == LogicalKeyboardKey.pageDown || k == LogicalKeyboardKey.pageUp)) {
      final step = scroll.hasClients
          ? (scroll.position.viewportDimension / rowHeight).floor().clamp(1, 20)
          : 6;
      if (items.isNotEmpty)
        move(
          (selected + (k == LogicalKeyboardKey.pageDown ? step : -step)).clamp(
                0,
                items.length - 1,
              ) -
              selected,
        );
    } else if (k == LogicalKeyboardKey.arrowDown) {
      move(1);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      move(-1);
    } else if (k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter) {
      submit();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // The same icon family and tint identify a command in the list and its
  // action menu. Use the darker variants on light custom themes.
  Color tint(LauncherEntry e) {
    final dark = c.panel.computeLuminance() < .4;
    if (e.id == 'service:gmail') {
      return dark ? const Color(0xffff9f96) : const Color(0xffb33e3a);
    }
    if (e.id == 'service:telegram' || e.id == 'service:calendar') {
      return dark ? const Color(0xff8ecbff) : const Color(0xff1b65aa);
    }
    if (e.id == 'service:drive' ||
        file(e) ||
        e.id == 'files' ||
        e.id == 'explorer') {
      return dark ? const Color(0xffffca71) : const Color(0xff9c5704);
    }
    if (e.id == 'notes' || e.id.startsWith('note:')) {
      return dark ? const Color(0xffff9f96) : const Color(0xffb33e3a);
    }
    if (e.id == 'latest' || e.id == 'sessions' || e.id == 'voice') {
      return dark ? const Color(0xffc8acff) : const Color(0xff7142b0);
    }
    if (e.id == 'focus' || e.id.startsWith('timer')) {
      return dark ? const Color(0xffffaacf) : const Color(0xffad2369);
    }
    if (e.group == CommandGroup.windows ||
        e.id == 'clipboard' ||
        e.id.startsWith('clip:')) {
      return dark ? const Color(0xff8ecbff) : const Color(0xff1b65aa);
    }
    return c.accent;
  }

  Widget glyph(LauncherEntry e) {
    final tone = tint(e);
    if (e.group == CommandGroup.app) {
      final fallback = Icon(e.icon, color: c.muted, size: 20);
      return FutureBuilder<Uint8List?>(
        key: ValueKey(e.id),
        future: host.icon(e.id),
        builder: (_, s) => s.data == null
            ? fallback
            : Image.memory(
                s.data!,
                width: 25,
                height: 25,
                errorBuilder: (_, _, _) => fallback,
              ),
      );
    }
    return Center(child: Icon(e.icon, color: tone, size: 19));
  }

  Widget resultTitle(LauncherEntry entry) {
    final title = entry.title;
    final base = TextStyle(
      color: c.text,
      fontSize: 14.5,
      fontWeight: FontWeight.w500,
    );
    final needle = file(entry) ? fileQuery : q;
    final index = needle.isEmpty || copyable(entry)
        ? -1
        : title.toLowerCase().indexOf(needle.toLowerCase());
    // Avoid slicing through a surrogate pair or an expanded case mapping.
    if (index < 0 ||
        index + needle.length > title.length ||
        title.substring(index, index + needle.length).toLowerCase() !=
            needle.toLowerCase()) {
      return Text(
        title,
        style: base,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: title.substring(0, index)),
          TextSpan(
            text: title.substring(index, index + needle.length),
            style: TextStyle(color: c.accent, fontWeight: FontWeight.w600),
          ),
          TextSpan(text: title.substring(index + needle.length)),
        ],
      ),
      style: base,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget emptyResults() {
    final loading = busy || (!fileMode && host.loading);
    final fileHint = fileMode && fileQuery.length < 2;
    final rates = !fileMode && math.needsRates(q);
    final label = fileHint
        ? tr(
            'Поиск файлов и папок',
            'Find files and folders',
            'Пошук файлів і папок',
          )
        : loading
        ? tr('Поиск…', 'Searching…', 'Пошук…')
        : rates
        ? tr('Курсы недоступны', 'Rates unavailable', 'Курси недоступні')
        : tr('Совпадений нет', 'No matches', 'Збігів немає');
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!loading) ...[
            Icon(
              fileHint
                  ? Icons.folder_open_rounded
                  : rates
                  ? Icons.currency_exchange_rounded
                  : Icons.search_off_rounded,
              color: c.muted,
              size: 28,
            ),
            const SizedBox(height: 10),
          ],
          Text(
            label,
            style: TextStyle(color: c.text, fontWeight: FontWeight.w500),
          ),
          if (!loading && !rates) ...[
            const SizedBox(height: 5),
            Text(
              fileHint
                  ? tr(
                      'Введите хотя бы два символа',
                      'Type at least two characters',
                      'Введіть щонайменше два символи',
                    )
                  : fileMode
                  ? tr(
                      'Ищите по части имени файла или папки',
                      'Try part of a file or folder name',
                      'Введіть частину назви файлу або папки',
                    )
                  : tr(
                      'Попробуйте другое название или команду',
                      'Try a different name or command',
                      'Спробуйте іншу назву або команду',
                    ),
              style: TextStyle(color: c.muted, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  Widget cap(String label) => Container(
    margin: const EdgeInsets.only(left: 4),
    constraints: const BoxConstraints(minWidth: 20),
    height: 21,
    alignment: Alignment.center,
    padding: const EdgeInsets.symmetric(horizontal: 5),
    decoration: BoxDecoration(
      color: c.text.withValues(alpha: .07),
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: c.text.withValues(alpha: .075)),
    ),
    child: Text(
      label,
      style: TextStyle(fontSize: 11.5, height: 1.2, color: c.text),
    ),
  );

  String category(LauncherEntry e) {
    if (file(e)) {
      return e.icon == Icons.folder_rounded
          ? tr('Папка', 'Folder', 'Папка')
          : tr('Файл', 'File', 'Файл');
    }
    if (e.id == 'asideSearch') return 'Ctrl+G';
    if (e.id == 'calc') return tr('Результат', 'Result', 'Результат');
    if (e.id == 'service:telegram') return 'OMS';
    if (googleCommand(e.id) != null) return 'Google';
    if (e.id.startsWith('service:')) return tr('Веб', 'Web', 'Веб');
    if (e.id.startsWith('note:')) return tr('Заметка', 'Note', 'Нотатка');
    if (e.id.startsWith('clip:')) return tr('Буфер', 'Clipboard', 'Буфер');
    if (e.id.startsWith('custom:')) {
      return e.icon == Icons.link_rounded
          ? tr('Ссылка', 'Quicklink', 'Посилання')
          : tr('Команда', 'Command', 'Команда');
    }
    return e.label;
  }

  void showActions(int i) {
    setState(() {
      navigating = true;
      selected = i;
      menu = true;
      action = 0;
    });
    focus();
  }

  Widget row(LauncherEntry e, int i) {
    final active = i == selected;
    final meta = e.id == "focus" && focusStatus.isNotEmpty
        ? focusStatus
        : e.id == 'phoneLink' && widget.phoneCard
        ? '$phone · $phoneDetail'
        : detail[e.id] ?? custom.target(e.id);
    final label = category(e);
    final ui = OmsTheme(c);
    const radius = OmsTheme.controlRadius;
    final pinned =
        home &&
        !layout.hidden.contains(LauncherSection.pinned) &&
        favorites.contains(e.id);
    Widget contents(bool dropTarget) => Semantics(
      selected: active,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Material(
          animationDuration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 85),
          color: dropTarget
              ? c.accent.withValues(alpha: .26)
              : active
              ? ui.selected
              : Colors.transparent,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: () => execute(e),
            overlayColor: ui.overlay(c.text),
            mouseCursor: SystemMouseCursors.click,
            onSecondaryTap: () => showActions(i),
            child: Row(
              children: [
                const SizedBox(width: 9),
                SizedBox.square(dimension: 26, child: glyph(e)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      resultTitle(e),
                      if (meta != null && !compact)
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.22,
                            color: c.muted,
                          ),
                        ),
                    ],
                  ),
                ),
                if (canPin(e) &&
                    active &&
                    !compact &&
                    MediaQuery.sizeOf(context).width >= 650)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: favorites.contains(e.id)
                          ? c.accent
                          : c.muted,
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: () => pin(e),
                    icon: Icon(
                      favorites.contains(e.id)
                          ? Icons.push_pin_rounded
                          : Icons.push_pin_outlined,
                      size: 16,
                    ),
                    label: Text(
                      favorites.contains(e.id)
                          ? tr('Открепить', 'Unpin', 'Відкріпити')
                          : tr('Закрепить', 'Pin', 'Закріпити'),
                      style: const TextStyle(fontSize: 12),
                    ),
                  )
                else if (canPin(e) && (active || favorites.contains(e.id)))
                  IconButton(
                    tooltip: favorites.contains(e.id)
                        ? tr('Открепить', 'Unpin', 'Відкріпити')
                        : tr('Закрепить', 'Pin', 'Закріпити'),
                    icon: Icon(
                      favorites.contains(e.id)
                          ? Icons.push_pin_rounded
                          : Icons.push_pin_outlined,
                      color: favorites.contains(e.id) ? c.accent : c.text,
                      size: 18,
                    ),
                    onPressed: () => pin(e),
                  ),
                if (pinned)
                  Draggable<String>(
                    key: ValueKey('launcher-grip:${e.id}'),
                    data: e.id,
                    maxSimultaneousDrags: savingPins ? 0 : 1,
                    feedback: Material(
                      color: ui.selected,
                      shape: RoundedRectangleBorder(
                        borderRadius: OmsTheme.controlRadius,
                        side: BorderSide(color: c.accent),
                      ),
                      child: SizedBox(
                        width: 218,
                        child: Padding(
                          padding: OmsTheme.compactInsets,
                          child: Text(
                            e.title,
                            style: TextStyle(color: c.text),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                    child: Tooltip(
                      message: tr(
                        'Перетащить закрепление',
                        'Drag to reorder pin',
                        'Перетягніть закріплення',
                      ),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: SizedBox(
                          width: 26,
                          height: 34,
                          child: Icon(
                            Icons.drag_indicator_rounded,
                            size: 17,
                            color: c.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 12),
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: active ? c.text : c.muted,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(width: 14),
              ],
            ),
          ),
        ),
      ),
    );
    if (!pinned) return contents(false);
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) =>
          !savingPins &&
          details.data != e.id &&
          favorites.contains(details.data),
      onAcceptWithDetails: (details) =>
          unawaited(reorderPin(details.data, e.id)),
      builder: (_, candidates, _) => contents(candidates.isNotEmpty),
    );
  }

  Widget homeRow(int i) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (homeHeadings[i] case final section?)
        SizedBox(
          height: headingHeight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                header: true,
                child: Text(
                  launcherSectionLabel(section),
                  style: TextStyle(
                    color: c.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      SizedBox(height: rowHeight, child: row(items[i], i)),
    ],
  );

  Widget calculation(LauncherEntry e) {
    final source = math.ratesDate == null ? null : detail[e.id];
    return InkWell(
      onTap: () => execute(e),
      onSecondaryTap: () => showActions(0),
      hoverColor: c.text.withValues(alpha: .018),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                q,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: c.muted, fontSize: 19),
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  e.title,
                  style: TextStyle(
                    color: c.accent,
                    height: 1.18,
                    fontSize: 48,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -1.25,
                  ),
                ),
              ),
              if (source != null) ...[
                const SizedBox(height: 14),
                Text(source, style: TextStyle(color: c.muted, fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget scopeSwitch(bool narrow) {
    final files = tr('Файлы', 'Files', 'Файли');
    final all = tr('Всё', 'All', 'Усе');
    final isFiles = fileMode;
    if (narrow) {
      return IconButton(
        tooltip: '${isFiles ? all : files}  Ctrl+Shift+F',
        onPressed: () => scope(!isFiles),
        icon: Icon(
          Icons.folder_open_rounded,
          size: 19,
          color: isFiles ? c.accent : c.muted,
        ),
      );
    }
    return Tooltip(
      message: 'Ctrl+Shift+F',
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          color: c.text.withValues(alpha: .043),
          border: Border.all(color: c.text.withValues(alpha: .065)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final onlyFiles in [false, true])
                Semantics(
                  selected: onlyFiles == isFiles,
                  child: Material(
                    color: onlyFiles == isFiles
                        ? c.text.withValues(alpha: .108)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    animationDuration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 95),
                    child: InkWell(
                      onTap: () => scope(onlyFiles),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Text(
                          onlyFiles
                              ? files
                              : fileMode
                              ? all
                              : switch (filter) {
                                  'note' => tr('Заметки', 'Notes', 'Нотатки'),
                                  'clip' => tr('Буфер', 'Clipboard', 'Буфер'),
                                  'commands' => tr(
                                    'Команды',
                                    'Commands',
                                    'Команди',
                                  ),
                                  'app' => tr('Приложения', 'Apps', 'Програми'),
                                  _ => all,
                                },
                          style: TextStyle(
                            height: 1.2,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: onlyFiles == isFiles ? c.text : c.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget header(bool narrow, String manageTitle) {
    return SizedBox(
      height: compact ? 51 : 64,
      child: Padding(
        padding: const EdgeInsets.only(left: 21, right: 10),
        child: Row(
          children: [
            Expanded(
              child: Focus(
                onKeyEvent: key,
                child: TextField(
                  controller: text,
                  focusNode: input,
                  autofocus: true,
                  // Blank areas and list controls should leave typing in search.
                  onTapOutside: (_) {},
                  onChanged: query,
                  onSubmitted: (_) => submit(),
                  onEditingComplete: () {},
                  style: TextStyle(
                    fontSize: compact ? 16 : 18.5,
                    letterSpacing: -.2,
                    color: c.text,
                  ),
                  cursorColor: c.accent,
                  decoration: InputDecoration(
                    hintText: listening
                        ? tr('Слушаю…', 'Listening…', 'Слухаю…')
                        : fileMode
                        ? tr(
                            'Имя файла или папки…',
                            'File or folder name…',
                            'Назва файлу або папки…',
                          )
                        : compact
                        ? tr('Поиск…', 'Search…', 'Пошук…')
                        : tr(
                            'Приложения, файлы, команды…',
                            'Search apps, files and commands…',
                            'Програми, файли, команди…',
                          ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: c.muted,
                      size: 21,
                    ),
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: 38,
                      minHeight: 30,
                    ),
                    hintStyle: TextStyle(color: c.muted, letterSpacing: -.2),
                  ),
                ),
              ),
            ),
            if (text.text.isNotEmpty)
              IconButton(
                onPressed: () {
                  text.clear();
                  query('');
                  focus();
                },
                tooltip: tr('Очистить', 'Clear', 'Очистити'),
                icon: Icon(Icons.cancel_rounded, size: 17, color: c.muted),
              ),
            if (MediaQuery.sizeOf(context).width >= 480)
              Tooltip(
                message: 'AI Actions · Ctrl+J',
                child: TextButton.icon(
                  key: const ValueKey('launcher-ai'),
                  onPressed: listening ? null : () => openPanel('ai'),
                  style: TextButton.styleFrom(
                    foregroundColor: c.accent,
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                  label: Text(
                    compact || MediaQuery.sizeOf(context).width < 760
                        ? 'AI'
                        : 'AI Actions',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 6),
            IconButton(
              tooltip: listening
                  ? tr(
                      'Остановить и найти',
                      'Stop and search',
                      'Зупинити й знайти',
                    )
                  : tr(
                      'Начать диктовку запроса · нажмите ещё раз для поиска',
                      'Dictate search · click again to search',
                      'Продиктувати запит · натисніть знову для пошуку',
                    ),
              onPressed: dictate,
              icon: Icon(
                listening ? Icons.stop_circle_outlined : Icons.mic_none_rounded,
                size: 19,
                color: listening ? const Color(0xffff705f) : c.muted,
              ),
            ),
            IconButton(
              tooltip: tr(
                'Открыть островок',
                'Open Island',
                'Відкрити острівець',
              ),
              onPressed: goToIsland,
              icon: Icon(
                Icons.vertical_align_top_rounded,
                size: 18,
                color: c.muted,
              ),
            ),
            IconButton(
              tooltip: attached
                  ? tr('В отдельное окно', 'Open in window', 'В окреме вікно')
                  : tr(
                      'К верхнему краю',
                      'Move to top edge',
                      'До верхнього краю',
                    ),
              onPressed: () => changeMode(!attached),
              icon: Icon(
                attached
                    ? Icons.open_in_full_rounded
                    : Icons.align_vertical_top_rounded,
                size: 18,
                color: c.muted,
              ),
            ),
            PopupMenuButton<String>(
              tooltip: tr(
                'Фильтры и поиск',
                'Search options',
                'Фільтри й пошук',
              ),
              icon: Icon(
                Icons.filter_list,
                color: filter == 'all' ? c.muted : c.accent,
              ),
              onSelected: (v) {
                if (v == 'settings') {
                  manage(true);
                } else if (v == 'home') {
                  setState(() => homeEditor = true);
                } else if (v == 'saved' || v == 'ai' || v == 'context') {
                  openPanel(v, v == 'context' ? '' : null);
                } else if (v == 'preview') {
                  setState(() => preview = !preview);
                  focus();
                } else {
                  restore(fileQuery, v);
                }
              },
              itemBuilder: (_) => [
                for (final r in {
                  'settings': '$manageTitle  Ctrl+,',
                  'home': tr(
                    'Настроить главную',
                    'Customize home',
                    'Налаштувати головну',
                  ),
                  'saved':
                      tr('Сохранённые', 'Saved searches', 'Збережені') +
                      '  Ctrl+D',
                  'preview': tr('Просмотр', 'Preview', 'Перегляд') + '  Ctrl+P',
                  'ai': 'AI Actions  Ctrl+J',
                  'context': tr(
                    'Команда над текстом',
                    'Context action',
                    'Команда над текстом',
                  ),
                  'all': tr('Все', 'All', 'Усі'),
                  'app': tr('Приложения', 'Apps', 'Програми'),
                  'commands': tr('Команды', 'Commands', 'Команди'),
                  'files': tr('Файлы', 'Files', 'Файли'),
                  if (custom.notes) 'note': tr('Заметки', 'Notes', 'Нотатки'),
                  if (custom.clipboard)
                    'clip': tr('Буфер', 'Clipboard', 'Буфер'),
                }.entries)
                  PopupMenuItem(value: r.key, child: Text(r.value)),
              ],
            ),
            if (!compact && !narrow) scopeSwitch(narrow),
          ],
        ),
      ),
    );
  }

  Widget sectionLabel(bool narrow, bool isCalculation) {
    final title = isCalculation
        ? tr('Калькулятор', 'Calculator', 'Калькулятор')
        : fileMode
        ? tr('Файлы и папки', 'Files and folders', 'Файли й папки')
        : q.isNotEmpty
        ? tr('Результаты', 'Results', 'Результати')
        : home
        ? tr('Главная', 'Home', 'Головна')
        : tr('Быстрый доступ', 'Quick access', 'Швидкий доступ');
    return SizedBox(
      height: 33,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(23, 3, 22, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                  color: c.muted,
                ),
              ),
            ),
            if (!fileMode && q.isNotEmpty && q.length <= 400)
              IconButton(
                tooltip: 'Google · Aside  Ctrl+G',
                icon: Icon(Icons.travel_explore, color: c.accent, size: 18),
                onPressed: () => execute(
                  LauncherEntry(
                    'asideSearch',
                    'Google',
                    Icons.travel_explore,
                    CommandGroup.windows,
                  ),
                ),
              ),
            if (!narrow &&
                q.isEmpty &&
                !fileMode &&
                MediaQuery.sizeOf(context).width < 780)
              for (final id in ['tray', if (widget.phoneCard) 'phoneLink'])
                IconButton(
                  tooltip: id == 'tray'
                      ? tr('Системный трей', 'System tray', 'Системний трей')
                      : phoneHint,
                  icon: Icon(
                    id == 'tray' ? launcherTrayIcon : Icons.smartphone_rounded,
                    size: 16,
                    color: c.accent,
                  ),
                  onPressed: () =>
                      execute(builtins.firstWhere((e) => e.id == id)),
                ),
            if (layout.services && !narrow && q.isEmpty && !fileMode)
              IconButton(
                tooltip: 'Telegram',
                icon: Icon(Icons.send_rounded, color: c.accent, size: 16),
                onPressed: () => setState(() => tg = true),
              ),
            if (layout.services && !narrow && q.isEmpty && !fileMode)
              for (final part in GooglePart.values)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: c.muted,
                    textStyle: const TextStyle(
                      fontFamily: 'Segoe UI',
                      fontSize: 12,
                    ),
                    minimumSize: const Size(40, 28),
                  ),
                  onPressed: () => setState(() => google = part),
                  child: Text(part.title),
                ),
            if ((busy && showProgress) ||
                (!fileMode && host.loading && items.isEmpty))
              SizedBox.square(
                dimension: 13,
                child: CircularProgressIndicator(
                  color: c.accent,
                  strokeWidth: 1.6,
                ),
              )
            else if (!isCalculation && items.isNotEmpty && q.isNotEmpty)
              Text(
                '${selected + 1} / ${items.length}',
                style: TextStyle(color: c.muted, fontSize: 12),
              )
            else if (MediaQuery.sizeOf(context).width >= 900 &&
                !fileMode &&
                q.isEmpty &&
                items.length > 1) ...[
              Icon(Icons.arrow_upward_rounded, size: 13, color: c.muted),
              Icon(Icons.arrow_downward_rounded, size: 13, color: c.muted),
              const SizedBox(width: 4),
              Text(
                tr('Выбрать', 'Navigate', 'Вибрати'),
                style: TextStyle(color: c.muted, fontSize: 11.5),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget footer(LauncherEntry? entry, bool narrow, Color line) {
    final refresh = tr(
      'Обновить приложения',
      'Refresh apps',
      'Оновити програми',
    );
    final canSubmit = entry != null;
    final trailing = menu
        ? tr('Закрыть', 'Close', 'Закрити')
        : tr('Действия', 'Actions', 'Дії');
    return Container(
      height: compact ? 37 : 45,
      color: c.background,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          if (home && !menu) ...[
            for (final id in [
              if (compact || !layout.desktop) 'tray',
              'preferences',
            ])
              IconButton(
                tooltip: builtins.firstWhere((e) => e.id == id).title,
                onPressed: () =>
                    execute(builtins.firstWhere((e) => e.id == id)),
                icon: Icon(
                  id == 'tray' ? launcherTrayIcon : Icons.settings_outlined,
                  color: c.muted,
                  size: 18,
                ),
              ),
          ],
          if (compact &&
              widget.phoneCard &&
              q.isEmpty &&
              !fileMode &&
              !menu &&
              !failed)
            Expanded(
              child: Tooltip(
                message: phoneHint,
                child: InkWell(
                  onTap: () =>
                      execute(builtins.firstWhere((e) => e.id == 'phoneLink')),
                  child: Row(
                    children: [
                      Icon(Icons.smartphone_rounded, color: c.muted, size: 16),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              phone,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.text,
                                fontSize: 12,
                                height: 1.1,
                              ),
                            ),
                            Text(
                              phoneDetail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.muted,
                                fontSize: 11,
                                height: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else if (compact)
            Expanded(
              child: Text(
                failed
                    ? tr('Недоступно', 'Unavailable', 'Недоступно')
                    : items.isEmpty
                    ? 'OMS'
                    : '${selected + 1} / ${items.length}',
                style: TextStyle(fontSize: 12, color: c.muted),
              ),
            )
          else if (!narrow || !canSubmit)
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Tooltip(
                  message: refresh,
                  child: InkWell(
                    onTap: () {
                      host.refresh(force: true);
                      unawaited(loadPhone());
                      focus();
                    },
                    borderRadius: BorderRadius.circular(7),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.refresh_rounded, size: 16, color: c.muted),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              failed
                                  ? tr(
                                      'Действие недоступно',
                                      'Action unavailable',
                                      'Дія недоступна',
                                    )
                                  : 'OMS Launcher',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: failed
                                    ? const Color(0xffff997d)
                                    : c.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            )
          else ...[
            IconButton(
              onPressed: () {
                host.refresh(force: true);
                unawaited(loadPhone());
                focus();
              },
              tooltip: failed
                  ? tr(
                      'Действие недоступно',
                      'Action unavailable',
                      'Дія недоступна',
                    )
                  : refresh,
              icon: Icon(
                failed ? Icons.error_outline_rounded : Icons.refresh_rounded,
                size: 17,
                color: failed ? const Color(0xffff997d) : c.muted,
              ),
            ),
            const Spacer(),
          ],
          if (canSubmit) ...[
            if (!menu && !narrow) ...[
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 210),
                child: InkWell(
                  onTap: submit,
                  borderRadius: BorderRadius.circular(7),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            primary(entry),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: c.text,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        cap('Enter'),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 16,
                child: VerticalDivider(width: 15, color: line),
              ),
            ],
            InkWell(
              onTap: toggleMenu,
              borderRadius: BorderRadius.circular(7),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      trailing,
                      style: TextStyle(color: c.text, fontSize: 13),
                    ),
                    const SizedBox(width: 4),
                    cap(menu ? 'Esc' : 'Ctrl'),
                    if (!menu) cap('K'),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget desktopRail() {
    final ui = OmsTheme(c);
    final index = {for (final item in builtins) item.id: item};
    return Container(
      width: 235,
      margin: const EdgeInsets.fromLTRB(0, 2, 12, 12),
      decoration: BoxDecoration(
        color: ui.card,
        border: Border.all(color: ui.line),
        borderRadius: OmsTheme.cardRadius,
      ),
      child: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 8, 8),
            child: Text(
              tr('Рабочий стол', 'Desktop', 'Робочий стіл'),
              style: TextStyle(
                color: c.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          for (final id in [
            'tray',
            'switcher',
            'taskManager',
            'settings',
            if (widget.phoneCard) 'phoneLink',
            'projects',
            'voice',
            'focus',
          ])
            if (index[id] case final item?)
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: c.text,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
                onPressed: () => execute(item),
                child: Row(
                  children: [
                    Icon(item.icon, size: 18, color: c.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: id == 'phoneLink'
                          ? Tooltip(
                              message: phoneHint,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    phone,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                  Text(
                                    phoneDetail,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: c.muted,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : Text(
                              id == 'focus' && focusStatus.isNotEmpty
                                  ? '${item.title} · $focusStatus'
                                  : item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13),
                            ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (compact &&
        (switcher ||
            tray ||
            homeEditor ||
            tg ||
            google != null ||
            panel != null ||
            managing ||
            preview)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && compact) {
          returnToEdge = true;
          changeMode(false);
        }
      });
      return ColoredBox(color: c.background);
    }
    if (returnToEdge &&
        !attached &&
        !preview &&
        !managing &&
        !homeEditor &&
        !tray &&
        !switcher &&
        !tg &&
        google == null &&
        panel == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && returnToEdge) {
          returnToEdge = false;
          changeMode(true);
        }
      });
    }
    final e = current;
    final line = OmsTheme(c).line;
    final manageTitle = tr(
      'Настроить поиск',
      'Customize Launcher',
      'Налаштувати пошук',
    );
    if (homeEditor) {
      return LauncherHomeEditor(
        layout: layout,
        colors: c,
        save: saveHome,
        close: () {
          setState(() => homeEditor = false);
          focus();
        },
      );
    }
    if (tray) {
      return LauncherTray(
        colors: c,
        scan: () => _api.invokeMethod<Object?>('trayApps'),
        power: () async =>
            SystemSignal.parse(await _api.invokeMethod<Object?>('trayBattery')),
        open: (key) async {
          try {
            await _window.invokeMethod<void>('allowParentForeground');
          } on MissingPluginException {
            // Embedded and test launchers already share the window process.
          }
          final ok = await _api.invokeMethod<bool>('trayAppOpen', key) ?? false;
          if (ok && mounted) await widget.close();
          return ok;
        },
        system: (id) async {
          if (id == 'tray') await widget.close();
          final ok = await host.launch(id);
          if (ok && mounted && id != 'tray') await widget.close();
          return ok;
        },
        close: () {
          setState(() => tray = false);
          focus();
        },
      );
    }
    if (switcher)
      return WindowSwitcher(c, () {
        setState(() => switcher = false);
        focus();
      });
    if (tg)
      return TelegramPanel(
        c,
        () {
          setState(() => tg = false);
          focus();
        },
        remote: (args) async =>
            (await _api.invokeMethod<Map>('telegram', args))!,
        connect: () async {
          await widget.close();
          await _api.invokeMethod('command', 'service:telegram');
        },
      );
    if (google != null)
      return GoogleSearch(
        google!,
        c,
        () {
          setState(() => google = null);
          focus();
        },
        (part) async {
          await widget.close();
          await _api.invokeMethod('command', 'service:${part.name}');
        },
        command: (v) {
          google = null;
          studio('', v);
        },
      );
    if (panel == 'context')
      return ContextActions(
        colors: c,
        selection: source ?? '',
        autoRecord: startContextMic,
        close: () {
          setState(() {
            panel = null;
            source = null;
            startContextMic = false;
          });
          focus();
        },
        record: () => _api.invokeMethod<String>('voiceQuery'),
        stop: () async {
          await _api.invokeMethod<bool>('stopQuery');
        },
        cancel: () async {
          await _api.invokeMethod<bool>('cancelQuery');
        },
        web: (value) async =>
            await _api.invokeMethod<bool>('asideSearch', value) ?? false,
        history: (value) async =>
            await _api.invokeMethod<String>('asideHistory', value) ?? '',
      );
    if (panel == 'studio')
      return CommandStudio(
        colors: c,
        dir: custom.directory,
        initial: recipeId,
        source: source ?? q,
        close: () {
          setState(() {
            panel = null;
            source = null;
          });
          unawaited(reloadRecipes());
          focus();
        },
        search: (q) => restore(q, 'all'),
        bridge: (op, value) => _api.invokeMethod<String>('recipe', [op, value]),
      );
    if (panel != null)
      return ActionPanel(
        builder: (value) => studio('', value),
        transcript: () => _api.invokeMethod<String>('voiceOriginal'),
        colors: c,
        dir: custom.directory,
        source: source ?? q,
        scope: fileMode ? 'files' : filter,
        saved: panel == 'saved',
        close: () {
          setState(() {
            panel = null;
            source = null;
          });
          focus();
        },
        search: restore,
      );
    if (managing)
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () => manage(false),
        },
        child: Focus(
          autofocus: true,
          child: CustomPanel(
            controller: custom,
            targets: [...builtins, ...host.apps],
            colors: c,
            onClose: () => manage(false),
          ),
        ),
      );
    final tiny = MediaQuery.sizeOf(context).width < 515;
    final singleCalculation = e?.id == 'calc' && items.length == 1;
    return Material(
      color: c.background,
      textStyle: TextStyle(color: c.text, fontFamily: 'Segoe UI', fontSize: 13),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: attached ? 13 : 0),
        decoration: BoxDecoration(color: c.background),
        child: Stack(
          children: [
            Column(
              children: [
                header(tiny, manageTitle),
                Divider(height: 1, color: line),
                if (!compact && (!home || layout.services))
                  sectionLabel(tiny, singleCalculation),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: items.isEmpty
                            ? home
                                  ? Center(
                                      child: TextButton.icon(
                                        onPressed: () =>
                                            setState(() => homeEditor = true),
                                        icon: const Icon(
                                          Icons.dashboard_customize_outlined,
                                        ),
                                        label: Text(
                                          tr(
                                            'Настроить главную',
                                            'Customize home',
                                            'Налаштувати головну',
                                          ),
                                        ),
                                      ),
                                    )
                                  : emptyResults()
                            : singleCalculation
                            ? calculation(e!)
                            : ListView.builder(
                                controller: scroll,
                                itemExtentBuilder: (i, _) => rowExtent(i),
                                scrollCacheExtent:
                                    const ScrollCacheExtent.pixels(88),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 2,
                                ),
                                itemCount: items.length,
                                itemBuilder: (_, i) => homeRow(i),
                              ),
                      ),
                      if (layout.desktop &&
                          !preview &&
                          !fileMode &&
                          q.isEmpty &&
                          filter == 'all' &&
                          MediaQuery.sizeOf(context).width >= 780)
                        desktopRail(),
                      if (preview && e != null)
                        Expanded(
                          child: Container(
                            height: double.infinity,
                            color: c.panel,
                            padding: const EdgeInsets.all(14),
                            child: SingleChildScrollView(
                              key: ValueKey(e.id),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    e.title,
                                    style: TextStyle(
                                      color: c.accent,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  SelectableText(detail[e.id] ?? e.label),
                                  TextButton(
                                    onPressed: () => openPanel(
                                      'ai',
                                      detail[e.id] ?? e.title,
                                    ),
                                    child: const Text('AI Actions'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Divider(height: 1, color: line),
                footer(e, tiny, line),
              ],
            ),
            if (menu && e != null) ...[
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: toggleMenu,
                ),
              ),
              Positioned(
                right: 12,
                bottom: compact ? 39 : 49,
                width: 284,
                child: TweenAnimationBuilder<double>(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 110),
                  tween: Tween(begin: 0.0, end: 1.0),
                  curve: Curves.easeOutCubic,
                  builder: (_, value, child) => Transform.translate(
                    offset: Offset(0, (1 - value) * 6),
                    child: Opacity(opacity: .65 + .35 * value, child: child),
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight:
                          MediaQuery.sizeOf(context).height -
                          (compact ? 47 : 56),
                    ),
                    child: Material(
                      elevation: 9,
                      shadowColor: const Color(0x66000000),
                      color: Color.alphaBlend(
                        c.text.withValues(alpha: .045),
                        c.panel,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: line),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 11,
                                ),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    e.title,
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: c.muted,
                                    ),
                                  ),
                                ),
                              ),
                              Divider(height: 1, color: line),
                              const SizedBox(height: 5),
                              for (final (i, a) in actions(e).indexed)
                                Material(
                                  key: action == i ? activeAction : null,
                                  color: action == i
                                      ? c.accent.withValues(alpha: .13)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                  child: InkWell(
                                    onTap: () => execute(e, a.$1),
                                    child: Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Row(
                                        children: [
                                          Icon(
                                            a.$3,
                                            size: 17,
                                            color: action == i
                                                ? c.accent
                                                : c.muted,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              a.$2,
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: c.text,
                                              ),
                                            ),
                                          ),
                                          if (action == i)
                                            cap('Enter')
                                          else if (a.$1 == 'manage') ...[
                                            cap('Ctrl'),
                                            cap(','),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
