import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'codex_events.dart';
import 'preferences.dart';

enum _Filter { all, active, history, pinned }

String _clip(String text, int limit) => text.length <= limit
    ? text
    : String.fromCharCodes(text.runes.take(limit)) + '…';

String _time(DateTime timestamp) {
  final t = timestamp.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return [t.hour, t.minute, t.second].map(two).join(':');
}

class _Step {
  const _Step(this.at, this.text, this.comment);
  final DateTime at;
  final String text;
  final bool comment;
}

class _Task {
  _Task(this.id, this.number, this.updated);
  final String id;
  final int number;
  DateTime updated;
  DateTime? started, ended;
  String? project;
  String answer = '';
  bool pinned = false, expired = false, interrupted = false;
  bool fromHook = false, trimmed = false;
  final steps = <_Step>[];

  bool get active => ended == null;
  String get title => project ?? 'IslandBot';
  String get status => active
      ? 'В работе'
      : expired
      ? 'Нет обновлений'
      : interrupted
      ? 'Прервана'
      : 'Завершена';
  String get preview {
    if (answer.isNotEmpty)
      return _clip(answer, 160).replaceAll(RegExp(r'\s+'), ' ');
    if (expired) return '30 минут без обновлений';
    if (interrupted) return 'Работа остановлена';
    if (steps.isNotEmpty) return steps.last.text;
    return active ? 'Ожидаю обновления' : 'Доступен только статус';
  }

  void progress(CodexEvent event, DateTime at) {
    final raw =
        (event.comment ? event.progress : event.action ?? event.progress)
            ?.trim();
    if (raw == null || raw.isEmpty) return;
    final text = _clip(raw, 1024);
    if (steps.any(
      (s) => s.at == at && s.comment == event.comment && s.text == text,
    ))
      return;
    final next = _Step(at, text, event.comment);
    final i = steps.indexWhere((s) => s.at.isAfter(at));
    steps.insert(i < 0 ? steps.length : i, next);
    if (steps.length > 96) {
      steps.removeAt(0);
      trimmed = true;
    }
  }
}

/// Memory only. A hook and the local status feed use the same opaque turn id.
class SessionJournal extends ChangeNotifier {
  final _tasks = <String, _Task>{};
  final _removed = <String>{};
  int _number = 0;
  int get activeCount => _tasks.values.where((t) => t.active).length;
  int get length => _tasks.length;

  void _forget(String id) {
    _tasks.remove(id);
    _removed.add(id);
    if (_removed.length > 256) _removed.remove(_removed.first);
  }

  void record(CodexEvent event) {
    if (event.id.isEmpty || _removed.contains(event.id)) return;
    final at = event.at ?? DateTime.now();
    final task = _tasks.putIfAbsent(
      event.id,
      () => _Task(event.id, ++_number, at),
    );
    if (event.project?.trim().isNotEmpty == true) {
      task.project = _clip(event.project!.trim(), 128);
    }
    switch (event.phase) {
      case CodexPhase.started:
        if (task.started == null || at.isBefore(task.started!))
          task.started = at;
      case CodexPhase.progress:
        // The status feed may deliver the last activity after the Stop hook.
        if (task.active || (event.at != null && !at.isAfter(task.ended!))) {
          task.progress(event, at);
          if (at.isAfter(task.updated)) task.updated = at;
        }
      case CodexPhase.interrupted:
      case CodexPhase.completed:
        final answered =
            event.phase == CodexPhase.completed && event.text.trim().isNotEmpty;
        if (task.active || task.expired || answered) {
          final wasExpired = task.expired;
          task.expired = false;
          task.interrupted = event.phase == CodexPhase.interrupted;
          if (task.ended == null || wasExpired || event.at != null)
            task.ended = at;
          task.updated = task.ended!;
          if (answered && (!event.metadata || !task.fromHook)) {
            task.answer = _clip(event.text, 65536);
            task.fromHook = !event.metadata;
          }
        }
    }
    if (_tasks.length > 64) {
      final candidates = _tasks.values.where((t) => !t.pinned).toList()
        ..sort(
          (a, b) => a.active == b.active
              ? a.updated.compareTo(b.updated)
              : a.active
              ? 1
              : -1,
        );
      _forget(candidates.first.id);
    }
    notifyListeners();
  }

  /// The main activity clock calls this after 30 minutes without updates.
  void expire(String id) {
    final task = _tasks[id];
    if (task == null || !task.active) return;
    task.expired = true;
    task.ended = task.updated.add(const Duration(minutes: 30));
    notifyListeners();
  }

  void _pin(_Task task) {
    if (!task.pinned && _tasks.values.where((t) => t.pinned).length >= 16)
      return;
    task.pinned = !task.pinned;
    notifyListeners();
  }

  void _clearPast() {
    for (final t in _tasks.values.toList()) {
      if (!t.active && !t.pinned) _forget(t.id);
    }
    notifyListeners();
  }

  void clear() {
    _tasks.clear();
    _removed.clear();
    _number = 0;
    notifyListeners();
  }

  @override
  void dispose() {
    _tasks.clear();
    _removed.clear();
    super.dispose();
  }
}

class SessionBoard extends StatefulWidget {
  const SessionBoard({super.key, required this.journal, required this.colors});
  final SessionJournal journal;
  final IslandColors colors;

  @override
  State<SessionBoard> createState() => _SessionBoardState();
}

class _SessionBoardState extends State<SessionBoard> {
  final _search = TextEditingController();
  _Filter filter = _Filter.all;
  String? selected;
  bool? showAnswer;
  bool confirm = false;
  Timer? feedback;
  String? copyStatus;
  IslandColors get c => widget.colors;
  SessionJournal get journal => widget.journal;

  @override
  void dispose() {
    feedback?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _select(String? id) {
    FocusScope.of(context).unfocus();
    feedback?.cancel();
    setState(() {
      selected = id;
      confirm = false;
      showAnswer = null;
      copyStatus = null;
    });
  }

  Future<void> _copy(_Task task) async {
    String message;
    try {
      await Clipboard.setData(ClipboardData(text: task.answer));
      message = 'Скопировано';
    } on Exception {
      message = 'Не удалось скопировать';
    }
    if (!mounted || selected != task.id) return;
    setState(() => copyStatus = message);
    feedback?.cancel();
    feedback = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => copyStatus = null);
    });
  }

  Widget label(
    String text, {
    Color? color,
    bool bold = false,
    double size = 13,
  }) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: color ?? c.text,
      fontSize: size,
      height: 1.25,
      fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
    ),
  );

  Widget icon(IconData icon, String tip, VoidCallback? tap, {Color? color}) =>
      IconButton(
        onPressed: tap,
        tooltip: tip,
        icon: Icon(icon, size: 18),
        style: IconButton.styleFrom(
          foregroundColor: color ?? c.muted,
          disabledForegroundColor: c.muted.withValues(alpha: 0.45),
          minimumSize: const Size.square(34),
          padding: const EdgeInsets.all(7),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );

  Widget pin(_Task t) {
    final full =
        !t.pinned &&
        journal._tasks.values.where((row) => row.pinned).length >= 16;
    return icon(
      t.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
      full
          ? 'Можно закрепить до 16 задач'
          : t.pinned
          ? 'Открепить задачу'
          : 'Закрепить задачу',
      full ? null : () => journal._pin(t),
      color: t.pinned ? c.accent : c.muted,
    );
  }

  Widget pill(String title, bool active, VoidCallback onTap) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: active ? c.accent.withValues(alpha: 0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 32,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: label(
                  title,
                  color: active ? c.accent : c.muted,
                  bold: active,
                  size: 12,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  List<_Task> _results() {
    final q = _search.text.trim().toLowerCase();
    bool match(String s) => s.toLowerCase().contains(q);
    final tasks = journal._tasks.values.where((t) {
      final included = switch (filter) {
        _Filter.all => true,
        _Filter.active => t.active,
        _Filter.history => !t.active,
        _Filter.pinned => t.pinned,
      };
      return included &&
          (q.isEmpty ||
              match(t.title) ||
              match('#' + t.number.toString()) ||
              match(t.answer) ||
              t.steps.any((s) => match(s.text)));
    }).toList();
    return tasks..sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      if (a.active != b.active) return a.active ? -1 : 1;
      final byDate = b.updated.compareTo(a.updated);
      return byDate == 0 ? b.number.compareTo(a.number) : byDate;
    });
  }

  Widget _row(_Task t) {
    final tone = t.active ? c.accent : c.muted;
    final glyph = t.active
        ? Icons.timelapse_rounded
        : t.expired
        ? Icons.history_rounded
        : t.interrupted
        ? Icons.stop_circle_outlined
        : Icons.check_circle_outline_rounded;
    return Material(
      key: ValueKey(t.id),
      color: c.panel,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: () => _select(t.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(11, 9, 5, 9),
          child: Row(
            children: [
              Icon(glyph, size: 20, color: tone),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: label(
                            t.title + '  #' + t.number.toString(),
                            bold: true,
                            size: 14,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(child: label(t.status, color: tone, size: 12)),
                        const SizedBox(width: 9),
                        label(_time(t.updated), size: 11, color: c.muted),
                      ],
                    ),
                    const SizedBox(height: 5),
                    label(t.preview, color: c.muted),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              pin(t),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list() {
    final tasks = _results();
    final hasPast = journal._tasks.values.any((t) => !t.active && !t.pinned);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() => confirm = false),
                style: TextStyle(fontSize: 14, color: c.text),
                cursorColor: c.accent,
                decoration: InputDecoration(
                  hintText: 'Поиск по проектам и ответам',
                  hintStyle: TextStyle(fontSize: 13, color: c.muted),
                  isDense: true,
                  filled: true,
                  fillColor: c.panel,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 11,
                    horizontal: 12,
                  ),
                  border: OutlineInputBorder(
                    borderSide: BorderSide.none,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: c.muted,
                    size: 19,
                  ),
                  prefixIconConstraints: const BoxConstraints(minWidth: 38),
                  suffixIconConstraints: const BoxConstraints(minWidth: 34),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : icon(
                          Icons.close_rounded,
                          'Очистить поиск',
                          () => setState(_search.clear),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            icon(
              Icons.delete_sweep_outlined,
              'Очистить историю',
              hasPast ? () => setState(() => confirm = !confirm) : null,
            ),
          ],
        ),
        const SizedBox(height: 7),
        if (confirm && hasPast)
          Row(
            children: [
              Expanded(
                child: label('Удалить завершённые без закрепления?', size: 12),
              ),
              TextButton(
                onPressed: () => setState(() => confirm = false),
                child: label('Нет', color: c.muted),
              ),
              TextButton(
                onPressed: () {
                  setState(() => confirm = false);
                  journal._clearPast();
                },
                child: label('Удалить', color: c.accent, bold: true),
              ),
            ],
          )
        else
          Row(
            children: [
              for (final f in _Filter.values)
                pill(
                  switch (f) {
                    _Filter.all => 'Все · ' + journal.length.toString(),
                    _Filter.active =>
                      'В работе · ' + journal.activeCount.toString(),
                    _Filter.history => 'История',
                    _Filter.pinned => 'Закреплено',
                  },
                  filter == f,
                  () => setState(() => filter = f),
                ),
            ],
          ),
        const SizedBox(height: 8),
        Expanded(
          child: tasks.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.forum_outlined, color: c.muted, size: 30),
                      const SizedBox(height: 10),
                      label(
                        journal.length == 0
                            ? 'Здесь появятся задачи Codex'
                            : 'Нет подходящих задач',
                        bold: true,
                        size: 15,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        journal.length == 0
                            ? 'История хранится только до закрытия IslandBot.'
                            : filter == _Filter.pinned && _search.text.isEmpty
                            ? 'Закрепите задачу кнопкой справа от неё.'
                            : 'Измените запрос или выберите другой фильтр.',
                        style: TextStyle(color: c.muted, fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  key: PageStorageKey((filter, _search.text)),
                  padding: EdgeInsets.zero,
                  itemCount: tasks.length,
                  itemBuilder: (_, i) => _row(tasks[i]),
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                ),
        ),
      ],
    );
  }

  Widget _line(DateTime at, String title, bool prominent) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: label(_time(at), color: c.muted, size: 12),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 5, 9, 0),
          child: Icon(
            Icons.circle,
            color: prominent ? c.accent : c.muted,
            size: 6,
          ),
        ),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: prominent ? c.text : c.muted,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _details(_Task t) {
    final answer = t.answer.isNotEmpty && (showAnswer ?? true);
    return Column(
      children: [
        Row(
          children: [
            icon(
              Icons.arrow_back_rounded,
              'К списку задач',
              () => _select(null),
              color: c.accent,
            ),
            const SizedBox(width: 5),
            Expanded(
              child: label(
                t.title + '  #' + t.number.toString(),
                size: 15,
                bold: true,
              ),
            ),
            Flexible(
              child: label(
                t.status,
                color: t.active ? c.accent : c.muted,
                size: 12,
              ),
            ),
            pin(t),
            if (t.answer.isNotEmpty)
              icon(
                Icons.copy_rounded,
                'Скопировать ответ',
                () => _copy(t),
                color: c.accent,
              ),
          ],
        ),
        const SizedBox(height: 7),
        Row(
          children: [
            if (t.answer.isNotEmpty)
              pill('Ответ', answer, () => setState(() => showAnswer = true)),
            pill(
              'Ход работы · ' + t.steps.length.toString(),
              !answer,
              () => setState(() => showAnswer = false),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (copyStatus != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: label(copyStatus!, color: c.accent),
          ),
        Expanded(
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: c.panel,
              borderRadius: BorderRadius.circular(14),
            ),
            padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
            child: answer
                ? SingleChildScrollView(
                    key: ValueKey(('answer', t.id)),
                    child: SelectableText(
                      t.answer,
                      style: TextStyle(
                        color: c.text,
                        fontSize: 14,
                        height: 1.48,
                      ),
                    ),
                  )
                : ListView(
                    key: ValueKey(('steps', t.id)),
                    padding: EdgeInsets.zero,
                    children: [
                      if (t.started != null)
                        _line(t.started!, 'Начало работы', true),
                      if (t.trimmed)
                        label(
                          'Показаны последние 96 шагов',
                          color: c.muted,
                          size: 12,
                        ),
                      for (final step in t.steps)
                        _line(step.at, step.text, step.comment),
                      if (t.ended != null)
                        _line(
                          t.ended!,
                          t.expired
                              ? '30 минут без обновлений'
                              : t.interrupted
                              ? 'Задача прервана'
                              : t.answer.isEmpty
                              ? 'Завершена. Текст ответа недоступен.'
                              : 'Ответ готов',
                          true,
                        ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.25,
    child: Material(
      color: c.background,
      child: ListenableBuilder(
        listenable: journal,
        builder: (_, _) {
          final task = journal._tasks[selected];
          return task == null ? _list() : _details(task);
        },
      ),
    ),
  );
}
