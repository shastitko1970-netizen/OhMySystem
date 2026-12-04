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

  static const efforts = [
    'minimal',
    'low',
    'medium',
    'high',
    'xhigh',
    'max',
    'ultra',
  ];
  static Map<String, List<String>> decodeModels(String json) {
    final data = jsonDecode(json);
    return {
      for (final m in data['models'] as List)
        if (m['visibility'] == 'list' && m['slug'] is String)
          m['slug'] as String: [
            for (final r in m['supported_reasoning_levels'] ?? [])
              if (efforts.contains(r['effort'])) r['effort'] as String,
          ],
    };
  }

  Future<Map<String, List<String>>> models() async {
    final p = await Process.start(exe, ['debug', 'models']);
    unawaited(p.stderr.drain<void>());
    final timer = Timer(const Duration(seconds: 15), () => p.kill());
    try {
      final raw = await utf8.decoder.bind(p.stdout).join();
      if (await p.exitCode != 0) return {};
      return decodeModels(raw);
    } finally {
      timer.cancel();
    }
  }

  Future<bool> login() async {
    final p = await Process.start(exe, ['login']);
    unawaited(p.stderr.drain<void>());
    unawaited(p.stdout.drain<void>());
    return await p.exitCode.timeout(
          const Duration(minutes: 3),
          onTimeout: () {
            p.kill();
            return -1;
          },
        ) ==
        0;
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
          if (efforts.contains(effort)) ...[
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

String? voiceEdit(String phrase, String selected) {
  final command = phrase.trim().toLowerCase().replaceFirst(
    RegExp(r'[.!?]+$'),
    '',
  );
  return switch (command) {
    'верхний регистр' ||
    'великими літерами' ||
    'uppercase' => selected.toUpperCase(),
    'нижний регистр' ||
    'малими літерами' ||
    'lowercase' => selected.toLowerCase(),
    'сделай списком' || 'зроби списком' || 'make a list' =>
      selected
          .split(RegExp(r'[,;\n]+'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .map((s) => '• $s')
          .join('\n'),
    _ => null,
  };
}
