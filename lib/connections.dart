import 'package:material_ui/material_ui.dart' show IconData, Icons;

import 'l10n.dart';

/// Public shortcuts only. Opening a website does not grant OMS account access.
/// Never append the search query, clipboard or current note to these URLs.
enum ConnectionService {
  gmail('Gmail', Icons.mail_outline_rounded, 'mail.google.com'),
  drive('Google Drive', Icons.cloud_outlined, 'drive.google.com'),
  calendar(
    'Google Calendar',
    Icons.calendar_month_rounded,
    'calendar.google.com',
  ),
  chatgpt('ChatGPT', Icons.auto_awesome_outlined, 'chatgpt.com'),
  dots('ChatGPT Dots', Icons.bubble_chart_outlined, 'chatgpt.com', '/dots'),
  notion('Notion', Icons.article_outlined, 'www.notion.so'),
  telegram('Telegram', Icons.send_rounded, 'web.telegram.org');

  const ConnectionService(
    this.title,
    this.icon,
    this._host, [
    this._path = '/',
  ]);
  final String title, _host, _path;
  final IconData icon;
  String get id => 'service:$name';
  Uri get landing => Uri.https(_host, _path);
  static ConnectionService? fromId(String id) =>
      values.where((service) => service.id == id).firstOrNull;

  String get description => switch (this) {
    gmail => tr(
      'Открыть почту в браузере',
      'Open your inbox in a browser',
      'Відкрити пошту в браузері',
    ),
    drive => tr(
      'Открыть файлы в браузере',
      'Browse your files on the web',
      'Відкрити файли в браузері',
    ),
    calendar => tr(
      'Открыть расписание в браузере',
      'View your calendar on the web',
      'Відкрити розклад у браузері',
    ),
    chatgpt => tr(
      'Открыть ChatGPT в браузере',
      'Open ChatGPT on the web',
      'Відкрити ChatGPT у браузері',
    ),
    dots => tr(
      'Открыть Dots в браузере',
      'Open Dots on the web',
      'Відкрити Dots у браузері',
    ),
    notion => tr(
      'Открыть страницы в браузере',
      'Open your workspace on the web',
      'Відкрити сторінки в браузері',
    ),
    telegram => tr(
      'Открыть чаты в Telegram Web',
      'Open chats in Telegram Web',
      'Відкрити чати в Telegram Web',
    ),
  };

  /// Upper bounds for future adapters, never a list of granted permissions.
  /// The ChatGPT shortcut does not expose the desktop app's conversations.
  Set<ConnectionScope> get allowed => switch (this) {
    gmail || telegram => const {
      ConnectionScope.list,
      ConnectionScope.detail,
      ConnectionScope.reply,
    },
    drive || calendar => const {ConnectionScope.list, ConnectionScope.detail},
    notion => const {
      ConnectionScope.list,
      ConnectionScope.detail,
      ConnectionScope.publishNote,
    },
    chatgpt || dots => const {},
  };
}

/// Application-level permissions. Each adapter must additionally enforce its
/// own provider's grants and restrictions on individual resources.
enum ConnectionScope { list, detail, reply, publishNote }

/// Summary rows must not include complete message bodies or file contents.
typedef ConnectionRow = ({String id, String title, String preview});

/// One adapter represents exactly one account and one service. The account
/// label is for display during confirmation, never a token or a session key.
abstract interface class ConnectionAdapter {
  ConnectionService get service;
  String get accountLabel;
  Future<List<ConnectionRow>> list(String query);
  Future<String> detail(String id);
  Future<void> submit(ConnectionDraft draft);
  Future<void> disconnect();
}

/// Immutable preview. The adapter receives exactly what the user reviewed.
final class ConnectionDraft {
  ConnectionDraft._(
    this._issuer,
    this.service,
    this.accountLabel,
    this.scope,
    this.target,
    this.body,
  );
  final Object _issuer;
  final ConnectionService service;
  final String accountLabel;
  final ConnectionScope scope;
  final ConnectionRow target;
  final String body;
  bool _used = false;
}

/// Create only after explicit account authorization. No global registry of
/// signed-in users, automatic fetches or persistent copies of private content.
final class ConnectionAccess {
  ConnectionAccess(this._adapter, Set<ConnectionScope> grants)
    : _grants = Set.unmodifiable(grants) {
    if (!_adapter.service.allowed.containsAll(grants)) {
      throw ArgumentError('Unsupported permission');
    }
  }

  final ConnectionAdapter _adapter;
  final Set<ConnectionScope> _grants;
  final _issuer = Object();
  Future<void>? _disconnecting;

  void _require(ConnectionScope scope) {
    if (_disconnecting != null || !_grants.contains(scope)) {
      throw StateError('Access unavailable');
    }
  }

  Future<List<ConnectionRow>> list([String query = '']) async {
    _require(ConnectionScope.list);
    final rows = await _adapter.list(query);
    _require(ConnectionScope.list);
    return List.unmodifiable(rows);
  }

  Future<String> detail(String id) async {
    _require(ConnectionScope.detail);
    final value = await _adapter.detail(id);
    _require(ConnectionScope.detail);
    return value;
  }

  ConnectionDraft prepare(
    ConnectionScope scope,
    ConnectionRow target,
    String body,
  ) {
    _require(scope);
    if (scope != ConnectionScope.reply &&
        scope != ConnectionScope.publishNote) {
      throw ArgumentError('A write permission is required');
    }
    if (target.id.trim().isEmpty ||
        target.title.trim().isEmpty ||
        body.trim().isEmpty) {
      throw ArgumentError('Destination and content are required');
    }
    return ConnectionDraft._(
      _issuer,
      _adapter.service,
      _adapter.accountLabel,
      scope,
      target,
      body,
    );
  }

  /// One attempt per draft, including cancellation and ambiguous network
  /// failures. A retry requires another review, never a background resend.
  Future<bool> confirm(
    ConnectionDraft draft,
    Future<bool> Function(ConnectionDraft) review,
  ) async {
    _require(draft.scope);
    if (draft._issuer != _issuer || draft._used)
      throw StateError('Invalid draft');
    draft._used = true;
    if (!await review(draft)) return false;
    _require(draft.scope);
    await _adapter.submit(draft);
    return true;
  }

  /// Stop local access immediately, even if provider cleanup is slow or fails.
  Future<void> revoke() =>
      _disconnecting ??= Future<void>.microtask(_adapter.disconnect);
}
