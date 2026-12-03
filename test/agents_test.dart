import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/agents.dart';
import 'package:island_bot/codex_events.dart';
import 'package:island_bot/session_board.dart';
import 'package:island_bot/preferences.dart';

void main() {
  test('all external adapters isolate parallel sessions, prioritize attention and exclude text', () {
    for (final p in Assistant.values.skip(1)) {
      final f = AgentFeed(p);
      final at = DateTime.now();
      List<CodexEvent> send(String key, String phase) => f.decode({
        'session': key * 64,
        'phase': phase,
        'project': 'Sandbox',
        'tool': 'Read',
        'prompt': 'private',
        'response': 'private',
        'threadId': 'private',
      }, at);
      final first = send('a', 'start').single;
      final second = send('b', 'step');
      expect(second.length, 2);
      expect(first.id, isNot(second.first.id));
      expect(Assistant.forTask(first.id), p);
      final wait = send('a', 'attention').single;
      expect(wait.id, first.id);
      expect(wait.action, 'attention');
      final journal = SessionJournal()
        ..record(first)
        ..record(wait);
      expect(journal.waiting, 1);
      final end = send('a', 'done').single;
      expect(end.text, isEmpty);
      expect(end.threadId, isNull);
      journal.record(end);
      expect(journal.waiting, 0);
      expect(journal.today(at).completed, 1);
      expect(journal.today(at).projects, 1);
      expect(send('a', 'done'), isEmpty);
      expect(send('a', 'start').single.id, isNot(first.id));
      expect(send('b', 'cancel').single.phase, CodexPhase.interrupted);
      expect(f.decode({'session': 'x', 'phase': 'done'}, at), isEmpty);
      journal.dispose();
    }
  });
  test('generated settings preserve the hook formats', () {
    for (final p in [
      Assistant.claude,
      Assistant.gemini,
      Assistant.cursor,
      Assistant.antigravity,
    ]) {
      final data = jsonDecode(p.config());
      if (p == Assistant.antigravity) {
        expect(
          data['islandbot']['Stop'][0]['command'],
          contains('-Phase done'),
        );
        expect(data['islandbot']['PreToolUse'][0]['hooks'], isList);
      } else if (p == Assistant.cursor) {
        expect(data['hooks']['stop'][0]['command'], contains('-Agent cursor'));
      } else {
        expect(
          (data['hooks'] as Map).values.first[0]['hooks'][0]['command'],
          contains('-Agent ' + p.name),
        );
      }
    }
  });
  test(
    'preferences round-trip with a different language and provider',
    () async {
      final d = await Directory.systemTemp.createTemp('island-prefs-');
      addTearDown(() => d.delete(recursive: true));
      await const IslandPreferences(
        english: true,
        agent: Assistant.hermes,
        horizontal: false,
      ).save(directory: d);
      final p = await IslandPreferences.load(directory: d);
      expect(p.agent, Assistant.hermes);
      expect(p.english, isTrue);
      expect(p.horizontal, isFalse);
    },
  );
  test('plugin event arrives via a local file and is consumed', () async {
    final d = await Directory.systemTemp.createTemp('island-feed-');
    addTearDown(() => d.delete(recursive: true));
    final file = File.fromUri(
      d.uri.resolve('0123456789abcdef0123456789abcdef.json'),
    );
    await file.writeAsString(
      jsonEncode({'phase': 'step', 'session': 'a' * 64, 'tool': 'Build'}),
    );
    final stream = AgentFeed(Assistant.claude).listen(root: d);
    final events = await stream
        .take(2)
        .toList()
        .timeout(const Duration(seconds: 5));
    expect(events.last.progress, 'Build');
    expect(await file.exists(), isFalse);
  });
}
