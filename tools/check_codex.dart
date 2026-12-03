// Run from the repository root with Dart on Windows. Does not invoke Codex.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../lib/codex_events.dart';

Future<void> main(List<String> args) async {
  if (!Platform.isWindows) throw UnsupportedError('Windows only');
  if (args.isEmpty) {
    final base = Directory('.tools').absolute;
    await base.create(recursive: true);
    final temp = await base.createTemp('islandbot-check-');
    try {
      final run = await Process.run(
        Platform.resolvedExecutable,
        [Platform.script.toFilePath(), temp.path],
        environment: {
          'LOCALAPPDATA': temp.path,
          'TEMP': temp.path,
          'TMP': temp.path,
        },
      );
      if (run.exitCode != 0) throw StateError('${run.stderr}');
      stdout.write(run.stdout);
    } finally {
      await temp.delete(recursive: true);
    }
    return;
  }
  if (Platform.environment['LOCALAPPDATA'] != args.single ||
      !args.single.contains('islandbot-check-')) {
    throw StateError('Expected an isolated test profile');
  }
  final pending = Directory('${args.single}\\IslandBot\\pending');
  await pending.create(recursive: true);
  final stale = File('${pending.path}\\${'A' * 64}.reply');
  await stale.writeAsString('stale');
  await stale.setLastModified(
    DateTime.now().subtract(const Duration(hours: 1)),
  );
  final received = <CodexEvent>[];
  final sub = codexEvents().listen(received.add);

  Future<void> send(
    String turn,
    String? text, {
    String? cwd,
    String hook = 'Stop',
    bool subagent = false,
  }) async {
    final proc = await Process.start('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-File',
      'tools/codex-stop.ps1',
    ]);
    proc.stdin.add(
      utf8.encode(
        jsonEncode({
          'cwd': cwd ?? Directory.current.path,
          'hook_event_name': hook,
          'prompt': 'test prompt must never be persisted',
          if (subagent) 'agent_id': 'worker',
          'session_id': 'synthetic',
          'turn_id': turn,
          'last_assistant_message': text,
        }),
      ),
    );
    await proc.stdin.close();
    final output = await proc.stdout.transform(utf8.decoder).join();
    final error = await proc.stderr.transform(systemEncoding.decoder).join();
    if (await proc.exitCode != 0 || output.trim() != '{}' || error.isNotEmpty) {
      throw StateError('Hook failed. $error');
    }
  }

  try {
    for (var i = 0; i < 100 && await stale.exists(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    if (await stale.exists()) throw StateError('Stale reply retained');
    const start = 'UserPromptSubmit';
    final path = r'\\?\' + Directory.current.path.toLowerCase() + '\\';
    await send('1', 'ignore', hook: start, cwd: path);
    await send('1', null, hook: start);
    await send('2', null, hook: start);
    await send('1', 'Привет 👋');
    await send('1', 'duplicate');
    await send('1', null, hook: start);
    await send('2', 'ignore', hook: 'Interrupt');
    await send('2', 'ignored after cancel');
    await send('5', 'wrong project', cwd: args.single);
    await send('6', 'subagent', subagent: true);
    await send('7', 'ignore', hook: 'PreToolUse');
    await send('3', null);
    for (var i = 0; i < 200 && received.length < 5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    if (received.length != 5 ||
        received.map((e) => e.phase.name).join(',') !=
            'started,started,completed,interrupted,completed' ||
        received.map((e) => e.text).join('|') != '||Привет 👋||' ||
        received[0].id != received[2].id ||
        received[1].id != received[3].id ||
        received.map((e) => e.id).toSet().length != 3) {
      throw StateError(
        'Unexpected events: ${received.map((e) => e.phase.name)}',
      );
    }
  } finally {
    await sub.cancel();
  }
  await send('4', 'reader closed');
  if (await pending.list().any((f) => !f.path.endsWith('reader.lock'))) {
    throw StateError('Unexpected pending files');
  }
  stdout.writeln(
    'PASS: UserPromptSubmit, Stop, Interrupt through PowerShell and Dart',
  );
}
