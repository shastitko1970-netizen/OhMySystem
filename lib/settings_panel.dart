import 'dart:io';

import 'package:flutter/services.dart';

import 'agents.dart';
import 'system_controls.dart';
import 'updates.dart';
import 'l10n.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'clipboard_history.dart';
import 'desktop.dart';
import 'island_storage.dart';
import 'pocket.dart';
import 'preferences.dart';
import 'session_board.dart';
import 'system_events.dart';
import 'widget_layout.dart';
import 'widget_tiles.dart';

class SettingsPanel extends StatefulWidget {
  const SettingsPanel({
    super.key,
    required this.prefs,
    required this.change,
    required this.close,
    required this.look,
    required this.workspace,
    required this.spotify,
    required this.monitor,
    required this.lastSignal,
    required this.toggleSource,
    required this.clips,
    required this.journal,
    required this.pocket,
    required this.shortcut,
    required this.choose,
  });
  final IslandPreferences prefs;
  final ValueChanged<IslandPreferences> change;
  final VoidCallback close, look, spotify, toggleSource;
  final ValueChanged<int> workspace;
  final SystemMonitor monitor;
  final ValueNotifier<DateTime?> lastSignal;
  final ClipboardHistory clips;
  final SessionJournal journal;
  final Pocket pocket;
  final ValueNotifier<String> shortcut;
  final Future<bool> Function(String) choose;
  @override
  State<SettingsPanel> createState() => _SettingsState();
}

class _SettingsState extends State<SettingsPanel> {
  IslandColors get c => widget.prefs.colors;
  EventPreferences get e => widget.prefs.events;
  void events(EventPreferences v) =>
      widget.change(widget.prefs.copyWith(events: v));
  int page = 0;
  SystemKind sample = SystemKind.volume;
  String hint = '', question = '';
  VoidCallback? confirm;
  bool picking = false;
  void ask(String text, VoidCallback action) => setState(() {
    question = text;
    confirm = action;
  });
  static List<(String, IconData)> get sections => [
    (tr('События', 'Events'), Icons.notifications_none_rounded),
    (tr('Виджеты таблетки', 'Pill widgets'), Icons.widgets_outlined),
    (tr('Буфер', 'Clipboard'), Icons.content_paste_rounded),
    (tr('ИИ-агент', 'AI agent'), Icons.terminal_rounded),
    (tr('Хранилище', 'Storage'), Icons.folder_outlined),
    (tr('Островок', 'Island'), Icons.tune_rounded),
    (tr('Обновления', 'Updates'), Icons.system_update_alt_rounded),
  ];
  Widget txt(
    String value, {
    double size = 13,
    Color? color,
    int lines = 2,
    bool bold = false,
  }) => Text(
    value,
    overflow: TextOverflow.ellipsis,
    maxLines: lines,
    style: TextStyle(
      fontFamily: 'Segoe UI',
      color: color ?? c.text,
      fontSize: size,
      height: 1.28,
      fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
    ),
  );
  Widget caption(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: txt(text, color: c.muted, size: 12, lines: 5),
  );
  Widget button(String label, VoidCallback? action, {bool selected = false}) =>
      TextButton(
        style: TextButton.styleFrom(
          backgroundColor: selected ? c.accent.withValues(alpha: .16) : c.panel,
          minimumSize: const Size(32, 32),
          padding: const EdgeInsets.symmetric(horizontal: 11),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: action,
        child: txt(
          label,
          color: action == null
              ? c.muted
              : selected
              ? c.accent
              : c.text,
          bold: true,
          size: 12,
        ),
      );
  Widget row(
    String title,
    Widget tail, {
    IconData? icon,
    String? sub,
    VoidCallback? tap,
    Color? tint,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Material(
      color: c.panel.withValues(alpha: .72),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: tap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 19, color: tint ?? c.accent),
                const SizedBox(width: 11),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    txt(title, bold: true),
                    if (sub != null)
                      txt(sub, size: 11, color: c.muted, lines: 3),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              tail,
            ],
          ),
        ),
      ),
    ),
  );
  Widget toggle(
    String title,
    bool checked,
    VoidCallback? action, {
    IconData? icon,
    String? sub,
    VoidCallback? preview,
    Color? tint,
  }) => row(
    title,
    SizedBox(
      height: 32,
      width: 48,
      child: FittedBox(
        child: Switch(
          value: checked,
          activeThumbColor: c.accent,
          activeTrackColor: c.accent.withValues(alpha: .3),
          onChanged: action == null ? null : (_) => action(),
        ),
      ),
    ),
    icon: icon,
    sub: sub,
    tap: preview ?? action,
    tint: tint,
  );
  Widget link(
    String title,
    IconData icon,
    VoidCallback action, {
    String? sub,
  }) => row(
    title,
    Icon(Icons.chevron_right_rounded, color: c.muted),
    icon: icon,
    tap: action,
    sub: sub,
  );
  Widget variants<T>(
    List<T> choices,
    T current,
    ValueChanged<T> onSelect,
    String Function(T) label,
  ) => Wrap(
    spacing: 5,
    runSpacing: 5,
    children: [
      for (final v in choices)
        button(label(v), () => onSelect(v), selected: v == current),
    ],
  );
  List<Widget> signals() {
    final available = widget.monitor.available.value;
    return [
      SystemControls(
        kind: sample,
        prefs: e,
        accent: c.accent,
        english: english,
      ),
      caption(
        tr(
          'Нажмите на название, чтобы открыть управление или пример. Справа включаются уведомления.',
          'Select a source for controls or a preview. Switches control notifications.',
        ),
      ),
      for (final k in SystemKind.values)
        toggle(
          k.label(english),
          !e.disabled.contains(k),
          () {
            final next = {...e.disabled};
            if (!next.remove(k)) next.add(k);
            setState(() => sample = k);
            events(e.copyWith(disabled: next));
          },
          icon: k.icon,
          tint: e.colored ? k.tint : c.accent,
          preview: () => setState(() => sample = k),
          sub: !e.disabled.contains(k) && available[k.name] == false
              ? tr(
                  'Источник недоступен на этом устройстве',
                  'Unavailable on this device',
                )
              : null,
        ),
      toggle(
        tr('Клавиши громкости · β', 'Volume keys · β'),
        e.volumeKeys,
        () => events(e.copyWith(volumeKeys: !e.volumeKeys)),
        icon: Icons.keyboard_rounded,
        sub: e.disabled.contains(SystemKind.volume)
            ? tr(
                'Для работы включите «Громкость»',
                'Enable Volume above to use this',
              )
            : e.volumeKeys && available['volumeKeys'] == false
            ? tr(
                'Клавиши недоступны. Ими управляет Windows. Выключите и включите для повтора.',
                'Keys unavailable. Windows handles them. Toggle off and on to retry.',
              )
            : tr(
                'Островок обрабатывает +, − и отключение звука без плашки Windows. Зависит от клавиатуры.',
                'Handle volume up, down and mute without the Windows popup. Depends on your keyboard.',
              ),
      ),
      caption(tr('Показывать в течение', 'Show for')),
      variants(
        [2, 3, 5, 8],
        e.duration,
        (v) => events(e.copyWith(duration: v)),
        (v) => v.toString() + tr(' сек', ' sec'),
      ),
      caption(tr('Предупредить о низком заряде', 'Low battery warning')),
      variants(
        [10, 15, 20, 30],
        e.batteryThreshold,
        (v) => events(e.copyWith(batteryThreshold: v)),
        (v) => v.toString() + '%',
      ),
      const SizedBox(height: 8),
      toggle(
        tr('Показывать имена устройств', 'Show device names'),
        e.names,
        () => events(e.copyWith(names: !e.names)),
      ),
      toggle(
        tr('Цвет по типу события', 'Color by event type'),
        e.colored,
        () => events(e.copyWith(colored: !e.colored)),
      ),
      toggle(
        tr('Будить каплю', 'Wake the drop'),
        e.wake,
        () => events(e.copyWith(wake: !e.wake)),
      ),
      caption(
        tr(
          'Яркость доступна для поддерживаемых встроенных дисплеев.',
          'Brightness requires a supported built-in display.',
        ),
      ),
    ];
  }

  List<Widget> pins() => [
    variants(
      [true, false],
      widget.prefs.horizontal,
      (v) => widget.change(widget.prefs.copyWith(horizontal: v)),
      (v) => v ? tr('Справа', 'On the right') : tr('Снизу', 'Below'),
    ),
    caption(
      tr(
        'Закрепите до трёх виджетов в нужном порядке. В свёрнутой таблетке появятся быстрые кнопки.',
        'Pin up to three widgets in order. The collapsed pill shows shortcuts.',
      ),
    ),
    for (final k in TileKind.values)
      Builder(
        builder: (_) {
          final index = widget.prefs.pins.indexOf(k);
          return toggle(
            k == TileKind.codex ? widget.prefs.agent.label : tileLabels[k]!.$1,
            index >= 0,
            index < 0 && widget.prefs.pins.length >= 3
                ? null
                : () => widget.change(widget.prefs.pin(k)),
            icon: tileLabels[k]!.$2,
            sub: index < 0
                ? null
                : tr('Позиция ', 'Position ') + (index + 1).toString(),
          );
        },
      ),
    link(
      tr('Конструктор виджетов', 'Widget editor'),
      Icons.dashboard_customize_rounded,
      () => widget.workspace(4),
    ),
  ];
  List<Widget> clipboard() {
    final h = widget.clips;
    return [
      toggle(
        tr('История буфера', 'Clipboard history'),
        h.enabled,
        h.busy
            ? null
            : () {
                if (h.enabled) {
                  ask(
                    tr(
                      'Отключить запись и удалить все копии IslandBot, включая закреплённые и сохранённые?',
                      'Stop recording and delete all IslandBot copies, including saved and pinned items?',
                    ),
                    () => h.setEnabled(false),
                  );
                } else {
                  h.setEnabled(true);
                }
              },
        icon: Icons.history_rounded,
      ),
      if (h.enabled) ...[
        toggle(
          tr('Приостановить запись', 'Pause recording'),
          h.paused,
          h.busy ? null : () => h.setPaused(!h.paused),
        ),
        toggle(
          tr('Сохранять на диске', 'Save to disk'),
          h.persistent,
          h.busy
              ? null
              : () => ask(
                  h.persistent
                      ? tr(
                          'Удалить зашифрованную историю с диска? Копии останутся в памяти.',
                          'Delete encrypted history from disk? Copies will stay in memory.',
                        )
                      : tr(
                          'Сохранить все текущие и будущие копии с шифрованием Windows для вашей учётной записи?',
                          'Encrypt existing and future copies for this Windows account?',
                        ),
                  () => h.setPersistent(!h.persistent),
                ),
          sub: tr(
            'До 150 записей, включая 20 закреплений',
            'Up to 150 entries, including 20 pins',
          ),
        ),
      ],
      caption(
        tr('Горячая клавиша · ', 'Shortcut · ') +
            (widget.shortcut.value.isEmpty
                ? tr('не назначена', 'unassigned')
                : widget.shortcut.value),
      ),
      variants(
        [
          'auto',
          'Ctrl+Alt+V',
          'Ctrl+Alt+B',
          'Ctrl+Shift+V',
          'Ctrl+Alt+Shift+V',
        ],
        widget.prefs.clipboardShortcut,
        (v) async {
          final ok = await widget.choose(v);
          if (mounted)
            setState(
              () => hint = ok
                  ? ''
                  : tr(
                      'Сочетание занято. Оставлено предыдущее.',
                      'Shortcut in use. Previous shortcut kept.',
                    ),
            );
        },
        (v) => v == 'auto' ? tr('Авто · Ctrl+Alt+V', 'Auto · Ctrl+Alt+V') : v,
      ),
      caption(
        tr(
          'Ctrl+Shift+V может перехватить вставку без форматирования. При копировании секретов поставьте запись на паузу.',
          'Ctrl+Shift+V can override paste as plain text. Pause recording before copying secrets.',
        ),
      ),
      link(
        tr('Открыть историю', 'Open history'),
        Icons.content_paste_rounded,
        () => widget.workspace(3),
      ),
    ];
  }

  Assistant get agent => widget.prefs.agent;
  Future<void> copyConfig() async {
    try {
      await Clipboard.setData(ClipboardData(text: agent.config()));
      if (mounted)
        setState(
          () => hint = tr(
            'JSON скопирован. Объедините с существующими настройками.',
            'JSON copied. Merge with your existing settings.',
          ),
        );
    } catch (_) {
      if (mounted)
        setState(() => hint = tr('Не удалось скопировать', 'Could not copy'));
    }
  }

  Future<void> openAdapters() async {
    try {
      if (!await Directory(agent.directory).exists())
        throw const FileSystemException();
      await Process.start('explorer.exe', [
        agent.directory,
      ], mode: ProcessStartMode.detached);
    } catch (_) {
      if (mounted)
        setState(
          () => hint = tr(
            'Папка адаптеров недоступна',
            'Adapter folder unavailable',
          ),
        );
    }
  }

  List<Widget> codex() => [
    variants(Assistant.values, agent, (v) {
      setState(() => hint = '');
      widget.change(widget.prefs.copyWith(agent: v));
    }, (v) => v.label),
    caption(
      tr(
        'Отслеживается выбранный агент. Прошлые задачи остаются в сессиях.',
        'Monitor one agent at a time. Past tasks remain in Sessions.',
      ),
    ),
    row(
      agent.label,
      Icon(
        Icons.circle,
        size: 10,
        color: widget.lastSignal.value == null ? c.muted : c.accent,
      ),
      sub: widget.lastSignal.value == null
          ? tr('Жду первое событие', 'Waiting for first event')
          : tr('Последний сигнал · ', 'Last signal · ') +
                widget.lastSignal.value!.toLocal().toString().substring(11, 19),
    ),
    if (agent != Assistant.codex) ...[
      caption(
        tr(
          'Экспериментально · не проверено с реальным клиентом. Только статусы и шаги. Разрешения подтверждаются в самом агенте.',
          'Experimental · untested with the real client. Status and steps only. Review permissions in the agent.',
        ),
      ),
      caption(
        agent.plugin
            ? tr(
                'Скопируйте из папки адаптеров ${agent.source} в указанное место и перезапустите агент.',
                'Copy ${agent.source} from the adapters folder to the location below and restart the agent.',
              )
            : tr(
                'Объедините JSON с настройками агента и перезапустите его. Существующие хуки оставьте на месте.',
                'Merge the JSON with the agent settings, keep existing hooks and restart the agent.',
              ),
      ),
      SelectableText(
        agent.target,
        style: TextStyle(color: c.accent, fontSize: 13),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          if (!agent.plugin)
            button(
              tr('Копировать JSON', 'Copy JSON'),
              copyConfig,
              selected: true,
            ),
          button(tr('Папка адаптеров', 'Adapters folder'), openAdapters),
        ],
      ),
    ],
    if (agent == Assistant.codex)
      toggle(
        tr('Все проекты Codex', 'All Codex projects'),
        widget.prefs.desktopStatus,
        () {
          if (widget.prefs.desktopStatus) {
            ask(
              tr(
                'Перейти на события хука и очистить журнал IslandBot, включая закрепления и данные на диске?',
                'Switch to hook events and clear IslandBot history including pins and disk data?',
              ),
              widget.toggleSource,
            );
          } else {
            widget.toggleSource();
          }
        },
        icon: Icons.terminal_rounded,
        sub: tr(
          'Отслеживать локальные сессии Codex Desktop',
          'Monitor local Codex Desktop sessions',
        ),
      ),
    toggle(
      tr('Показывать завершение', 'Show completion'),
      e.notifyDone,
      () => events(e.copyWith(notifyDone: !e.notifyDone)),
      sub: agent != Assistant.codex
          ? tr('Нажмите, чтобы открыть сессии', 'Click to open Sessions')
          : tr(
              'Нажатие на уведомление открывает нужный чат',
              'Click a notification to open the chat',
            ),
    ),
    toggle(
      tr('Сохранять сессии', 'Save sessions'),
      widget.journal.persistent,
      () => ask(
        widget.journal.persistent
            ? tr(
                'Удалить с диска журнал агентов с закреплениями? В памяти задачи останутся.',
                'Remove encrypted history and pins from disk? Tasks stay in memory.',
              )
            : tr(
                'Сохранять проекты, шаги, ответы и ссылки на чаты с шифрованием Windows?',
                'Encrypt projects, steps, replies and chat links with Windows?',
              ),
        () => widget.journal.setPersistence(!widget.journal.persistent),
      ),
      sub: tr('До 64 задач и 16 закреплений', 'Up to 64 tasks and 16 pins'),
    ),
    if (widget.journal.storageError != null)
      caption(widget.journal.storageError!),
    link(
      tr('Открыть сессии', 'Open sessions'),
      Icons.history_rounded,
      () => widget.workspace(0),
    ),
    if (agent == Assistant.codex)
      caption(
        tr(
          'Переход доступен у задач с идентификатором чата. Нажмите на ответ или на стрелку рядом с ним.',
          'Click the reply or arrow to open a task with a known chat ID.',
        ),
      ),
  ];
  Future<void> folder() async {
    setState(() {
      picking = true;
      hint = '';
    });
    try {
      final chosen = await Desktop.channel.invokeMethod<String>(
        'pickStorageFolder',
      );
      if (!mounted || chosen == null || chosen.isEmpty) return;
      final ok = await widget.pocket.changeFolder(chosen);
      if (mounted)
        setState(
          () => hint = ok
              ? tr(
                  'Данные скопированы. Старая папка сохранена.',
                  'Data copied. Previous folder kept.',
                )
              : widget.pocket.message ??
                    tr('Не удалось перенести данные', 'Could not move data'),
        );
    } catch (_) {
      if (mounted)
        setState(
          () => hint = tr(
            'Не удалось открыть или изменить папку.',
            'Could not open or change folder.',
          ),
        );
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  List<Widget> storage() => [
    caption(
      tr(
        'Папка для заметок и сохранённых файлов',
        'Folder for notes and saved files',
      ),
    ),
    SelectableText(
      IslandStorage.instance.path,
      style: TextStyle(fontSize: 13, color: c.accent),
    ),
    const SizedBox(height: 10),
    Align(
      alignment: Alignment.centerLeft,
      child: button(
        picking
            ? tr('Перенос…', 'Moving…')
            : tr('Выбрать папку', 'Choose folder'),
        picking || widget.pocket.busy ? null : folder,
        selected: true,
      ),
    ),
    caption(
      tr(
        'В выбранном месте появится папка IslandBot с копиями данных. Старые файлы останутся на месте. Заметки и сохранённые файлы доступны в обычном виде.',
        'IslandBot will copy your data into an IslandBot subfolder. Old files stay in place. Notes and saved files are unencrypted.',
      ),
    ),
    link(
      tr('Файлы', 'Files'),
      Icons.folder_rounded,
      () => widget.workspace(1),
      sub: tr(
        'Сохраните копию в кармане, чтобы оставить её после выхода',
        'Save a copy in the pocket to keep it after quitting',
      ),
    ),
    link(
      tr('Заметки', 'Notes'),
      Icons.edit_note_rounded,
      () => widget.workspace(2),
      sub: tr(
        'Сохранённые заметки остаются после обновления',
        'Saved notes survive updates',
      ),
    ),
    caption(
      tr(
        r'Настройки и зашифрованные истории буфера и агентов хранятся отдельно в %LOCALAPPDATA%\IslandBot. Шифрование привязано к учётной записи Windows.',
        r'Settings and encrypted histories are stored separately in %LOCALAPPDATA%\IslandBot. Encryption is tied to your Windows account.',
      ),
    ),
  ];
  List<Widget> general() => [
    toggle(
      tr('Лимиты в капле', 'Limits in the drop'),
      widget.prefs.dropInfo,
      () => widget.change(
        widget.prefs.copyWith(dropInfo: !widget.prefs.dropInfo),
      ),
      icon: Icons.timelapse_rounded,
      sub: tr(
        'Остаток Codex за каждый период. Без свежих данных — часы.',
        'Remaining Codex quota by window. Shows the time without recent data.',
      ),
    ),
    toggle(
      tr('Нижняя панель', 'Bottom bar'),
      widget.prefs.voiceBar,
      () => widget.change(
        widget.prefs.copyWith(voiceBar: !widget.prefs.voiceBar),
      ),
      icon: Icons.mic_none_rounded,
      sub: tr(
        'Буфер, заметки и голосовой ввод Windows (Win+H). При нажатии на микрофон Windows использует онлайн-распознавание.',
        'Clipboard, notes and Windows voice typing (Win+H). Clicking the mic uses Windows online speech recognition.',
      ),
    ),
    toggle(
      tr('Свернуть по клику снаружи', 'Collapse on outside click'),
      e.outside,
      () => events(e.copyWith(outside: !e.outside)),
      icon: Icons.touch_app_outlined,
    ),
    link(
      tr('Оформление', 'Appearance'),
      Icons.palette_outlined,
      widget.look,
      sub: tr(
        'Цвета, контраст и предпросмотр капли',
        'Colors, contrast and drop preview',
      ),
    ),
    caption(tr('Переход в каплю после бездействия', 'Shrink to a drop after')),
    variants(
      [0, 15, 60, 180],
      widget.prefs.idleSeconds,
      (v) => widget.change(widget.prefs.copyWith(idleSeconds: v)),
      (v) =>
          v == 0 ? tr('Никогда', 'Never') : v.toString() + tr(' сек', ' sec'),
    ),
    const SizedBox(height: 8),
    link(
      'Spotify',
      Icons.music_note_rounded,
      widget.spotify,
      sub: tr(
        'Аккаунт, библиотека и устройства',
        'Account, library and devices',
      ),
    ),
    link(
      tr('Конструктор виджетов', 'Widget editor'),
      Icons.dashboard_rounded,
      () => widget.workspace(4),
    ),
    caption(
      tr(
        'Ctrl+Alt+I · Рабочая панель      Esc · Назад',
        'Ctrl+Alt+I · Workspace      Esc · Back',
      ),
    ),
  ];
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.monitor.available,
      widget.lastSignal,
      widget.shortcut,
      widget.pocket,
      widget.clips,
      widget.journal,
      IslandStorage.instance,
    ]),
    builder: (_, _) => Material(
      color: c.background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 13),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: tr('К островку', 'Back to island'),
                  onPressed: widget.close,
                  icon: Icon(
                    Icons.arrow_back_rounded,
                    color: c.accent,
                    size: 20,
                  ),
                ),
                Expanded(
                  child: txt(
                    tr('Настройки', 'Settings'),
                    size: 18,
                    bold: true,
                    lines: 1,
                  ),
                ),
                button(
                  'RU',
                  () => widget.change(widget.prefs.copyWith(english: false)),
                  selected: !english,
                ),
                const SizedBox(width: 4),
                button(
                  'EN',
                  () => widget.change(widget.prefs.copyWith(english: true)),
                  selected: english,
                ),
                const SizedBox(width: 12),
                txt('IslandBot  $islandVersion', color: c.muted, size: 12),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: LayoutBuilder(
                builder: (_, b) {
                  final roomy = b.maxWidth > 605;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: roomy ? 202 : 46,
                        child: Column(
                          children: [
                            for (final (i, s) in sections.indexed)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 5),
                                child: Tooltip(
                                  message: s.$1,
                                  child: Material(
                                    color: i == page
                                        ? c.accent.withValues(alpha: .15)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(13),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(13),
                                      onTap: () => setState(() {
                                        page = i;
                                        hint = '';
                                        confirm = null;
                                      }),
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Row(
                                          children: [
                                            Icon(
                                              s.$2,
                                              size: 19,
                                              color: i == page
                                                  ? c.accent
                                                  : c.muted,
                                            ),
                                            if (roomy) ...[
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: txt(
                                                  s.$1,
                                                  color: i == page
                                                      ? c.accent
                                                      : c.muted,
                                                  bold: true,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            txt(sections[page].$1, size: 16, bold: true),
                            const SizedBox(height: 8),
                            if (hint.isNotEmpty) caption(hint),
                            if (confirm != null) ...[
                              caption(question),
                              Row(
                                children: [
                                  button(
                                    tr('Отмена', 'Cancel'),
                                    () => setState(() => confirm = null),
                                  ),
                                  const SizedBox(width: 10),
                                  button(tr('Подтвердить', 'Confirm'), () {
                                    final action = confirm;
                                    setState(() => confirm = null);
                                    action?.call();
                                  }, selected: true),
                                ],
                              ),
                            ] else
                              Expanded(
                                child: ListView(
                                  key: ValueKey(page),
                                  padding: const EdgeInsets.only(right: 8),
                                  children: switch (page) {
                                    0 => signals(),
                                    1 => pins(),
                                    2 => clipboard(),
                                    3 => codex(),
                                    4 => storage(),
                                    5 => general(),
                                    _ => [UpdatesPanel(english: english)],
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
