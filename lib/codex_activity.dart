import 'l10n.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'codex_events.dart';
import 'task_changes.dart';
import 'agent_quota.dart';

// Public messages and applied edit previews are limited to the trusted project.
final _marker = RegExp(
  r'(?:^|\n)\{"timestamp":"([^"]{10,40})",(?:"ordinal":\d+,)?"type":"event_msg","payload":\{"type":"(task_started|task_complete|turn_aborted)"[^\n]{0,450}?"turn_id":"([a-f0-9-]{32,36})"',
);
final _session = RegExp(r'"id":"([a-f0-9-]{32,36})"');
const _limit = Duration(minutes: 30);

final _cwd = RegExp(r'"cwd":("(?:[^"\\]|\\.)*")');

String _normalize(String path) => path
    .replaceAll('\\', '/')
    .replaceFirst(RegExp(r'^//\?/UNC/', caseSensitive: false), '//')
    .replaceFirst(RegExp(r'^//\?/'), '')
    .replaceFirst(RegExp(r'/+$'), '');

String? findIslandProjectRoot({
  String? executable,
  Map<String, String>? environment,
}) {
  final explicit =
      (environment ?? Platform.environment)['ISLANDBOT_PROJECT_ROOT']?.trim();
  if (explicit != null && explicit.isNotEmpty) {
    final dir = Directory(explicit);
    return dir.existsSync() ? dir.absolute.path : null;
  }
  var dir = File(executable ?? Platform.resolvedExecutable).absolute.parent;
  while (true) {
    final manifest = File.fromUri(dir.uri.resolve('pubspec.yaml'));
    final hook = File.fromUri(dir.uri.resolve('tools/codex-stop.ps1'));
    try {
      if (manifest.existsSync() &&
          hook.existsSync() &&
          RegExp(
            r'^name:\s*island_bot\s*$',
            multiLine: true,
          ).hasMatch(manifest.readAsStringSync()))
        return dir.path;
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) return null;
    dir = parent;
  }
}

final _item = RegExp(
  r'(?:^|\n)\{"timestamp":"([^"]{10,40})",(?:"ordinal":\d+,)?"type":"event_msg","payload":\{"type":"item_completed","thread_id":"[a-f0-9-]+","turn_id":"([a-f0-9-]+)","item":\{"type":"(AgentMessage|CommandExecution|McpToolCall|FileChange|WebSearch|SubAgentActivity)"',
);
List<TaskChange> _changes(String line, String root) {
  try {
    final data = jsonDecode(utf8.decode(latin1.encode(line)));
    if (data case {'payload': {'item': final item}}) {
      return appliedChanges(item, root);
    }
  } on FormatException {
    // Large items are prefix-only. Keep the generic step without a preview.
  }
  return const [];
}

String? _directory(String header) {
  final raw = _cwd.firstMatch(header)?[1];
  if (raw == null) return null;
  try {
    return _normalize(jsonDecode(utf8.decode(latin1.encode(raw))) as String);
  } on FormatException {
    return null;
  }
}

({bool finalAnswer, String text})? _message(String block) {
  try {
    final line = utf8.decode(latin1.encode(block));
    final item = jsonDecode(line)['payload']['item'];
    if (item is! Map ||
        item['type'] != 'AgentMessage' ||
        (item['phase'] != 'commentary' && item['phase'] != 'final_answer') ||
        item['content'] is! List)
      return null;
    final text = (item['content'] as List)
        .whereType<Map>()
        .where((v) => v['type'] == 'Text' && v['text'] is String)
        .map((v) => v['text'])
        .join('\n')
        .trim();
    if (text.isEmpty) return null;
    if (item['phase'] == 'final_answer') {
      return (finalAnswer: true, text: text);
    }
    final compact = text.replaceAll(RegExp(r'\s+'), ' ');
    return (
      finalAnswer: false,
      text: compact.length <= 240
          ? compact
          : String.fromCharCodes(compact.runes.take(236)) + '…',
    );
  } on FormatException {
    return null;
  }
}

// Read complete lines backwards, retaining at most a prefix of a large tool
// response. Keep byte offsets in latin1 and decode only eligible public text.
Iterable<String> _tail(RandomAccessFile file, int floor, int end) sync* {
  const limit = 256 * 1024;
  String suffix = '';
  while (end > floor) {
    final start = max(floor, end - 256 * 1024);
    file.setPositionSync(start);
    final block = latin1.decode(file.readSync(end - start));
    var right = block.length;
    while (right > 0) {
      final boundary = block.lastIndexOf('\n', right - 1);
      final left = boundary + 1;
      final prefix = block.substring(left, min(left + limit, right));
      final line =
          prefix +
          suffix.substring(0, min(suffix.length, limit - prefix.length));
      if (boundary < 0) {
        suffix = line;
        break;
      }
      if (line.isNotEmpty) yield line;
      suffix = '';
      right = boundary;
    }
    end = start;
  }
  if (suffix.isNotEmpty) yield suffix;
}

int _completeEnd(RandomAccessFile file, int floor, int length) {
  var end = length;
  while (end > floor) {
    final start = max(floor, end - 8192);
    file.setPositionSync(start);
    final newline = file.readSync(end - start).lastIndexOf(10);
    if (newline >= 0) return start + newline + 1;
    end = start;
  }
  return floor;
}

class ActivityScanner {
  final Directory root;
  final String? _trusted;
  ActivityScanner(this.root, {String? projectRoot})
    : _trusted = projectRoot == null
          ? null
          : _normalize(projectRoot).toLowerCase();
  final _sizes = <String, int>{};
  final _consumed = <String, int>{};
  final _details = <String, CodexEvent>{};
  final _live = <String, CodexEvent>{};
  final _answers = <String, String>{};
  final _ignored = <String>{};
  final _updates = <String>{};
  DateTime? _scan;
  DateTime? _archiveScan;
  DateTime? _since;
  void changed(String path) {
    if (path.endsWith('.jsonl')) _updates.add(path);
  }

  List<CodexEvent> poll(DateTime now, {bool watching = false}) {
    _since ??= now;
    final events = <CodexEvent>[];
    if (_scan == null ||
        now.difference(_scan!) >= const Duration(seconds: 20)) {
      try {
        // A working recursive watcher reports writes even when an old chat
        // resumes. Keep the 20 s recovery scan for recent/known sessions,
        // but avoid stat'ing the entire archive on every pass. If there is
        // no watcher, always do a full sweep as before.
        final full =
            !watching ||
            _archiveScan == null ||
            now.difference(_archiveScan!) >= const Duration(minutes: 3);
        if (!full) _updates.addAll(_sizes.keys);
        final folders = full ? [root] : _recentFolders(now);
        for (final folder in folders) {
          for (final f in folder.listSync(
            recursive: full,
            followLinks: false,
          )) {
            if (f is! File ||
                !f.path.endsWith('.jsonl') ||
                _ignored.contains(f.path))
              continue;
            final stat = f.statSync();
            if (_sizes[f.path] != stat.size &&
                (_sizes.containsKey(f.path) ||
                    now.difference(stat.modified) < const Duration(hours: 6))) {
              _updates.add(f.path);
            }
          }
        }
        _scan = now;
        if (full) _archiveScan = now;
      } on FileSystemException {
        // Still drain watcher events if an archive directory disappeared.
      }
    }
    _updates.addAll(_live.keys);
    final paths = _updates.toList();
    _updates.clear();
    for (final path in paths) {
      if (_ignored.contains(path)) continue;
      final file = File(path);
      try {
        if (FileSystemEntity.typeSync(path, followLinks: false) !=
            FileSystemEntityType.file)
          continue;
        final length = file.lengthSync();
        final previous = _sizes[path];
        if (length == 0 || length == previous) continue;
        final handle = file.openSync();
        try {
          final header = latin1.decode(handle.readSync(4096)).split('\n').first;
          if (!header.contains('"type":"session_meta"') ||
              !header.contains('"originator":"Codex Desktop"') ||
              !header.contains('"source":"vscode"') ||
              (header.contains('"thread_source":') &&
                  !header.contains('"thread_source":"user"'))) {
            if (length >= 4096 || length > header.length) _ignored.add(path);
            continue;
          }
          final session = _session.firstMatch(header)?[1];
          if (session == null) continue;
          final directory = _directory(header);
          final project = directory?.split('/').last;
          final local =
              _trusted != null && _trusted == directory?.toLowerCase();
          final consumed = previous != null && previous <= length
              ? _consumed[path] ?? 0
              : 0;
          final floor = max(consumed, length - 64 * 1024 * 1024);
          final complete = _completeEnd(handle, floor, length);
          final updates = <CodexEvent>[];
          int comments = 0;
          int actions = 0;
          bool foundQuota = false;
          CodexEvent? terminal;
          String? lastAnswer;
          String? turn;
          String key(String value) => sha256
              .convert(utf8.encode('$session/$value'))
              .toString()
              .toUpperCase();
          for (final line in _tail(handle, floor, complete)) {
            if (local && !foundQuota && line.contains('"type":"token_count"')) {
              final q = AgentQuota.parse(line, now);
              if (q != null) {
                foundQuota = true;
                events.add(
                  CodexEvent(
                    'quota',
                    CodexPhase.progress,
                    '',
                    now,
                    true,
                    null,
                    null,
                    null,
                    false,
                    null,
                    const [],
                    q,
                  ),
                );
              }
            }
            final marker = _marker.matchAsPrefix(line);
            if (marker == null) {
              final item = _item.matchAsPrefix(line);
              if (item == null || (turn != null && turn != item[2])) continue;
              final at = DateTime.tryParse(item[1]!);
              if (at == null || at.isAfter(now.add(const Duration(minutes: 1))))
                continue;
              final type = item[3];
              final comment = local && type == 'AgentMessage';
              if (!comment && actions >= 72) continue;
              if (!local && type == 'AgentMessage' && actions > 0) continue;
              String? preview;
              if (comment) {
                final message = _message(line);
                if (message == null) continue;
                if (message.finalAnswer) {
                  turn = item[2]!;
                  lastAnswer ??= message.text;
                  continue;
                }
                if (comments >= 24) continue;
                preview = message.text;
              }
              final action = switch (type) {
                'CommandExecution' => tr('Выполнена команда', 'Ran a command'),
                'McpToolCall' => tr(
                  'Получены данные инструмента',
                  'Received tool results',
                ),
                'FileChange' => tr(
                  'Обновлены файлы проекта',
                  'Updated project files',
                ),
                'WebSearch' => tr('Завершён поиск', 'Finished search'),
                'SubAgentActivity' => tr(
                  'Работа с помощниками',
                  'Working with assistants',
                ),
                _ => tr('Обновлён ход задачи', 'Updated task progress'),
              };
              final text = preview ?? action;
              turn = item[2]!;
              if (comment) {
                comments++;
              } else {
                actions++;
              }
              updates.add(
                CodexEvent(
                  key(turn),
                  CodexPhase.progress,
                  '',
                  at,
                  true,
                  project,
                  text,
                  comment ? null : action,
                  comment,
                  session,
                  local && type == 'FileChange'
                      ? _changes(line, _trusted)
                      : const [],
                  null,
                  directory,
                ),
              );
              continue;
            }
            final at = DateTime.tryParse(marker[1]!);
            final id = key(marker[3]!);
            if (terminal != null &&
                (terminal.id != id || marker[2] != 'task_started'))
              break;
            final newest = updates.isNotEmpty && updates.first.id == id
                ? updates.first.at
                : null;
            if (at == null ||
                (terminal == null && now.difference(newest ?? at) > _limit) ||
                at.isAfter(now.add(const Duration(minutes: 1))))
              break;
            final phase = switch (marker[2]) {
              'task_started' => CodexPhase.started,
              'task_complete' => CodexPhase.completed,
              _ => CodexPhase.interrupted,
            };
            final old = _live[path];
            if (phase != CodexPhase.started) {
              // Scan back to the start boundary for the same turn. The final
              // public item and task_complete often arrive in one write.
              if (old?.id == id ||
                  at.isAfter(_since!) ||
                  (previous != null &&
                      now.difference(at) < const Duration(seconds: 10))) {
                terminal = CodexEvent(
                  id,
                  phase,
                  '',
                  at,
                  true,
                  project,
                  null,
                  null,
                  false,
                  session,
                  const [],
                  null,
                  directory,
                );
                turn = marker[3]!;
                continue;
              }
              break;
            }
            if (old != null && old.id != id) {
              _live.remove(path);
              events.add(
                CodexEvent(
                  old.id,
                  CodexPhase.completed,
                  '',
                  at,
                  true,
                  old.project,
                  null,
                  null,
                  false,
                  old.threadId,
                  const [],
                  null,
                  old.directory,
                ),
              );
            }
            final event = CodexEvent(
              id,
              phase,
              '',
              at,
              true,
              project,
              null,
              null,
              false,
              session,
              const [],
              null,
              directory,
            );
            if (old?.id != id) {
              _live[path] = event;
              events.add(event);
            }
            break;
          }
          final current = _live[path] ?? terminal;
          if (local &&
              lastAnswer != null &&
              turn != null &&
              key(turn) == current?.id) {
            _answers[key(turn)] = lastAnswer;
          }
          if (current != null) {
            for (final update in updates.reversed) {
              if (update.id != current.id || update.at!.isBefore(current.at!))
                continue;
              _details[current.id] = update;
              events.add(update);
            }
          }
          if (terminal != null) {
            final value = _answers.remove(terminal.id);
            if (_live[path]?.id == terminal.id) _live.remove(path);
            events.add(
              CodexEvent(
                terminal.id,
                terminal.phase,
                local && terminal.phase == CodexPhase.completed
                    ? value ?? ''
                    : '',
                terminal.at,
                true,
                project,
                null,
                null,
                false,
                session,
                const [],
                null,
                directory,
              ),
            );
          }
          _consumed[path] = complete;
          _sizes[path] = length;
        } finally {
          handle.closeSync();
        }
      } on FileSystemException {
        _updates.add(path);
      }
    }
    _live.removeWhere(
      (_, e) => now.difference(_details[e.id]?.at ?? e.at!) >= _limit,
    );
    final currentIds = _live.values.map((e) => e.id).toSet();
    _details.removeWhere((id, _) => !currentIds.contains(id));
    _answers.removeWhere((id, _) => !currentIds.contains(id));
    return events;
  }

  Iterable<Directory> _recentFolders(DateTime now) sync* {
    // Codex's YYYY/MM/DD partition may use local time or UTC. Include
    // the previous day across midnight without revisiting duplicate paths.
    final paths = <String>{};
    for (final time in [now.toLocal(), now.toUtc()]) {
      for (final day in [time, time.subtract(const Duration(hours: 6))]) {
        final date = day
            .toIso8601String()
            .substring(0, 10)
            .replaceAll('-', '/');
        if (!paths.add(date)) continue;
        // Match the full sweep's no-follow rule for every path component.
        var partition = root;
        var valid = true;
        for (final part in date.split('/')) {
          partition = Directory.fromUri(partition.uri.resolve('$part/'));
          if (FileSystemEntity.typeSync(partition.path, followLinks: false) !=
              FileSystemEntityType.directory) {
            valid = false;
            break;
          }
        }
        if (valid) yield partition;
      }
    }
  }
}

void _watch((SendPort, String) args) {
  final port = args.$1;
  uiLanguage = args.$2;
  final env = Platform.environment;
  final home = env['CODEX_HOME'] ?? (env['USERPROFILE']! + r'\.codex');
  final scanner = ActivityScanner(
    Directory('$home\\sessions'),
    projectRoot: findIslandProjectRoot(),
  );
  StreamSubscription<FileSystemEvent>? watcher;
  void scan() {
    if (watcher == null && scanner.root.existsSync()) {
      try {
        watcher = scanner.root
            .watch(recursive: true)
            .listen(
              (e) => scanner.changed(e.path),
              onError: (Object _) {
                watcher = null;
              },
              onDone: () {
                watcher = null;
              },
              cancelOnError: true,
            );
      } on FileSystemException {
        /* Polling still works. */
      }
    }
    for (final e in scanner.poll(DateTime.now(), watching: watcher != null)) {
      port.send(e);
    }
  }

  scan();
  Timer.periodic(const Duration(seconds: 2), (_) => scan());
}

Stream<CodexEvent> desktopActivity() async* {
  final port = ReceivePort();
  final worker = await Isolate.spawn(_watch, (port.sendPort, uiLanguage));
  try {
    yield* port.cast<CodexEvent>();
  } finally {
    worker.kill(priority: Isolate.immediate);
    port.close();
  }
}
