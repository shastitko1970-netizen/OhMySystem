import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'l10n.dart';
import 'preferences.dart';
import 'voice.dart';
import 'voice_options.dart';

class VoiceStrip extends StatefulWidget {
  const VoiceStrip({
    super.key,
    required this.voice,
    required this.review,
    required this.onReview,
    required this.onClose,
    this.onToggle,
    this.expanded = false,
    this.colors = const IslandColors(),
  });
  final VoiceController voice;
  final bool review, expanded;
  final IslandColors colors;
  final VoidCallback? onToggle;
  final VoidCallback onReview, onClose;
  @override
  State<VoiceStrip> createState() => _VoiceStripState();
}

class _VoiceStripState extends State<VoiceStrip> {
  static const coral = Color(0xffff705f);
  final elapsed = Stopwatch()..start();
  Timer? timer;
  final trace = VoiceTrace();
  Timer? meterClock;
  bool copied = false, original = false, copyFailed = false;

  void refresh() => setState(() {});

  VoiceController get v => widget.voice;
  @override
  void initState() {
    super.initState();
    v.addListener(refresh);
    if (v.phase == 'recording') {
      meterClock = Timer.periodic(const Duration(milliseconds: 40), (clock) {
        if (v.phase != 'recording') return clock.cancel();
        trace.advance(clock.tick, v.frame, v.level);
      });
    }
    if (v.active)
      timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (v.active)
          setState(() {});
        else
          timer?.cancel();
      });
  }

  @override
  void dispose() {
    v.removeListener(refresh);
    timer?.cancel();
    meterClock?.cancel();
    trace.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = v.polishSecondsLeft;
    final sec = remaining ?? elapsed.elapsed.inSeconds;
    final colors = widget.colors;
    final hasAlternate = v.original.isNotEmpty && v.original != v.last;
    final transcript = (original || v.last.isEmpty) && v.original.isNotEmpty
        ? v.original
        : v.last;
    final dest = switch (v.options.target) {
      VoiceTarget.cursor =>
        v.destination.isEmpty
            ? tr('Курсор', 'Cursor', 'Курсор')
            : v.destination,
      VoiceTarget.codex => 'Codex',
      VoiceTarget.note => tr('Заметки', 'Notes', 'Нотатки'),
      VoiceTarget.clipboard => tr('Буфер', 'Clipboard', 'Буфер'),
    };
    final status = switch (v.phase) {
      'done' || 'pastedOnly' =>
        v.polishFallback
            ? tr(
                'Вставлен локальный текст',
                'Local text inserted',
                'Вставлено локальний текст',
              )
            : tr('Вставлено', 'Inserted', 'Вставлено'),
      'saved' => tr('Текст в буфере', 'In clipboard', 'Текст у буфері'),
      'retry' => tr(
        'Не удалось вставить',
        'Could not paste',
        'Не вдалося вставити',
      ),
      'note' => tr('Заметка сохранена', 'Note saved', 'Нотатку збережено'),
      'microphone' => tr(
        'Проверьте микрофон',
        'Check microphone',
        'Перевірте мікрофон',
      ),
      'silence' => tr(
        'Речь не обнаружена',
        'No speech detected',
        'Мовлення не виявлено',
      ),
      'empty' => tr(
        'Пока нет расшифровки',
        'No transcript yet',
        'Ще немає тексту',
      ),
      'engine' => tr('Проверьте TinyASR', 'Check TinyASR', 'Перевірте TinyASR'),
      _ => tr('Ошибка диктовки', 'Dictation failed', 'Помилка диктування'),
    };
    final close = IconButton(
      tooltip: tr('Закрыть', 'Close', 'Закрити'),
      icon: Icon(Icons.close, size: 17, color: colors.muted),
      onPressed: widget.onClose,
    );
    final ok = {'done', 'pastedOnly', 'note', 'saved'}.contains(v.phase);
    return Material(
      color: colors.background,
      textStyle: TextStyle(
        fontFamily: 'Segoe UI',
        color: colors.text,
        fontSize: 13,
      ),
      child: SizedBox(
        width: widget.review
            ? 416
            : v.active
            ? 380
            : 354,
        height: widget.review
            ? 178
            : v.active
            ? 54
            : 62,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: widget.review
              ? Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            original || !hasAlternate
                                ? tr(
                                    'Оригинал диктовки',
                                    'Original transcript',
                                    'Оригінал диктування',
                                  )
                                : tr(
                                    'Готовый текст',
                                    'Processed text',
                                    'Готовий текст',
                                  ),
                          ),
                        ),
                        close,
                      ],
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        child: SelectableText(transcript),
                      ),
                    ),
                    Row(
                      children: [
                        if (hasAlternate)
                          TextButton(
                            onPressed: () => setState(() {
                              original = !original;
                              copied = copyFailed = false;
                            }),
                            child: Text(
                              original
                                  ? tr(
                                      'Готовый текст',
                                      'Processed text',
                                      'Готовий текст',
                                    )
                                  : tr('Оригинал', 'Original', 'Оригінал'),
                            ),
                          ),
                        const Spacer(),
                        TextButton(
                          onPressed: () async {
                            try {
                              await Clipboard.setData(
                                ClipboardData(text: transcript),
                              );
                              if (mounted)
                                setState(() {
                                  copied = true;
                                  copyFailed = false;
                                });
                            } on PlatformException {
                              if (mounted) setState(() => copyFailed = true);
                            }
                          },
                          child: Text(
                            copyFailed
                                ? tr(
                                    'Повторить копирование',
                                    'Retry copy',
                                    'Повторити копіювання',
                                  )
                                : copied
                                ? '✓'
                                : tr('Скопировать', 'Copy', 'Скопіювати'),
                          ),
                        ),
                      ],
                    ),
                  ],
                )
              : v.active
              ? Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: widget.expanded
                            ? tr(
                                'Свернуть остров',
                                'Collapse island',
                                'Згорнути острівець',
                              )
                            : tr(
                                'Открыть остров, продолжая запись',
                                'Open island while recording',
                                'Відкрити острівець під час запису',
                              ),
                        child: InkWell(
                          key: const ValueKey('voice-island'),
                          onTap: widget.onToggle,
                          overlayColor: const WidgetStatePropertyAll(
                            Colors.transparent,
                          ),
                          child: SizedBox(
                            height: 48,
                            child: Row(
                              children: [
                                Icon(
                                  widget.expanded
                                      ? Icons.expand_less_rounded
                                      : Icons.expand_more_rounded,
                                  size: 17,
                                  color: colors.muted,
                                ),
                                const SizedBox(width: 6),
                                const Icon(Icons.circle, color: coral, size: 8),
                                const SizedBox(width: 7),
                                SizedBox(
                                  width: 65,
                                  child: Text(
                                    dest,
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1,
                                  ),
                                ),
                                Expanded(
                                  child: v.phase == 'polishing'
                                      ? Text(
                                          tr(
                                            'Правлю текст…',
                                            'Proofreading…',
                                            'Редагую текст…',
                                          ),
                                          textAlign: TextAlign.center,
                                        )
                                      : v.phase == 'processing'
                                      ? Text(
                                          tr(
                                            'Распознаю…',
                                            'Transcribing…',
                                            'Розпізнаю…',
                                          ),
                                          textAlign: TextAlign.center,
                                        )
                                      : RepaintBoundary(
                                          child: CustomPaint(
                                            size: const Size(110, 32),
                                            painter: _Meter(trace),
                                          ),
                                        ),
                                ),
                                const SizedBox(width: 9),
                                SizedBox(
                                  width: 42,
                                  child: Tooltip(
                                    message: remaining == null
                                        ? tr(
                                            'Время записи',
                                            'Recording time',
                                            'Час запису',
                                          )
                                        : tr(
                                            'До вставки локального текста',
                                            'Time left for formatting',
                                            'Час до вставлення локального тексту',
                                          ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: colors.text,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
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
                    const SizedBox(width: 12),
                    if (v.discardPending) ...[
                      TextButton(
                        onPressed: v.requestDiscard,
                        style: TextButton.styleFrom(foregroundColor: coral),
                        child: Text(tr('Удалить?', 'Discard?', 'Видалити?')),
                      ),
                      IconButton(
                        tooltip: tr(
                          'Продолжить',
                          'Keep recording',
                          'Продовжити',
                        ),
                        onPressed: v.keepRecording,
                        icon: Icon(
                          Icons.undo_rounded,
                          size: 18,
                          color: colors.text,
                        ),
                      ),
                    ] else ...[
                      if (v.phase == 'recording')
                        IconButton(
                          tooltip: switch (v.options.target) {
                            VoiceTarget.clipboard => tr(
                              'Завершить и скопировать',
                              'Finish and copy',
                              'Завершити й скопіювати',
                            ),
                            VoiceTarget.note => tr(
                              'Завершить и сохранить заметку',
                              'Finish and save note',
                              'Завершити й зберегти нотатку',
                            ),
                            _ => tr(
                              'Завершить и вставить',
                              'Finish and insert',
                              'Завершити й вставити',
                            ),
                          },
                          style: IconButton.styleFrom(
                            fixedSize: const Size.square(36),
                            minimumSize: const Size.square(36),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: () => v.action('stop'),
                          icon: const Icon(
                            Icons.stop_circle_rounded,
                            color: coral,
                            size: 24,
                          ),
                        ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: v.phase == 'polishing'
                            ? tr(
                                'Вставить без правки',
                                'Use local transcript',
                                'Вставити без правок',
                              )
                            : tr(
                                'Отменить без вставки',
                                'Discard without inserting',
                                'Скасувати без вставлення',
                              ),
                        onPressed: v.requestDiscard,
                        style: IconButton.styleFrom(
                          fixedSize: const Size.square(36),
                          minimumSize: const Size.square(36),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: EdgeInsets.zero,
                        ),
                        icon: Icon(
                          v.phase == 'polishing'
                              ? Icons.skip_next_rounded
                              : Icons.delete_outline_rounded,
                          size: 19,
                          color: colors.muted,
                        ),
                      ),
                    ],
                  ],
                )
              : Row(
                  children: [
                    Icon(
                      ok ? Icons.check_rounded : Icons.info_outline,
                      color: ok ? colors.accent : coral,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        status,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if ({'retry', 'saved'}.contains(v.phase) &&
                        v.last.isNotEmpty)
                      TextButton(
                        onPressed: widget.onReview,
                        child: Text(tr('Показать', 'Review', 'Показати')),
                      ),
                    close,
                  ],
                ),
        ),
      ),
    );
  }
}

// The horizontal axis measures time, independent of microphone callbacks.
class VoiceTrace extends ChangeNotifier {
  final samples = List<double>.filled(30, 0);
  int _tick = 0, _frame = -1, _lastInput = 0;
  void advance(int tick, int frame, double level) {
    final shift = (tick - _tick).clamp(0, samples.length);
    if (shift == 0) return;
    _tick = tick;
    if (frame != _frame) {
      _frame = frame;
      _lastInput = tick;
    }
    // Absorb a single late frame. Missing audio must never freeze the trace.
    final end = samples.length - shift;
    samples.setRange(0, end, samples, shift);
    samples.fillRange(end, samples.length, 0);
    samples.last = tick - _lastInput <= 1 ? level : 0;
    notifyListeners();
  }
}

class _Meter extends CustomPainter {
  _Meter(this.trace) : super(repaint: trace);
  final VoiceTrace trace;
  List<double> get data => trace.samples;
  @override
  void paint(Canvas canvas, Size size) {
    final dx = size.width / data.length, cy = size.height / 2;
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = dx * .57;
    for (var i = 0; i < data.length; i++) {
      final x = dx * (i + .5), h = .45 + data[i] * (cy - 2);
      paint.color = Color.lerp(
        const Color(0xffff705f),
        const Color(0xffffdfbd),
        data[i],
      )!;
      canvas.drawLine(Offset(x, cy - h), Offset(x, cy + h), paint);
    }
  }

  @override
  bool shouldRepaint(_Meter old) => old.trace != trace;
}
