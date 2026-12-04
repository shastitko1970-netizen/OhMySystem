import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/island_storage.dart';
import '../lib/projects.dart';
import '../lib/launcher.dart';

void main() {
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
