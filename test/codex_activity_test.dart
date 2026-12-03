import 'package:island_bot/l10n.dart' show uiLanguage;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/codex_activity.dart';
import 'package:island_bot/codex_events.dart';

void main() {
  setUp(() => uiLanguage = 'ru');
  const sessionA = 'aaaaaaaa-0000-0000-0000-000000000001';
  const sessionB = 'bbbbbbbb-0000-0000-0000-000000000002';
  const turn = 'cccccccc-1111-2222-3333-000000000003';
  const privateText = 'Синтетическое личное сообщение 🔒';
  late Directory root;
  late Directory project;
  late ActivityScanner scanner;
  late DateTime now;

  setUp(() {
    root = Directory.systemTemp.createTempSync('islandbot-activity-');
    project = Directory.fromUri(root.uri.resolve('LocalProject/'))
      ..createSync();
    scanner = ActivityScanner(root, projectRoot: project.path);
    now = DateTime.now().toUtc();
  });
  tearDown(() => root.deleteSync(recursive: true));

  String id(String session) =>
      sha256.convert(utf8.encode('$session/$turn')).toString().toUpperCase();

  String event(String type, {DateTime? at, int? ordinal}) => jsonEncode({
    'timestamp': (at ?? now).toIso8601String(),
    if (ordinal != null) 'ordinal': ordinal,
    'type': 'event_msg',
    'payload': {
      'type': type,
      'turn_id': turn,
      if (type == 'task_complete') 'last_agent_message': privateText,
    },
  });

  File rollout(
    String session,
    List<String> lines, {
    String thread = 'user',
    String? cwd,
    String originator = 'Codex Desktop',
    Object source = 'vscode',
  }) {
    final header = jsonEncode({
      'timestamp': now.toIso8601String(),
      'type': 'session_meta',
      'payload': {
        'id': session,
        'cwd': cwd ?? project.path,
        'originator': originator,
        'source': source,
        'thread_source': thread,
      },
    });
    final file = File.fromUri(
      root.uri.resolve('2026/12/03/rollout-$session.jsonl'),
    );
    file.createSync(recursive: true);
    file.writeAsStringSync([header, ...lines, ''].join('\n'));
    return file;
  }

  void append(File file, String data) {
    file.writeAsStringSync(data, mode: FileMode.append);
    scanner.changed(file.path);
  }

  test(
    'only completed trusted FileChange items yield bounded local previews',
    () {
      String fileChange(String session, String status) => jsonEncode({
        'timestamp': now.toIso8601String(),
        'type': 'event_msg',
        'payload': {
          'type': 'item_completed',
          'thread_id': session,
          'turn_id': turn,
          'item': {
            'type': 'FileChange',
            'id': 'call_test',
            'status': status,
            'stdout': privateText,
            'changes': {
              project.uri.resolve('lib/ёж.dart').toFilePath(): {
                'type': 'update',
                'unified_diff':
                    '--- a\n+++ b\n@@ -1 +1 @@\n-old\n+new\n unchanged\n',
              },
              'notes.md': {'type': 'add', 'content': 'a\n' * 300},
              'gone.txt': {'type': 'delete', 'content': 'one\ntwo'},
              for (final path in [
                '../outside',
                '.env',
                'c:/other/file',
                'src/.git/config',
                'lib/secrets.json',
              ])
                path: {'type': 'add', 'content': privateText},
            },
          },
        },
      });
      rollout(sessionA, [
        event('task_started'),
        fileChange(sessionA, 'failed'),
        fileChange(sessionA, 'completed'),
      ]);
      rollout(sessionB, [
        event('task_started'),
        fileChange(sessionB, 'completed'),
      ], cwd: root.path);
      final events = scanner.poll(now);
      final changed = events.where((e) => e.changes.isNotEmpty).single;
      expect(changed.id, id(sessionA));
      expect(changed.changes.map((c) => c.path), [
        'lib/ёж.dart',
        'notes.md',
        'gone.txt',
      ]);
      expect(changed.changes.first.lines, ['-old', '+new']);
      expect(changed.changes.first.removed, 1);
      expect(changed.changes[1].added, 300);
      expect(changed.changes[1].truncated, isTrue);
      expect(changed.changes[1].lines, hasLength(60));
      expect(changed.changes.last.removed, 2);
      expect(scanner.poll(now), isEmpty);
    },
  );

  test(
    'startup restores two live Desktop chats without conflating their turns',
    () {
      final first = rollout(sessionA, [event('task_started', ordinal: 7)]);
      final second = rollout(sessionB, [event('task_started')]);
      final initial = scanner.poll(now);
      expect(
        initial.map((e) => e.id),
        unorderedEquals([id(sessionA), id(sessionB)]),
      );
      expect(
        initial.map((e) => e.threadId),
        unorderedEquals([sessionA, sessionB]),
      );
      for (final e in initial) {
        expect(e.phase, CodexPhase.started);
        expect(e.metadata, isTrue);
        expect(e.at, now);
        expect(e.text, isEmpty);
      }
      expect(scanner.poll(now), isEmpty);

      append(first, event('task_complete') + '\n');
      final done = scanner.poll(now).single;
      expect(done.id, id(sessionA));
      expect(done.threadId, sessionA);
      expect(done.phase, CodexPhase.completed);
      expect(done.text, isEmpty);
      expect(done.metadata, isTrue);
      append(second, event('turn_aborted') + '\n');
      final cancelled = scanner.poll(now).single;
      expect(cancelled.id, id(sessionB));
      expect(cancelled.phase, CodexPhase.interrupted);
      expect(scanner.poll(now.add(const Duration(seconds: 21))), isEmpty);
    },
  );

  test('watcher recovery covers new files, old chats and dropped events', () {
    expect(scanner.poll(now, watching: true), isEmpty);
    final day = now.toIso8601String().substring(0, 10).replaceAll('-', '/');
    final folder = Directory.fromUri(root.uri.resolve('$day/'))
      ..createSync(recursive: true);
    final first = rollout(sessionA, [event('task_started')]);
    final path = folder.uri.resolve('first.jsonl').toFilePath();
    final current = first.renameSync(path);
    // No notification for a new file in today's partition.
    expect(
      scanner
          .poll(now.add(const Duration(seconds: 21)), watching: true)
          .single
          .id,
      id(sessionA),
    );
    current.writeAsStringSync(
      event('task_complete') + '\n',
      mode: FileMode.append,
    );
    expect(
      scanner
          .poll(now.add(const Duration(seconds: 23)), watching: true)
          .single
          .phase,
      CodexPhase.completed,
    );
    final oldFolder = Directory.fromUri(root.uri.resolve('2020/01/02/'))
      ..createSync(recursive: true);
    final older = rollout(sessionB, [
      event('task_started'),
    ]).renameSync(oldFolder.uri.resolve('old.jsonl').toFilePath());
    scanner.changed(older.path);
    expect(
      scanner
          .poll(now.add(const Duration(seconds: 25)), watching: true)
          .single
          .id,
      id(sessionB),
    );
    final unseen = rollout(turn, [event('task_started')]);
    unseen.renameSync(oldFolder.uri.resolve('missed.jsonl').toFilePath());
    expect(
      scanner
          .poll(now.add(const Duration(minutes: 3)), watching: true)
          .single
          .id,
      id(turn),
    );
  });

  test('ignores subagents and non-Desktop sessions', () {
    rollout(sessionA, [event('task_started')], thread: 'subagent');
    rollout(sessionB, [event('task_started')], source: {'subagent': 'other'});
    rollout(turn, [event('task_started')], originator: 'codex_cli_rs');
    expect(scanner.poll(now), isEmpty);
  });

  test('old starts and completed history do not become live work', () {
    rollout(sessionA, [
      event('task_started', at: now.subtract(const Duration(minutes: 31))),
    ]);
    rollout(sessionB, [event('task_started'), event('task_complete')]);
    expect(scanner.poll(now), isEmpty);
  });

  test('finds a start before a large private line and ignores quoted lifecycle data', () {
    final privateLine = jsonEncode({
      'type': 'response_item',
      'payload': {'text': privateText * 18000 + '\n' + event('turn_aborted')},
    });
    final file = rollout(sessionA, [event('task_started'), privateLine]);
    final start = scanner.poll(now).single;
    expect(start.phase, CodexPhase.started);
    expect(start.text, isEmpty);
    expect(start.id, id(sessionA));
    append(file, privateLine + '\n');
    expect(scanner.poll(now), isEmpty);
    append(file, event('task_complete') + '\n');
    final done = scanner.poll(now).single;
    expect(done.phase, CodexPhase.completed);
    expect(done.text, isEmpty);
    expect(done.id, start.id);
  });

  test('partial turn id waits for the next write and is emitted only once', () {
    final file = rollout(sessionA, []);
    expect(scanner.poll(now), isEmpty);
    final start = event('task_started');
    final cut = start.indexOf(turn) + 15;
    append(file, start.substring(0, cut));
    expect(scanner.poll(now), isEmpty);
    append(file, start.substring(cut) + '\n');
    expect(scanner.poll(now).single.id, id(sessionA));
    scanner.changed(file.path);
    expect(scanner.poll(now), isEmpty);
  });

  String item(String type, String phase, String message, {DateTime? at}) =>
      jsonEncode({
        'timestamp': (at ?? now).toIso8601String(),
        'type': 'event_msg',
        'payload': {
          'type': 'item_completed',
          'thread_id': sessionA,
          'turn_id': turn,
          'item': {
            'type': type,
            'phase': phase,
            'content': [
              {'type': 'Text', 'text': message},
            ],
          },
        },
      });
  test('preview contains only public commentary from this project', () {
    final lines = [
      event('task_started'),
      item('AgentMessage', 'commentary', 'Проверяю сборку'),
      item('AgentMessage', 'final_answer', privateText),
      item('UserMessage', 'commentary', privateText),
      item('CommandExecution', '', privateText),
    ];
    rollout(sessionA, lines);
    rollout(sessionB, lines, cwd: 'D:/Elsewhere');
    final all = scanner
        .poll(now)
        .where((e) => e.phase == CodexPhase.progress)
        .toList();
    expect(all.length, 3);
    expect(
      all.singleWhere((e) => e.comment && e.project == 'LocalProject').progress,
      'Проверяю сборку',
    );
    expect(
      all.firstWhere((e) => e.project == 'Elsewhere').progress,
      'Выполнена команда',
    );
    expect(
      all
          .where((e) => !e.comment)
          .every((e) => e.action == 'Выполнена команда'),
      isTrue,
    );
    expect(
      all.every((e) => e.text.isEmpty && e.progress != privateText),
      isTrue,
    );
  });

  test('only the latest 24 comments are restored in order with their own timestamps', () {
    final start = now.subtract(const Duration(minutes: 5));
    final file = rollout(sessionA, [
      item('AgentMessage', 'commentary', privateText, at: start),
      event('task_started', at: start),
      for (var index = 0; index < 27; index++)
        item(
          'AgentMessage',
          'commentary',
          'Этап $index',
          at: start.add(Duration(seconds: index)),
        ),
      item('WebSearch', '', privateText),
    ]);
    final initial = scanner.poll(now);
    final comments = initial.where((e) => e.comment).toList();
    expect(comments, hasLength(24));
    for (var index = 0; index < 24; index++) {
      final comment = comments[index];
      final step = index + 3;
      expect(comment.progress, 'Этап $step');
      expect(comment.at, start.add(Duration(seconds: step)));
      expect(comment.action, isNull);
      expect(comment.phase, CodexPhase.progress);
    }
    expect(initial.last.action, 'Завершён поиск');
    expect(initial.last.comment, isFalse);
    expect(scanner.poll(now), isEmpty);

    // Identical timestamps are valid; byte positions distinguish messages.
    append(
      file,
      [
        item('AgentMessage', 'commentary', 'Проверяю'),
        item('FileChange', '', privateText),
        item('AgentMessage', 'commentary', 'Готовлю результат'),
        '',
      ].join('\n'),
    );
    final changes = scanner.poll(now);
    expect(changes.map((e) => e.progress), [
      'Проверяю',
      'Обновлены файлы проекта',
      'Готовлю результат',
    ]);
    expect(changes.map((e) => e.comment), [true, false, true]);
    append(file, item('AgentMessage', 'commentary', 'Неполная строка'));
    expect(scanner.poll(now), isEmpty);
    append(file, '\n');
    expect(scanner.poll(now).single.progress, 'Неполная строка');
  });

  test('a final answer is released on completion only, with no tool or prompt text', () {
    final file = rollout(sessionA, [event('task_started')]);
    scanner.poll(now);
    const answer = 'Результат\n\nСписок\n• первый\n• второй';
    append(
      file,
      [
        item('AgentMessage', 'analysis', privateText),
        item('CommandExecution', '', privateText),
        item('WebSearch', '', privateText),
        item('AgentMessage', 'commentary', 'Проверяю'),
        item('AgentMessage', 'final_answer', answer),
        event('task_complete'),
        '',
      ].join('\n'),
    );
    final batch = scanner.poll(now);
    expect(batch.map((e) => e.progress), [
      'Выполнена команда',
      'Завершён поиск',
      'Проверяю',
      null,
    ]);
    expect(batch.last.phase, CodexPhase.completed);
    expect(batch.last.text, answer);
    expect(batch.last.metadata, isTrue);
    expect(
      batch
          .where((e) => e.phase == CodexPhase.progress)
          .every((e) => e.text.isEmpty),
      isTrue,
    );
    expect(scanner.poll(now), isEmpty);
  });

  test('only trusted local finals survive separate writes and stop metadata has no text', () {
    final local = rollout(sessionA, [event('task_started')]);
    final foreign = rollout(sessionB, [event('task_started')], cwd: root.path);
    scanner.poll(now);
    for (final file in [local, foreign]) {
      append(
        file,
        item('AgentMessage', 'final_answer', 'Ответ\nс переносом') + '\n',
      );
    }
    expect(scanner.poll(now).every((e) => e.text.isEmpty), isTrue);
    for (final file in [local, foreign]) {
      append(file, event('task_complete') + '\n');
    }
    final finished = scanner.poll(now);
    expect(
      finished.singleWhere((e) => e.id == id(sessionA)).text,
      'Ответ\nс переносом',
    );
    expect(finished.singleWhere((e) => e.id == id(sessionB)).text, isEmpty);
  });

  test('a cancelled turn discards pending final text', () {
    final file = rollout(sessionA, [event('task_started')]);
    scanner.poll(now);
    append(file, item('AgentMessage', 'final_answer', privateText) + '\n');
    expect(scanner.poll(now), isEmpty);
    append(file, event('turn_aborted') + '\n');
    final cancelled = scanner.poll(now).single;
    expect(cancelled.phase, CodexPhase.interrupted);
    expect(cancelled.text, isEmpty);
  });

  test('a standalone build with no trusted directory emits no free text', () {
    final bare = ActivityScanner(root);
    rollout(sessionA, [
      event('task_started'),
      item('AgentMessage', 'commentary', privateText),
    ]);
    final all = bare.poll(now);
    expect(all.last.progress, 'Обновлён ход задачи');
    expect(all.every((e) => !e.comment && e.text.isEmpty), isTrue);
  });

  test(
    'a project must be explicitly selected or have both project markers',
    () {
      final exe = File.fromUri(project.uri.resolve('build/windows/app.exe'));
      String? resolve([Map<String, String> env = const {}]) =>
          findIslandProjectRoot(executable: exe.path, environment: env);
      expect(resolve(), isNull);
      final manifest = File.fromUri(project.uri.resolve('pubspec.yaml'));
      manifest.writeAsStringSync('name: island_bot\n');
      expect(resolve(), isNull);
      File.fromUri(project.uri.resolve('tools/codex-stop.ps1'))
          .createSync(recursive: true);
      expect(Directory(resolve()!).uri, project.uri);
      manifest.writeAsStringSync('name: another_app\n');
      expect(resolve(), isNull);
      expect(
        resolve({'ISLANDBOT_PROJECT_ROOT': root.path}),
        root.absolute.path,
      );
    },
  );
}
