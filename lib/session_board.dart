import 'agents.dart';
import 'task_changes.dart';
import 'l10n.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'codex_events.dart';
import 'codex_thread.dart';
import 'codex_markdown.dart';
import 'history_store.dart';
import 'preferences.dart';

enum _Filter { all, active, attention, history, pinned }

String projectDirectoryKey(String path) =>
    path.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '').toLowerCase();

bool isProjectDirectory(String path) =>
    RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path) &&
    path.length <= 2048 &&
    !path.contains(RegExp(r'[\x00-\x1f]'));

typedef ObservedProject = ({String name, String? path, DateTime updated});
typedef ProjectSession = ({
  String agent,
  String status,
  String? thread,
  String id,
  DateTime updated,
});

String _clip(String text, int limit) => text.length <= limit
    ? text
    : String.fromCharCodes(text.runes.take(limit)) + '…';

String _time(DateTime timestamp) {
  final t = timestamp.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return [t.hour, t.minute, t.second].map(two).join(':');
}

String _when(DateTime timestamp) {
  final t = timestamp.toLocal();
  final now = DateTime.now();
  if (t.year == now.year && t.month == now.month && t.day == now.day) {
    return _time(t);
  }
  final day = t.day.toString().padLeft(2, '0');
  final month = t.month.toString().padLeft(2, '0');
  final year = t.year == now.year ? '' : '.${t.year}';
  return '$day.$month$year  ${_time(t).substring(0, 5)}';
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
  int number;
  DateTime updated;
  DateTime? started, ended;
  String? project, threadId, directory;
  bool detached = false;
  String answer = '';
  bool pinned = false, expired = false, interrupted = false;
  bool fromHook = false, trimmed = false;
  final steps = <_Step>[];
  // Latest edit per path. Neither filenames nor previews go into snapshots.
  final files = <String, TaskChange>{};

  bool get active => ended == null && !detached;
  Assistant get agent => Assistant.forTask(id);
  String get title => agent == Assistant.codex
      ? (project ?? agent.label)
      : project == null || project == agent.label
      ? agent.label
      : '${agent.label} · $project';
  bool attention = false;
  String get status => active && attention
      ? tr("Нужен ответ", "Needs input")
      : active
      ? tr('В работе', 'Working')
      : expired || detached
      ? tr('Нет обновлений', 'No updates')
      : interrupted
      ? tr('Прервана', 'Interrupted')
      : tr('Завершена', 'Completed');
  String get preview {
    if (answer.isNotEmpty)
      return _clip(answer, 160).replaceAll(RegExp(r'\s+'), ' ');
    if (detached)
      return tr(
        'Нет новых событий после перезапуска',
        'No new events since restart',
      );
    if (expired)
      return tr('30 минут без обновлений', 'No updates for 30 minutes');
    if (interrupted) return tr('Работа остановлена', 'Stopped');
    if (steps.isNotEmpty) return steps.last.text;
    return active
        ? tr('Ожидаю обновления', 'Waiting for updates')
        : tr('Доступен только статус', 'Status only');
  }

  Map<String, Object?> snapshot() => {
    'id': id,
    'number': number,
    'updated': updated.microsecondsSinceEpoch,
    'started': started?.microsecondsSinceEpoch,
    'ended': ended?.microsecondsSinceEpoch,
    'project': project,
    'directory': directory,
    'thread': threadId,
    'answer': answer,
    'pinned': pinned,
    'expired': expired,
    'interrupted': interrupted,
    'hook': fromHook,
    'trimmed': trimmed,
    'steps': [
      for (final s in steps) [s.at.microsecondsSinceEpoch, s.text, s.comment],
    ],
  };

  static _Task decode(Object? value) {
    final m = value as Map;
    DateTime time(Object? v) =>
        DateTime.fromMicrosecondsSinceEpoch(v as int, isUtc: true);
    final id = m['id'] as String;
    final number = m['number'] as int;
    final steps = m['steps'] as List;
    if (id.isEmpty || id.length > 128 || number <= 0 || steps.length > 96) {
      throw const FormatException();
    }
    final t = _Task(id, number, time(m['updated']))
      ..started = m['started'] == null ? null : time(m['started'])
      ..ended = m['ended'] == null ? null : time(m['ended'])
      ..project = m['project'] as String?
      ..directory = m['directory'] as String?
      ..threadId = m['thread'] as String?
      ..answer = m['answer'] as String
      ..pinned = m['pinned'] as bool
      ..expired = m['expired'] as bool
      ..interrupted = m['interrupted'] as bool
      ..fromHook = m['hook'] as bool
      ..trimmed = m['trimmed'] as bool;
    // A restored task isn't live until the local Desktop feed confirms it.
    t.detached = t.ended == null;
    for (final step in steps) {
      if (step case [int at, String text, bool comment]) {
        t.steps.add(_Step(time(at), text, comment));
      } else {
        throw const FormatException();
      }
    }
    return t;
  }

  void progress(CodexEvent event, DateTime at) {
    for (final change in event.changes) {
      files.remove(change.path);
      files[change.path] = change;
      if (files.length > 24) files.remove(files.keys.first);
    }
    final raw =
        (event.comment ? event.progress : event.action ?? event.progress)
            ?.trim();
    if (raw == null || raw.isEmpty) return;
    final text = _clip(raw, 1024);
    if (steps.any(
      (s) =>
          s.at.isAtSameMomentAs(at) &&
          s.comment == event.comment &&
          s.text == text,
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

/// A hook and the Desktop feed use the same opaque turn ID. Disk storage is
/// opt-in. The encrypted snapshot itself records the choice to keep history.
class SessionJournal extends ChangeNotifier {
  SessionJournal({HistoryStore? store}) : _store = store;
  HistoryStore? _store;
  bool _enabled = false, _disposed = false, _restoring = false;
  int _revision = 0;
  bool get persistent => _enabled;
  String? storageError;
  Timer? _save;
  final _tasks = <String, _Task>{};
  final _removed = <String>{};
  int _number = 0;
  int get activeCount => _tasks.values.where((t) => t.active).length;
  int get length => _tasks.length;
  int get projectCount => {
    for (final session in _tasks.values)
      if (session.project case final project? when project.isNotEmpty) project,
  }.length;
  String? requested;
  bool requestFiles = false;
  int fileCount(String? id) => _tasks[id]?.files.length ?? 0;
  bool isPinned(String? id) => _tasks[id]?.pinned ?? false;
  bool togglePin(String? id) {
    final task = _tasks[id];
    if (task == null) return false;
    final before = task.pinned;
    _pin(task);
    return before != task.pinned;
  }

  int get waiting => _tasks.values.where((t) => t.active && t.attention).length;
  ({int completed, int projects, int steps}) today(DateTime now) {
    final done = _tasks.values
        .where(
          (t) =>
              !t.interrupted &&
              !t.expired &&
              t.ended != null &&
              DateUtils.isSameDay(t.ended!.toLocal(), now.toLocal()),
        )
        .toList();
    final steps = _tasks.values
        .expand((t) => t.steps)
        .where((s) => DateUtils.isSameDay(s.at.toLocal(), now.toLocal()))
        .length;
    return (
      completed: done.length,
      projects: done.map((t) => t.project).whereType<String>().toSet().length,
      steps: steps,
    );
  }

  ({String title, String status, String id})? latestFor(Assistant agent) {
    _Task? item;
    for (final task in _tasks.values) {
      if (task.agent == agent &&
          (item == null || task.updated.isAfter(item.updated)))
        item = task;
    }
    return item == null
        ? null
        : (title: item.title, status: item.status, id: item.id);
  }

  List<ObservedProject> get observedProjects {
    final projects = <String, ObservedProject>{};
    for (final task in _tasks.values) {
      final name = task.project;
      if (name == null ||
          name.isEmpty ||
          task.directory == null && name == task.agent.label)
        continue;
      final path = task.directory;
      final key = path == null ? name.toLowerCase() : projectDirectoryKey(path);
      if (projects[key]?.updated.isAfter(task.updated) == true) continue;
      projects[key] = (name: name, path: path, updated: task.updated);
    }
    return projects.values.toList()
      ..sort((a, b) => b.updated.compareTo(a.updated));
  }

  List<ProjectSession> projectAgents(
    String name, {
    String? directory,
    bool matchLabel = true,
    bool labelsOnly = false,
  }) {
    final key = directory == null ? null : projectDirectoryKey(directory);
    final matches =
        _tasks.values.where((t) {
          if (!labelsOnly && key != null && t.directory != null) {
            return projectDirectoryKey(t.directory!) == key;
          }
          return matchLabel &&
              (t.directory == null || key == null && !labelsOnly) &&
              t.project?.toLowerCase() == name.toLowerCase();
        }).toList()..sort((a, b) {
          final time = b.updated.compareTo(a.updated);
          return time != 0 ? time : b.number.compareTo(a.number);
        });
    final seen = <Assistant>{};
    return [
      for (final t in matches)
        if (seen.add(t.agent))
          (
            agent: t.agent.label,
            status: t.status,
            id: t.id,
            thread: t.agent == Assistant.codex ? threadFor(t.id) : null,
            updated: t.updated,
          ),
    ];
  }

  ({String status, String? thread})? projectSession(String name) {
    _Task? found;
    for (final t in _tasks.values) {
      if (t.project?.toLowerCase() == name.toLowerCase() &&
          (found == null || t.updated.isAfter(found.updated)))
        found = t;
    }
    return found == null
        ? null
        : (status: found.status, thread: threadFor(found.id));
  }

  _Task? get _latest {
    _Task? latest;
    for (final t in _tasks.values) {
      if (latest == null ||
          t.updated.isAfter(latest.updated) ||
          (t.updated == latest.updated && t.number > latest.number))
        latest = t;
    }
    return latest;
  }

  String? threadFor(String? id) {
    final thread = _tasks[id]?.threadId;
    return codexThreadUri(thread) == null ? null : thread;
  }

  String? get latestLinkedId {
    final latest = _latest;
    return threadFor(latest?.id) == null ? null : latest?.id;
  }

  String? get latestProject => _latest?.title;
  String? get latestStatus => _latest?.status;

  Future<void> restore() async {
    if (_disposed || _restoring || _enabled) return;
    _restoring = true;
    final revision = ++_revision;
    final store = _store ??= HistoryStore('codex');
    try {
      final raw = await store.read();
      if (_disposed || revision != _revision || raw == null) return;
      if (raw is! List || raw.length > 64) throw const FormatException();
      final restored = raw.map(_Task.decode).toList();
      if (restored.where((t) => t.pinned).length > 16 ||
          restored.map((t) => t.id).toSet().length != restored.length) {
        throw const FormatException();
      }
      // The scanner may have published events while DPAPI was decoding.
      final live = _tasks.values.toList();
      _tasks.clear();
      for (final t in restored) {
        if (_removed.contains(t.id)) continue;
        if (t.number > _number) _number = t.number;
        _tasks[t.id] = t;
      }
      for (final t in live) {
        final old = _tasks[t.id];
        if (old == null) {
          t.number = ++_number;
        } else {
          t.number = old.number;
          t.pinned = t.pinned || old.pinned;
          t.project ??= old.project;
          t.directory ??= old.directory;
          t.threadId ??= old.threadId;
          t.started ??= old.started;
          if (old.ended != null && t.ended == null) {
            t.ended = old.ended;
            t.interrupted = old.interrupted;
            t.expired = old.expired;
            t.updated = old.updated;
          }
          if (t.answer.isEmpty || (old.fromHook && !t.fromHook)) {
            t.answer = old.answer;
            t.fromHook = old.fromHook;
          }
          t.trimmed = t.trimmed || old.trimmed;
          for (final s in old.steps) {
            t.progress(
              CodexEvent(
                t.id,
                CodexPhase.progress,
                '',
                s.at,
                true,
                t.project,
                s.text,
                null,
                s.comment,
              ),
              s.at,
            );
          }
        }
        _tasks[t.id] = t;
        _bound();
      }
      _enabled = true;
      if (live.isNotEmpty) _changed();
    } catch (_) {
      if (!_disposed && revision == _revision) {
        storageError = tr(
          'Не удалось прочитать историю. Сохранение выключено.',
          'Could not read history. Saving disabled.',
        );
      }
    } finally {
      _restoring = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _changed() {
    if (_enabled) {
      _save?.cancel();
      _save = Timer(const Duration(milliseconds: 350), _write);
    }
    notifyListeners();
  }

  Future<void> _write() async {
    _save?.cancel();
    _save = null;
    if (!_enabled) return;
    final version = ++_revision;
    final snapshot = [for (final task in _tasks.values) task.snapshot()];
    String? error;
    try {
      await _store!.write(snapshot);
    } catch (_) {
      error = tr(
        'Не удалось сохранить историю на этом компьютере.',
        'Could not save history on this computer.',
      );
    }
    if (!_disposed && version == _revision && storageError != error) {
      storageError = error;
      notifyListeners();
    }
  }

  Future<void> setPersistence(bool enabled) async {
    if (_disposed) return;
    _save?.cancel();
    _save = null;
    _enabled = enabled;
    storageError = null;
    final version = ++_revision;
    final store = _store ??= HistoryStore('codex');
    notifyListeners();
    if (enabled) return _write();
    try {
      await store.clear();
    } catch (_) {
      if (!_disposed && version == _revision) {
        storageError = tr(
          'Не удалось удалить историю с диска. Повторите удаление.',
          'Could not delete history from disk. Retry.',
        );
        notifyListeners();
      }
    }
  }

  Future<void> flush() async {
    if (_save != null) await _write();
    try {
      await _store?.flush();
    } catch (_) {
      // Each individual write also reports its own error to the board.
    }
  }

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
    task.detached = false;
    if (codexThreadUri(event.threadId) != null) task.threadId = event.threadId;
    if (event.project?.trim().isNotEmpty == true) {
      task.project = _clip(event.project!.trim(), 128);
    }
    if (event.directory case final String path when isProjectDirectory(path)) {
      task.directory = path;
    }
    switch (event.phase) {
      case CodexPhase.started:
        if (task.started == null || at.isBefore(task.started!))
          task.started = at;
      case CodexPhase.progress:
        // The status feed may deliver the last activity after the Stop hook.
        if (task.active || (event.at != null && !at.isAfter(task.ended!))) {
          task.attention = event.action == 'attention';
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
    _bound();
    _changed();
  }

  void _bound() {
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
  }

  /// The main activity clock calls this after 30 minutes without updates.
  void detachAgent(Assistant a) {
    for (final t in _tasks.values) {
      if (t.active && t.agent == a) t.detached = true;
    }
    _changed();
  }

  void detachActive() {
    for (final t in _tasks.values) {
      if (t.active) t.detached = true;
    }
    _changed();
  }

  void expire(String id) {
    final task = _tasks[id];
    if (task == null || !task.active) return;
    task.expired = true;
    task.ended = task.updated.add(const Duration(minutes: 30));
    _changed();
  }

  void _pin(_Task task) {
    if (!task.pinned && _tasks.values.where((t) => t.pinned).length >= 16)
      return;
    task.pinned = !task.pinned;
    _changed();
  }

  void _clearPast() {
    for (final t in _tasks.values.toList()) {
      if (!t.active && !t.pinned) _forget(t.id);
    }
    _changed();
  }

  void clear() {
    _tasks.clear();
    _removed.clear();
    _number = 0;
    if (_store != null) {
      unawaited(setPersistence(false));
    } else {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    if (_save != null) unawaited(_write());
    _disposed = true;
    _tasks.clear();
    _removed.clear();
    super.dispose();
  }
}

class SessionBoard extends StatefulWidget {
  const SessionBoard({
    super.key,
    required this.journal,
    required this.colors,
    this.openThread = openCodexThread,
  });
  final Future<void> Function(Uri) openThread;
  final SessionJournal journal;
  final IslandColors colors;

  @override
  State<SessionBoard> createState() => _SessionBoardState();
}

class _SessionBoardState extends State<SessionBoard> {
  final _search = TextEditingController();
  _Filter filter = _Filter.all;
  String? selected;
  @override
  void initState() {
    super.initState();
    selected = journal.requested;
    journal.requested = null;
    showFiles = journal.requestFiles && journal.fileCount(selected) > 0;
    journal.requestFiles = false;
  }

  bool? showAnswer;
  bool showFiles = false;
  String? file;
  bool confirm = false, confirmStorage = false;
  Uri? failedLink;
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
      confirmStorage = false;
      failedLink = null;
      confirm = false;
      showAnswer = null;
      showFiles = false;
      file = null;
      copyStatus = null;
    });
  }

  Future<void> _open(_Task task) async {
    final uri = codexThreadUri(task.threadId);
    if (uri == null) return;
    final screen = selected;
    try {
      await widget.openThread(uri);
    } catch (_) {
      if (!mounted ||
          selected != screen ||
          !journal._tasks.containsKey(task.id))
        return;
      _select(task.id);
      setState(() => failedLink = uri);
    }
  }

  Future<void> _copy(_Task task, [String? link]) async {
    String message;
    try {
      await Clipboard.setData(ClipboardData(text: link ?? task.answer));
      message = tr('Скопировано', 'Copied');
    } on Exception {
      message = tr('Не удалось скопировать', 'Could not copy');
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
          ? tr('Можно закрепить до 16 задач', 'Pin up to 16 tasks')
          : t.pinned
          ? tr('Открепить задачу', 'Unpin task')
          : tr('Закрепить задачу', 'Pin task'),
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
        _Filter.attention => t.active && t.attention,
        _Filter.history => !t.active,
        _Filter.pinned => t.pinned,
      };
      return included &&
          (q.isEmpty ||
              match(t.agent.label) ||
              match(t.title) ||
              match('#' + t.number.toString()) ||
              match(t.answer) ||
              t.files.keys.any(match) ||
              t.steps.any((s) => match(s.text)));
    }).toList();
    return tasks..sort((a, b) {
      if ((a.active && a.attention) != (b.active && b.attention))
        return a.active && a.attention ? -1 : 1;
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
        : t.expired || t.detached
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
                        label(_when(t.updated), size: 11, color: c.muted),
                      ],
                    ),
                    const SizedBox(height: 5),
                    label(t.preview, color: c.muted),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              if (codexThreadUri(t.threadId) != null)
                icon(
                  Icons.open_in_new_rounded,
                  tr('Открыть чат в Codex', 'Open chat in Codex'),
                  () => _open(t),
                ),
              pin(t),
            ],
          ),
        ),
      ),
    );
  }

  Widget _storage() {
    final error = journal.storageError;
    final saving = journal.persistent || error != null;
    if (error != null && !confirmStorage) {
      return Row(
        children: [
          Expanded(child: label(error, color: c.muted, size: 12)),
          TextButton(
            onPressed: () => setState(() => confirmStorage = true),
            child: label(
              tr('Удалить с диска', 'Delete from disk'),
              color: c.accent,
              size: 12,
            ),
          ),
        ],
      );
    }
    if (confirmStorage) {
      return Row(
        children: [
          Expanded(
            child: Text(
              saving
                  ? tr(
                      'Удалить с диска все задачи, включая закреплённые? В памяти они останутся.',
                      'Delete all tasks including pins from disk? They will stay in memory.',
                    )
                  : tr(
                      'Сохранять проекты, шаги, ответы и ссылки на чаты с шифрованием Windows?',
                      'Encrypt projects, steps, replies and chat links with Windows?',
                    ),
              style: TextStyle(color: c.text, fontSize: 12),
            ),
          ),
          TextButton(
            onPressed: () => setState(() => confirmStorage = false),
            child: label(tr('Нет', 'No'), color: c.muted),
          ),
          TextButton(
            onPressed: () {
              setState(() => confirmStorage = false);
              unawaited(journal.setPersistence(!saving));
            },
            child: label(
              saving
                  ? tr('Удалить с диска', 'Delete from disk')
                  : tr('Сохранять', 'Save'),
              color: c.accent,
              bold: true,
            ),
          ),
        ],
      );
    }
    return const SizedBox.shrink();
  }

  Widget _list() {
    final tasks = _results();
    final totals = journal.today(DateTime.now());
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
                  hintText: tr(
                    'Поиск по проектам и ответам',
                    'Search projects and replies',
                  ),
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
                          tr('Очистить поиск', 'Clear search'),
                          () => setState(_search.clear),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            if (journal._store != null)
              TextButton.icon(
                onPressed: journal._restoring
                    ? null
                    : () => setState(() {
                        confirmStorage = !confirmStorage;
                        confirm = false;
                      }),
                icon: Icon(
                  journal.persistent
                      ? Icons.lock_rounded
                      : Icons.memory_rounded,
                  size: 16,
                  color: journal.persistent ? c.accent : c.muted,
                ),
                label: label(
                  journal.persistent
                      ? tr('На диске', 'On disk')
                      : tr('В памяти', 'In memory'),
                  color: journal.persistent ? c.accent : c.muted,
                  size: 12,
                ),
              ),
            icon(
              Icons.delete_sweep_outlined,
              tr('Очистить историю', 'Clear history'),
              hasPast
                  ? () => setState(() {
                      confirm = !confirm;
                      confirmStorage = false;
                    })
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 7),
        _storage(),
        if (confirm && hasPast)
          Row(
            children: [
              Expanded(
                child: label(
                  tr(
                    'Удалить завершённые без закрепления?',
                    'Delete completed unpinned tasks?',
                  ),
                  size: 12,
                ),
              ),
              TextButton(
                onPressed: () => setState(() => confirm = false),
                child: label(tr('Нет', 'No'), color: c.muted),
              ),
              TextButton(
                onPressed: () {
                  setState(() => confirm = false);
                  journal._clearPast();
                },
                child: label(
                  tr('Удалить', 'Delete'),
                  color: c.accent,
                  bold: true,
                ),
              ),
            ],
          )
        else
          Row(
            children: [
              for (final f in _Filter.values)
                if (f != _Filter.attention ||
                    journal.waiting > 0 ||
                    filter == f)
                  pill(
                    switch (f) {
                      _Filter.all =>
                        tr('Все · ', 'All · ') + journal.length.toString(),
                      _Filter.active =>
                        tr('В работе · ', 'Working · ') +
                            journal.activeCount.toString(),
                      _Filter.attention =>
                        tr('Нужен ответ', 'Needs input') +
                            ' · ' +
                            journal.waiting.toString(),
                      _Filter.history => tr('История', 'History'),
                      _Filter.pinned => tr('Закреплено', 'Pinned'),
                    },
                    filter == f,
                    () => setState(() => filter = f),
                  ),
            ],
          ),
        if (journal.length > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: label(
                tr(
                  'Сегодня в журнале · завершено ${totals.completed}   ·   проектов ${totals.projects}   ·   шагов ${totals.steps}',
                  'Today in history · ${totals.completed} completed   ·   ${totals.projects} projects   ·   ${totals.steps} steps',
                  'Сьогодні в історії · завершено ${totals.completed}   ·   проєктів ${totals.projects}   ·   кроків ${totals.steps}',
                ),
                color: c.muted,
                size: 12,
              ),
            ),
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
                            ? tr(
                                'Здесь появятся задачи агентов',
                                'Agent tasks will appear here',
                              )
                            : tr('Нет подходящих задач', 'No matching tasks'),
                        bold: true,
                        size: 15,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        journal.length == 0
                            ? journal.persistent
                                  ? tr(
                                      'До 64 задач в зашифрованной истории на этом компьютере.',
                                      'Up to 64 tasks in encrypted history on this computer.',
                                    )
                                  : tr(
                                      'История хранится только до закрытия OMS.',
                                      'History stays until you exit OMS.',
                                    )
                            : filter == _Filter.pinned && _search.text.isEmpty
                            ? tr(
                                'Закрепите задачу кнопкой справа от неё.',
                                'Pin a task using the button on its right.',
                              )
                            : tr(
                                'Измените запрос или выберите другой фильтр.',
                                'Try another query or filter.',
                              ),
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

  Widget _stats(_Task t) {
    final start = t.started;
    final end = t.expired || t.detached ? t.updated : t.ended ?? DateTime.now();
    final comments = t.steps.where((s) => s.comment).length;
    final count = t.steps.length - comments;
    final parts = <String>[];
    if (start != null && !end.isBefore(start)) {
      final span = end.difference(start);
      String two(int n) => n.toString().padLeft(2, '0');
      parts.add(
        [
          if (span.inHours > 0) two(span.inHours),
          two(span.inMinutes % 60),
          two(span.inSeconds % 60),
        ].join(':'),
      );
    }
    parts.add(tr('Действия · $count', 'Actions · $count', 'Дії · $count'));
    parts.add(
      tr(
        'Комментарии · $comments',
        'Comments · $comments',
        'Коментарі · $comments',
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(Icons.timer_outlined, color: c.muted, size: 15),
          const SizedBox(width: 6),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: label(parts.join('     '), size: 12, color: c.muted),
              ),
            ),
          ),
          if (t.trimmed)
            Tooltip(
              message: tr(
                'Статистика последних 96 шагов',
                'Counts for the last 96 steps',
              ),
              child: Icon(Icons.info_outline, color: c.muted, size: 15),
            ),
        ],
      ),
    );
  }

  Widget _files(_Task t) {
    final dark = c.panel.computeLuminance() < 0.4;
    final plus = dark ? const Color(0xff8de1b7) : const Color(0xff125c37);
    final minus = dark ? const Color(0xffffa99f) : const Color(0xff98231e);
    return ListView(
      key: ValueKey(('files', t.id)),
      padding: EdgeInsets.zero,
      children: [
        Text(
          tr(
            'Последняя правка каждого файла · до 24 файлов в памяти',
            'Latest edit per file · up to 24 files in memory',
          ),
          style: TextStyle(color: c.muted, fontSize: 11),
        ),
        const SizedBox(height: 6),
        for (final edit in t.files.values.toList().reversed)
          Builder(
            builder: (context) {
              final opened = file == edit.path;
              final operation = switch (edit.kind) {
                'add' => tr('Создан', 'Added'),
                'delete' => tr('Удалён', 'Deleted'),
                'move' => tr('Перемещён', 'Moved'),
                _ => tr('Изменён', 'Modified'),
              };
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Material(
                    color: opened ? c.background : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: () =>
                          setState(() => file = opened ? null : edit.path),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 9,
                          horizontal: 6,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              opened ? Icons.expand_more : Icons.chevron_right,
                              size: 18,
                              color: c.accent,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Tooltip(
                                message: edit.path,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      edit.path,
                                      maxLines: opened ? null : 1,
                                      overflow: opened
                                          ? TextOverflow.visible
                                          : TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: c.text,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    label(operation, size: 11, color: c.muted),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            label(
                              '+${edit.added}',
                              size: 12,
                              color: plus,
                              bold: true,
                            ),
                            const SizedBox(width: 8),
                            label(
                              '−${edit.removed}',
                              size: 12,
                              color: minus,
                              bold: true,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (opened)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (edit.lines.isNotEmpty)
                            SelectableText.rich(
                              TextSpan(
                                style: const TextStyle(
                                  fontFamily: 'Consolas',
                                  fontSize: 12,
                                  height: 1.45,
                                ),
                                children: [
                                  for (final line in edit.lines)
                                    TextSpan(
                                      text: '$line\n',
                                      style: TextStyle(
                                        color: line.startsWith('+')
                                            ? plus
                                            : minus,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          if (edit.truncated || edit.lines.isEmpty)
                            label(
                              edit.lines.isEmpty
                                  ? tr('Нет превью строк', 'No line preview')
                                  : tr(
                                      'Показана часть правки',
                                      'Partial preview',
                                    ),
                              size: 11,
                              color: c.muted,
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _details(_Task t) {
    final answer = !showFiles && t.answer.isNotEmpty && (showAnswer ?? true);
    return Column(
      children: [
        Row(
          children: [
            icon(
              Icons.arrow_back_rounded,
              tr('К списку задач', 'Back to tasks'),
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
            if (codexThreadUri(t.threadId) != null)
              icon(
                Icons.open_in_new_rounded,
                tr('Открыть чат в Codex', 'Open chat in Codex'),
                () => _open(t),
                color: c.accent,
              ),
            pin(t),
            if (t.answer.isNotEmpty)
              icon(
                Icons.copy_rounded,
                tr('Скопировать ответ', 'Copy reply'),
                () => _copy(t),
                color: c.accent,
              ),
          ],
        ),
        const SizedBox(height: 7),
        Row(
          children: [
            if (t.answer.isNotEmpty)
              pill(
                tr('Ответ', 'Reply'),
                answer,
                () => setState(() {
                  showAnswer = true;
                  showFiles = false;
                }),
              ),
            pill(
              tr('Ход работы · ', 'Progress · ') + t.steps.length.toString(),
              !answer && !showFiles,
              () => setState(() {
                showAnswer = false;
                showFiles = false;
              }),
            ),
            if (t.files.isNotEmpty)
              pill(
                tr('Файлы · ', 'Files · ') + t.files.length.toString(),
                showFiles,
                () => setState(() => showFiles = true),
              ),
          ],
        ),
        const SizedBox(height: 8),
        _stats(t),
        if (failedLink != null)
          Row(
            children: [
              Expanded(
                child: label(
                  tr('Не удалось открыть Codex', 'Could not open Codex'),
                  color: c.muted,
                ),
              ),
              TextButton(
                onPressed: () => _copy(t, failedLink.toString()),
                child: label(
                  tr('Скопировать ссылку', 'Copy link'),
                  color: c.accent,
                ),
              ),
            ],
          ),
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
            child: showFiles
                ? _files(t)
                : answer
                ? SingleChildScrollView(
                    key: ValueKey(('answer', t.id)),
                    child: CodexMarkdown(text: t.answer, colors: c),
                  )
                : ListView(
                    key: ValueKey(('steps', t.id)),
                    padding: EdgeInsets.zero,
                    children: [
                      if (t.started != null)
                        _line(t.started!, tr('Начало работы', 'Started'), true),
                      if (t.trimmed)
                        label(
                          tr(
                            'Показаны последние 96 шагов',
                            'Showing the last 96 steps',
                          ),
                          color: c.muted,
                          size: 12,
                        ),
                      for (final step in t.steps)
                        _line(step.at, step.text, step.comment),
                      if (t.detached)
                        _line(
                          t.updated,
                          tr(
                            'Нет новых событий после перезапуска',
                            'No new events since restart',
                          ),
                          false,
                        ),
                      if (t.ended != null)
                        _line(
                          t.ended!,
                          t.expired
                              ? tr(
                                  '30 минут без обновлений',
                                  'No updates for 30 minutes',
                                )
                              : t.interrupted
                              ? tr('Задача прервана', 'Task interrupted')
                              : t.answer.isEmpty
                              ? tr(
                                  'Завершена. Текст ответа недоступен.',
                                  'Completed. Reply unavailable.',
                                )
                              : tr('Ответ готов', 'Reply ready'),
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
