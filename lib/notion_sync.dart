part of 'notebook.dart';

String notionId(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri != null &&
      uri.hasAuthority &&
      (uri.pathSegments.isEmpty ||
          ![
            'www.notion.so',
            'notion.so',
            'app.notion.com',
            'www.notion.com',
            'notion.com',
          ].contains(uri.host)))
    throw const FormatException();
  final value = uri != null && uri.hasAuthority
      ? uri.pathSegments.last
      : input.trim();
  final match = RegExp(
    r'([0-9a-f]{8}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{12})$',
    caseSensitive: false,
  ).firstMatch(value);
  if (match == null) throw const FormatException();
  return match[1]!.replaceAll('-', '').toLowerCase();
}

String noteDigest(String title, String body) =>
    sha256.convert(utf8.encode(jsonEncode([title, body]))).toString();

enum SyncPlan { same, pull, push, conflict }

SyncPlan syncPlan(
  String local,
  String remote,
  String baseLocal,
  String baseRemote,
) {
  if (local == remote) return SyncPlan.same;
  if (local != baseLocal)
    return remote == baseRemote ? SyncPlan.push : SyncPlan.conflict;
  return remote == baseRemote ? SyncPlan.same : SyncPlan.pull;
}

class NotionApi {
  NotionApi(this.token, {this.transport});
  final String token;
  final http.Client? transport;
  static DateTime next = DateTime(2000);
  Future<Map> call(String path, [Map? data, String method = 'PATCH']) async {
    final wait = next.difference(DateTime.now());
    if (!wait.isNegative && transport == null) await Future.delayed(wait);
    next = DateTime.now().add(const Duration(milliseconds: 360));
    final req = http.Request(
      data == null ? 'GET' : method,
      Uri.https('api.notion.com', '/v1/$path'),
    )..followRedirects = false;
    req.headers.addAll({
      'Authorization': 'Bearer $token',
      'Notion-Version': '2026-12-01',
      'Content-Type': 'application/json; charset=utf-8',
    });
    if (data != null) req.bodyBytes = utf8.encode(jsonEncode(data));
    final response = await (transport?.send(req) ?? req.send())
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      if (response.statusCode == 429)
        next = DateTime.now().add(
          Duration(
            seconds: int.tryParse(response.headers['retry-after'] ?? '') ?? 30,
          ),
        );
      throw HttpException('${response.statusCode}');
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map;
  }

  Future<Map> page(String id) async {
    final p = await call('pages/${notionId(id)}');
    if (p['in_trash'] == true || p['archived'] == true)
      throw const HttpException('404');
    return p;
  }

  Future<NotebookEntry> read(String id, String local) async {
    final p = await page(id);
    final title =
        (p['properties'] as Map).values.firstWhere(
              (v) => v['type'] == 'title',
            )['title']
            as List;
    final data = await call('pages/${notionId(id)}/markdown');
    final body = data['markdown'] as String;
    if (data['truncated'] != false ||
        (data['unknown_block_ids'] as List?)?.isNotEmpty == true ||
        RegExp(
          r'<(unknown|page|database|synced_block|custom-block|file|image|video|audio|pdf)\b',
        ).hasMatch(body))
      throw const FormatException();
    final e = NotebookEntry(
      id: local,
      title: title.map((v) => v['plain_text']).join(),
      body: body,
    );
    if (e.copyText.trim().isEmpty) throw const FormatException();
    return e;
  }

  Map props(String title) => {
    'title': {
      'type': 'title',
      'title': [
        if (title.isNotEmpty)
          {
            'type': 'text',
            'text': {'content': title},
          },
      ],
    },
  };
  Future<String> create(String parent, NotebookEntry note) async {
    final p = await call('pages', {
      'parent': {'page_id': notionId(parent)},
      'properties': props(note.title),
      if (note.body.isNotEmpty) 'markdown': note.body,
    }, 'POST');
    return notionId(p['id']);
  }

  Future<void> update(String id, NotebookEntry from, NotebookEntry to) async {
    final path = 'pages/${notionId(id)}';
    if (from.body != to.body) {
      final data = await call(
        '$path/markdown',
        from.body.isEmpty
            ? {
                'type': 'insert_content',
                'insert_content': {
                  'content': to.body,
                  'position': {'type': 'start'},
                },
              }
            : {
                'type': 'update_content',
                'update_content': {
                  'content_updates': [
                    {'old_str': from.body, 'new_str': to.body},
                  ],
                },
              },
      );
      if ((data['warnings'] as List?)?.isNotEmpty == true)
        throw const FormatException();
    }
    if (from.title != to.title)
      await call(path, {'properties': props(to.title)});
  }
}

extension _Revision on NotebookEntry {
  String get digest => noteDigest(title, body);
  NotebookEntry asLocal(String key, bool pin) =>
      NotebookEntry(id: key, title: title, body: body, pinned: pin);
}

final notionSync = NoteSync();

class NoteSync extends ChangeNotifier {
  NoteSync({
    this.store = const NotebookStore(),
    HistoryStore? history,
    this.client,
  }) : vault = history ?? HistoryStore('notion');
  final HistoryStore vault;
  final NotebookStore store;
  final http.Client? client;
  String token = '', parent = '', status = '';
  final links = <String, Map>{};
  final conflicts = <String, NotebookEntry>{};
  final issues = <String, String>{};
  bool busy = false, ready = false;
  Timer? timer, debounce;
  NotionApi get api => NotionApi(token, transport: client);
  Future<void> save() =>
      vault.write({'token': token, 'parent': parent, 'links': links});
  Future<void> start() async {
    if (ready || busy || (!Platform.isWindows && client == null)) return;
    await run(() async {
      final data = await vault.read() as Map?;
      if (data != null) {
        token = data['token'];
        parent = data['parent'];
        links.addAll(Map<String, Map>.from(data['links']));
      }
      ready = true;
      if (client != null) return;
      IslandStorage.instance.addListener(schedule);
      timer = Timer.periodic(const Duration(minutes: 3), (_) => sync());
    });
    if (ready && links.isNotEmpty) await sync();
  }

  void schedule() {
    debounce?.cancel();
    if (links.isNotEmpty) debounce = Timer(const Duration(seconds: 4), sync);
  }

  String describe(Object e) {
    if (e is StateError)
      return tr(
        'Изменения в процессе · повторите после сохранения',
        'Changes in progress · retry after saving',
        'Триває редагування · повторіть після збереження',
      );
    if (e is HttpException && ['401', '403', '404'].contains(e.message))
      return tr(
        'Проверьте доступ к странице или ключ',
        'Check page access or key',
        'Перевірте доступ до сторінки або ключ',
      );
    if (e is FormatException)
      return tr(
        'Проверьте ссылку и формат страницы',
        'Check link and page format',
        'Перевірте посилання та формат сторінки',
      );
    if (e is HttpException) return 'Notion · HTTP ${e.message}';
    return tr(
      'Нет связи или локальной записи. Повторите позже',
      'Connection or storage error. Retry later',
      'Помилка мережі або сховища. Спробуйте пізніше',
    );
  }

  Future<void> run(Future<void> Function() job) async {
    if (busy) return;
    busy = true;
    status = '';
    notifyListeners();
    try {
      await job();
    } catch (e) {
      status = describe(e);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> connect(String key, String url) => run(() async {
    final id = notionId(url);
    await NotionApi(key.trim(), transport: client).page(id);
    if (links.isNotEmpty && id != parent) throw const FormatException();
    await vault.write({'token': key.trim(), 'parent': id, 'links': links});
    token = key.trim();
    parent = id;
  });
  Future<void> disconnect() => run(() async {
    await vault.clear();
    token = parent = '';
    links.clear();
    issues.clear();
    conflicts.clear();
  });
  Future<void> unlink(String id) => run(() async {
    final old = links.remove(id);
    try {
      await save();
    } catch (_) {
      if (old != null) links[id] = old;
      rethrow;
    }
    conflicts.remove(id);
    issues.remove(id);
  });
  Future<void> publish(NotebookEntry note) => run(() async {
    if (links.containsKey(note.id) || note.isLink) return;
    final id = await api.create(parent, note);
    links[note.id] = {'page': id, 'local': '', 'remote': ''};
    await save();
    await reconcile(note.id);
  });
  Future<void> importPage(String url) => run(() async {
    final id = notionId(url);
    if (id == parent || links.values.any((v) => v['page'] == id))
      throw const FormatException();
    final key = 'notion-$id-${DateTime.now().microsecondsSinceEpoch}';
    final entry = await api.read(id, key);
    await replace(null, entry);
    links[key] = {'page': id, 'local': entry.digest, 'remote': entry.digest};
    await save();
  });
  Future<void> replace(
    NotebookEntry? old,
    NotebookEntry updated, {
    bool copy = false,
  }) async {
    await store._use((file) async {
      final all = await store._load(file);
      final current = all.where((e) => e.id == updated.id).firstOrNull;
      if (current?.digest != old?.digest ||
          _drafts[IslandStorage.instance]?.id == updated.id)
        throw StateError('editing');
      await store._write(file, [
        updated.asLocal(updated.id, current?.pinned ?? false),
        if (copy && current != null)
          current.asLocal(
            'copy-${DateTime.now().microsecondsSinceEpoch}',
            false,
          ),
        ...all.where((e) => e.id != updated.id),
      ]);
    });
    if (client == null) IslandStorage.instance.notesChanged();
  }

  Future<void> sync() async {
    if (!ready || links.isEmpty || token.isEmpty) return;
    await run(() async {
      for (final id in links.keys.toList()) {
        try {
          await reconcile(id);
          issues.remove(id);
        } catch (e) {
          issues[id] = describe(e);
          if (e is SocketException ||
              e is TimeoutException ||
              e is HttpException && ['401', '429'].contains(e.message))
            break;
        }
      }
    });
  }

  Future<void> reconcile(String key, {NotebookEntry? keepBoth}) async {
    final link = links[key]!;
    final id = link['page'];
    final local = (await store.load())
        .where((e) => e.id == key && !e.isLink)
        .firstOrNull;
    if (local == null) {
      conflicts.remove(key);
      throw const HttpException('404');
    }
    var remote = await api.read(id, key);
    final plan = syncPlan(
      local.digest,
      remote.digest,
      link['local'],
      link['remote'],
    );
    var result = local;
    switch (plan) {
      case SyncPlan.conflict:
        if (keepBoth == null || keepBoth.digest != remote.digest) {
          conflicts[key] = remote;
          return;
        }
        await replace(local, remote, copy: true);
        result = remote;
      case SyncPlan.push:
        if ((await api.read(id, key)).digest != remote.digest)
          throw StateError('changed');
        if ((await store.load())
                .where((e) => e.id == key)
                .firstOrNull
                ?.digest !=
            local.digest)
          throw StateError('changed');
        await api.update(id, remote, local);
        remote = await api.read(id, key);
        if (remote.digest != local.digest) {
          conflicts[key] = remote;
          return;
        }
      case SyncPlan.pull:
        await replace(local, remote);
        result = remote;
      case SyncPlan.same:
        break;
    }
    conflicts.remove(key);
    issues.remove(key);
    if (link['local'] != result.digest || link['remote'] != remote.digest) {
      links[key] = {
        'page': id,
        'local': result.digest,
        'remote': remote.digest,
      };
      await save();
    }
  }
}
