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
  static const sections = [
    ('События', Icons.notifications_none_rounded),
    ('Таблетка', Icons.widgets_outlined),
    ('Буфер', Icons.content_paste_rounded),
    ('Codex', Icons.terminal_rounded),
    ('Хранилище', Icons.folder_outlined),
    ('Островок', Icons.tune_rounded),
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
      Center(
        child: SizedBox(
          height: 48,
          width: 344,
          child: EventBanner(
            event: SystemSignal.sample(sample),
            prefs: e,
            accent: c.accent,
          ),
        ),
      ),
      caption(
        'Нажмите название для примера. Переключатель справа управляет уведомлениями.',
      ),
      for (final k in SystemKind.values)
        toggle(
          k.title,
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
              ? 'Источник недоступен на этом устройстве'
              : null,
        ),
      caption('Показывать в течение'),
      variants(
        [2, 3, 5, 8],
        e.duration,
        (v) => events(e.copyWith(duration: v)),
        (v) => v.toString() + ' сек',
      ),
      caption('Предупредить о низком заряде'),
      variants(
        [10, 15, 20, 30],
        e.batteryThreshold,
        (v) => events(e.copyWith(batteryThreshold: v)),
        (v) => v.toString() + '%',
      ),
      const SizedBox(height: 8),
      toggle(
        'Показывать имена устройств',
        e.names,
        () => events(e.copyWith(names: !e.names)),
      ),
      toggle(
        'Цвет по типу события',
        e.colored,
        () => events(e.copyWith(colored: !e.colored)),
      ),
      toggle('Будить каплю', e.wake, () => events(e.copyWith(wake: !e.wake))),
      caption(
        'Яркость доступна для поддерживаемых встроенных дисплеев. Островок не отключает стандартные уведомления Windows.',
      ),
    ];
  }

  List<Widget> pins() => [
    caption(
      'Закрепите до трёх виджетов. При раскрытии они останутся под вкладками, а в свёрнутой таблетке появятся быстрые кнопки. Порядок задаётся последовательностью выбора.',
    ),
    for (final k in TileKind.values)
      Builder(
        builder: (_) {
          final index = widget.prefs.pins.indexOf(k);
          return toggle(
            tileLabels[k]!.$1,
            index >= 0,
            index < 0 && widget.prefs.pins.length >= 3
                ? null
                : () => widget.change(widget.prefs.pin(k)),
            icon: tileLabels[k]!.$2,
            sub: index < 0 ? null : 'Позиция ' + (index + 1).toString(),
          );
        },
      ),
    link(
      'Конструктор виджетов',
      Icons.dashboard_customize_rounded,
      () => widget.workspace(4),
    ),
  ];
  List<Widget> clipboard() {
    final h = widget.clips;
    return [
      toggle(
        'История буфера',
        h.enabled,
        h.busy
            ? null
            : () {
                if (h.enabled) {
                  ask(
                    'Отключить запись и удалить все копии IslandBot, включая закреплённые и сохранённые?',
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
          'Приостановить запись',
          h.paused,
          h.busy ? null : () => h.setPaused(!h.paused),
        ),
        toggle(
          'Сохранять на диске',
          h.persistent,
          h.busy
              ? null
              : () => ask(
                  h.persistent
                      ? 'Удалить зашифрованную историю с диска? Копии останутся в памяти.'
                      : 'Сохранить все текущие и будущие копии с шифрованием Windows для вашей учётной записи?',
                  () => h.setPersistent(!h.persistent),
                ),
          sub: 'До 150 записей, включая 20 закреплений',
        ),
      ],
      caption(
        'Горячая клавиша · ' +
            (widget.shortcut.value.isEmpty
                ? 'не назначена'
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
              () => hint = ok ? '' : 'Сочетание занято. Оставлено предыдущее.',
            );
        },
        (v) => v == 'auto' ? 'Авто · Ctrl+Alt+V' : v,
      ),
      caption(
        'Ctrl+Shift+V может перехватить вставку без форматирования. При копировании секретов поставьте запись на паузу.',
      ),
      link(
        'Открыть историю',
        Icons.content_paste_rounded,
        () => widget.workspace(3),
      ),
    ];
  }

  List<Widget> codex() => [
    toggle(
      'Все проекты Codex',
      widget.prefs.desktopStatus,
      () {
        if (widget.prefs.desktopStatus) {
          ask(
            'Перейти на события хука и очистить журнал IslandBot, включая закрепления и данные на диске?',
            widget.toggleSource,
          );
        } else {
          widget.toggleSource();
        }
      },
      icon: Icons.terminal_rounded,
      sub: 'Отслеживать локальные сессии Codex Desktop',
    ),
    toggle(
      'Показывать завершение',
      e.notifyDone,
      () => events(e.copyWith(notifyDone: !e.notifyDone)),
      sub: 'Нажатие на уведомление открывает нужный чат',
    ),
    toggle(
      'Сохранять сессии',
      widget.journal.persistent,
      () => ask(
        widget.journal.persistent
            ? 'Удалить с диска журнал Codex с закреплениями? В памяти задачи останутся.'
            : 'Сохранять проекты, шаги, ответы и ссылки на чаты с шифрованием Windows?',
        () => widget.journal.setPersistence(!widget.journal.persistent),
      ),
      sub: 'До 64 задач и 16 закреплений',
    ),
    if (widget.journal.storageError != null)
      caption(widget.journal.storageError!),
    link('Открыть сессии', Icons.history_rounded, () => widget.workspace(0)),
    caption(
      'Переход доступен у задач с идентификатором чата. Нажмите на ответ или на стрелку рядом с ним.',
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
              ? 'Данные скопированы. Старая папка сохранена.'
              : widget.pocket.message ?? 'Не удалось перенести данные',
        );
    } catch (_) {
      if (mounted)
        setState(() => hint = 'Не удалось открыть или изменить папку.');
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  List<Widget> storage() => [
    caption('Папка для заметок и сохранённых файлов'),
    SelectableText(
      IslandStorage.instance.path,
      style: TextStyle(fontSize: 13, color: c.accent),
    ),
    const SizedBox(height: 10),
    Align(
      alignment: Alignment.centerLeft,
      child: button(
        picking ? 'Перенос…' : 'Выбрать папку',
        picking || widget.pocket.busy ? null : folder,
        selected: true,
      ),
    ),
    caption(
      'В выбранном месте появится папка IslandBot с копиями данных. Старые файлы останутся на месте. Заметки и сохранённые файлы доступны в обычном виде.',
    ),
    link(
      'Файлы',
      Icons.folder_rounded,
      () => widget.workspace(1),
      sub: 'Сохраните копию в кармане, чтобы оставить её после выхода',
    ),
    link(
      'Заметки',
      Icons.edit_note_rounded,
      () => widget.workspace(2),
      sub: 'Сохранённые заметки остаются после обновления',
    ),
    caption(
      r'Настройки и зашифрованные истории буфера и Codex хранятся отдельно в %LOCALAPPDATA%\IslandBot. Шифрование привязано к учётной записи Windows.',
    ),
  ];
  List<Widget> general() => [
    toggle(
      'Свернуть по клику снаружи',
      e.outside,
      () => events(e.copyWith(outside: !e.outside)),
      icon: Icons.touch_app_outlined,
    ),
    link(
      'Оформление',
      Icons.palette_outlined,
      widget.look,
      sub: 'Цвета, контраст и предпросмотр капли',
    ),
    caption('Переход в каплю после бездействия'),
    variants(
      [0, 15, 60, 180],
      widget.prefs.idleSeconds,
      (v) => widget.change(widget.prefs.copyWith(idleSeconds: v)),
      (v) => v == 0 ? 'Никогда' : v.toString() + ' сек',
    ),
    const SizedBox(height: 8),
    link(
      'Spotify',
      Icons.music_note_rounded,
      widget.spotify,
      sub: 'Аккаунт, библиотека и устройства',
    ),
    link(
      'Конструктор виджетов',
      Icons.dashboard_rounded,
      () => widget.workspace(4),
    ),
    caption('Ctrl+Alt+I · Рабочая панель      Esc · Назад'),
  ];
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.monitor.available,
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
                  tooltip: 'К островку',
                  onPressed: widget.close,
                  icon: Icon(
                    Icons.arrow_back_rounded,
                    color: c.accent,
                    size: 20,
                  ),
                ),
                txt('Настройки', size: 18, bold: true),
                const Spacer(),
                txt('IslandBot  0.5.6', color: c.muted, size: 12),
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
                        width: roomy ? 178 : 46,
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
                                              txt(
                                                s.$1,
                                                color: i == page
                                                    ? c.accent
                                                    : c.muted,
                                                bold: true,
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
                                    'Отмена',
                                    () => setState(() => confirm = null),
                                  ),
                                  const SizedBox(width: 10),
                                  button('Подтвердить', () {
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
                                    _ => general(),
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
