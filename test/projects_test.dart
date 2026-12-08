import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/island_storage.dart';
import '../lib/projects.dart';
import '../lib/launcher.dart';
import '../lib/codex_events.dart';
import '../lib/session_board.dart';

void main() {
  test(
    'same-name projects retain distinct sessions and unassigned legacy history',
    () {
      final journal = SessionJournal();
      addTearDown(journal.dispose);
      final now = DateTime.utc(2026, 12, 8);
      void start(String id, String? path, int minute) => journal.record(
        CodexEvent(
          id,
          CodexPhase.started,
          '',
          now.add(Duration(minutes: minute)),
          true,
          'Demo',
          null,
          null,
          false,
          null,
          const [],
          null,
          path,
        ),
      );
      start('older', 'c:/one/Demo', 0);
      start('first', r'C:\one\demo', 1);
      start('second', r'D:\other\Demo', 2);
      start('legacy', null, 3);
      expect(journal.observedProjects, hasLength(3));
      final first = journal.projectAgents(
        'Demo',
        directory: r'C:\one\Demo',
        matchLabel: false,
      );
      final second = journal.projectAgents(
        'Demo',
        directory: 'd:/other/demo',
        matchLabel: false,
      );
      expect(first.single.id, 'first');
      expect(second.single.id, 'second');
      expect(
        journal.projectAgents('Demo', labelsOnly: true).single.id,
        'legacy',
      );
    },
  );

  test('local preview only accepts loopback web URLs', () {
    expect(projectPreview('http://localhost:3000/demo')?.port, 3000);
    expect(projectPreview('http://127.0.0.1:8080'), isNotNull);
    for (final value in [
      'https://localhost.example',
      'file:///C:/test',
      'http://localhost@other',
      'http://192.168.1.2',
    ]) {
      expect(projectPreview(value), isNull);
    }
  });
  test(
    'project notes and URLs survive restart and storage relocation',
    () async {
      final root = await Directory.systemTemp.createTemp('oms-projects');
      addTearDown(() => root.delete(recursive: true));
      final from = await Directory(root.path + '/from').create();
      final to = await Directory(root.path + '/to').create();
      final db = IslandStorage(local: from);
      final rows = [
        {'path': root.path, 'notes': 'план', 'url': 'http://localhost:4321'},
      ];
      await db.saveProjects(rows);
      expect(await IslandStorage(local: from).projects(), rows);
      await db.changeFolder(to.path);
      expect(await IslandStorage(local: from).projects(), rows);
      await db.updateProject(root.path, {'pinned': '1'});
      expect((await db.projects()).single, {...rows.single, 'pinned': '1'});
      await db.saveProjects([]);
      expect(await root.exists(), true);
    },
  );
  test('launcher finds projects in all languages', () {
    for (final q in ['projects', 'проекты', 'проєкти']) {
      expect(
        rankCommands(commands('Codex', false), q, []).first.id,
        'projects',
      );
    }
  });
}
