import 'l10n.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

part 'spotify_auth.dart';

typedef _Json = Map<String, dynamic>;

class SpotifyException implements Exception {
  const SpotifyException(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

class SpotifyStorage {
  const SpotifyStorage();
  static const _channel = MethodChannel('island/spotify-storage');

  Future<String?> read({required String key}) =>
      _channel.invokeMethod<String>('read', {'key': key});

  Future<void> write({required String key, required String value}) =>
      _channel.invokeMethod<void>('write', {'key': key, 'value': value});

  Future<void> delete({required String key}) =>
      _channel.invokeMethod<void>('delete', {'key': key});
}

class SpotifyClient {
  SpotifyClient({
    http.Client? transport,
    SpotifyStorage? storage,
    Future<void> Function(Uri)? launcher,
    Directory? settingsDirectory,
  }) : _transport = transport ?? http.Client(),
       _storage = storage ?? const SpotifyStorage(),
       _launchUri = launcher ?? _launch,
       _directory = settingsDirectory;
  static const redirectUri = 'http://127.0.0.1:43821/callback';
  static const dashboardUrl = 'https://developer.spotify.com/dashboard';
  static const _define = String.fromEnvironment('SPOTIFY_CLIENT_ID');
  static final _validId = RegExp(r'^[a-zA-Z0-9]{32}$');
  static SpotifyException get _signIn => SpotifyException(
    tr('Войдите в Spotify ещё раз.', 'Sign in to Spotify again.'),
    401,
  );
  final http.Client _transport;
  final SpotifyStorage _storage;
  final Future<void> Function(Uri) _launchUri;
  final Directory? _directory;
  String? _access;
  DateTime _expiry = DateTime(1970);
  DateTime _retryAt = DateTime(1970);
  Future<void>? _refreshing;
  int _generation = 0;
  bool _loggingIn = false;

  File? get _settings {
    final local = Platform.environment['LOCALAPPDATA'];
    if (_directory == null && (local == null || local.isEmpty)) return null;
    final dir = _directory ?? Directory('$local\\IslandBot');
    return File.fromUri(dir.uri.resolve('spotify.json'));
  }

  Future<String> _clientId() async {
    final file = _settings;
    if (file != null && await file.exists()) {
      try {
        final data = jsonDecode(await file.readAsString());
        if (data is _Json &&
            data['clientId'] is String &&
            _validId.hasMatch(data['clientId']))
          return data['clientId'];
      } on FormatException {
        // An invalid local override can be replaced from the settings UI.
      } on FileSystemException {
        throw SpotifyException(
          tr(
            'Не удалось прочитать настройки Spotify.',
            'Could not read Spotify settings.',
          ),
        );
      }
    }
    return _validId.hasMatch(_define) ? _define : '';
  }

  Future<bool> configured() async => (await _clientId()).isNotEmpty;
  Future<void> configure(String clientId) async {
    final value = clientId.trim();
    if (!_validId.hasMatch(value))
      throw SpotifyException(
        tr(
          'Проверьте Client ID из Spotify Dashboard.',
          'Check the Client ID from Spotify Dashboard.',
        ),
      );
    final file = _settings;
    if (file == null)
      throw SpotifyException(
        tr('Недоступна папка настроек.', 'Settings folder unavailable.'),
      );
    final old = await _clientId();
    if (old == value) return;
    if (old.isNotEmpty) await logout();
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode({'clientId': value}), flush: true);
    } on FileSystemException {
      throw SpotifyException(
        tr('Не удалось сохранить Client ID.', 'Could not save Client ID.'),
      );
    }
  }

  Future<void> openDashboard() => _launchUri(Uri.parse(dashboardUrl));
  Future<void> openSpotify() async {
    try {
      await _launchUri(Uri.parse('spotify:'));
    } on SpotifyException {
      await _launchUri(Uri.https('open.spotify.com', '/'));
    }
  }

  Future<void> openItem(String uri) {
    _validateUri(uri);
    return _launchUri(Uri.parse(uri));
  }

  Future<T> _secure<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on Exception {
      throw SpotifyException(
        tr('Хранилище Windows недоступно.', 'Windows storage unavailable.'),
      );
    }
  }

  String _key(String id) => 'islandbot.spotify.refresh.$id';
  Future<String?> _read(String id) =>
      _secure(() => _storage.read(key: _key(id)));
  Future<bool> connected() async {
    final id = await _clientId();
    return id.isNotEmpty && (await _read(id) ?? '').isNotEmpty;
  }

  Future<void> logout() async {
    _generation++;
    _access = null;
    _refreshing = null;
    final id = await _clientId();
    if (id.isNotEmpty) await _secure(() => _storage.delete(key: _key(id)));
  }

  Future<void> login() async {
    if (_loggingIn)
      throw SpotifyException(
        tr('Завершите вход в браузере.', 'Complete sign-in in the browser.'),
      );
    _loggingIn = true;
    try {
      final epoch = _generation;
      final id = await _clientId();
      if (id.isEmpty)
        throw SpotifyException(
          tr('Сначала укажите Client ID.', 'Enter a Client ID first.'),
        );
      final verifier = _nonce();
      final code = await _authorize(id, verifier, _launchUri);
      await _exchange(id, epoch, {
        'grant_type': 'authorization_code',
        'code': code,
        'code_verifier': verifier,
        'redirect_uri': redirectUri,
      });
    } finally {
      _loggingIn = false;
    }
  }

  Future<void> _exchange(
    String id,
    int epoch,
    Map<String, String> fields,
  ) async {
    if (epoch != _generation) throw _signIn;
    final request = http.Request(
      'POST',
      Uri.https('accounts.spotify.com', '/api/token'),
    )..bodyFields = {'client_id': id, ...fields};
    final response = await _send(request);
    if (epoch != _generation) throw _signIn;
    if (response.statusCode != 200) {
      if (response.statusCode == 400 && fields.containsKey('refresh_token')) {
        await logout();
        throw _signIn;
      }
      throw SpotifyException(
        tr(
          'Spotify отклонил вход. Проверьте Client ID и Redirect URI.',
          'Spotify rejected sign-in. Check Client ID and Redirect URI.',
        ),
        response.statusCode,
      );
    }
    final data = _decode(response);
    if (data is! _Json || data['access_token'] is! String) throw _signIn;
    final token = data['refresh_token'];
    if (token is String && token.isNotEmpty) {
      await _secure(() => _storage.write(key: _key(id), value: token));
    } else if (!fields.containsKey('refresh_token')) {
      throw _signIn;
    }
    if (epoch != _generation) throw _signIn;
    _access = data['access_token'];
    final seconds = data['expires_in'] is int
        ? data['expires_in'] as int
        : 3600;
    _expiry = DateTime.now().add(Duration(seconds: seconds - 30));
  }

  Future<void> _refresh(int epoch) async {
    final id = await _clientId();
    if (id.isEmpty) throw _signIn;
    final token = await _read(id);
    if (token == null || token.isEmpty) throw _signIn;
    await _exchange(id, epoch, {
      'grant_type': 'refresh_token',
      'refresh_token': token,
    });
  }

  Future<String> _bearer() async {
    if (_access == null || DateTime.now().isAfter(_expiry)) {
      final request = _refreshing ??= _refresh(_generation);
      try {
        await request;
      } finally {
        if (identical(request, _refreshing)) _refreshing = null;
      }
    }
    return _access ?? (throw _signIn);
  }

  Future<http.Response> _send(http.Request request) async {
    request.followRedirects = false;
    try {
      return await _transport
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw SpotifyException(
        tr('Spotify не ответил вовремя.', 'Spotify timed out.'),
      );
    } on http.ClientException {
      throw SpotifyException(
        tr('Нет соединения со Spotify.', 'No connection to Spotify.'),
      );
    } on IOException {
      throw SpotifyException(
        tr(
          'Проверьте подключение к интернету.',
          'Check your internet connection.',
        ),
      );
    }
  }

  dynamic _decode(http.Response response) {
    if (response.bodyBytes.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw SpotifyException(
        tr('Некорректный ответ Spotify.', 'Invalid Spotify response.'),
      );
    }
  }

  Future<dynamic> _api(
    String path, {
    String method = 'GET',
    Map<String, String>? query,
    _Json? body,
  }) async {
    final epoch = _generation;
    for (var attempt = 0; attempt < 2; attempt++) {
      if (DateTime.now().isBefore(_retryAt))
        throw SpotifyException(
          tr(
            'Лимит Spotify. Повторите позже.',
            'Spotify rate limit. Try later.',
          ),
          429,
        );
      final token = await _bearer();
      if (epoch != _generation) throw _signIn;
      final request = http.Request(
        method,
        Uri.https('api.spotify.com', '/v1/$path', query),
      )..headers['Authorization'] = 'Bearer $token';
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.bodyBytes = utf8.encode(jsonEncode(body));
      }
      final response = await _send(request);
      if (epoch != _generation) throw _signIn;
      final status = response.statusCode;
      if (status >= 200 && status < 300) {
        // Player writes have no response model. Acknowledgements need not
        // be JSON, so reconcile with the next playback state read instead.
        if (method != 'GET' && path.startsWith('me/player/')) return null;
        return _decode(response);
      }
      if (status == 401) {
        if (_access == token) _access = null;
        continue;
      }
      if (status == 429) {
        final seconds =
            int.tryParse(response.headers['retry-after'] ?? '') ?? 30;
        _retryAt = DateTime.now().add(Duration(seconds: seconds));
        throw SpotifyException(
          tr(
            'Лимит Spotify. Повторите через $seconds с.',
            'Spotify rate limit. Retry in $seconds s.',
            'Ліміт запитів Spotify. Повторіть через $seconds с.',
          ),
          status,
        );
      }
      if (status == 403 && path.startsWith('playlists/')) {
        throw SpotifyException(
          tr(
            'Доступны треки только своих и совместных плейлистов.',
            'Only owned and collaborative playlist tracks are available.',
          ),
          403,
        );
      }
      if (status == 403)
        throw SpotifyException(
          tr(
            'Нет доступа. Проверьте Premium и разрешения приложения.',
            'Access denied. Check Premium and app permissions.',
          ),
          403,
        );
      if (status == 404 && path.startsWith('me/player'))
        throw SpotifyException(
          tr(
            'Выберите устройство или откройте Spotify кнопкой ↗ вверху.',
            'Select a device or open Spotify using ↗ above.',
          ),
          404,
        );
      throw SpotifyException(
        tr(
          'Spotify не выполнил запрос ($status).',
          'Spotify request failed ($status).',
          'Помилка запиту Spotify ($status).',
        ),
        status,
      );
    }
    throw _signIn;
  }

  Future<_Json> _get(String path, [Map<String, String>? query]) async {
    final value = await _api(path, query: query);
    if (value is _Json) return value;
    if (value == null && path == 'me/player') return {};
    throw SpotifyException(
      tr('Нет данных от Spotify.', 'No data from Spotify.'),
    );
  }

  List<_Json> _list(dynamic value) =>
      value is List ? value.whereType<_Json>().toList() : [];
  Map<String, String> _page(int offset, int limit) => {
    'offset': max(0, offset).toString(),
    'limit': limit.clamp(1, 50).toString(),
  };
  Future<_Json> account() => _get('me');
  Future<_Json> current() => _get('me/player');
  Future<_Json> queue() => _get('me/player/queue');
  Future<List<_Json>> devices() async =>
      _list((await _get('me/player/devices'))['devices']);
  Future<_Json> search(String query, {int offset = 0, int limit = 10}) =>
      _get('search', {
        'q': query.trim(),
        'type': 'track,album,playlist',
        ..._page(offset, min(limit, 10)),
      });
  Future<List<_Json>> playlists({int offset = 0, int limit = 50}) async =>
      _list((await _get('me/playlists', _page(offset, limit)))['items']);
  // Spotify counts missing tracks towards the offset. Keep an empty slot
  // until the consumer has calculated the next page's position.
  Future<List<_Json>> liked({int offset = 0, int limit = 50}) async {
    final items = (await _get('me/tracks', _page(offset, limit)))['items'];
    if (items is! List) return [];
    return [
      for (final item in items)
        if (item case {'track': _Json track})
          track
        else
          const <String, dynamic>{},
    ];
  }

  Future<_Json> album(String id, {int offset = 0, int limit = 50}) async {
    _validateUri('spotify:album:$id');
    return {'tracks': await _get('albums/$id/tracks', _page(offset, limit))};
  }

  Future<_Json> playlist(String id, {int offset = 0, int limit = 50}) async {
    _validateUri('spotify:playlist:$id');
    return {'items': await _get('playlists/$id/items', _page(offset, limit))};
  }

  void _validateUri(String uri) {
    if (!RegExp(r'^spotify:(track|album|playlist|episode|artist):[A-Za-z0-9]+$')
        .hasMatch(uri)) {
      throw SpotifyException(
        tr('Некорректная ссылка Spotify.', 'Invalid Spotify link.'),
      );
    }
  }

  Future<void> _command(
    String action, {
    String method = 'PUT',
    Map<String, String>? query,
    _Json? body,
  }) async {
    await _api('me/player$action', method: method, query: query, body: body);
  }

  Future<void> transfer(String deviceId) => _command(
    '',
    body: {
      'device_ids': [deviceId],
    },
  );
  Future<void> pause() => _command('/pause');
  Future<void> next() => _command('/next', method: 'POST');
  Future<void> previous() => _command('/previous', method: 'POST');
  Future<void> volume(int percent) => _command(
    '/volume',
    query: {'volume_percent': percent.clamp(0, 100).toString()},
  );
  Future<void> seek(int ms) =>
      _command('/seek', query: {'position_ms': max(0, ms).toString()});
  Future<void> shuffle(bool on) =>
      _command('/shuffle', query: {'state': on.toString()});
  Future<void> repeat(String mode) async {
    if (!{'off', 'context', 'track'}.contains(mode))
      throw SpotifyException(
        tr('Неизвестный режим повтора.', 'Unknown repeat mode.'),
      );
    await _command('/repeat', query: {'state': mode});
  }

  Future<void> addToQueue(String uri) async {
    _validateUri(uri);
    await _command('/queue', method: 'POST', query: {'uri': uri});
  }

  Future<bool> isSaved(String uri) async {
    _validateUri(uri);
    final data = await _api('me/library/contains', query: {'uris': uri});
    return data is List && data.isNotEmpty && data.first == true;
  }

  Future<void> save(String uri, bool saved) async {
    _validateUri(uri);
    await _api(
      'me/library',
      method: saved ? 'PUT' : 'DELETE',
      query: {'uris': uri},
    );
  }

  static const maxPlaybackTracks = 100;
  static final _trackUri = RegExp(r'^spotify:track:[A-Za-z0-9]+$');

  Future<void> playTracks(List<String> uris) async {
    if (uris.isEmpty || uris.length > maxPlaybackTracks) {
      throw SpotifyException(
        tr(
          'Выберите от 1 до $maxPlaybackTracks треков.',
          'Choose between 1 and $maxPlaybackTracks tracks.',
          'Виберіть від 1 до $maxPlaybackTracks треків.',
        ),
      );
    }
    if (!uris.every(_trackUri.hasMatch)) {
      throw SpotifyException(
        tr('Некорректная ссылка Spotify.', 'Invalid Spotify link.'),
      );
    }
    await _play({'uris': List<String>.of(uris)});
  }

  Future<void> play(String uri, {String? contextUri, int? offset}) async {
    _validateUri(uri);
    if (contextUri != null) _validateUri(contextUri);
    final single =
        uri.startsWith('spotify:track:') || uri.startsWith('spotify:episode:');
    if (single && contextUri == null) {
      await _play({
        'uris': [uri],
      });
    } else {
      await _play({
        'context_uri': contextUri ?? uri,
        if (offset != null)
          'offset': {'position': max(0, offset)}
        else if (single)
          'offset': {'uri': uri},
      });
    }
  }

  Future<void> resume() => _play(null);
  // A missing Connect endpoint is not permission to raise the desktop app.
  // Opening the Spotify URI is reserved for the explicit launch button.
  Future<void> _play(_Json? body) => _command('/play', body: body);
}
