import 'dart:async';
import 'dart:io';

import 'task_changes.dart';
import 'agent_quota.dart';

enum CodexPhase { started, completed, interrupted, progress }

class CodexEvent {
  const CodexEvent(
    this.id,
    this.phase, [
    this.text = '',
    this.at,
    this.metadata = false,
    this.project,
    this.progress,
    this.action,
    this.comment = false,
    this.threadId,
    this.changes = const [],
    this.quota,
    this.directory,
  ]);
  final String id;
  final CodexPhase phase;
  final String text;
  final DateTime? at;
  final bool metadata;
  final bool comment;
  final String? project, progress, action;
  // The local Desktop thread UUID is distinct from the opaque turn hash.
  final String? threadId;
  final List<TaskChange> changes;
  final AgentQuota? quota;
  final String? directory;
}

final _eventName = RegExp(r'^([A-F0-9]{64})\.(start|reply|cancel)$');
final _tempName = RegExp(r'^[A-F0-9]{64}-[a-f0-9]{32}\.tmp$');

/// Optional local Windows transport. Only a completed turn can contain text.
Stream<CodexEvent> codexEvents() {
  final local = Platform.environment['LOCALAPPDATA'];
  if (!Platform.isWindows || local == null || local.isEmpty) {
    return const Stream.empty();
  }
  final pending = Directory('$local\\IslandBot\\pending');
  final active = <String>{};
  final finished = <String>{};
  final replies = StreamController<CodexEvent>();
  RandomAccessFile? marker;
  StreamSubscription<FileSystemEvent>? watcher;
  Timer? retry;
  Timer? sweep;
  var cancelled = false;
  var scanning = false;
  var dirty = false;

  Future<void> drain() async {
    dirty = true;
    if (scanning || cancelled) return;
    scanning = true;
    try {
      while (dirty && !cancelled) {
        dirty = false;
        final batch = <({DateTime time, CodexEvent event})>[];
        await for (final file in pending.list(followLinks: false)) {
          if (cancelled) return;
          if (file is! File) continue;
          final name = file.uri.pathSegments.last;
          final match = _eventName.firstMatch(name);
          if (match == null && !_tempName.hasMatch(name)) continue;
          try {
            final time = await file.lastModified();
            if (DateTime.now().difference(time) > const Duration(minutes: 2)) {
              await file.delete();
            } else if (match != null) {
              final id = match[1]!;
              final phase = switch (match[2]) {
                'start' => CodexPhase.started,
                'cancel' => CodexPhase.interrupted,
                _ => CodexPhase.completed,
              };
              final message = phase == CodexPhase.completed
                  ? await file.readAsString()
                  : '';
              await file.delete();
              batch.add((time: time, event: CodexEvent(id, phase, message)));
            }
          } on FileSystemException {
            // A temporary file can disappear during the atomic rename.
          } on FormatException {
            // Ignore malformed UTF-8 from an unrelated local writer.
          }
        }
        // Directory enumeration isn't chronological. On a timestamp tie,
        // process starts first so a terminal event always settles the turn.
        batch.sort((a, b) {
          final order = a.time.compareTo(b.time);
          return order != 0
              ? order
              : a.event.phase.index.compareTo(b.event.phase.index);
        });
        for (final item in batch) {
          if (cancelled) return;
          final event = item.event;
          final id = event.id;
          if (finished.contains(id)) continue;
          if (event.phase == CodexPhase.started) {
            if (!active.add(id)) continue;
            if (active.length > 256) active.remove(active.first);
          } else {
            active.remove(id);
            finished.add(id);
            if (finished.length > 256) finished.remove(finished.first);
          }
          replies.add(event);
        }
      }
    } on FileSystemException {
      // The profile may be unavailable during sign-out.
    } finally {
      scanning = false;
    }
  }

  Future<void> start() async {
    try {
      await pending.create(recursive: true);
      final lock = await File('$local\\IslandBot\\pending\\reader.lock')
          .open(mode: FileMode.append);
      marker = lock;
      await lock.lock(FileLock.exclusive, 0, 1);
      if (cancelled) return;
      // Windows can signal a rename before the new file is readable. Also
      // recover if the OS drops a change notification entirely.
      sweep = Timer.periodic(const Duration(seconds: 5), (_) => drain());
      watcher = pending.watch().listen(
        (_) {
          if (cancelled) return;
          retry?.cancel();
          retry = Timer(const Duration(milliseconds: 120), drain);
        },
        onError: (Object _) {
          /* The low-frequency sweep remains active. */
        },
      );
      await drain();
    } on FileSystemException {
      // A second instance or unavailable profile must not break the widget.
      unawaited(replies.close());
    }
  }

  late Future<void> ready;
  replies.onListen = () => ready = start();
  replies.onCancel = () async {
    cancelled = true;
    retry?.cancel();
    sweep?.cancel();
    await ready;
    await watcher?.cancel();
    await marker?.close();
  };
  return replies.stream;
}
