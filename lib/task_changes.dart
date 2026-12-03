import 'dart:convert';

/// A preview of an applied edit. Never used for file I/O or serialized.
class TaskChange {
  const TaskChange(
    this.path,
    this.kind,
    this.added,
    this.removed,
    this.lines,
    this.truncated,
  );

  final String path, kind;
  final int added, removed;
  final List<String> lines;
  final bool truncated;
}

// Paths come from the Desktop log. Only show relative names inside the exact
// trusted project. Reject traversal, device/stream names and control characters.
String? _relative(String raw, String root) {
  var path = raw.replaceAll('\\', '/').replaceFirst(RegExp(r'^//\?/'), '');
  if (root.isEmpty || path.length > 1024) return null;
  if (path.toLowerCase().startsWith('$root/')) {
    path = path.substring(root.length + 1);
  }
  if (path.isEmpty ||
      path.length > 300 ||
      RegExp(r'[:\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(path) ||
      path
          .split('/')
          .any(
            (p) =>
                p.isEmpty ||
                p.startsWith('.') ||
                p.endsWith(' ') ||
                p.endsWith('.'),
          ) ||
      RegExp(
        r'(?:^|/)(?:id_rsa|id_ed25519|credentials|secrets?|private[-_]?key)(?:\.|$)|\.(?:pem|pfx|key|p12|env)$',
        caseSensitive: false,
      ).hasMatch(path)) {
    return null;
  }
  return path;
}

/// Parse only completed FileChange items. Never use stdout, stderr, proposed
/// tool arguments or transcripts as a fallback. The scanner limits line size.
List<TaskChange> appliedChanges(Object? item, String trustedRoot) {
  if (item is! Map ||
      item['type'] != 'FileChange' ||
      item['status'] != 'completed' ||
      item['changes'] is! Map)
    return const [];
  final results = <TaskChange>[];
  var budget = 8192;
  for (final entry in (item['changes'] as Map).entries.take(24)) {
    final change = entry.value;
    if (entry.key is! String || change is! Map) continue;
    final path = _relative(entry.key as String, trustedRoot.toLowerCase());
    if (path == null) continue;
    final target = change['move_path'];
    String? moved;
    if (target != null) {
      if (target is! String) continue;
      moved = _relative(target, trustedRoot.toLowerCase());
      if (moved == null) continue;
    }
    final kind = change['type'];
    if (kind != 'add' && kind != 'delete' && kind != 'update') continue;
    final content = change[kind == 'update' ? 'unified_diff' : 'content'];
    if (content is! String || content.contains('\x00')) continue;
    var added = 0, removed = 0, size = 0;
    var clipped = false, hunk = false;
    final lines = <String>[];
    for (var line in const LineSplitter().convert(content)) {
      if (kind == 'update') {
        if (line.startsWith('@@')) {
          hunk = true;
          continue;
        }
        if (!hunk || (!line.startsWith('+') && !line.startsWith('-'))) continue;
      } else {
        line = (kind == 'add' ? '+' : '-') + line;
      }
      if (line.startsWith('+')) {
        added++;
      } else {
        removed++;
      }
      if (lines.length >= 60 || budget <= 0 || size >= 4096) {
        clipped = true;
        continue;
      }
      if (line.length > 256) {
        line = String.fromCharCodes(line.runes.take(250)) + '…';
        clipped = true;
      }
      if (size + line.length > 4096 || line.length > budget) {
        clipped = true;
        continue;
      }
      lines.add(line);
      size += line.length;
      budget -= line.length;
    }
    results.add(
      TaskChange(
        moved == null ? path : '$path → $moved',
        moved == null ? kind as String : 'move',
        added,
        removed,
        lines,
        clipped,
      ),
    );
  }
  return results;
}
