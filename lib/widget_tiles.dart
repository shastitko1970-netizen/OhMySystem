import 'l10n.dart';

import 'dart:io';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'focus_timer.dart';
import 'media_panel.dart';
import 'widget_layout.dart';
import 'widget_utilities.dart';
export 'widget_utilities.dart' show isUtilityTile, openUtilityTile;

Map<TileKind, (String, IconData)> get tileLabels => ukrainian
    ? const {
        TileKind.music: ('Музика', Icons.graphic_eq_rounded),
        TileKind.clock: ('Годинник', Icons.schedule_rounded),
        TileKind.calendar: ('Календар', Icons.calendar_month_rounded),
        TileKind.focus: ('Фокус', Icons.timelapse_rounded),
        TileKind.codex: ('Codex', Icons.terminal_rounded),
        TileKind.notes: ('Нотатки', Icons.edit_note_rounded),
        TileKind.files: ('Файли', Icons.folder_open_rounded),
        TileKind.clipboard: ('Буфер', Icons.content_paste_rounded),
        TileKind.system: ('Система', Icons.monitor_heart_outlined),
        TileKind.battery: ('Батарея', Icons.battery_std_rounded),
        TileKind.volume: ('Гучність', Icons.volume_up_rounded),
        TileKind.telegram: ('Telegram', Icons.send_rounded),
        TileKind.gmail: ('Gmail', Icons.mail_outline_rounded),
        TileKind.drive: ('Google Drive', Icons.cloud_outlined),
        TileKind.agenda: ('Google Calendar', Icons.event_outlined),
        TileKind.calculator: ('Windows', Icons.apps_rounded),
        TileKind.dictation: ('Диктування', Icons.mic_none_rounded),
        TileKind.projects: ('Проєкти', Icons.workspaces_outline),
      }
    : english
    ? const {
        TileKind.music: ('Music', Icons.graphic_eq_rounded),
        TileKind.clock: ('Clock', Icons.schedule_rounded),
        TileKind.calendar: ('Calendar', Icons.calendar_month_rounded),
        TileKind.focus: ('Focus', Icons.timelapse_rounded),
        TileKind.codex: ('Codex', Icons.terminal_rounded),
        TileKind.notes: ('Notes', Icons.edit_note_rounded),
        TileKind.files: ('Files', Icons.folder_open_rounded),
        TileKind.clipboard: ('Clipboard', Icons.content_paste_rounded),
        TileKind.system: ('System', Icons.monitor_heart_outlined),
        TileKind.battery: ('Battery', Icons.battery_std_rounded),
        TileKind.volume: ('Volume', Icons.volume_up_rounded),
        TileKind.telegram: ('Telegram', Icons.send_rounded),
        TileKind.gmail: ('Gmail', Icons.mail_outline_rounded),
        TileKind.drive: ('Google Drive', Icons.cloud_outlined),
        TileKind.agenda: ('Google Calendar', Icons.event_outlined),
        TileKind.calculator: ('Windows', Icons.apps_rounded),
        TileKind.dictation: ('Dictation', Icons.mic_none_rounded),
        TileKind.projects: ('Projects', Icons.workspaces_outline),
      }
    : const {
        TileKind.music: ('Музыка', Icons.graphic_eq_rounded),
        TileKind.clock: ('Часы', Icons.schedule_rounded),
        TileKind.calendar: ('Календарь', Icons.calendar_month_rounded),
        TileKind.focus: ('Фокус', Icons.timelapse_rounded),
        TileKind.codex: ('Codex', Icons.terminal_rounded),
        TileKind.notes: ('Заметки', Icons.edit_note_rounded),
        TileKind.files: ('Файлы', Icons.folder_open_rounded),
        TileKind.clipboard: ('Буфер', Icons.content_paste_rounded),
        TileKind.system: ('Система', Icons.monitor_heart_outlined),
        TileKind.battery: ('Батарея', Icons.battery_std_rounded),
        TileKind.volume: ('Громкость', Icons.volume_up_rounded),
        TileKind.telegram: ('Telegram', Icons.send_rounded),
        TileKind.gmail: ('Gmail', Icons.mail_outline_rounded),
        TileKind.drive: ('Google Drive', Icons.cloud_outlined),
        TileKind.agenda: ('Google Calendar', Icons.event_outlined),
        TileKind.calculator: ('Windows', Icons.apps_rounded),
        TileKind.dictation: ('Диктовка', Icons.mic_none_rounded),
        TileKind.projects: ('Проекты', Icons.workspaces_outline),
      };
List<String> get months => ukrainian
    ? const [
        'січня',
        'лютого',
        'березня',
        'квітня',
        'травня',
        'червня',
        'липня',
        'серпня',
        'вересня',
        'жовтня',
        'листопада',
        'грудня',
      ]
    : english
    ? const [
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December',
      ]
    : const [
        'января',
        'февраля',
        'марта',
        'апреля',
        'мая',
        'июня',
        'июля',
        'августа',
        'сентября',
        'октября',
        'ноября',
        'декабря',
      ];
List<String> get days => ukrainian
    ? const [
        'Понеділок',
        'Вівторок',
        'Середа',
        'Четвер',
        'П’ятниця',
        'Субота',
        'Неділя',
      ]
    : english
    ? const [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ]
    : const [
        'Понедельник',
        'Вторник',
        'Среда',
        'Четверг',
        'Пятница',
        'Суббота',
        'Воскресенье',
      ];

class TileData {
  const TileData({
    required this.now,
    required this.timer,
    required this.player,
    required this.toggleTimer,
    required this.open,
    required this.project,
    required this.task,
    required this.tasks,
    required this.pocket,
    required this.lastFile,
    required this.copies,
    this.telegramCount = 0,
    this.telegramReady = false,
    this.reminder = '',
    this.agentName = 'Codex',
    this.voicePhase = 'idle',
    this.voiceRecent = false,
    this.projectsCount = 0,
    required this.recording,
  });
  final DateTime now;
  final FocusTimer timer;
  final MediaController player;
  final VoidCallback toggleTimer;
  final ValueChanged<TileKind> open;
  final String project, task, lastFile, agentName;
  final int tasks, pocket, copies, telegramCount;
  final bool telegramReady;
  final String reminder;
  final String voicePhase;
  final bool voiceRecent;
  final int projectsCount;
  final bool recording;
}

class LiveTile extends StatelessWidget {
  const LiveTile({
    super.key,
    required this.spec,
    this.active = true,
    required this.data,
    required this.note,
    required this.onTap,
  });
  final TileSpec spec;
  final bool active;
  bool get cover =>
      spec.kind == TileKind.music && spec.fill == TileFill.artwork;
  final TileData data;
  final String note;
  final VoidCallback onTap;
  Color get ink =>
      spec.fill == TileFill.photo ||
          cover ||
          spec.background.computeLuminance() < .22
      ? Colors.white
      : const Color(0xff12131a);
  Color get sub => ink.withValues(alpha: .72);
  Color get tint => spec.tint;
  Widget label(
    String value,
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w500,
    int lines = 1,
  }) => Text(
    value,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontFamily: 'Segoe UI',
      height: 1.15,
      fontSize: size,
      fontWeight: weight,
      color: color ?? ink,
    ),
  );
  Widget smallButton(
    String title,
    IconData icon,
    VoidCallback? cb, {
    bool primary = false,
  }) => Tooltip(
    message: title,
    child: SizedBox.square(
      dimension: primary ? 36 : 31,
      child: IconButton(
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          backgroundColor: primary ? tint : Colors.transparent,
        ),
        onPressed: cb,
        icon: Icon(
          icon,
          size: primary ? 23 : 20,
          color: cb == null
              ? sub
              : primary
              ? (tint.computeLuminance() > .4 ? Colors.black : Colors.white)
              : ink,
        ),
      ),
    ),
  );
  Widget smallTitle(String title, IconData icon) => Row(
    children: [
      Icon(icon, color: tint, size: 17),
      const SizedBox(width: 6),
      Expanded(
        child: label(title, 13, color: tint, weight: FontWeight.w600),
      ),
    ],
  );
  Widget clock(bool tall) {
    final t = data.now;
    String two(int i) => i.toString().padLeft(2, '0');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        label(days[t.weekday - 1], 13, weight: FontWeight.w600),
        const SizedBox(height: 4),
        FittedBox(
          child: label(
            two(t.hour) + ':' + two(t.minute),
            tall ? 78 : 42,
            weight: FontWeight.w600,
          ),
        ),
        const Spacer(),
        label(t.day.toString() + ' ' + months[t.month - 1], 13),
      ],
    );
  }

  Widget calendar(bool tall) {
    final t = data.now;
    final first = DateTime(t.year, t.month).weekday - 1;
    final last = DateTime(t.year, t.month + 1, 0).day;
    final rows = ((last + first) / 7).ceil();
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: label(
                t.day.toString() + ' ' + months[t.month - 1],
                tall ? 20 : 14,
                color: tint,
                weight: FontWeight.w700,
              ),
            ),
            label(t.year.toString(), 12, color: sub),
          ],
        ),
        const SizedBox(height: 6),
        for (var row = -1; row < rows; row++)
          Expanded(
            child: Row(
              children: [
                for (int col = 0; col < 7; col++)
                  Expanded(
                    child: Center(
                      child: Builder(
                        builder: (_) {
                          int day = row * 7 + col - first + 1;
                          final today = day == t.day;
                          return Container(
                            alignment: Alignment.center,
                            decoration: today
                                ? BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: tint,
                                  )
                                : null,
                            child: FittedBox(
                              child: label(
                                row < 0
                                    ? (ukrainian
                                          ? const [
                                              "П",
                                              "В",
                                              "С",
                                              "Ч",
                                              "П",
                                              "С",
                                              "Н",
                                            ]
                                          : english
                                          ? const [
                                              'M',
                                              'T',
                                              'W',
                                              'T',
                                              'F',
                                              'S',
                                              'S',
                                            ]
                                          : const [
                                              'П',
                                              'В',
                                              'С',
                                              'Ч',
                                              'П',
                                              'С',
                                              'В',
                                            ])[col]
                                    : day < 1 || day > last
                                    ? ''
                                    : day.toString(),
                                tall ? 16 : 10.5,
                                color: today
                                    ? (tint.computeLuminance() > .4
                                          ? Colors.black
                                          : Colors.white)
                                    : row < 0 || col >= 5
                                    ? sub
                                    : ink,
                                weight: today
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget music(bool wide, bool tall) {
    final player = data.player, track = player.track;
    final playing = track?['playing'] == true;
    final subtitle = track?['subtitle']?.toString().trim() ?? '';
    final showSubtitle =
        spec.showSubtitle &&
        subtitle.isNotEmpty &&
        subtitle != track?['artist'] &&
        subtitle != track?['title'];
    final duration = (track?['duration'] as num?)?.toDouble() ?? 0;
    final position = (track?['position'] as num?)?.toDouble() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tall && cover) const Spacer(),
        if (tall && !cover)
          Expanded(
            child: Center(
              child: MediaArtwork(track: track, accent: tint, size: 130),
            ),
          ),
        Row(
          children: [
            if (!tall && wide && !cover) ...[
              MediaArtwork(track: track, accent: tint, size: 56),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label(
                    track?['title']?.toString() ?? tr('Музыка', 'Music'),
                    wide ? 18 : 15,
                    weight: FontWeight.w700,
                  ),
                  const SizedBox(height: 4),
                  label(
                    track?['artist']?.toString() ??
                        tr('Открыть Spotify', 'Open Spotify'),
                    12,
                    color: sub,
                  ),
                  if (showSubtitle) ...[
                    const SizedBox(height: 3),
                    label(subtitle, 11, color: ink, lines: tall ? 2 : 1),
                  ],
                ],
              ),
            ),
            if (wide) Icon(Icons.graphic_eq_rounded, size: 24, color: tint),
          ],
        ),
        if (!tall) const Spacer() else const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: LinearProgressIndicator(
            value: duration > 0 ? (position / duration).clamp(0, 1) : 0,
            minHeight: 3,
            backgroundColor: ink.withValues(alpha: .14),
            color: tint,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final key in ['previous', 'toggle', 'next']) ...[
              if (key != 'previous') SizedBox(width: wide ? 12 : 2),
              smallButton(
                key == 'toggle'
                    ? (playing
                          ? tr('Пауза', 'Pause')
                          : tr('Воспроизвести', 'Play'))
                    : key == 'next'
                    ? tr('Следующий', 'Next')
                    : tr('Предыдущий', 'Previous'),
                key == 'toggle'
                    ? (playing ? Icons.pause_rounded : Icons.play_arrow_rounded)
                    : key == 'next'
                    ? Icons.skip_next_rounded
                    : Icons.skip_previous_rounded,
                track?[{
                              'toggle': 'canToggle',
                              'previous': 'canPrevious',
                              'next': 'canNext',
                            }[key]] ==
                            true &&
                        !player.busy
                    ? () => player.request(key)
                    : null,
                primary: key == 'toggle',
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget focus(bool tall) {
    final timer = data.timer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        smallTitle(tr('Фокус', 'Focus'), Icons.timelapse_rounded),
        const Spacer(),
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  child: label(
                    timer.label,
                    tall ? 62 : 31,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 5),
            smallButton(
              timer.running
                  ? tr('Приостановить фокус', 'Pause focus')
                  : tr('Начать фокус', 'Start focus'),
              timer.running ? Icons.pause_rounded : Icons.play_arrow_rounded,
              data.toggleTimer,
              primary: true,
            ),
          ],
        ),
        const Spacer(),
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: LinearProgressIndicator(
            minHeight: 4,
            value: 1 - timer.remaining.inMilliseconds / (timer.minutes * 60000),
            backgroundColor: ink.withValues(alpha: .14),
            color: tint,
          ),
        ),
        const SizedBox(height: 8),
        label(
          timer.done
              ? tr('Готово', 'Done')
              : timer.running
              ? tr('Таймер запущен', 'Timer running')
              : timer.minutes.toString() + tr(' мин', ' min'),
          12,
          color: sub,
        ),
      ],
    );
  }

  Widget content(bool wide, bool tall) {
    final k = spec.kind;
    if (k == TileKind.clock) return clock(tall);
    if (k == TileKind.calendar) return calendar(tall);
    if (k == TileKind.music) return music(wide, tall);
    if (k == TileKind.focus) return focus(tall);
    final meta = tileLabels[k]!;
    if (isUtilityTile(k))
      return WindowsTile(
        kind: k,
        tint: tint,
        ink: ink,
        active: active,
        title: smallTitle(meta.$1, meta.$2),
        tall: tall,
      );
    final (heading, detail) = switch (k) {
      TileKind.telegram => (
        data.telegramReady
            ? '${data.telegramCount}'
            : tr('Подключить', 'Connect', 'Підключити'),
        tr('Непрочитанные · чаты', 'Unread · chats', 'Непрочитані · чати'),
      ),
      TileKind.gmail => (
        tr('Входящие', 'Inbox', 'Вхідні'),
        tr('Найти письмо', 'Find email', 'Знайти лист'),
      ),
      TileKind.drive => (
        tr('Мой диск', 'My Drive', 'Мій диск'),
        tr('Найти файл', 'Find a file', 'Знайти файл'),
      ),
      TileKind.agenda => (
        data.reminder.isEmpty
            ? tr('События', 'Events', 'Події')
            : data.reminder,
        tr('Открыть календарь', 'Open calendar', 'Відкрити календар'),
      ),
      TileKind.codex => (
        data.project.isEmpty ? data.agentName : data.project,
        data.task.isEmpty ? tr('Открыть сессии', 'Open sessions') : data.task,
      ),
      TileKind.files => (
        data.pocket == 0 ? tr('Карман пуст', 'Pocket is empty') : data.lastFile,
        tr('Файлов · ', 'Files · ') + data.pocket.toString(),
      ),
      TileKind.notes => (
        note.isEmpty ? tr('Новая заметка', 'New note') : note,
        tr('Открыть заметки', 'Open notes'),
      ),
      TileKind.dictation => (
        switch (data.voicePhase) {
          'recording' => tr('Идёт запись', 'Listening', 'Триває запис'),
          'processing' => tr(
            'Распознавание…',
            'Transcribing…',
            'Розпізнавання…',
          ),
          'polishing' => tr(
            'Правка текста…',
            'Proofreading…',
            'Редагування тексту…',
          ),
          'retry' => tr('Забрать текст', 'Recover text', 'Забрати текст'),
          _ =>
            data.voiceRecent
                ? tr(
                    'Последний результат',
                    'Latest result',
                    'Останній результат',
                  )
                : tr('Локально', 'Local', 'Локально'),
        },
        data.voiceRecent &&
                !{
                  'recording',
                  'processing',
                  'polishing',
                }.contains(data.voicePhase)
            ? tr(
                'Открыть расшифровку',
                'Review transcript',
                'Відкрити розшифрування',
              )
            : tr(
                'Настройки диктовки',
                'Dictation settings',
                'Налаштування диктування',
              ),
      ),
      TileKind.projects => (
        data.projectsCount > 0
            ? data.projectsCount.toString()
            : tr('Рабочее пространство', 'Workspace', 'Робочий простір'),
        tr('Открыть проекты', 'Open projects', 'Відкрити проєкти'),
      ),
      _ => (
        data.recording
            ? data.copies.toString() + tr(' в истории', ' in history')
            : tr('История', 'History'),
        tr('Открыть буфер', 'Open clipboard'),
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: smallTitle(
                k == TileKind.codex ? data.agentName : meta.$1,
                meta.$2,
              ),
            ),
            if (k == TileKind.codex && data.tasks > 0)
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
              ),
          ],
        ),
        const SizedBox(height: 9),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: label(
              heading,
              tall
                  ? 27
                  : wide
                  ? 21
                  : 16,
              weight: FontWeight.w600,
              lines: tall ? 5 : 2,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(child: label(detail, 12, color: sub)),
            Icon(Icons.arrow_forward_rounded, size: 15, color: sub),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bg = spec.background;
    final bytes = cover ? (data.player.track?['artwork']) : null;
    final photo = spec.fill == TileFill.photo && spec.photo.isNotEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(19),
      child: Material(
        color: bg,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (spec.fill == TileFill.glow)
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(.91, -1.5),
                      radius: 1.5,
                      colors: [
                        tint.withValues(alpha: .36),
                        tint.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              if (spec.fill == TileFill.landscape)
                CustomPaint(painter: _Horizon(bg, tint)),
              if (cover) ...[
                if (bytes is Uint8List &&
                    bytes.isNotEmpty &&
                    bytes.length <= 2 * 1024 * 1024)
                  Image.memory(
                    bytes,
                    cacheWidth: 640,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) =>
                        CustomPaint(painter: _Horizon(bg, tint)),
                  )
                else
                  CustomPaint(painter: _Horizon(bg, tint)),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x99000000),
                        Color(0x55000000),
                        Color(0xd9000000),
                      ],
                    ),
                  ),
                ),
              ],
              if (photo) ...[
                Image.file(
                  File(spec.photo),
                  fit: BoxFit.cover,
                  cacheWidth: 820,
                  errorBuilder: (_, _, _) =>
                      const Center(child: Icon(Icons.broken_image_outlined)),
                ),
                const ColoredBox(color: Color(0x80000000)),
              ],
              Padding(
                padding: const EdgeInsets.all(14),
                child: LayoutBuilder(
                  builder: (_, b) =>
                      content(b.maxWidth > 222, b.maxHeight > 215),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Horizon extends CustomPainter {
  _Horizon(this.bg, this.sun);
  final Color bg, sun;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final center = Offset(w * .72, h * .64);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          colors: [sun.withValues(alpha: .7), sun.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: h * .68)),
    );
    canvas.drawCircle(center, math.min(w, h) * .15, Paint()..color = sun);
    for (int i = 0; i < 3; i++) {
      final y = h * (.58 + i * .11);
      final path = Path()
        ..moveTo(0, y)
        ..cubicTo(w * .27, y + h * .18, w * .63, y - h * .21, w, y + h * .025)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(
        path,
        Paint()..color = Color.lerp(bg, sun, .22 - i * .1)!,
      );
    }
  }

  @override
  bool shouldRepaint(_Horizon old) => old.bg != bg || old.sun != sun;
}

/// Width beyond the core 380 logical pixels. On narrow screens only the
/// side strip scrolls, leaving the current activity and its controls in place.
double pinnedSideWidth(int count, double panelWidth) {
  if (count <= 0 || panelWidth < 500) return 0;
  final requested = switch (count) {
    1 => 248.0,
    2 => 382.0,
    _ => 436.0,
  };
  return math.min(requested, panelWidth - 380);
}

class SidePins extends StatefulWidget {
  const SidePins({
    super.key,
    required this.pins,
    required this.tiles,
    required this.data,
    required this.note,
    required this.open,
  });
  final List<TileKind> pins;
  final List<TileSpec> tiles;
  final TileData data;
  final String note;
  final ValueChanged<TileKind> open;
  @override
  State<SidePins> createState() => _SidePinsState();
}

class _SidePinsState extends State<SidePins> {
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void page(int direction, double step) {
    if (!scroll.hasClients) return;
    final target = (scroll.offset + direction * step).clamp(
      0.0,
      scroll.position.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(target);
      return;
    }
    scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  Widget arrow(int direction, double step) => SizedBox(
    width: 35,
    height: 24,
    child: IconButton(
      padding: EdgeInsets.zero,
      tooltip: direction < 0
          ? tr('Предыдущий виджет', 'Previous widget')
          : tr('Следующий виджет', 'Next widget'),
      icon: Icon(
        direction < 0
            ? Icons.chevron_left_rounded
            : Icons.chevron_right_rounded,
        size: 19,
      ),
      onPressed: () => page(direction, step),
    ),
  );
  @override
  Widget build(BuildContext context) {
    if (widget.pins.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 12, 12),
      child: LayoutBuilder(
        builder: (_, b) {
          const gap = 8.0;
          // Three fitted cards can share the remaining width beside Little One.
          final visible = ((b.maxWidth + gap) / 114).floor().clamp(
            1,
            widget.pins.length,
          );
          final paged = visible < widget.pins.length;
          final step = (b.maxWidth + gap) / visible;
          return Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  controller: scroll,
                  scrollDirection: Axis.horizontal,
                  physics: paged ? null : const NeverScrollableScrollPhysics(),
                  child: Row(
                    children: [
                      for (final k in widget.pins) ...[
                        if (k != widget.pins.first) const SizedBox(width: gap),
                        SizedBox(
                          width: step - gap,
                          child: LayoutBuilder(
                            builder: (_, box) {
                              final card = LiveTile(
                                key: ValueKey(k),
                                spec:
                                    widget.tiles
                                        .where((t) => t.kind == k)
                                        .firstOrNull ??
                                    tileDefaults[k]!,
                                data: widget.data,
                                note: widget.note,
                                onTap: () => widget.open(k),
                              );
                              if (box.maxWidth >= 132 && box.maxHeight >= 148)
                                return card;
                              final zoom = math.max(
                                132 / box.maxWidth,
                                148 / box.maxHeight,
                              );
                              return FittedBox(
                                child: SizedBox(
                                  width: box.maxWidth * zoom,
                                  height: box.maxHeight * zoom,
                                  child: card,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (paged)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    arrow(-1, step),
                    const SizedBox(width: 6),
                    arrow(1, step),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
