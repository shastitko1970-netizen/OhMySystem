import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/connections.dart';
import 'package:island_bot/l10n.dart';

const row = (id: '42', title: 'Example', preview: 'Preview');

class _Adapter implements ConnectionAdapter {
  _Adapter(this.service);
  @override
  final ConnectionService service;
  @override
  String get accountLabel => 'Local test';
  final sent = <ConnectionDraft>[];
  final results = Completer<List<ConnectionRow>>();
  int lists = 0, details = 0, disconnects = 0;

  @override
  Future<List<ConnectionRow>> list(String query) {
    lists++;
    return results.future;
  }

  @override
  Future<String> detail(String id) async {
    details++;
    return 'Body of $id';
  }

  @override
  Future<void> submit(ConnectionDraft draft) async => sent.add(draft);

  @override
  Future<void> disconnect() async {
    disconnects++;
  }
}

void main() {
  test('shortcuts map exact IDs to fixed public sites in every locale', () {
    final original = uiLanguage;
    addTearDown(() => uiLanguage = original);
    expect(ConnectionService.values.map((s) => s.landing.toString()), [
      'https://mail.google.com/',
      'https://drive.google.com/',
      'https://calendar.google.com/',
      'https://chatgpt.com/',
      'https://chatgpt.com/dots',
      'https://www.notion.so/',
      'https://web.telegram.org/',
    ]);
    for (final s in ConnectionService.values) {
      expect(ConnectionService.fromId(s.id), s);
      expect(ConnectionService.fromId('${s.id}?query=private'), isNull);
      final translations = <String>{};
      for (final locale in ['en', 'ru', 'uk']) {
        uiLanguage = locale;
        translations.add(s.description);
      }
      expect(translations, hasLength(3));
    }
  });

  test(
    'unsupported operations and ungranted detail reads fail locally',
    () async {
      for (final service in [
        ConnectionService.drive,
        ConnectionService.calendar,
        ConnectionService.notion,
      ]) {
        expect(
          () => ConnectionAccess(_Adapter(service), {ConnectionScope.reply}),
          throwsArgumentError,
        );
      }
      expect(ConnectionService.chatgpt.allowed, isEmpty);
      expect(ConnectionService.dots.allowed, isEmpty);
      final adapter = _Adapter(ConnectionService.gmail);
      final grants = {ConnectionScope.list};
      final access = ConnectionAccess(adapter, grants);
      grants.add(ConnectionScope.detail);
      expect(adapter.lists, 0);
      await expectLater(access.detail('42'), throwsStateError);
      expect(adapter.details, 0);
      adapter.results.complete([row]);
      expect(await access.list(), [row]);
      expect(adapter.lists, 1);
      expect(
        () => access.prepare(ConnectionScope.list, row, 'text'),
        throwsArgumentError,
      );
    },
  );

  test('revocation suppresses stale results and disconnects once', () async {
    final adapter = _Adapter(ConnectionService.calendar);
    final access = ConnectionAccess(adapter, {
      ConnectionScope.list,
      ConnectionScope.detail,
    });
    expect(await access.detail('42'), 'Body of 42');
    final read = access.list();
    final pending = access.revoke();
    await expectLater(access.detail('42'), throwsStateError);
    adapter.results.complete([row]);
    await expectLater(read, throwsStateError);
    await Future.wait([pending, access.revoke()]);
    expect(adapter.disconnects, 1);
    expect(adapter.details, 1);
  });

  test('only the issuing account can submit the reviewed draft once', () async {
    final adapter = _Adapter(ConnectionService.telegram);
    final access = ConnectionAccess(adapter, {ConnectionScope.reply});
    final other = ConnectionAccess(_Adapter(ConnectionService.telegram), {
      ConnectionScope.reply,
    });
    final draft = access.prepare(ConnectionScope.reply, row, 'Hello');
    await expectLater(
      other.confirm(draft, (_) async => true),
      throwsStateError,
    );
    final choice = Completer<bool>();
    final result = access.confirm(draft, (preview) {
      expect(preview.target, row);
      expect(preview.body, 'Hello');
      expect(preview.accountLabel, 'Local test');
      return choice.future;
    });
    await expectLater(
      access.confirm(draft, (_) async => true),
      throwsStateError,
    );
    expect(adapter.sent, isEmpty);
    choice.complete(true);
    expect(await result, isTrue);
    expect(adapter.sent.single, same(draft));
  });

  test(
    'cancellation and revocation during note review never publish',
    () async {
      final adapter = _Adapter(ConnectionService.notion);
      final access = ConnectionAccess(adapter, {ConnectionScope.publishNote});
      ConnectionDraft prepare() =>
          access.prepare(ConnectionScope.publishNote, row, 'Private note');
      final canceled = prepare();
      expect(await access.confirm(canceled, (_) async => false), isFalse);
      await expectLater(
        access.confirm(canceled, (_) async => true),
        throwsStateError,
      );
      final submission = access.confirm(prepare(), (_) async {
        await access.revoke();
        return true;
      });
      await expectLater(submission, throwsStateError);
      expect(adapter.sent, isEmpty);
    },
  );
}
