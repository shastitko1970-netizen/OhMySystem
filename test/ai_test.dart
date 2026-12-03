import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/ai_actions.dart';

void main() {
  test('Searches and task profiles survive a restart and removal', () async {
    final dir = await Directory.systemTemp.createTemp('oms_test');
    addTearDown(() => dir.delete(recursive: true));
    final prefs = SearchPrefs(dir);
    prefs.data = {
      'saved': {
        'OMS': ['проєкт', 'note'],
      },
      'task1': {'model': 'example', 'effort': 'low'},
      'task2': {'model': 'another'},
    };
    await prefs.save();
    final reload = SearchPrefs(dir);
    await reload.read();
    expect(reload.data, prefs.data);
    reload.data.remove('saved');
    await reload.save();
    await prefs.read();
    expect(prefs.data.containsKey('saved'), false);
    expect(prefs.data['task2']['model'], 'another');
  });
  test('model validation precedes any Codex process', () async {
    await expectLater(
      OmsAi().run('test', model: '--invalid'),
      throwsFormatException,
    );
  });
}
