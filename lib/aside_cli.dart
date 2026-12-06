import 'dart:async';
import 'dart:convert';
import 'dart:io';

class AsideCli {
  const AsideCli();

  String get executable {
    final local = File(
      '${Platform.environment['LOCALAPPDATA']}/Aside/CLI/current/aside.exe',
    );
    return local.existsSync() ? local.path : 'aside.exe';
  }

  Future<bool> search(String query) async {
    if (query.trim().isEmpty || query.length > 400) return false;
    final url = Uri.https('www.google.com', '/search', {'q': query});
    try {
      await _run([
        'repl',
        '--agent',
        'other',
        '--title',
        'OMS web search',
        'await openTab(${jsonEncode(url.toString())})',
      ]);
      return true;
    } on Exception {
      return false;
    }
  }

  Future<String> history(String query) {
    if (query.trim().isEmpty || query.length > 400) {
      throw const FormatException('Aside history query');
    }
    return _run(['history', 'search', '--limit', '5', '--', query]);
  }

  Future<String> _run(List<String> args) async {
    final process = await Process.start(
      executable,
      args,
      runInShell: false,
      environment: {'NO_COLOR': '1'},
    );
    unawaited(process.stderr.drain<void>());
    final timer = Timer(const Duration(seconds: 12), process.kill);
    try {
      final output = await utf8.decoder.bind(process.stdout).join();
      if (await process.exitCode != 0) {
        throw const ProcessException('aside', [], 'Command failed');
      }
      return output.trim();
    } finally {
      timer.cancel();
    }
  }
}
