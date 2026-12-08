import 'voice.dart';
import 'ai_actions.dart';
import 'oms_theme.dart';
import 'google_panel.dart';
import 'connections.dart';
import 'codex_thread.dart' show openCodexWebLink;
import 'launcher.dart';
import 'voice_options.dart';
import 'voice_editor.dart';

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
    required this.voice,
    required this.launcher,
    required this.openLauncher,
    required this.pickCopilot,
    this.initialPage = 0,this.openTelegram,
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
  final VoiceController voice;
  final LauncherController launcher;
  final VoidCallback openLauncher, pickCopilot;
  final int initialPage;
  final VoidCallback? openTelegram;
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
  late int page = widget.initialPage;
  bool choosingMic = false;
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
    (tr('Диктовка', 'Dictation'), Icons.mic_none_rounded),
    (tr('Обновления', 'Updates'), Icons.system_update_alt_rounded),
    ('OMS Launcher', Icons.search_rounded),
    (tr('Сервисы', 'Services', 'Сервіси'), Icons.hub_outlined),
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
  OmsTheme get ui => OmsTheme(c);
  Widget button(String label, VoidCallback? action, {bool selected = false}) =>
      Semantics(
        selected: selected,
        child: TextButton(
          style: ui.choice(selected).copyWith(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: action,
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          ),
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
      color: ui.card,
      shape: RoundedRectangleBorder(
        borderRadius: OmsTheme.cardRadius,
        side: BorderSide(color: ui.line),
      ),
      child: InkWell(
        borderRadius: OmsTheme.cardRadius,
        overlayColor: ui.overlay(c.text),
        onTap: tap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 19, color: tint ?? c.muted),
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
      toggle(
        tr('Клавиши яркости · β','Brightness keys · β','Клавіші яскравості · β'),
        e.brightnessKeys,
        () => events(e.copyWith(brightnessKeys: !e.brightnessKeys)),
        icon: Icons.brightness_6_rounded,
        sub: e.disabled.contains(SystemKind.brightness)
          ? tr('Сначала включите яркость','Enable brightness first','Спочатку ввімкніть яскравість')
          : e.brightnessKeys && available['brightnessKeys']==false
          ? tr('Сочетание занято','Shortcut unavailable','Сполучення зайняте')
          : tr('Ctrl+Alt+PgUp / PgDn · шаг 5%. Клавиши Fn остаются у производителя.','Ctrl+Alt+PgUp / PgDn · 5% steps. Fn keys stay with the manufacturer.','Ctrl+Alt+PgUp / PgDn · крок 5%. Клавіші Fn залишаються у виробника.'),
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
      [0, 1, 2],
      !widget.prefs.horizontal ? 2 : widget.prefs.pinsOnLeft ? 1 : 0,
      (v) => widget.change(widget.prefs.copyWith(horizontal: v != 2, pinsOnLeft: v == 1)),
      (v) => [
        tr('Справа', 'On the right', 'Праворуч'),
        tr('Слева', 'On the left', 'Ліворуч'),
        tr('Снизу', 'Below', 'Знизу'),
      ][v],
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
          final control = toggle(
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
          if (index < 0 || widget.prefs.pins.length < 2) return control;
          return Row(
            children: [
              Expanded(child: control),
              for (final (step, icon, label) in [
                (-1, Icons.arrow_upward, tr('Выше', 'Move up', 'Вище')),
                (1, Icons.arrow_downward, tr('Ниже', 'Move down', 'Нижче')),
              ])
                IconButton(
                  tooltip: label,
                  icon: Icon(icon, size: 17),
                  onPressed: index + step < 0 || index + step >= widget.prefs.pins.length
                      ? null
                      : () => widget.change(widget.prefs.movePin(k, step)),
                ),
            ],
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
                      'Отключить запись и удалить все копии OMS, включая закреплённые и сохранённые?',
                      'Stop recording and delete all OMS copies, including saved and pinned items?',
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
                'Скопіюйте ${agent.source} з папки адаптерів у вказане нижче місце й перезапустіть агента.',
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
    caption(
      tr(
        'В таблетке показан основной агент. Выберите дополнительные источники для сессий и проектов.',
        'The pill follows the primary agent. Add other sources to Sessions and Projects.',
        'Крапля показує основного агента. Додайте інші джерела до сесій і проєктів.',
      ),
    ),
    Wrap(spacing:6,runSpacing:6,children:[for(final a in Assistant.values)if(a!=agent)
      FilterChip(label:Text(a.label),selected:widget.prefs.backgroundAgents.contains(a),selectedColor:c.accent.withValues(alpha:.22),onSelected:(on){
        final values={...widget.prefs.backgroundAgents};if(on){values.add(a);}else{values.remove(a);}
        widget.change(widget.prefs.copyWith(backgroundAgents:values));
      })]),
    if (agent == Assistant.codex)
      toggle(
        tr('Все проекты Codex', 'All Codex projects'),
        widget.prefs.desktopStatus,
        () {
          if (widget.prefs.desktopStatus) {
            ask(
              tr(
                'Перейти на события хука и очистить журнал OMS, включая закрепления и данные на диске?',
                'Switch to hook events and clear OMS history including pins and disk data?',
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
        'OMS will copy your data into an IslandBot subfolder. Old files stay in place. Notes and saved files are unencrypted.',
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
  List<Widget> dictation() {
    final v = widget.voice;
    final o = widget.prefs.voice;
    void save(VoiceOptions next) =>
        widget.change(widget.prefs.copyWith(voice: next));
    final source = v.devices
        .where((d) => o.microphone.isEmpty ? d.primary : d.id == o.microphone)
        .firstOrNull;
    final system = tr('Как в Windows', 'Windows default');
    final status = switch (v.phase) {
      'recording' => tr('Слушаю…', 'Listening…'),
      'processing' => tr('Распознаю…', 'Transcribing…'),
      'polishing' => tr('ChatGPT правит текст…', 'ChatGPT is proofreading…', 'ChatGPT редагує текст…'),
      'done' => tr('Вставка отправлена', 'Paste sent'),
      'pastedOnly' => tr('Вставлено без копии', 'Pasted without backup'),
      'retry' => tr(
        'Поле изменилось · повторите вставку',
        'Focus changed · retry paste',
      ),
      'note' => tr('Заметка сохранена', 'Note saved'),
      'saved' => tr('В буфере · Ctrl+V', 'Copied · Ctrl+V'),
      'empty' => tr('Пока нет расшифровки', 'No transcript yet'),
      'cancelled' => tr('Запись отменена', 'Cancelled'),
      'silence' => tr('Речь не обнаружена', 'No speech detected'),
      'engine' => tr('Проверьте файлы TinyASR', 'Check TinyASR files'),
      'microphone' => tr(
        'Проверьте доступ к микрофону',
        'Check microphone access',
      ),
      'error' ||
      'recognition' => tr('Не удалось завершить действие', 'Could not finish'),
      _ =>
        v.ready
            ? tr('Готово к записи', 'Ready to dictate')
            : tr('Панель недоступна', 'Bar unavailable'),
    };
    return [
      row(
        'TinyASR  ·  ' + status,
        Icon(
          v.active ? Icons.graphic_eq_rounded : Icons.offline_bolt_outlined,
          color: c.accent,
        ),
        sub: tr(
          'На этом ПК · до 5 минут · Esc для отмены. Аудио не сохраняется.',
          'On this PC · 5 min maximum · Esc cancels. Audio is never saved.',
        ),
      ),
      if (v.active) ...[
        if (v.partial.isNotEmpty) caption(v.partial),
        Wrap(
          children: [
            if (v.phase == 'recording')
              button(tr('Завершить', 'Finish'), () => v.action('stop')),
            if (v.phase == 'polishing')
              button(tr('Вставить без правки', 'Use local transcript', 'Вставити без правок'), v.skipPolish)
            else
              button(tr('Отменить', 'Cancel'), () => v.action('cancel')),
          ],
        ),
      ] else ...[
        toggle(
          tr('Править текст через ChatGPT', 'Proofread with ChatGPT', 'Редагувати текст через ChatGPT'),
          o.aiPolish,
          () => save(o.copyWith(aiPolish: !o.aiPolish)),
          icon: Icons.auto_fix_high_outlined,
          sub: tr(
            'GPT-6 Luna · Low. Добавляет абзацы, списки и пунктуацию. Отправляется только текст.',
            'GPT-6 Luna · Low. Adds paragraphs, lists and punctuation. Sends only the transcript.',
            'GPT-6 Luna · Low. Додає абзаци, списки й пунктуацію. Надсилається лише текст.',
          ),
        ),
        if (o.aiPolish) ...[
          caption(
            tr(
              'Время на оформление',
              'Formatting time limit',
              'Час на оформлення',
            ),
          ),
          variants(
            VoiceOptions.polishTimeouts,
            o.aiPolishSeconds,
            (seconds) => save(o.copyWith(aiPolishSeconds: seconds)),
            (seconds) => switch (seconds) {
              0 => tr('Авто', 'Auto', 'Авто'),
              60 => tr('1 мин', '1 min', '1 хв'),
              120 => tr('2 мин', '2 min', '2 хв'),
              _ => tr('$seconds с', '$seconds s', '$seconds с'),
            },
          ),
          caption(
            tr(
              'Авто даёт коротким фразам около 20 секунд, длинным — до двух минут. Оформление можно пропустить и вставить локальный текст.',
              'Auto gives short phrases about 20 seconds and long transcripts up to two minutes. Skip formatting to insert the local text.',
              'Авто дає коротким фразам близько 20 секунд, довгим — до двох хвилин. Оформлення можна пропустити й вставити локальний текст.',
            ),
          ),
        ],
        link(
          tr('Подключение ChatGPT', 'ChatGPT connection', 'Підключення ChatGPT'),
          Icons.hub_outlined,
          () => setState(() => page = 9),
        ),
        if (v.formatLog.isNotEmpty) ...[
          caption(tr('Последние попытки оформления', 'Recent formatting attempts', 'Останні спроби оформлення')),
          for (final entry in v.formatLog.take(5))
            caption(
              '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(entry.at))} · '
              '${switch (entry.result) {
                VoiceFormatResult.formatted => tr('Готово', 'Formatted', 'Готово'),
                VoiceFormatResult.skipped => tr('Пропущено', 'Skipped', 'Пропущено'),
                VoiceFormatResult.timeout => tr('Истекло время', 'Timed out', 'Час вичерпано'),
                VoiceFormatResult.changed => tr('Модель изменила текст', 'Model changed the text', 'Модель змінила текст'),
                VoiceFormatResult.unavailable => tr('Ошибка ChatGPT', 'ChatGPT error', 'Помилка ChatGPT'),
                VoiceFormatResult.tooLong => tr('Текст слишком длинный', 'Transcript too long', 'Текст задовгий'),
              }} · ${entry.seconds}/${entry.budget} ${tr('с', 's', 'с')}',
            ),
          button(tr('Очистить журнал оформления', 'Clear formatting log', 'Очистити журнал оформлення'), v.clearFormatLog),
        ],
        caption(
          tr(
            'Запись · нажмите сочетание, чтобы изменить',
            'Record · click the binding to change it',
          ),
        ),
        ShortcutEditor(
          key: const ValueKey('record'),
          value: o.key,
          other: o.repeat,
          defaultKey: const VoiceOptions().key,
          onSave: (k) => save(o.copyWith(key: k)),
          accent: c.accent,
        ),
        if (!v.bound && o.key.isNotEmpty)
          caption(
            tr(
              'Клавиша недоступна. Выберите другую.',
              'Shortcut unavailable. Choose another.',
            ),
          ),
        const SizedBox(height: 8),
        variants(
          [false, true],
          o.hold,
          (b) => save(o.copyWith(hold: b)),
          (b) => b
              ? tr('Удерживать', 'Hold to talk')
              : tr('Старт / стоп', 'Toggle'),
        ),
        caption(
          tr(
            'Повторно вставить последнюю фразу',
            'Paste last transcript again',
          ),
        ),
        ShortcutEditor(
          key: const ValueKey('repeat'),
          value: o.repeat,
          other: o.key,
          defaultKey: const VoiceOptions().repeat,
          onSave: (k) => save(o.copyWith(repeat: k)),
          accent: c.accent,
        ),
        if (!v.repeatBound && o.repeat.isNotEmpty)
          caption(
            tr(
              'Сочетание занято. Назначьте другое.',
              'Shortcut unavailable. Choose another.',
            ),
          ),
        caption(
          tr(
            'На G705 мышь 4 и 5 заменяют «Назад» и «Вперёд» только для назначенных кнопок. В G HUB оставьте стандартные действия.',
            'On G705, assigned buttons replace Back or Forward. Leave their default actions in G HUB.',
          ),
        ),
        toggle(
          tr('Результат диктовки', 'Dictation result', 'Результат диктування'),
          widget.prefs.voiceBar,
          () => widget.change(
            widget.prefs.copyWith(voiceBar: !widget.prefs.voiceBar),
          ),
          icon: Icons.mic_none_rounded,
          sub: tr(
            'Во время записи индикатор виден всегда.',
            'The recording indicator is always visible.',
          ),
        ),
        row(
          source?.name ??
              (o.microphone.isEmpty
                  ? system
                  : tr('Микрофон недоступен', 'Microphone unavailable')),
          Icon(
            choosingMic ? Icons.expand_less_rounded : Icons.expand_more_rounded,
            color: c.accent,
          ),
          icon: Icons.mic_rounded,
          sub: o.microphone.isEmpty
              ? tr('Микрофон по умолчанию в Windows', 'Windows default input')
              : tr('Выбранный микрофон', 'Selected input'),
          tap: () {
            setState(() => choosingMic = !choosingMic);
            if (choosingMic) unawaited(v.refreshDevices());
          },
        ),
        if (choosingMic) ...[
          for (final device in [
            (id: '', name: system, primary: false),
            ...v.devices,
          ])
            row(
              device.name,
              Icon(
                device.id == o.microphone
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: c.accent,
              ),
              sub: device.primary ? tr('По умолчанию', 'Default') : null,
              tap: () {
                setState(() => choosingMic = false);
                save(o.copyWith(microphone: device.id));
              },
            ),
          if (v.devicesLoaded && v.devices.isEmpty)
            caption(
              tr(
                'Нет доступных входов. Проверьте микрофон в Windows.',
                'No inputs found. Check Windows sound settings.',
              ),
            ),
          button(tr('Обновить список', 'Refresh inputs'), v.refreshDevices),
        ],
        caption(tr('Язык речи', 'Speech language')),
        variants(
          ['', 'uk-en', 'ru-en', 'en', 'uk', 'ru'],
          o.language,
          (l) => save(o.copyWith(language: l)),
          (l) => switch (l) {
            'uk-en' => tr('Авто UK + EN', 'Auto UK + EN', 'Авто UK + EN'),
            'ru-en' => tr('Авто RU + EN', 'Auto RU + EN'),
            '' => tr('Авто · все', 'Auto · all'),
            _ => l.toUpperCase(),
          },
        ),
        if (o.language == 'ru-en' || o.language == 'uk-en')
          toggle(
            tr('Названия приложений', 'Product names'),
            o.productNames,
            () => save(o.copyWith(productNames: !o.productNames)),
            icon: Icons.spellcheck_rounded,
            sub: tr(
              'Гитхаб → GitHub, спотифай → Spotify. Личный словарь имеет приоритет.',
              'Normalize names like GitHub and Spotify. Your dictionary takes priority.',
            ),
          ),
        caption(tr('Куда отправить текст', 'Destination')),
        variants(
          VoiceTarget.values,
          o.target,
          (t) => save(o.copyWith(target: t)),
          (t) => switch (t) {
            VoiceTarget.cursor => tr('Автовставка', 'Auto-paste'),
            VoiceTarget.clipboard => tr('Копировать', 'Copy only'),
            VoiceTarget.note => tr('В заметки', 'New note'),
            VoiceTarget.codex => tr('Черновик Codex', 'Codex draft'),
          },
        ),
        caption(switch (o.target) {
          VoiceTarget.codex => tr(
            'Сначала поставьте курсор в чат Codex. Отправка остаётся за вами.',
            'Focus the Codex composer first. You send the message.',
          ),
          VoiceTarget.note => tr(
            'Создаётся обычная локальная заметка в выбранной папке.',
            'Creates a plain local note in your selected folder.',
          ),
          VoiceTarget.clipboard => tr(
            'Только копировать без вставки.',
            'Copy without pasting.',
          ),
          VoiceTarget.cursor => tr(
            'Поставьте курсор в поле до начала записи. После остановки текст вставится сам. При смене поля повторите вставку с помощью ${keyName(o.repeat)}.',
            'Focus the field before recording. Text is inserted when you stop. If focus changes, retry with ${keyName(o.repeat)}.',
            'Поставте курсор у поле до початку запису. Після зупинки текст вставиться автоматично. Якщо фокус змінився, повторіть вставлення за допомогою ${keyName(o.repeat)}.',
          ),
        }),
        if (o.target != VoiceTarget.clipboard)
          toggle(
            tr('Копия в буфере Windows', 'Keep a clipboard copy'),
            o.copy,
            () => save(o.copyWith(copy: !o.copy)),
            icon: Icons.content_copy_rounded,
            sub: tr(
              'Отключите, чтобы сохранить прежнее содержимое буфера.',
              'Turn off to keep the previous clipboard contents.',
            ),
          ),
        toggle(
          tr('История расшифровок', 'Transcript history'),
          o.history,
          () => save(o.copyWith(history: !o.history)),
          icon: Icons.history_rounded,
          sub: widget.clips.enabled && !widget.clips.paused
              ? tr(
                  'Ищите TinyASR в буфере. Действуют общие настройки хранения.',
                  'Search TinyASR in Clipboard. The same retention settings apply.',
                )
              : tr(
                  'Запись истории буфера выключена или приостановлена.',
                  'Clipboard history is off or paused.',
                ),
        ),
        link(
          tr('Настройки буфера', 'Clipboard settings'),
          Icons.content_paste_rounded,
          () => setState(() => page = 2),
        ),
        if (v.last.isNotEmpty) ...[
          caption(
            tr(
              'Последняя фраза · в памяти до выхода',
              'Last transcript · in memory until exit',
            ),
          ),
          txt(v.last, lines: 5),
          Wrap(
            spacing: 6,
            children: [
              button(tr('Скопировать', 'Copy'), () async {
                await clipboardChannel.invokeMethod<String>('copy', {
                  'text': v.last,
                });
              }),
              button(tr('Забыть фразу', 'Forget phrase'), v.forget),
            ],
          ),
        ],
        caption(
          tr(
            'Словарь · одна замена на строку. Хранится локально в настройках.',
            'Dictionary · one replacement per line. Stored locally in settings.',
          ),
        ),
        caption(tr(r'Шаблон целой фразы · @отчёт = Итоги\nПланы',r'Whole phrase template · @report = Summary\nPlans',r'Шаблон цілої фрази · @звіт = Підсумки\nПлани')),
        VoiceDictionary(
          initial: o.dictionary,
          onSave: (d) => save(o.copyWith(dictionary: d)),
        ),
      ],
    ];
  }

  List<Widget> services() => [
    AiConnectionCard(colors: c),
    if(widget.openTelegram!=null)link('Telegram',Icons.send_rounded,widget.openTelegram!,sub:tr('Чаты, ответы и уведомления','Chats, replies and notifications','Чати, відповіді та сповіщення')),
    GooglePanel(c,key:ValueKey(selectedGoogle)),
    caption(tr('Открыть в браузере','Open in browser','Відкрити у браузері')),
    for (final service in ConnectionService.values)
      row(service.title, Icon(Icons.open_in_new_rounded, size: 16, color: c.muted),
          icon: service.icon, sub: service.description, tap: () async {
            try {
              await openCodexWebLink(service.landing);
            } on Exception {
              if (mounted) setState(() => hint = tr('Не удалось открыть браузер', 'Could not open browser', 'Не вдалося відкрити браузер'));
            }
          }),
  ];

  List<Widget> launcherOptions() {
    final launcher = widget.launcher;
    final prefs = widget.prefs;
    final selected = launcher.apps
        .where((e) => e.id == prefs.copilotApp)
        .firstOrNull;
    return [
      link(
        tr('Открыть поиск', 'Open launcher', 'Відкрити пошук'),
        Icons.search_rounded,
        widget.openLauncher,
        sub: launcher.hotkey
            ? 'Ctrl+Alt+L'
            : tr(
                'Ctrl+Alt+L занято. Используйте значок поиска.',
                'Ctrl+Alt+L unavailable. Use the search icon.',
                'Ctrl+Alt+L недоступне. Скористайтеся пошуком.',
              ),
      ),
      toggle(
        tr('Открывать в острове с клавиатуры','Open in island from keyboard','Відкривати в острівці з клавіатури'),
        prefs.launcherAttached,
        () => widget.change(prefs.copyWith(launcherAttached: !prefs.launcherAttached)),
        icon: Icons.vertical_align_top,
        sub: tr('Win и Ctrl+Alt+L. Лупа всегда открывает поиск сверху.', 'Win and Ctrl+Alt+L. The island button always opens at the top.', 'Win і Ctrl+Alt+L. Лупа завжди відкриває пошук угорі.'),
      ),
      toggle(
        tr('Быстрый запуск', 'Keep Launcher ready', 'Швидкий запуск'),
        prefs.launcherReady,
        () =>
            widget.change(prefs.copyWith(launcherReady: !prefs.launcherReady)),
        icon: Icons.bolt_rounded,
        sub: tr(
          'Заранее загружает поиск. Требует больше памяти, пока окно закрыто.',
          'Preload search for faster access. Uses more memory while closed.',
          'Заздалегідь завантажує пошук. Потребує більше пам’яті, коли вікно закрите.',
        ),
      ),
      toggle(
        tr('Открывать по Win', 'Open with Win', 'Відкривати клавішею Win'),
        prefs.launcherWin,
        () => widget.change(prefs.copyWith(launcherWin: !prefs.launcherWin)),
        icon: Icons.keyboard_rounded,
        sub: tr(
          'Одиночное нажатие вместо меню «Пуск». Сочетания Win сохраняются.',
          'Replaces Start on a single tap. Win combinations still work.',
          'Одне натискання замість меню «Пуск». Комбінації з Win зберігаються.',
        ),
      ),
      if (prefs.launcherWin && !launcher.win)
        caption(
          tr(
            'Клавиша Win недоступна',
            'Win key unavailable',
            'Клавіша Win недоступна',
          ),
        ),
      caption(tr('Клавиша Copilot', 'Copilot key', 'Клавіша Copilot')),
      link(
        selected?.title ??
            (prefs.copilotApp.isEmpty
                ? tr('Выбрать приложение', 'Choose an app', 'Вибрати програму')
                : tr(
                    'Приложение недоступно',
                    'App unavailable',
                    'Програма недоступна',
                  )),
        Icons.apps_rounded,
        widget.pickCopilot,
        sub: tr(
          'Например, ChatGPT. Назначение действует на Win+Shift+F23 и Win+C, пока работает OMS.',
          'Try ChatGPT. This maps Win+Shift+F23 and Win+C while OMS runs.',
          'Наприклад, ChatGPT. Діє для Win+Shift+F23 та Win+C, поки працює OMS.',
        ),
      ),
      if (prefs.copilotApp.isNotEmpty) ...[
        if (!launcher.copilot)
          caption(
            tr(
              'Не удалось назначить клавишу',
              'Could not bind key',
              'Не вдалося призначити клавішу',
            ),
          ),
        button(
          tr(
            'Вернуть действие Windows',
            'Restore Windows action',
            'Відновити дію Windows',
          ),
          () => widget.change(prefs.copyWith(copilotApp: '')),
        ),
      ],
      caption(tr('Размер окна Launcher','Launcher size','Розмір вікна Launcher')),
      variants([0,1,2],prefs.launcherSize,(v)=>widget.change(prefs.copyWith(launcherSize:v)),(v)=>['696 × 456','816 × 540','960 × 640'][v]),
      caption(tr('Размер Launcher у верхнего края', 'Top-edge Launcher size', 'Розмір Launcher біля верхнього краю')),
      variants(
        [0, 1, 2, 3],
        prefs.launcherEdgeSize,
        (size) => widget.change(prefs.copyWith(launcherEdgeSize: size)),
        (size) => [
          tr('Компактный', 'Compact', 'Компактний'),
          '696 × 456',
          '816 × 540',
          '960 × 640',
        ][size],
      ),
      toggle(
        tr('Островок по Ctrl+Win', 'Open Island with Ctrl+Win', 'Острівець за Ctrl+Win'),
        prefs.islandHotkey,
        () => widget.change(prefs.copyWith(islandHotkey: !prefs.islandHotkey)),
        icon: Icons.vertical_align_top_rounded,
        sub: tr('Удерживайте Ctrl и нажмите Win.', 'Hold Ctrl and tap Win.', 'Утримуйте Ctrl і натисніть Win.'),
      ),
      toggle(tr('Телефон в Launcher','Phone in Launcher','Телефон у Launcher'),prefs.phoneCard,()=>widget.change(prefs.copyWith(phoneCard:!prefs.phoneCard)),icon:Icons.smartphone_rounded,sub:tr('Имя и последний контакт из локальных данных Phone Link. Bluetooth показывается отдельно.','Name and last contact from local Phone Link data. Bluetooth is separate.','Ім’я та останній контакт із локальних даних Phone Link. Bluetooth окремо.')),
      caption(
        launcher.voiceAction
            ? tr(
                'Команда над текстом · Ctrl+Alt+Shift+Space',
                'Context action · Ctrl+Alt+Shift+Space',
                'Команда над текстом · Ctrl+Alt+Shift+Space',
              )
            : tr(
                'Сочетание для команды над текстом недоступно',
                'Context action shortcut unavailable',
                'Сполучення для команди над текстом недоступне',
              ),
      ),
    ];
  }

  static const _desktop=MethodChannel('island/desktop');
  late Future<bool?> startup=_startup();
  Future<bool?> _startup([bool? enable])async{
    try{return await _desktop.invokeMethod<bool>('launchAtLogin',enable);}
    on Exception{return null;}
  }
  List<Widget> general() => [
    caption(tr('Тема OMS', 'OMS theme', 'Тема OMS')),
    Wrap(
      spacing: 5,
      runSpacing: 5,
      children: [
        for (final (label, colors) in [
          (tr('Чёрная', 'Black', 'Чорна'), const IslandColors()),
          (tr('Бумага', 'Paper', 'Папір'), IslandColors.paper),
          (tr('Дневная', 'Daylight', 'Денна'), IslandColors.daylight),
        ])
          button(label, () => widget.change(widget.prefs.copyWith(colors: colors))),
        button(tr('Настроить цвета', 'Customize colors', 'Налаштувати кольори'), widget.look),
      ],
    ),
    caption(tr('Ctrl+1…6 · Сессии, файлы, заметки, буфер, виджеты, проекты','Ctrl+1…6 · Sessions, files, notes, clipboard, widgets, projects','Ctrl+1…6 · Сесії, файли, нотатки, буфер, віджети, проєкти')),
    FutureBuilder<bool?>(future:startup,builder:(_,state){
      final failed=state.connectionState==ConnectionState.done&&!state.hasData;
      return toggle(tr('Запускать при входе в Windows','Start at Windows sign-in','Запускати під час входу у Windows'),state.data==true,
      state.connectionState!=ConnectionState.done?null:()=>setState(()=>startup=_startup(failed?null:!state.data!)),
      icon:Icons.power_settings_new_rounded,sub:failed?tr('Ошибка автозапуска. Нажмите для повтора','Startup unavailable. Click to retry','Помилка автозапуску. Натисніть для повтору'):null);
    }),
    caption(tr('Форма капли','Drop shape','Форма краплі')),
    variants([0,1,2],widget.prefs.dropStyle,(v)=>widget.change(widget.prefs.copyWith(dropStyle:v)),(i)=>[tr('Компактно','Compact','Компактно'),tr('Широко','Wide','Широко'),tr('Под камеру · β','Camera gap · β','Під камеру · β')][i]),
    if (widget.prefs.dropInfo) ...[
      caption(tr('Минимальная ширина капли', 'Minimum drop width', 'Мінімальна ширина краплі')),
      variants(
        IslandPreferences.dropWidths,
        widget.prefs.dropMinWidth,
        (width) => widget.change(widget.prefs.copyWith(dropMinWidth: width)),
        (width) => width == 0 ? tr('Авто', 'Auto', 'Авто') : '$width',
      ),
      toggle(
        tr('Всегда показывать часы', 'Always show the clock', 'Завжди показувати годинник'),
        widget.prefs.dropClock,
        () => widget.change(widget.prefs.copyWith(dropClock: !widget.prefs.dropClock)),
        icon: Icons.schedule_rounded,
        sub: tr('Часы остаются рядом со статусом агента, таймером и лимитами.',
            'Keep the clock alongside agent activity, timers and quotas.',
            'Годинник залишається поруч зі статусом агента, таймером і лімітами.'),
      ),
      toggle(
        tr('Заряд батареи в капле', 'Battery in the drop', 'Заряд батареї у краплі'),
        widget.prefs.dropBattery,
        () => widget.change(widget.prefs.copyWith(dropBattery: !widget.prefs.dropBattery)),
        icon: Icons.battery_charging_full_rounded,
      ),
    ],
    toggle(
      tr('Медиа в капле', 'Media in the drop', 'Медіа у краплі'),
      widget.prefs.dropMedia,
      () => widget.change(widget.prefs.copyWith(dropMedia: !widget.prefs.dropMedia)),
      icon: Icons.graphic_eq_rounded,
    ),
    toggle(
      tr('Telegram в капле', 'Telegram in the drop', 'Telegram у краплі'),
      widget.prefs.dropTelegram,
      () => widget.change(widget.prefs.copyWith(dropTelegram: !widget.prefs.dropTelegram)),
      icon: Icons.send_rounded,
    ),
    toggle(
      tr('Раскрывать при наведении', 'Expand on hover', 'Розгортати при наведенні'),
      widget.prefs.dropHover,
      () => widget.change(widget.prefs.copyWith(dropHover: !widget.prefs.dropHover)),
      icon: Icons.mouse_outlined,
      sub: tr('Если выключено, капля раскрывается по нажатию.',
          'When off, click the drop to expand it.',
          'Якщо вимкнено, натисніть краплю, щоб розгорнути її.'),
    ),
    caption(tr('Игровой режим', 'Game mode', 'Ігровий режим')),
    variants(
      [0, 1, 2],
      widget.prefs.gameDrop ? 2 : widget.prefs.autoGameDrop ? 1 : 0,
      (mode) => widget.change(
        widget.prefs.copyWith(gameDrop: mode == 2, autoGameDrop: mode == 1),
      ),
      (mode) => switch (mode) {
        0 => tr('Выкл.', 'Off', 'Вимк.'),
        1 => tr('Полноэкранный', 'Full screen', 'Повноекранний'),
        _ => tr('Всегда', 'Always', 'Завжди'),
      },
    ),
    caption(
      tr(
        'В игровом режиме узкая капля открывается нажатием.',
        'In game mode, click the small drop to expand it.',
        'В ігровому режимі натисніть вузьку краплю, щоб розгорнути її.',
      ),
    ),
    toggle(
      tr('Сворачивать при работе агента','Collapse while agents work','Згортати під час роботи агента'),widget.prefs.quietAgent,()=>widget.change(widget.prefs.copyWith(quietAgent:!widget.prefs.quietAgent)),icon:Icons.bubble_chart_outlined,
    ),
    caption(tr('Всплытия острова', 'Island pop-ups', 'Спливні сповіщення острівця')),
    toggle(
      tr('Обновления агента', 'Agent updates', 'Оновлення агента'),
      widget.prefs.agentPeek,
      () => widget.change(widget.prefs.copyWith(agentPeek: !widget.prefs.agentPeek)),
      icon: Icons.terminal_rounded,
    ),
    toggle(
      tr('Сообщения Telegram', 'Telegram messages', 'Повідомлення Telegram'),
      widget.prefs.telegramPeek,
      () => widget.change(widget.prefs.copyWith(telegramPeek: !widget.prefs.telegramPeek)),
      icon: Icons.send_rounded,
    ),
    toggle(tr('Показывать смену трека','Show track changes','Показувати зміну треку'),widget.prefs.trackPeek,()=>widget.change(widget.prefs.copyWith(trackPeek:!widget.prefs.trackPeek)),icon:Icons.music_note_rounded),
    toggle(
      tr('Сводка в капле', 'Live drop', 'Зведення в краплі'),
      widget.prefs.dropInfo,
      () => widget.change(
        widget.prefs.copyWith(dropInfo: !widget.prefs.dropInfo),
      ),
      icon: Icons.timelapse_rounded,
      sub: tr(
        'Задачи, фокус и остаток Codex со временем до сброса.',
        'Tasks, focus and remaining Codex quota with time until reset.', 'Завдання, фокус і залишок Codex із часом до скидання.',
      ),
    ),
    toggle(
      tr('Результат диктовки', 'Dictation result', 'Результат диктування'),
      widget.prefs.voiceBar,
      () => widget.change(
        widget.prefs.copyWith(voiceBar: !widget.prefs.voiceBar),
      ),
      icon: Icons.mic_none_rounded,
      sub: tr(
        'Показывать запись и результат у верхнего края.',
        'Show recording and result at the top edge.', 'Показувати запис і результат угорі.',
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
      widget.launcher,
      widget.voice,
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
                for (final lang in ['en', 'uk', 'ru']) ...[
                  button(
                    lang.toUpperCase(),
                    () => widget.change(widget.prefs.copyWith(language: lang)),
                    selected: uiLanguage == lang,
                  ),
                  const SizedBox(width: 4),
                ],
                const SizedBox(width: 12),
                txt('OMS  $islandVersion', color: c.muted, size: 12),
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
                        child: ListView(
                          padding: EdgeInsets.zero,
                          children: [
                            for (final (i, s) in sections.indexed)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: Tooltip(
                                  message: s.$1,
                                  child: Material(
                                    color: i == page ? ui.selected : Colors.transparent,
                                    borderRadius: OmsTheme.controlRadius,
                                    child: InkWell(
                                      borderRadius: OmsTheme.controlRadius,
                                      overlayColor: ui.overlay(c.text),
                                      onTap: () => setState(() {
                                        page = i;
                                        choosingMic = false;
                                        if (i == 6)
                                          unawaited(
                                            widget.voice.refreshDevices(),
                                          );
                                        hint = '';
                                        confirm = null;
                                      }),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 9,
                                        ),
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
                                    6 => dictation(),
                                    8 => launcherOptions(),
                                    9 => services(),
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

class AiConnectionCard extends StatefulWidget {
  const AiConnectionCard({super.key, required this.colors});
  final IslandColors colors;

  @override
  State<AiConnectionCard> createState() => _AiConnectionCardState();
}

class _AiConnectionCardState extends State<AiConnectionCard> {
  final ai = OmsAi();
  String? account;
  bool busy = true;
  String error = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final result = await ai.account();
      if (mounted) setState(() => account = result);
    } catch (_) {
      if (mounted) setState(() => error = tr(
        'Хранилище аккаунта недоступно',
        'Account storage is unavailable',
        'Сховище облікового запису недоступне',
      ));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> change(bool connect) async {
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final done = await (connect ? ai.login() : ai.logout());
      if (mounted && !done) setState(() => error = connect
        ? tr('Вход или доступ к подписке не подтверждён', 'Sign-in or plan access was not approved', 'Вхід або доступ до підписки не підтверджено')
        : tr('Локальный вход отключён. Проверьте подключения в ChatGPT.', 'Signed out locally. Review connected apps in ChatGPT.', 'Локальний вхід вимкнено. Перевірте підключення в ChatGPT.'));
    } catch (_) {
      if (mounted) setState(() => error = tr(
        'Не удалось изменить подключение. Попробуйте ещё раз.',
        'Could not change the connection. Try again.',
        'Не вдалося змінити підключення. Спробуйте ще раз.',
      ));
    } finally {
      await load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.auto_awesome_outlined, size: 20, color: c.accent),
            const SizedBox(width: 8),
            Expanded(child: Text('ChatGPT', style: TextStyle(color: c.text, fontWeight: FontWeight.w600))),
            if (busy) const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2)),
          ]),
          const SizedBox(height: 8),
          Text(account ?? tr(
            'Подключите подписку для диктовки и AI Actions.',
            'Connect your ChatGPT plan for Dictation and AI Actions.',
            'Підключіть підписку для диктування та AI Actions.',
          ), style: TextStyle(color: c.muted)),
          if (error.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(error, style: TextStyle(color: c.text)),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8, runSpacing: 6,
            children: [
              if (account == null)
                FilledButton(onPressed: busy ? null : () => change(true), child: const Text('Continue with ChatGPT'))
              else ...[
                OutlinedButton(onPressed: busy ? null : () => change(false), child: Text(tr('Отключить', 'Disconnect', 'Відключити'))),
                TextButton(
                  onPressed: () async {
                    try {
                      await openCodexWebLink(Uri.https('chatgpt.com', '/settings/usage'));
                    } catch (_) {
                      if (mounted) setState(() => error = tr('Не удалось открыть браузер', 'Could not open the browser', 'Не вдалося відкрити браузер'));
                    }
                  },
                  child: Text(tr('Лимиты подписки', 'Manage usage', 'Ліміти підписки')),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
