import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'focus_timer.dart';
import 'media_panel.dart';
import 'widget_layout.dart';

const tileLabels = {
  TileKind.music: ('Музыка', Icons.graphic_eq_rounded),
  TileKind.clock: ('Часы', Icons.schedule_rounded),
  TileKind.calendar: ('Календарь', Icons.calendar_month_rounded),
  TileKind.focus: ('Фокус', Icons.timelapse_rounded),
  TileKind.codex: ('Codex', Icons.terminal_rounded),
  TileKind.notes: ('Заметки', Icons.edit_note_rounded),
  TileKind.files: ('Файлы', Icons.folder_open_rounded),
  TileKind.clipboard: ('Буфер', Icons.content_paste_rounded),
};
const months = [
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
const days = [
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
    required this.recording,
  });
  final DateTime now;
  final FocusTimer timer;
  final MediaController player;
  final VoidCallback toggleTimer;
  final ValueChanged<TileKind> open;
  final String project, task, lastFile;
  final int tasks, pocket, copies;
  final bool recording;
}

class LiveTile extends StatelessWidget {
  const LiveTile({
    super.key,
    required this.spec,
    required this.data,
    required this.note,
    required this.onTap,
  });
  final TileSpec spec;
  final TileData data;
  final String note;
  final VoidCallback onTap;
  Color get ink =>
      spec.fill == TileFill.photo || spec.background.computeLuminance() < .22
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
                                    ? ['П', 'В', 'С', 'Ч', 'П', 'С', 'В'][col]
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
    final duration = (track?['duration'] as num?)?.toDouble() ?? 0;
    final position = (track?['position'] as num?)?.toDouble() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tall)
          Expanded(
            child: Center(
              child: MediaArtwork(track: track, accent: tint, size: 130),
            ),
          ),
        Row(
          children: [
            if (!tall && wide) ...[
              MediaArtwork(track: track, accent: tint, size: 56),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label(
                    track?['title']?.toString() ?? 'Музыка',
                    wide ? 18 : 15,
                    weight: FontWeight.w700,
                  ),
                  const SizedBox(height: 4),
                  label(
                    track?['artist']?.toString() ?? 'Открыть Spotify',
                    12,
                    color: sub,
                  ),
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
                    ? (playing ? 'Пауза' : 'Воспроизвести')
                    : key == 'next'
                    ? 'Следующий'
                    : 'Предыдущий',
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
        smallTitle('Фокус', Icons.timelapse_rounded),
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
              timer.running ? 'Приостановить фокус' : 'Начать фокус',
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
              ? 'Готово'
              : timer.running
              ? 'Таймер запущен'
              : timer.minutes.toString() + ' мин',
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
    final (heading, detail) = switch (k) {
      TileKind.codex => (
        data.project.isEmpty ? 'Codex' : data.project,
        data.task.isEmpty ? 'Открыть сессии' : data.task,
      ),
      TileKind.files => (
        data.pocket == 0 ? 'Карман пуст' : data.lastFile,
        'Файлов · ' + data.pocket.toString(),
      ),
      TileKind.notes => (
        note.isEmpty ? 'Новая заметка' : note,
        'Открыть заметки',
      ),
      _ => (
        data.recording ? data.copies.toString() + ' в истории' : 'История',
        'Открыть буфер',
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: smallTitle(meta.$1, meta.$2)),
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
