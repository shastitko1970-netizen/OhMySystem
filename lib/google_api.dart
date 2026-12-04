import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

enum GooglePart {
  gmail('Gmail', 'gmail.readonly', 'gmail.googleapis.com'),
  calendar('Calendar', 'calendar.events.owned', 'www.googleapis.com'),
  drive('Drive', 'drive.metadata.readonly', 'www.googleapis.com');

  const GooglePart(this.title, this.permission, this.host);
  final String title, permission, host;
  String get scope => 'https://www.googleapis.com/auth/$permission';
}

String nonce() => base64Url
    .encode(List.generate(48, (_) => Random.secure().nextInt(256)))
    .replaceAll('=', '');
String challenge(String verifier) => base64Url
    .encode(sha256.convert(ascii.encode(verifier)).bytes)
    .replaceAll('=', '');

class GoogleError implements Exception {
  final String code;
  GoogleError(this.code);
}

class GoogleApi {
  GoogleApi(this.client, this.persist);
  final Map client;
  final Future<void> Function(Map?) persist;
  Map? session;
  String _access = '';
  DateTime _expiry = DateTime(2000);
  String get account => session?['email'] ?? '';
  bool has(GooglePart part) =>
      ((session?['scope'] ?? '') as String).split(' ').contains(part.scope);
  Future<Map> token(Map<String, String> fields) async {
    final r = await http
        .post(
          Uri.https('oauth2.googleapis.com', '/token'),
          body: {
            'client_id': client['client_id'] as String,
            'client_secret': client['client_secret'] as String,
            ...fields,
          },
        )
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw GoogleError('login');
    return jsonDecode(r.body) as Map;
  }

  Future<void> login(
    Set<GooglePart> parts,
    Future<void> Function(Uri) open,
  ) async {
    if (parts.isEmpty) throw GoogleError('scope');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirect = 'http://127.0.0.1:${server.port}/callback';
    final verifier = nonce(), state = nonce();
    try {
      final uri = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
        'client_id': client['client_id'],
        'redirect_uri': redirect,
        'response_type': 'code',
        'scope': ['openid', 'email', ...parts.map((p) => p.scope)].join(' '),
        'state': state,
        'access_type': 'offline',
        'prompt': 'select_account consent',
        'code_challenge': challenge(verifier),
        'code_challenge_method': 'S256',
      });
      await open(uri);
      final request = await server
          .firstWhere((r) {
            if (r.method == 'GET' &&
                r.uri.path == '/callback' &&
                r.uri.queryParameters['state'] == state)
              return true;
            r.response.statusCode = 400;
            unawaited(r.response.close());
            return false;
          })
          .timeout(const Duration(minutes: 4));
      final code = request.uri.queryParameters['code'];
      try {
        if (code == null) throw GoogleError('denied');
        final auth = await token({
          'code': code,
          'code_verifier': verifier,
          'redirect_uri': redirect,
          'grant_type': 'authorization_code',
        });
        if (auth['refresh_token'] == null) throw GoogleError('login');
        final info = await http
            .get(
              Uri.https('openidconnect.googleapis.com', '/v1/userinfo'),
              headers: {'Authorization': 'Bearer ${auth['access_token']}'},
            )
            .timeout(const Duration(seconds: 15));
        if (info.statusCode != 200) throw GoogleError('login');
        final identity = jsonDecode(info.body);
        if (identity['email_verified'] != true) throw GoogleError('login');
        final next = {
          'email': identity['email'],
          'scope': auth['scope'],
          'refresh_token': auth['refresh_token'],
        };
        await persist(next);
        session = next;
        _access = '';
        request.response.write(
          'Oh My System connected. You can close this tab.',
        );
      } catch (_) {
        request.response.write('Not connected. Return to OMS.');
        rethrow;
      } finally {
        await request.response.close();
      }
    } finally {
      await server.close(force: true);
    }
  }

  Future<void> disconnect() async {
    final old = session;
    await persist(null);
    session = null;
    _access = '';
    if (old != null) {
      final r = await http
          .post(
            Uri.https('oauth2.googleapis.com', '/revoke'),
            body: {'token': old['refresh_token'] as String},
          )
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) throw GoogleError('revoke');
    }
  }

  Future<Map> request(
    GooglePart part,
    String path,
    Map<String, String> query, {
    Map? event,
  }) async {
    if (!has(part)) throw GoogleError('scope');
    final current = session;
    if (_access.isEmpty || DateTime.now().isAfter(_expiry)) {
      final auth = await token({
        'grant_type': 'refresh_token',
        'refresh_token': current!['refresh_token'] as String,
      });
      if (current != session) throw GoogleError('login');
      _access = auth['access_token'];
      _expiry = DateTime.now().add(
        Duration(seconds: (auth['expires_in'] as int) - 90),
      );
    }
    final uri = Uri.https(part.host, path, query);
    final headers = {'Authorization': 'Bearer $_access'};
    final r =
        await (event == null
                ? http.get(uri, headers: headers)
                : http.post(
                    uri,
                    headers: {...headers, 'Content-Type': 'application/json'},
                    body: utf8.encode(jsonEncode(event)),
                  ))
            .timeout(const Duration(seconds: 20));
    if (current != session) throw GoogleError('login');
    if (r.statusCode == 401) {
      _access = '';
      throw GoogleError('login');
    }
    if (r.statusCode == 403) throw GoogleError('scope');
    if (r.statusCode >= 400) throw GoogleError('api');
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map;
  }

  Future<List<Map>> list(GooglePart part, String q) async {
    switch (part) {
      case GooglePart.gmail:
        final data = await request(part, '/gmail/v1/users/me/threads', {
          'maxResults': '10',
          'q': q.isEmpty ? 'in:inbox is:unread' : q,
        });
        return Future.wait<Map>([
          for (final row in data['threads'] ?? [])
            request(part, '/gmail/v1/users/me/threads/${row['id']}', {
              'format': 'metadata',
              'fields': 'id,messages(id,payload(headers),snippet)',
            }),
        ]);
      case GooglePart.calendar:
        final data = await request(
          part,
          '/calendar/v3/calendars/primary/events',
          {
            'maxResults': '20',
            'singleEvents': 'true',
            'orderBy': 'startTime',
            'timeMin': DateTime.now().toUtc().toIso8601String(),
            if (q.isNotEmpty) 'q': q,
          },
        );
        return List<Map>.from(data['items'] ?? []);
      case GooglePart.drive:
        final data = await request(part, '/drive/v3/files', {
          'pageSize': '20',
          'orderBy': 'modifiedTime desc',
          'fields': 'files(id,name,webViewLink,modifiedTime)',
          'q':
              "trashed = false" +
              (q.isEmpty ? '' : " and name contains '${driveLiteral(q)}'"),
        });
        return List<Map>.from(data['files'] ?? []);
    }
  }
}

String driveLiteral(String s) =>
    s.replaceAll(r'\', r'\\').replaceAll("'", r"\'");
String mailHeader(Map msg, String key) {
  for (final h in msg['payload']?['headers'] ?? []) {
    if (h['name'].toString().toLowerCase() == key.toLowerCase())
      return h['value'].toString();
  }
  return '';
}

String plainMail(Map p) {
  if (p['mimeType'] == 'text/plain' &&
      (p['filename'] ?? '') == '' &&
      p['body']?['data'] is String) {
    return utf8.decode(
      base64Url.decode(base64Url.normalize(p['body']['data'])),
      allowMalformed: true,
    );
  }
  return [for (final child in p['parts'] ?? []) plainMail(child)]
      .where((s) => s.isNotEmpty)
      .join('\n');
}
