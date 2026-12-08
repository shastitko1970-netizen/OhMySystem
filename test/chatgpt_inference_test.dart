import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/ai_actions.dart';

Stream<List<int>> stream(String body) => Stream.value(utf8.encode(body));

void main() {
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
