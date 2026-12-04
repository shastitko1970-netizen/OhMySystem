import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/agent_quota.dart';

void main() {
  final now = DateTime.utc(2026, 12, 3);
  String sample({
    String id = 'codex',
    int used = 12,
    String type = 'event_msg',
  }) => jsonEncode({
    'timestamp': now.toIso8601String(),
    'type': type,
    'payload': {
      'type': 'token_count',
      'rate_limits': {
        'limit_id': id,
        'primary': {
          'used_percent': used,
          'window_minutes': 10080,
          'resets_at': now.millisecondsSinceEpoch ~/ 1000 + 3600,
        },
        'secondary': {
          'used_percent': 98.5,
          'window_minutes': 300,
          'resets_at': now.millisecondsSinceEpoch ~/ 1000 + 50,
        },
      },
    },
  });
  test('remaining quota follows actual window, reset and freshness', () {
    final quota = AgentQuota.parse(sample(), now)!;
    expect(quota.label(now, english: true), '1h 88%  ·  1m 1%');
    expect(
      quota.label(now.add(const Duration(minutes: 1)), english: false),
      '59м 88%',
    );
    expect(
      quota.label(now.add(const Duration(minutes: 20)), english: false),
      isNull,
    );
  });
  test(
    'unrelated, malformed and invalid quota samples do not create a reading',
    () {
      for (final line in [
        sample(id: 'other'),
        sample(type: 'response_item'),
        '{"timestamp":"bad',
        'not json',
      ]) {
        expect(AgentQuota.parse(line, now), isNull);
      }
      expect(
        AgentQuota.parse(sample(used: 101), now)!.label(now, english: true),
        '1m 1%',
      );
    },
  );
}
