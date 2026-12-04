import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:island_bot/notebook.dart';
import 'package:island_bot/history_store.dart';

class MemoryVault extends HistoryStore {
  MemoryVault() : super('fake');
  Object? data;
  @override
  Future<Object?> read() async => data;
  @override
  Future<void> write(Object value) async {
    data = jsonDecode(jsonEncode(value));
  }
}

void main() {
  const id = '11111111222233334444555555555555';
  test('Notion link parsing strips view IDs and rejects malformed IDs', () {
    expect(notionId('https://www.notion.so/Notes-$id?v=foo'), id);
    expect(() => notionId('bad'), throwsFormatException);
  });
  test('offline edit survives restart, pulls, conflicts, keeps both and never propagates deletes', () async {
    final folder = await Directory.systemTemp.createTemp();
    addTearDown(() => folder.delete(recursive: true));
    final book = NotebookStore(directory: folder);
    final vault = MemoryVault();
    String remote = 'initial';
    int writes = 0, code = 200;
    bool truncated = false;
    final client = MockClient((r) async {
      expect(r.url.host, 'api.notion.com');
      expect(r.method, isNot('DELETE'));
      if (code != 200) return http.Response('{}', code);
      if (r.method == 'POST') return http.Response(jsonEncode({'id': id}), 200);
      if (r.url.path.endsWith('markdown')) {
        if (r.method == 'PATCH') {
          final edit = jsonDecode(
            r.body,
          )['update_content']['content_updates'].single;
          expect(edit['old_str'], remote);
          remote = edit['new_str'];
          writes++;
        }
        return http.Response(
          jsonEncode({'markdown': remote, 'truncated': truncated}),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'properties': {
            'title': {
              'type': 'title',
              'title': [
                {'plain_text': 'Test'},
              ],
            },
          },
        }),
        200,
      );
    });
    NoteSync fresh() => NoteSync(store: book, history: vault, client: client);
    var sync = fresh();
    await sync.start();
    await sync.connect('fake', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
    NotebookEntry note(String text) =>
        NotebookEntry(id: 'a', title: 'Test', body: text, pinned: true);
    await book.save([note('initial')]);
    await sync.publish(note('initial'));
    expect(sync.links, hasLength(1));
    await book.save([note('offline')]);
    code = 403;
    await sync.sync();
    expect(sync.issues, isNotEmpty);
    expect(writes, 0);
    code = 200;
    sync = fresh();
    await sync.start();
    expect(remote, 'offline');
    expect(writes, 1);
    remote = 'cloud';
    truncated = true;
    await sync.sync();
    expect((await book.load()).single.body, 'offline');
    truncated = false;
    await sync.sync();
    expect((await book.load()).single.body, 'cloud');
    expect((await book.load()).single.pinned, true);
    remote = 'both remote';
    await book.save([note('both local')]);
    await sync.sync();
    expect(sync.conflicts['a']?.body, remote);
    expect(writes, 1);
    await sync.reconcile('a', keepBoth: sync.conflicts['a']);
    expect(
      (await book.load()).map((e) => e.body),
      unorderedEquals(['both local', 'both remote']),
    );
    code = 404;
    await sync.sync();
    expect(await book.load(), hasLength(2));
    code = 200;
    await book.save([]);
    await sync.sync();
    expect(writes, 1);
    expect(await book.load(), isEmpty);
  });
}
