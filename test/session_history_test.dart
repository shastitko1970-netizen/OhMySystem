import 'package:island_bot/l10n.dart' show uiLanguage;
import 'package:island_bot/task_changes.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/codex_events.dart';
import 'package:island_bot/codex_thread.dart';
import 'package:island_bot/history_store.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/session_board.dart';
import 'package:material_ui/material_ui.dart';

class _Memory extends HistoryStore {
  _Memory() : super('codex');
  Object? snapshot;
  int writes = 0;
  Completer<Object?>? pending;
  bool fail = false;
  @override
  Future<Object?> read() async => pending == null ? snapshot : pending!.future;
  @override
  Future<void> write(Object value) async {
    if (fail) throw StateError('not available');
    snapshot = value;
    writes++;
  }

  @override
  Future<void> flush() async {}
  @override
  Future<void> clear() async => snapshot = null;
}

const thread = 'aaaaaaaa-0000-0000-0000-000000000001';
const start = CodexEvent(
  'hash',
  CodexPhase.started,
  '',
  null,
  true,
  'Проект',
  null,
  null,
  false,
  thread,
);
const step = CodexEvent(
  'hash',
  CodexPhase.progress,
  '',
  null,
  true,
  'Проект',
  'Готовлю сборку',
  null,
  true,
  thread,
);
const end = CodexEvent('hash', CodexPhase.completed, 'Готово');

void main() {
  setUp(() => uiLanguage = 'ru');
  late _Memory store;
  late SessionJournal journal;
  setUp(() {
    store = _Memory();
    journal = SessionJournal(store: store);
  });
  tearDown(() => journal.dispose());

  Future<void> mount(WidgetTester t, {Future<void> Function(Uri)? open}) async {
    await t.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 730,
            height: 390,
            child: SessionBoard(
              journal: journal,
              colors: const IslandColors(),
              openThread: open ?? (_) async => fail('unexpected launch'),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('file tab opens direct, latest edits stay out of snapshots', (
    t,
  ) async {
    await journal.setPersistence(true);
    journal
      ..record(start)
      ..record(
        const CodexEvent(
          'hash',
          CodexPhase.progress,
          '',
          null,
          true,
          'Проект',
          'Изменены файлы',
          'Изменены файлы',
          false,
          thread,
          [
            TaskChange('lib/one.dart', 'update', 1, 1, ['-old', '+new'], false),
          ],
        ),
      )
      ..record(end)
      ..requested = 'hash'
      ..requestFiles = true;
    expect(journal.fileCount('hash'), 1);
    expect(journal.togglePin('hash'), isTrue);
    expect(journal.isPinned('hash'), isTrue);
    await journal.flush();
    expect(store.snapshot.toString(), isNot(contains('one.dart')));
    expect(store.snapshot.toString(), isNot(contains('+new')));
    await mount(t);
    expect(find.textContaining('Действия · 1'), findsOneWidget);
    expect(find.text('Файлы · 1'), findsOneWidget);
    await tap(t, find.text('lib/one.dart'));
    expect(find.byType(SelectableText), findsOneWidget);
    await tap(t, find.text('Ответ'));
    expect(find.text('Готово'), findsOneWidget);
  });

  testWidgets(
    'opt in, restore pinned details and clear the encrypted snapshot',
    (t) async {
      await journal.restore();
      journal
        ..record(start)
        ..record(step)
        ..record(end);
      await journal.flush();
      expect(store.writes, 0);
      await mount(t);
      await tap(t, find.byTooltip('Закрепить задачу'));
      await tap(t, find.text('В памяти'));
      expect(store.writes, 0);
      await tap(t, find.text('Сохранять'));
      expect(store.writes, 1);
      await t.pumpWidget(const SizedBox());
      journal.dispose();
      journal = SessionJournal(store: store);
      await journal.restore();
      expect(journal.persistent, isTrue);
      expect(journal.latestProject, 'Проект');
      expect(journal.latestStatus, 'Завершена');
      await mount(t);
      await tap(t, find.text('Закреплено'));
      await tap(t, find.text('Готово'));
      expect(find.byTooltip('Открыть чат в Codex'), findsOneWidget);
      await tap(t, find.text('Ход работы · 1'));
      expect(find.text('Готовлю сборку'), findsOneWidget);
      await tap(t, find.byTooltip('К списку задач'));
      await tap(t, find.text('На диске'));
      await tap(t, find.text('Удалить с диска'));
      expect(store.snapshot, isNull);
      expect(journal.length, 1);
      expect(journal.persistent, isFalse);
    },
  );

  test(
    'restoring a former live task waits for a fresh event, then merges it',
    () async {
      journal
        ..record(start)
        ..record(step);
      await journal.setPersistence(true);
      journal.dispose();
      journal = SessionJournal(store: store);
      await journal.restore();
      expect(journal.activeCount, 0);
      expect(journal.latestStatus, 'Нет обновлений');
      journal.record(start);
      expect(journal.activeCount, 1);
      journal.record(end);
      await journal.flush();
      expect(journal.length, 1);
      expect(journal.activeCount, 0);
      journal.clear();
      await journal.flush();
      expect(store.snapshot, isNull);
      expect(journal.length, 0);
    },
  );

  test(
    'restore cannot overwrite a new final answer or undo a user purge',
    () async {
      journal
        ..record(start)
        ..record(step);
      await journal.setPersistence(true);
      final snapshot = store.snapshot;
      journal.dispose();
      journal = SessionJournal(store: store);
      store.pending = Completer();
      final wait = journal.restore();
      journal.record(end);
      store.pending!.complete(snapshot);
      await wait;
      expect(journal.latestProject, 'Проект');
      expect(journal.latestStatus, 'Завершена');
      await journal.flush();
      expect((store.snapshot as List).single['answer'], 'Готово');
      journal.dispose();
      journal = SessionJournal(store: store);
      store.pending = Completer();
      final another = journal.restore();
      journal.clear();
      store.pending!.complete(snapshot);
      await another;
      expect(journal.persistent, isFalse);
      expect(journal.length, 0);
      expect(store.snapshot, isNull);
    },
  );

  test(
    'unreadable history is never overwritten, failed writes stay local',
    () async {
      store.snapshot = ['broken'];
      await journal.restore();
      expect(journal.storageError, isNotNull);
      journal.record(end);
      await journal.flush();
      expect(store.writes, 0);
      expect(store.snapshot, ['broken']);
      await journal.setPersistence(false);
      store.fail = true;
      await journal.setPersistence(true);
      expect(store.snapshot, isNull);
      expect(journal.storageError, isNotNull);
      expect(journal.length, 1);
    },
  );

  testWidgets('only verified UUIDs can launch, copy fallback is explicit', (
    t,
  ) async {
    for (final id in [
      null,
      'turnhash',
      '../',
      'https://example.org',
      '$thread?view=review',
    ]) {
      expect(codexThreadUri(id), isNull);
    }
    Uri? opened;
    String? copied;
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    journal
      ..record(start)
      ..record(end);
    await mount(
      t,
      open: (uri) async {
        opened = uri;
        throw StateError('missing');
      },
    );
    await tap(t, find.text('Готово'));
    expect(opened, isNull);
    await tap(t, find.byTooltip('Открыть чат в Codex'));
    expect(opened.toString(), 'codex://threads/$thread');
    expect(copied, isNull);
    await tap(t, find.text('Скопировать ссылку'));
    expect(copied, opened.toString());
    await t.pumpWidget(const SizedBox());
  });
}
