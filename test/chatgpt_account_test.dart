import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:island_bot/chatgpt_account.dart';
import 'package:island_bot/history_store.dart';

class _LoopbackHttp extends HttpOverrides {}

Future<http.Response> getLocal(Uri uri) =>
    HttpOverrides.runWithHttpOverrides(() => http.get(uri), _LoopbackHttp());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const vault = MethodChannel('island/vault');

  test(
    'OAuth binds to loopback, rejects wrong state and honors denial',
    () async {
      final dir = await Directory.systemTemp.createTemp('oms-oauth-');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(vault, (call) async => call.arguments);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(vault, null);
        await dir.delete(recursive: true);
      });
      final opened = Completer<Uri>();
      final account = ChatGptAccount(
        store: HistoryStore('ai-chatgpt', directory: dir),
        launch: (uri) async => opened.complete(uri),
      );
      final login = account.signIn();
      expect(identical(account.signIn(), login), true);
      final url = await opened.future;
      expect(url.origin, 'https://auth.openai.com');
      expect(url.path, '/api/accounts/authorize');
      final query = url.queryParameters;
      expect(query['client_id'], 'dynamic_agent_client');
      expect(query['agent_name_hint'], 'Oh My System');
      expect(query['code_challenge_method'], 'S256');
      expect(query['code_challenge'], hasLength(43));
      expect(query['nonce'], isNot(query['state']));
      final callback = Uri.parse(query['redirect_uri']!);
      expect(callback.host, '127.0.0.1');
      expect(callback.path, '/auth/callback');
      final wrong = await getLocal(
        callback.replace(queryParameters: {'state': 'wrong'}),
      );
      expect(wrong.statusCode, 400);
      final denied = await getLocal(
        callback.replace(
          queryParameters: {'state': query['state']!, 'error': 'access_denied'},
        ),
      );
      expect(denied.statusCode, 200);
      expect(await login, false);
      expect(await account.account(), isNull);
    },
    timeout: const Timeout(Duration(seconds: 15)),
  );
}
