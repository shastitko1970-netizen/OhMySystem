import 'dart:io';
import 'dart:convert';
import 'dart:async';

class OmsAi {
  Process? _child;
  bool stopped = false;
  void cancel() {
    stopped = true;
    _child?.kill();
  }

  String get exe {
    final path = r'\Programs\OpenAI\Codex\bin\codex.exe';
    final f = File('${Platform.environment["LOCALAPPDATA"]}$path');
    return f.existsSync() ? f.path : 'codex.exe';
  }

  Future<bool> connected() async {
    try {
      final r = await Process.run(exe, [
        'login',
        'status',
      ]).timeout(const Duration(seconds: 8));
      return r.exitCode == 0 &&
          '${r.stdout} ${r.stderr}'.toLowerCase().contains(
            'logged in using chatgpt',
          );
    } catch (_) {
      return false;
    }
  }

  Future<String> run(
    String prompt, {
    String model = '',
    String effort = '',
  }) async {
    if (model.isNotEmpty &&
        !RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._-]{0,79}$').hasMatch(model))
      throw const FormatException();
    if (!await connected() || stopped) throw StateError('login');
    final dir = await Directory.systemTemp.createTemp('oms_action_');
    final out = File('${dir.path}/answer.txt');
    try {
      final p = _child = await Process.start(
        exe,
        [
          'exec',
          '--ignore-user-config',
          '--ephemeral',
          '--skip-git-repo-check',
          '--sandbox',
          'read-only',
          for (final flag in ['apps', 'plugins', 'shell_tool']) ...[
            '--disable',
            flag,
          ],
          '-c',
          'web_search="disabled"',
          if (model.isNotEmpty) ...['-m', model],
          if (['low', 'medium', 'high'].contains(effort)) ...[
            '-c',
            'model_reasoning_effort="$effort"',
          ],
          '-o',
          out.path,
          '-',
        ],
        workingDirectory: dir.path,
        environment: {
          for (final e in Platform.environment.entries)
            if (![
              'OPENAI_API_KEY',
              'CODEX_API_KEY',
            ].contains(e.key.toUpperCase()))
              e.key: e.value,
        },
        includeParentEnvironment: false,
      );
      unawaited(p.stdout.drain<void>());
      unawaited(p.stderr.drain<void>());
      if (stopped) {
        p.kill();
        throw StateError('cancel');
      }
      p.stdin.add(utf8.encode(prompt));
      await p.stdin.close();
      final code = await p.exitCode.timeout(
        const Duration(seconds: 100),
        onTimeout: () {
          p.kill();
          return -1;
        },
      );
      if (code != 0 || stopped) throw StateError('request $code');
      return (await out.readAsString()).trim();
    } finally {
      _child = null;
      try {
        if (await out.exists()) await out.delete();
        await dir.delete();
      } on FileSystemException catch (_) {}
    }
  }
}

class SearchPrefs {
  SearchPrefs(Directory? dir)
    : file = File(
        '${dir?.path ?? "${Platform.environment['LOCALAPPDATA']}/IslandBot"}/search-actions.json',
      );
  final File file;
  Map<String, dynamic> data = {};
  Future<void> read() async {
    if (await file.exists())
      data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  }

  Future<void> save() async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.$pid.tmp');
    await tmp.writeAsString(jsonEncode(data), flush: true);
    await tmp.rename(file.path);
  }
}
