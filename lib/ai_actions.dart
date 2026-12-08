import 'dart:io';
import 'dart:convert';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'chatgpt_account.dart';

abstract interface class AiProvider {
  Future<String?> account();
  Future<bool> signIn();
  Future<bool> signOut();
  Future<Map<String, List<String>>> models();
  Future<String> run(
    http.Client client,
    String prompt,
    String model,
    String effort, {
    String instructions = '',
  });
}

class ChatGptProvider implements AiProvider {
  ChatGptProvider({ChatGptAccount? session})
    : _session = session ?? ChatGptAccount();
  final ChatGptAccount _session;
  @override
  Future<String?> account() => _session.account();
  @override
  Future<bool> signIn() => _session.signIn();
  @override
  Future<bool> signOut() => _session.signOut();

  Future<http.StreamedResponse> _send(
    http.Client client,
    String path, {
    Object? body,
    Duration? headerTimeout,
  }) async {
    final token = await _session.token();
    final request =
        http.Request(
            body == null ? 'GET' : 'POST',
            Uri.https('api.openai.com', '/v1/$path'),
          )
          ..followRedirects = false
          ..headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final pending = client.send(request);
    final response = await (headerTimeout == null
        ? pending
        : pending.timeout(headerTimeout));
    if (response.statusCode != 200) {
      if (response.statusCode == 401) await _session.expire(token);
      throw StateError('ChatGPT request failed (${response.statusCode})');
    }
    return response;
  }

  @override
  Future<Map<String, List<String>>> models() async {
    final client = http.Client();
    try {
      final result = await _send(
        client,
        'models',
        headerTimeout: const Duration(seconds: 15),
      );
      return OmsAi.decodeModels(
        await utf8.decoder
            .bind(result.stream)
            .join()
            .timeout(const Duration(seconds: 12)),
      );
    } finally {
      client.close();
    }
  }

  @override
  Future<String> run(
    http.Client client,
    String prompt,
    String model,
    String effort, {
    String instructions = '',
  }) async {
    final result = await _send(
      client,
      'responses',
      body: {
        'model': model.isEmpty ? 'gpt-6-luna' : model,
        'input': [
          if (instructions.isNotEmpty)
            {'role': 'developer', 'content': instructions},
          {'role': 'user', 'content': prompt},
        ],
        if (OmsAi.efforts.contains(effort)) 'reasoning': {'effort': effort},
        'store': false,
        'stream': true,
      },
    );
    return decodeAnswer(result.stream);
  }

  static Future<String> decodeAnswer(Stream<List<int>> body) async {
    final answer = StringBuffer();
    var complete = false;
    await for (final line
        in body.transform(utf8.decoder).transform(const LineSplitter())) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trimLeft();
      if (data == '[DONE]') break;
      final event = jsonDecode(data) as Map;
      switch (event['type']) {
        case 'response.output_text.delta':
          final delta = event['delta'];
          if (delta is String) answer.write(delta);
          if (answer.length > 200000)
            throw const FormatException('AI response too long');
        case 'response.completed':
          complete = true;
        case 'error' || 'response.failed' || 'response.incomplete':
          throw StateError('ChatGPT could not complete the request');
      }
      if (complete) break;
    }
    if (!complete || answer.isEmpty)
      throw StateError('Incomplete ChatGPT response');
    return answer.toString().trim();
  }
}

class OmsAi {
  OmsAi({
    AiProvider? provider,
    this.timeout = const Duration(seconds: 95),
    this.instructions = '',
  }) : _provider = provider ?? _default;
  static final _default = ChatGptProvider();
  static MethodChannel? remote;
  static int _nextJob = 0;
  final AiProvider _provider;
  final Duration timeout;
  final String instructions;
  static const maxInputLength = 60000;
  http.Client? _client;
  int? _remoteJob;
  bool stopped = false;

  void cancel() {
    stopped = true;
    _client?.close();
    if (_remoteJob case final int id) unawaited(_cancel(id));
  }

  Future<void> _cancel(int id) async {
    try {
      await remote?.invokeMethod<bool>('aiCancel', id);
    } catch (_) {}
  }

  static const efforts = [
    'minimal',
    'low',
    'medium',
    'high',
    'xhigh',
    'max',
    'ultra',
  ];

  static Map<String, List<String>> decodeModels(String json) {
    final data = jsonDecode(json);
    return {
      for (final m in data['models'] as List)
        if (m['visibility'] == 'list' && m['slug'] is String)
          m['slug'] as String: [
            for (final r in m['supported_reasoning_levels'] ?? [])
              if (efforts.contains(r['effort'])) r['effort'] as String,
          ],
    };
  }

  Future<Map<String, List<String>>> models() async {
    if (remote case final MethodChannel channel) {
      final result = await channel.invokeMethod<Map>('aiModels');
      return {
        for (final entry in (result ?? const {}).entries)
          entry.key as String: (entry.value as List).cast<String>(),
      };
    }
    if (!await connected()) return {};
    return _provider.models();
  }

  Future<String?> account() async {
    if (remote case final MethodChannel channel) {
      return channel.invokeMethod<String>('aiAccount');
    }
    return _provider.account();
  }

  Future<bool> login() async {
    if (remote case final MethodChannel channel) {
      return await channel.invokeMethod<bool>('aiLogin') ?? false;
    }
    return _provider.signIn();
  }

  Future<bool> logout() => _provider.signOut();

  Future<bool> connected() async {
    try {
      return await account() != null;
    } catch (_) {
      return false;
    }
  }

  Future<String> run(
    String prompt, {
    String model = '',
    String effort = '',
  }) async {
    if (model.isNotEmpty &&
        !RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._-]{0,79}$').hasMatch(model)) {
      throw const FormatException('Invalid model');
    }
    if (stopped || prompt.length > maxInputLength)
      throw StateError('Cannot run AI action');
    if (remote case final MethodChannel channel) {
      final id = _remoteJob = ++_nextJob;
      try {
        final answer = await channel.invokeMethod<String>('aiRun', [
          id,
          prompt,
          model,
          effort,
          instructions,
        ]);
        if (answer == null || stopped) throw StateError('AI request ended');
        return answer;
      } finally {
        _remoteJob = null;
      }
    }
    final client = _client = http.Client();
    try {
      return await _provider
          .run(client, prompt, model, effort, instructions: instructions)
          .timeout(timeout);
    } finally {
      client.close();
      _client = null;
    }
  }
}

class SearchPrefs {
  SearchPrefs(Directory? dir)
    : file = File(
        '${dir?.path ?? "${Platform.environment['LOCALAPPDATA']}/IslandBot"}/search-actions.json',
      );
  final File file;
  Map<String, dynamic> data = {};
  Future<void> read() async {
    if (await file.exists())
      data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  }

  Future<void> save() async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.$pid.tmp');
    await tmp.writeAsString(jsonEncode(data), flush: true);
    await tmp.rename(file.path);
  }
}

String? voiceEdit(String phrase, String selected) {
  final command = phrase.trim().toLowerCase().replaceFirst(
    RegExp(r'[.!?]+$'),
    '',
  );
  return switch (command) {
    'верхний регистр' ||
    'великими літерами' ||
    'uppercase' => selected.toUpperCase(),
    'нижний регистр' ||
    'малими літерами' ||
    'lowercase' => selected.toLowerCase(),
    'сделай списком' || 'зроби списком' || 'make a list' =>
      selected
          .split(RegExp(r'[,;\n]+'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .map((s) => '• $s')
          .join('\n'),
    _ => null,
  };
}
