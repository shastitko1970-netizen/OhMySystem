import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'codex_events.dart';
import 'l10n.dart';

enum Assistant {
  codex('Codex', ''),
  claude('Claude', r'~/.claude/settings.json'),
  cursor('Cursor', r'~/.cursor/hooks.json'),
  gemini('Gemini CLI', r'~/.gemini/settings.json'),
  antigravity('Antigravity', r'~/.gemini/config/hooks.json'),
  opencode('OpenCode', r'~/.config/opencode/plugins/islandbot.js'),
  hermes('Hermes', r'~/.hermes/hooks/islandbot/');

  const Assistant(this.label, this.target);
  final String label, target;
  static Assistant read(Object? name) =>
      values.where((v) => v.name == name).firstOrNull ?? codex;
  static Assistant forTask(String id) => read(id.split(':').first);
  bool get plugin => this == hermes || this == opencode;
  String get source => this == hermes
      ? 'hermes'
      : this == opencode
      ? 'islandbot.js'
      : 'island.ps1';
  String get directory => Directory.fromUri(
    File(Platform.resolvedExecutable).parent.uri.resolve('agents/'),
  ).path;
  String config() {
    if (this == codex || plugin) return '';
    final script = File.fromUri(Directory(directory).uri.resolve(source)).path;
    final stages = switch (this) {
      claude => {
        'UserPromptSubmit': 'start',
        'PreToolUse': 'step',
        'PermissionRequest': 'attention',
        'Stop': 'done',
        'StopFailure': 'cancel',
      },
      cursor => {
        'beforeSubmitPrompt': 'start',
        'preToolUse': 'step',
        'stop': 'done',
      },
      gemini => {
        'BeforeAgent': 'start',
        'BeforeTool': 'step',
        'AfterAgent': 'done',
      },
      _ => {'PreInvocation': 'step', 'PreToolUse': 'step', 'Stop': 'done'},
    };
    final hooks = <String, Object>{};
    for (final e in stages.entries) {
      final command =
          'powershell.exe -NoLogo -NoProfile -NonInteractive -File "$script" -Agent $name -Phase ${e.value}';
      hooks[e.key] = this == antigravity && e.key != 'PreToolUse'
          ? [
              {'type': 'command', 'command': command},
            ]
          : this == cursor
          ? [
              {'command': command},
            ]
          : [
              {
                'hooks': [
                  {'type': 'command', 'command': command},
                ],
              },
            ];
    }
    return const JsonEncoder.withIndent('  ').convert(
      this == antigravity
          ? {'islandbot': hooks}
          : {if (this == cursor) 'version': 1, 'hooks': hooks},
    );
  }
}

class AgentFeed {
  AgentFeed(this.provider);
  final Assistant provider;
  bool _closed = false;
  void close() {
    _closed = true;
  }

  final _runs = <String, String>{};
  int _number = 0;
  static final _session = RegExp(r'^[a-f0-9]{64}$');
  static final _tool = RegExp(r'^[a-zA-Z0-9_.:-]{1,64}$');
  static final _file = RegExp(r'^[a-f0-9]{32}\.json$');
  List<CodexEvent> decode(Object? raw, DateTime at) {
    if (raw is! Map || provider == Assistant.codex) return [];
    final key = raw['session'], phase = raw['phase'];
    if (key is! String ||
        !_session.hasMatch(key) ||
        !const {'start', 'step', 'attention', 'done', 'cancel'}.contains(phase))
      return [];
    final project = raw['project'];
    final name =
        project is String &&
            project.length <= 96 &&
            project.isNotEmpty &&
            !RegExp(r'[\\/\x00-\x1f]').hasMatch(project)
        ? project
        : provider.label;
    final tool = raw['tool'];
    final result = <CodexEvent>[];
    final previous = _runs[key];
    if (phase == 'done' || phase == 'cancel') {
      if (previous == null) return [];
      _runs.remove(key);
      return [
        CodexEvent(
          previous,
          phase == 'done' ? CodexPhase.completed : CodexPhase.interrupted,
          '',
          at,
          false,
          name,
        ),
      ];
    }
    if (phase == 'start' && previous != null) {
      result.add(
        CodexEvent(previous, CodexPhase.interrupted, '', at, false, name),
      );
      _runs.remove(key);
    }
    if (_runs.length >= 128 && !_runs.containsKey(key))
      _runs.remove(_runs.keys.first);
    final id = _runs.putIfAbsent(key, () {
      final value =
          '${provider.name}:${at.microsecondsSinceEpoch}:${++_number}:${key.substring(0, 16)}';
      result.add(CodexEvent(value, CodexPhase.started, '', at, false, name));
      return value;
    });
    if (phase != 'start') {
      final attention = phase == 'attention';
      final step = attention
          ? tr('Нужен ваш ответ', 'Needs your input')
          : tool is String && _tool.hasMatch(tool)
          ? tool
          : tr('В работе', 'Working');
      result.add(
        CodexEvent(
          id,
          CodexPhase.progress,
          '',
          at,
          false,
          name,
          step,
          phase,
          true,
        ),
      );
    }
    return result;
  }

  Stream<CodexEvent> listen({Directory? root}) async* {
    final local = Platform.environment['LOCALAPPDATA'];
    if (provider == Assistant.codex || root == null && local == null) return;
    final dir =
        root ?? Directory('$local\\IslandBot\\signals\\${provider.name}');
    final lease = File.fromUri(dir.uri.resolve('active'));
    var next = DateTime(0);
    final started = DateTime.now().subtract(const Duration(seconds: 2));
    while (!_closed) {
      try {
        if (DateTime.now().isAfter(next)) {
          await dir.create(recursive: true);
          await lease.writeAsString('1');
          next = DateTime.now().add(const Duration(seconds: 15));
        }
        final batch = <({DateTime at, File file})>[];
        await for (final file in dir.list(followLinks: false)) {
          if (file is! File || !_file.hasMatch(file.uri.pathSegments.last))
            continue;
          final stat = await file.stat();
          if (stat.modified.isBefore(started) || stat.size > 4096) {
            await file.delete();
            continue;
          }
          batch.add((at: stat.modified, file: file));
          if (batch.length >= 256) break;
        }
        batch.sort((a, b) => a.at.compareTo(b.at));
        for (final item in batch) {
          if (_closed) return;
          try {
            final raw = jsonDecode(await item.file.readAsString());
            for (final e in decode(raw, item.at)) {
              yield e;
            }
          } on FormatException {
            /* Skip malformed event. */
          } finally {
            await item.file.delete();
          }
        }
      } on FileSystemException {
        next = DateTime(0);
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }
}
