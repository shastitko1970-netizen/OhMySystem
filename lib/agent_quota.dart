import 'l10n.dart' as l10n;

import 'dart:convert';

/// A local usage sample, never written to the task journal.
class AgentQuota {
  const AgentQuota(this.at, this.windows);
  final DateTime at;
  final List<({int minutes, int left, DateTime reset})> windows;

  String? label(DateTime now, {required bool english}) {
    if (now.difference(at) >= const Duration(minutes: 20)) return null;
    final labels = <String>[];
    for (final w in windows) {
      if (!w.reset.isAfter(now)) continue;
      final seconds = (w.reset.difference(now).inMilliseconds / 1000).ceil();
      final unit = seconds >= 86400
          ? '${(seconds / 86400).ceil()}${english ? "d" : "д"}'
          : seconds >= 3600
          ? '${(seconds / 3600).ceil()}${english
                ? "h"
                : l10n.ukrainian
                ? "год"
                : "ч"}'
          : '${(seconds / 60).ceil()}${english
                ? "m"
                : l10n.ukrainian
                ? "хв"
                : "м"}';
      labels.add('$unit ${w.left}%');
    }
    return labels.isEmpty ? null : labels.join('  ·  ');
  }

  static AgentQuota? parse(String line, DateTime now) {
    if (line.length > 16384 || !line.startsWith('{"timestamp":"')) return null;
    try {
      final record = jsonDecode(line);
      if (record is! Map || record['type'] != 'event_msg') return null;
      final event = record['payload'];
      if (event is! Map || event['type'] != 'token_count') return null;
      final rate = event['rate_limits'];
      if (rate is! Map || rate['limit_id'] != 'codex') return null;
      final time = DateTime.tryParse(record['timestamp'].toString());
      if (time == null ||
          time.isAfter(now.add(const Duration(minutes: 1))) ||
          now.difference(time) >= const Duration(minutes: 20))
        return null;
      final data = <({int minutes, int left, DateTime reset})>[];
      for (final window in [rate['primary'], rate['secondary']]) {
        if (window is! Map) continue;
        final minutes = window['window_minutes'],
            used = window['used_percent'],
            end = window['resets_at'];
        if (minutes is! int ||
            minutes < 1 ||
            minutes > 525600 ||
            used is! num ||
            !used.isFinite ||
            used < 0 ||
            used > 100 ||
            end is! int ||
            end < 0 ||
            end > 32503680000)
          continue;
        final reset = DateTime.fromMillisecondsSinceEpoch(end * 1000);
        if (reset.isAfter(now))
          data.add((
            minutes: minutes,
            left: (100 - used).floor(),
            reset: reset,
          ));
      }
      return data.isEmpty ? null : AgentQuota(time, data);
    } on FormatException {
      return null;
    }
  }
}
