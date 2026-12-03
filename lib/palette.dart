import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'launcher.dart';
import 'palette_process.dart';
import 'launcher_math.dart';
import 'launcher_custom.dart';
import 'codex_thread.dart';
import 'preferences.dart';
import 'l10n.dart';

const _window = MethodChannel('oms/palette');
MethodChannel get _api => LauncherController.channel;

void startPalette() {
  WidgetsFlutterBinding.ensureInitialized();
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
  Widget? content;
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
        setState(() => content = null);
        return;
      }
      if (call.method != 'present') return;
      final args = call.arguments as List;
      unawaited(_api.invokeMethod<Object?>('presented'));
      if (args.length > 4 && controller.recent.isEmpty)
        controller.recent.addAll((args[4] as List).cast<String>());
      uiLanguage = args[0] as String;
      final colors =
          IslandColors.fromJson(Map<String, dynamic>.from(args[3] as Map)) ??
          const IslandColors();
      unawaited(custom.load());
      setState(
        () => content = PaletteScreen(
          key: ValueKey(token),
          controller: controller,
          custom: custom,
          calculator: calculator,
          colors: colors,
          agent: args[1],
          hasTask: args[2],
          close: () => _window.invokeMethod<void>('hide'),
        ),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && token == version) _window.invokeMethod<void>('painted');
      });
    });
    connectPalette(_window);
    // Populate the catalogue while the optional warm host is still hidden.
    unawaited(controller.refresh());
  }

  @override
  void dispose() {
    _window.setMethodCallHandler(null);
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
    theme: ThemeData(
      brightness: Brightness.dark,
      fontFamily: 'Segoe UI',
      colorSchemeSeed: const Color(0xffa7efcd),
    ),
    home: content ?? const SizedBox.shrink(),
  );
}

class PaletteScreen extends StatefulWidget {
  const PaletteScreen({
    super.key,
    required this.controller,
    required this.custom,
    required this.calculator,
    required this.agent,
    required this.hasTask,
    required this.colors,
    required this.close,
  });
  final LauncherController controller;
  final LauncherCustom custom;
  final CalculatorService calculator;
  final String agent;
  final bool hasTask;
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
  late final host = widget.controller;
  late final custom = widget.custom;
  late final math = widget.calculator;
  late final builtins = commands(widget.agent, widget.hasTask);
  Timer? delay, progressDelay;
  bool showProgress = false;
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
  String get q => text.text.trim();
  String get fileQuery => q.replaceFirst(prefix, '');
  bool get fileMode => fileQuery != q;
  IslandColors get c => widget.colors;
  LauncherEntry? get current => items.elementAtOrNull(selected);
  @override
  void initState() {
    super.initState();
    items = [];
    host.addListener(updated);
    custom.addListener(updated);
    unawaited(host.refresh());
    updateItems();
    focus();
  }

  void focus() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && !managing) input.requestFocus();
  });
  @override
  void dispose() {
    delay?.cancel();
    progressDelay?.cancel();
    host.removeListener(updated);
    custom.removeListener(updated);
    text.dispose();
    scroll.dispose();
    input.dispose();
    super.dispose();
  }

  void updated() {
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
    final result = math.evaluate(q);
    if (result != null)
      detail['calc'] = math.ratesDate == null
          ? q
          : '${math.ratesSource} · ${math.ratesDate}';
    final ranked = fileMode
        ? <LauncherEntry>[]
        : rankCommands(
            [...custom.entries, ...builtins, ...host.apps],
            q,
            host.recent,
          );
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
    final keep = items.indexWhere((e) => e.id == old);
    if (keep < 0) menu = false;
    selected = keep < 0 ? 0 : keep;
  }

  void query(String _) {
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
    final rates = math.needsRates(q);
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
    if (mode == 'manage') {
      manage(true);
      return;
    }
    pending = true;
    bool ok = false;
    final id = e.id;
    try {
      final target = custom.target(id) ?? id;
      if (mode == 'copy' || id == 'calc') {
        await Clipboard.setData(
          ClipboardData(text: file(e) ? detail[id]! : e.title),
        );
        ok = true;
      } else if (mode == 'module' ||
          builtins.any(
            (b) => b.id == target && b.group == CommandGroup.island,
          )) {
        if (mode != 'module') host.remember(id);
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
      return;
    }
    navigating = true;
    setState(() => selected = (selected + d) % items.length);
    if (!scroll.hasClients) return;
    final p = scroll.position;
    scroll.jumpTo(
      p.pixels
          .clamp(
            ((selected + 1) * 48 + 6 - p.viewportDimension).clamp(
              0.0,
              selected * 48.0,
            ),
            selected * 48.0,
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
    if (e is KeyRepeatEvent &&
        (k == LogicalKeyboardKey.enter ||
            k == LogicalKeyboardKey.numpadEnter ||
            k == LogicalKeyboardKey.escape ||
            (HardwareKeyboard.instance.isControlPressed &&
                k == LogicalKeyboardKey.keyK))) {
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      if (menu) {
        toggleMenu();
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
          ? (scroll.position.viewportDimension / 48).floor().clamp(1, 20)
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

  Widget glyph(LauncherEntry e, bool active) {
    final icon = Icon(
      e.icon,
      size: 20,
      color: file(e)
          ? const Color(0xffe9bd76)
          : active
          ? c.accent
          : c.muted,
    );
    if (e.group == CommandGroup.app)
      return FutureBuilder<Uint8List?>(
        key: ValueKey(e.id),
        future: host.icon(e.id),
        builder: (_, s) => s.data == null
            ? icon
            : Image.memory(
                s.data!,
                width: 24,
                height: 24,
                errorBuilder: (_, _, _) => icon,
              ),
      );
    return icon;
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
    final loading = busy || host.loading;
    final rates = math.needsRates(q);
    final label = loading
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
              rates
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
              fileMode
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
    margin: const EdgeInsets.only(left: 5),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: c.text.withValues(alpha: .065),
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: c.text.withValues(alpha: .075)),
    ),
    child: Text(label, style: TextStyle(fontSize: 11, color: c.text)),
  );
  Widget row(LauncherEntry e, int i) {
    final active = i == selected;
    final meta = detail[e.id] ?? custom.target(e.id);
    final label = file(e)
        ? (e.icon == Icons.folder_rounded
              ? tr('Папка', 'Folder', 'Папка')
              : tr('Файл', 'File', 'Файл'))
        : e.id == 'calc'
        ? tr('Результат', 'Result', 'Результат')
        : e.id.startsWith('note:')
        ? tr('Заметка', 'Note', 'Нотатка')
        : e.id.startsWith('clip:')
        ? tr('Буфер', 'Clipboard', 'Буфер')
        : e.label;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        animationDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 90),
        color: active
            ? Color.alphaBlend(
                c.accent.withValues(alpha: .09),
                c.text.withValues(alpha: .04),
              )
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => execute(e),
          hoverColor: c.text.withValues(alpha: .055),
          mouseCursor: SystemMouseCursors.click,
          onSecondaryTap: () {
            setState(() {
              navigating = true;
              selected = i;
              menu = true;
              action = 0;
            });
            focus();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: Row(
              children: [
                SizedBox(width: 26, child: Center(child: glyph(e, active))),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      resultTitle(e),
                      if (meta != null)
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: c.muted),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  label,
                  style: TextStyle(
                    color: active ? c.accent : c.muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = current;
    final line = c.text.withValues(alpha: .105);
    final manageTitle = tr(
      'Настроить поиск',
      'Customize Launcher',
      'Налаштувати пошук',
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
    final tiny = MediaQuery.sizeOf(context).width < 540;
    return Material(
      color: c.background,
      textStyle: TextStyle(color: c.text, fontFamily: 'Segoe UI', fontSize: 13),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: c.text.withValues(alpha: .19)),
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.alphaBlend(c.text.withValues(alpha: .045), c.panel),
              c.background,
            ],
          ),
        ),
        child: Stack(
          children: [
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 11, 12, 10),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, color: c.muted, size: 26),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Focus(
                          onKeyEvent: key,
                          child: TextField(
                            controller: text,
                            focusNode: input,
                            autofocus: true,
                            // Tapping blank results while a search is pending must not
                            // leave a visible query with no keyboard focus.
                            onTapOutside: (_) {},
                            onChanged: query,
                            onSubmitted: (_) => submit(),
                            onEditingComplete: () {},
                            style: TextStyle(
                              fontSize: 19,
                              color: c.text,
                              fontWeight: FontWeight.w400,
                            ),
                            cursorColor: c.accent,
                            decoration: InputDecoration(
                              hintText: tr(
                                'Приложения, файлы, команды…',
                                'Search apps, files and commands…',
                                'Програми, файли, команди…',
                              ),
                              hintStyle: TextStyle(color: c.muted),
                              border: InputBorder.none,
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
                          icon: Icon(Icons.close, size: 18, color: c.muted),
                        ),
                      IconButton(
                        onPressed: () => manage(true),
                        tooltip: '$manageTitle  Ctrl+,',
                        icon: Icon(
                          Icons.tune_rounded,
                          size: 21,
                          color: c.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: line),
                Padding(
                  padding: const EdgeInsets.fromLTRB(23, 10, 18, 6),
                  child: Row(
                    children: [
                      Text(
                        q.isNotEmpty
                            ? tr('Результаты', 'Results', 'Результати')
                            : host.recent.isNotEmpty
                            ? tr('Недавние', 'Recent', 'Нещодавні')
                            : tr(
                                'Быстрый доступ',
                                'Quick access',
                                'Швидкий доступ',
                              ),
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          color: c.muted,
                        ),
                      ),
                      const Spacer(),
                      if ((busy && showProgress) ||
                          (host.loading && items.isEmpty))
                        SizedBox.square(
                          dimension: 13,
                          child: CircularProgressIndicator(
                            color: c.accent,
                            strokeWidth: 1.6,
                          ),
                        )
                      else if (q.isNotEmpty && items.isNotEmpty)
                        Text(
                          '${items.length}',
                          style: TextStyle(color: c.muted, fontSize: 12),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: items.isEmpty
                      ? emptyResults()
                      : ListView.builder(
                          controller: scroll,
                          itemExtent: 48,
                          scrollCacheExtent: const ScrollCacheExtent.pixels(96),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          itemCount: items.length,
                          itemBuilder: (_, i) => row(items[i], i),
                        ),
                ),
                Divider(height: 1, color: line),
                SizedBox(
                  height: 46,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                    child: Row(
                      children: [
                        if (failed)
                          Expanded(
                            child: Text(
                              tr(
                                'Действие недоступно',
                                'Action unavailable',
                                'Дія недоступна',
                              ),
                              style: const TextStyle(color: Color(0xffff997d)),
                            ),
                          )
                        else ...[
                          IconButton(
                            onPressed: () {
                              host.refresh(force: true);
                              focus();
                            },
                            tooltip: tr(
                              'Обновить приложения',
                              'Refresh apps',
                              'Оновити програми',
                            ),
                            icon: Icon(
                              Icons.refresh_rounded,
                              size: 17,
                              color: c.muted,
                            ),
                          ),
                          if (!tiny)
                            Text(
                              'OMS Launcher',
                              style: TextStyle(fontSize: 12, color: c.muted),
                            ),
                          const Spacer(),
                        ],
                        if (e != null) ...[
                          if (!tiny) ...[
                            Flexible(
                              child: Text(
                                primary(e),
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                              ),
                            ),
                            cap('Enter'),
                            const SizedBox(width: 18),
                            SizedBox(
                              height: 17,
                              child: VerticalDivider(color: line),
                            ),
                          ],
                          TextButton(
                            onPressed: toggleMenu,
                            child: Row(
                              children: [
                                Text(
                                  tr('Действия', 'Actions', 'Дії'),
                                  style: TextStyle(color: c.text, fontSize: 13),
                                ),
                                cap('Ctrl'),
                                cap('K'),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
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
                bottom: 49,
                width: 260,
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
                  child: Material(
                    elevation: 4,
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
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                e.title,
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                                style: TextStyle(fontSize: 12, color: c.muted),
                              ),
                            ),
                          ),
                          for (final (i, a) in actions(e).indexed)
                            Material(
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
                                      Icon(a.$3, size: 17, color: c.accent),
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
                                      if (action == i) cap('Enter'),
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
            ],
          ],
        ),
      ),
    );
  }
}
