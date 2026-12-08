import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:island_bot/ai_actions.dart';
import 'package:island_bot/chatgpt_account.dart';

Stream<List<int>> stream(String body) => Stream.value(utf8.encode(body));

class _Account extends ChatGptAccount {
  @override
  Future<String> token() async => 'test-only';
}

void main() {
  test(
    'inference skips the catalog deadline and keeps the transcript separate',
    () async {
      final response = Completer<http.Response>();
      final requested = Completer<http.Request>();
      final client = MockClient((req) {
        requested.complete(req);
        return response.future;
      });
      addTearDown(client.close);
      final deadlines = <Duration>[];
      final formatted = runZoned(
        () => ChatGptProvider(session: _Account()).run(
          client,
          'Проверь проект',
          'gpt-6-luna',
          'low',
          instructions: 'Format as plain text.',
        ),
        zoneSpecification: ZoneSpecification(
          createTimer: (_, parent, zone, duration, callback) {
            deadlines.add(duration);
            return parent.createTimer(zone, duration, callback);
          },
        ),
      );
      final request = await requested.future;
      expect(deadlines, isNot(contains(const Duration(seconds: 15))));
      expect(request.url.path, '/v1/responses');
      final payload = jsonDecode(request.body);
      expect(payload['reasoning'], {'effort': 'low'});
      expect(payload['input'], [
        {'role': 'developer', 'content': 'Format as plain text.'},
        {'role': 'user', 'content': 'Проверь проект'},
      ]);
      response.complete(
        http.Response.bytes(
          utf8.encode(
            'data: {"type":"response.output_text.delta","delta":"Проверь проект."}\n\n'
            'data: {"type":"response.completed"}\n\n',
          ),
          200,
          headers: {'Content-Type': 'text/event-stream; charset=utf-8'},
        ),
      );
      expect(await formatted, 'Проверь проект.');
    },
    timeout: const Timeout(Duration(seconds: 5)),
  );

  test('returns only deltas from a complete answer', () async {
    final result = await ChatGptProvider.decodeAnswer(
      stream(
        'data: {"type":"response.output_text.delta","delta":"Привет"}\r\n\r\n'
        'data: {"type":"response.output_text.delta","delta":", GitHub!"}\n\n'
        'data: {"type":"response.completed"}\n\n',
      ),
    );
    expect(result, 'Привет, GitHub!');
  });

  test('never returns partial cloud edits as a final answer', () async {
    for (final end in ['', 'data: {"type":"response.failed"}\n\n']) {
      await expectLater(
        ChatGptProvider.decodeAnswer(
          stream(
            'data: {"type":"response.output_text.delta","delta":"partial"}\n\n$end',
          ),
        ),
        throwsStateError,
      );
    }
  });
}
