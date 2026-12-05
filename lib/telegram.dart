import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:flutter/widgets.dart' hide Size;

import 'history_store.dart';

DynamicLibrary _library() => DynamicLibrary.open(
  '${File(Platform.resolvedExecutable).parent.path}/tdjson.dll',
);
void _receive(SendPort port) {
  final dll = _library();
  final receive = dll
      .lookupFunction<
        Pointer<Utf8> Function(Double),
        Pointer<Utf8> Function(double)
      >('td_receive');
  while (true) {
    final p = receive(1);
    if (p == nullptr) continue;
    final m = jsonDecode(p.toDartString()) as Map;
    if (m.containsKey('@extra') ||
        const {
          'updateAuthorizationState',
          'updateConnectionState',
          'updateNewChat',
          'updateChatLastMessage',
          'updateChatTitle',
          'updateChatReadInbox',
          'updateNewMessage',
          'updateDeleteMessages',
          'updateMessageContent',
          'updateMessageSendFailed',
          'updateMessageSendSucceeded',
          'updateUser',
          'updateChatNotificationSettings',
        }.contains(m['@type']))
      port.send(m);
    if (m['@type'] == 'updateAuthorizationState' &&
        m['authorization_state']['@type'] == 'authorizationStateClosed')
      break;
  }
}

class TdWire {
  final inbox = ReceivePort();
  late final dll = _library();
  late final id = dll.lookupFunction<Int32 Function(), int Function()>(
    'td_create_client_id',
  )();
  late final send = dll
      .lookupFunction<
        Void Function(Int32, Pointer<Utf8>),
        void Function(int, Pointer<Utf8>)
      >('td_send');
  int seq = 0;
  final pending = <int, Completer<Map>>{};
  Future<void> start(void Function(Map) update) async {
    final execute = dll
        .lookupFunction<
          Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)
        >('td_execute');
    final quiet = '{"@type":"setLogVerbosityLevel","new_verbosity_level":0}'
        .toNativeUtf8();
    execute(quiet);
    malloc.free(quiet);
    inbox.listen((m) {
      final c = pending.remove(m['@extra']);
      if (c != null) {
        c.complete(m);
        return;
      }
      update(m);
      if (m['authorization_state']?['@type'] == 'authorizationStateClosed')
        inbox.close();
    });
    await Isolate.spawn(_receive, inbox.sendPort);
    await call('getOption', {'name': 'version'});
  }

  Future<Map> call(String method, [Map args = const {}]) async {
    final n = ++seq, c = Completer<Map>();
    pending[n] = c;
    final p = jsonEncode({'@type': method, '@extra': n, ...args})
        .toNativeUtf8();
    try {
      send(id, p);
    } finally {
      malloc.free(p);
    }
    try {
      final m = await c.future.timeout(const Duration(seconds: 18));
      if (m['@type'] == 'error') throw StateError('TDLib ${m["code"]}');
      return m;
    } finally {
      pending.remove(n);
    }
  }
}

String telegramText(Map? m) {
  final c = m?['content'];
  return c?['text']?['text'] ??
      c?['caption']?['text'] ??
      (c == null
          ? ''
          : switch (c['@type']) {
              'messagePhoto' => '📷',
              'messageVideo' => '🎬',
              'messageVoiceNote' => '🎙',
              'messageSticker' => c['sticker']?['emoji'] ?? '🙂',
              _ => '📎',
            });
}

final telegram = TelegramService();

class TelegramService extends ChangeNotifier {
  final vault = HistoryStore('telegram');
  Map config = {};
  TdWire? wire;
  String state = 'setup', qr = '', error = '';
  bool online = false, starting = false;
  int revision = 0;
  final chats = <int, Map>{}, users = <int, String>{};
  final selected = <int>{}, seen = <String>{};
  final messages = <int, Map<int, Map>>{};
  final sending = <int, String>{};
  final deliveries = <String, String>{};
  final used = <String>{};
  int? alertChat, alertMessage;
  Map? alertItem;
  int alertSerial = 0;
  Timer? hide;
  bool get reveal => config['preview'] == true;
  bool get muted =>
      (config['until'] ?? 0) > DateTime.now().millisecondsSinceEpoch;
  bool get ready => state == 'Ready';
  int get unread => selected.fold(
    0,
    (n, id) => n + (chats[id]?['unread_count'] as int? ?? 0),
  );
  void changed() {
    revision++;
    notifyListeners();
  }

  Future<void> save() => vault.write({...config, 'chosen': selected.toList()});
  Future<void> start() async {
    if (!Platform.isWindows || wire != null || starting) return;
    starting = true;
    try {
      config = Map.of(await vault.read() as Map? ?? {});
      if (config.isEmpty) return;
      selected.addAll((config['chosen'] as List).cast<int>());
      state = 'starting';
      changed();
      wire = TdWire();
      await wire!.start(update);
    } catch (_) {
      error = 'startup';
      state = 'setup';
      wire = null;
    } finally {
      starting = false;
      changed();
    }
  }

  Future<void> configure(int id, String hash) async {
    if (wire != null || id <= 0 || !RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(hash))
      throw const FormatException();
    config = {
      'id': id,
      'hash': hash,
      'key': base64Encode(
        List.generate(32, (_) => Random.secure().nextInt(256)),
      ),
      'dir': DateTime.now().microsecondsSinceEpoch.toString(),
    };
    await save();
    await start();
  }

  Future<Map> call(String type, [Map args = const {}]) =>
      wire!.call(type, args);
  Future<void> authorize() async {
    try {
      error = '';
      if (state == 'WaitTdlibParameters') {
        final root =
            '${Platform.environment["LOCALAPPDATA"]}/IslandBot/telegram/${config["dir"]}';
        await call('setTdlibParameters', {
          'database_directory': root,
          'files_directory': '$root/files',
          'database_encryption_key': config['key'],
          'use_file_database': true,
          'use_chat_info_database': true,
          'use_message_database': true,
          'api_id': config['id'],
          'api_hash': config['hash'],
          'system_language_code': 'en',
          'device_model': 'Oh My System',
          'system_version': 'Windows',
          'application_version': '0.6.13',
        });
      } else if (state == 'WaitPhoneNumber') {
        await call('requestQrCodeAuthentication', {'other_user_ids': []});
      } else if (ready) {
        await load();
      } else if (state == 'Closed') {
        wire = null;
        state = 'setup';
        config = {};
        selected.clear();
        chats.clear();
        users.clear();
        messages.clear();
        used.clear();
        seen.clear();
        sending.clear();
        deliveries.clear();
        online = false;
        dismiss();
        await vault.clear();
      }
    } catch (_) {
      error = 'connect';
    }
    changed();
  }

  Future<void> load() async {
    try {
      await call('loadChats', {
        'chat_list': {'@type': 'chatListMain'},
        'limit': 80,
      });
    } on StateError catch (e) {
      if (!e.toString().endsWith('404')) rethrow;
    }
  }

  void dismiss() {
    hide?.cancel();
    alertChat = null;
    alertMessage = null;
    alertItem = null;
    changed();
  }

  void update(Map m) {
    final type = m['@type'],
        id = m['chat_id'],
        chat = chats[id],
        msg = m['message'];
    switch (type) {
      case 'updateAuthorizationState':
        final auth = m['authorization_state'];
        state = (auth['@type'] as String).replaceFirst(
          'authorizationState',
          '',
        );
        qr = auth['link'] ?? '';
        unawaited(authorize());
      case 'updateConnectionState':
        online = m['state']['@type'] == 'connectionStateReady';
      case 'updateUser':
        final u = m['user'];
        users[u['id']] = '${u["first_name"]} ${u["last_name"]}'.trim();
        return;
      case 'updateNewChat':
        final c = m['chat'];
        if (c['type']?['@type'] == 'chatTypeSecret') return;
        chats[c['id']] = Map.of(c);
      case 'updateChatTitle':
        chat?['title'] = m['title'];
      case 'updateChatNotificationSettings':
        chat?['notification_settings'] = m['notification_settings'];
      case 'updateChatLastMessage':
        chat?['last_message'] = m['last_message'];
      case 'updateChatReadInbox':
        chat?['unread_count'] = m['unread_count'];
        if (alertChat == id &&
            (alertMessage ?? 0) <= m['last_read_inbox_message_id'])
          dismiss();
      case 'updateNewMessage':
        final cid = msg['chat_id'] as int, mid = msg['id'] as int;
        if (!chats.containsKey(cid)) return;
        chats[cid]!['last_message'] = msg;
        messages[cid]?[mid] = msg;
        final key = '$cid/$mid';
        if (!seen.add(key)) return;
        if (seen.length > 2048) seen.remove(seen.first);
        if (msg['is_outgoing'] == false &&
            selected.contains(cid) &&
            !muted &&
            (chats[cid]?['notification_settings']?['mute_for'] ?? 0) == 0 &&
            msg['is_from_offline'] != true &&
            DateTime.now().millisecondsSinceEpoch ~/ 1000 - (msg['date'] ?? 0) <
                90) {
          alertChat = cid;
          alertMessage = mid;
          alertItem = msg;
          alertSerial++;
          hide?.cancel();
          hide = Timer(const Duration(seconds: 9), dismiss);
        }
      case 'updateMessageContent':
        final entry = messages[id]?[m['message_id']];
        entry?['content'] = m['new_content'];
        if (alertChat == id && alertMessage == m['message_id'])
          alertItem?['content'] = m['new_content'];
        if (chat?['last_message']?['id'] == m['message_id'])
          chat!['last_message']['content'] = m['new_content'];
      case 'updateDeleteMessages':
        if (m['is_permanent'] != true) return;
        for (final mid in m['message_ids']) {
          messages[id]?.remove(mid);
          if (chat?['last_message']?['id'] == mid) chat!['last_message'] = null;
          if (alertChat == id && alertMessage == mid) dismiss();
        }
      case 'updateMessageSendFailed':
      case 'updateMessageSendSucceeded':
        final cid = msg['chat_id'];
        final old = m['old_message_id'];
        messages[cid]?.remove(old);
        final success = type == 'updateMessageSendSucceeded';
        if (success) messages[cid]?[msg['id']] = msg;
        final k = '$cid/$old';
        deliveries[k] = success ? 'sent' : 'failed';
        if (sending[cid] == k) sending[cid] = deliveries[k]!;
        if (deliveries.length > 128) deliveries.remove(deliveries.keys.first);
      default:
        return;
    }
    changed();
  }

  Future<void> history(int id, {bool older = false}) async {
    if (!ready || !chats.containsKey(id)) throw StateError('chat');
    final cache = messages.putIfAbsent(id, () => {});
    if (messages.length > 8) messages.remove(messages.keys.first);
    final cursor = older && cache.isNotEmpty ? cache.keys.reduce(min) : 0;
    final data = await call('getChatHistory', {
      'chat_id': id,
      'from_message_id': cursor,
      'offset': 0,
      'limit': 40,
      'only_local': false,
    });
    if (!ready || messages[id] != cache) return;
    for (final m in data['messages']) {
      cache[m['id']] = m;
    }
    if (!older && cache.length == 1 && cursor == 0)
      await history(id, older: true);
    changed();
  }

  Future<void> reply(int id, int mid, String body, String request) async {
    if (!ready ||
        !online ||
        !chats.containsKey(id) ||
        body.trim().isEmpty ||
        body.length > 4096 ||
        request.isEmpty ||
        messages[id]?.containsKey(mid) != true ||
        sending[id] == 'pending' ||
        sending[id]?.contains('/') == true ||
        !used.add(request))
      throw StateError('invalid reply');
    sending[id] = 'pending';
    changed();
    try {
      final m = await call('sendMessage', {
        'chat_id': id,
        'reply_to': {'@type': 'inputMessageReplyToMessage', 'message_id': mid},
        'input_message_content': {
          '@type': 'inputMessageText',
          'text': {'@type': 'formattedText', 'text': body, 'entities': []},
          'link_preview_options': {
            '@type': 'linkPreviewOptions',
            'is_disabled': true,
          },
          'clear_draft': false,
        },
      });
      final k = '$id/${m["id"]}';
      sending[id] = deliveries[k] ?? (m['sending_state'] == null ? 'sent' : k);
    } on TimeoutException {
      sending[id] = 'unknown';
    } catch (_) {
      sending[id] = 'failed';
    }
    changed();
  }

  Future<void> markRead(int id) async {
    final ids = messages[id]?.keys.toList() ?? [];
    if (ids.isNotEmpty)
      await call('viewMessages', {
        'chat_id': id,
        'message_ids': ids,
        'source': {'@type': 'messageSourceChatHistory'},
        'force_read': true,
      });
  }

  Map brief(Map m) => {
    'id': m['id'],
    'out': m['is_outgoing'] == true,
    'text': telegramText(m),
    'time': m['date'],
    'who':
        users[m['sender_id']?['user_id']] ??
        chats[m['sender_id']?['chat_id']]?['title'] ??
        '',
  };
  Future<Map> handle(List a) async {
    final op = a[0], id = a[1] as int;
    if (op == 'poll' && a[2] == revision) return {'same': true};
    if (ready) {
      switch (op) {
        case 'more':
          await load();
        case 'open':
        case 'older':
          await history(id, older: op == 'older');
          if (op == 'open' && ready && online) {
            try {
              await markRead(id);
            } catch (_) {
              /* Manual retry remains available. */
            }
          }
        case 'read':
          await markRead(id);
        case 'watch':
          if (chats.containsKey(id)) {
            if (!selected.add(id)) {
              selected.remove(id);
              if (alertChat == id) dismiss();
            }
            await save();
            changed();
          }
        case 'preview':
          config['preview'] = !reveal;
          await save();
          changed();
        case 'mute':
          config['until'] = muted
              ? 0
              : DateTime.now()
                    .add(const Duration(hours: 1))
                    .millisecondsSinceEpoch;
          dismiss();
          await save();
        case 'reply':
          await reply(id, a[2], a[3], a[4]);
      }
    }
    final list =
        chats.values
            .where(
              (c) =>
                  c['last_message'] != null ||
                  c['positions'] == null ||
                  (c['positions'] as List).isNotEmpty ||
                  selected.contains(c['id']) ||
                  c['id'] == id,
            )
            .toList()
          ..sort(
            (a, b) => (b['last_message']?['date'] ?? 0).compareTo(
              a['last_message']?['date'] ?? 0,
            ),
          );
    final rows = messages[id]?.values.toList() ?? [];
    rows.sort((a, b) => b['id'].compareTo(a['id']));
    final send = sending[id] ?? '';
    return {
      'revision': revision,
      'ready': ready,
      'online': online,
      'preview': reveal,
      'muted': muted,
      'delivery': send.contains('/') ? 'pending' : send,
      'chats': [
        if (ready)
          for (final c in list)
            {
              'id': c['id'],
              'name': c['title'],
              'count': c['unread_count'] ?? 0,
              'watch': selected.contains(c['id']),
              'last': reveal
                  ? telegramText(c['last_message']).characters
                        .take(100)
                        .toString()
                  : '',
              'channel': c['type']?['is_channel'] == true,
            },
      ],
      'rows': [
        if (ready)
          for (final m in rows) brief(m),
      ],
    };
  }
}
