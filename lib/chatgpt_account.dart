import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart';

import 'codex_thread.dart';
import 'history_store.dart';

typedef AiJson = Map<String, dynamic>;

const _issuer = 'https://auth.openai.com';
const _resource = 'https://api.openai.com/v1';
const _dynamicClient = 'dynamic_agent_client';
const _planScope = 'chatgpt.tokens.use.direct';
const _scope =
    'openid profile email offline_access resource.invoke $_planScope';
final _tokenUrl = Uri.parse('$_issuer/api/accounts/oauth/token');
final _metadataUrl = Uri.parse('$_issuer/.well-known/openid-configuration');
const _requestLimit = Duration(seconds: 12);

String _base64(List<int> value) => base64UrlEncode(value).replaceAll('=', '');
Uint8List _decode(String value) => base64Url.decode(base64Url.normalize(value));

final _random = Random.secure();
List<int> _bytes(int length) =>
    List.generate(length, (_) => _random.nextInt(256));
String _installationId() {
  final bytes = _bytes(16);
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return 'urn:uuid:${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

AiJson _object(String text) =>
    Map<String, dynamic>.from(jsonDecode(text) as Map);

bool _allowed(AiJson record) => (record['scope'] as String? ?? '')
    .split(RegExp(r'\s+'))
    .contains(_planScope);

class ChatGptAccount {
  ChatGptAccount({
    HistoryStore? store,
    Future<void> Function(Uri) launch = openCodexWebLink,
  }) : _store = store ?? HistoryStore('ai-chatgpt', maxBytes: 512 * 1024),
       _launch = launch;

  final HistoryStore _store;
  final Future<void> Function(Uri) _launch;
  Future<void> _tail = Future.value();
  Future<bool>? _signingIn;
  AiJson? _data;

  Future<T> _serial<T>(Future<T> Function(AiJson) action) {
    final result = _tail.then((_) async {
      final raw = _data ?? await _store.read();
      final state = _data ??= raw == null
          ? {}
          : Map<String, dynamic>.from(raw as Map);
      return action(state);
    });
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> _save(AiJson current, AiJson next) async {
    await _store.write(next);
    current
      ..clear()
      ..addAll(next);
  }

  AiJson _profile(AiJson state) =>
      Map<String, dynamic>.from(state['profile'] as Map? ?? {});

  Future<String?> account() => _serial((state) async {
    final r = _profile(state);
    if (!_allowed(r) || r['refresh_token'] is! String) return null;
    return r['email'] as String? ?? 'ChatGPT';
  });

  Future<bool> signIn() => _signingIn ??= _serial(_authorize).whenComplete(() {
    _signingIn = null;
  });

  Future<bool> _authorize(AiJson state) async {
    final saved = _profile(state);
    final host = state['host'] as String? ?? _installationId();
    if (state['host'] == null) await _save(state, {...state, 'host': host});
    final clientId = saved['client_id'] as String? ?? _dynamicClient;
    final verifier = _base64(_bytes(48));
    final nonce = _base64(_bytes(24));
    final authState = _base64(_bytes(24));
    final callback = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirect = Uri.http('127.0.0.1:${callback.port}', '/auth/callback');
    final completed = Completer<HttpRequest>();
    final listener = callback.listen((request) {
      if (request.method == 'GET' &&
          request.uri.path == redirect.path &&
          request.uri.queryParametersAll['state']?.length == 1 &&
          request.uri.queryParameters['state'] == authState &&
          !completed.isCompleted) {
        completed.complete(request);
      } else {
        request.response.statusCode = HttpStatus.badRequest;
        unawaited(request.response.close());
      }
    });
    HttpRequest? incoming;
    try {
      final authorize = Uri.parse('$_issuer/api/accounts/authorize').replace(
        queryParameters: {
          'client_id': clientId,
          if (clientId == _dynamicClient) 'agent_name_hint': 'Oh My System',
          'ext_agent_host_id': host,
          'response_type': 'code',
          'redirect_uri': redirect.toString(),
          'scope': _scope,
          'resource': _resource,
          'state': authState,
          'nonce': nonce,
          'code_challenge_method': 'S256',
          'code_challenge': _base64(sha256.convert(verifier.codeUnits).bytes),
          if (saved['id_token'] is String)
            'id_token_hint': saved['id_token'] as String,
          if (saved['email'] is String && saved['email'] != 'ChatGPT')
            'login_hint': saved['email'] as String,
        },
      );
      await _launch(authorize);
      incoming = await completed.future.timeout(const Duration(minutes: 3));
      final query = incoming.uri.queryParameters;
      final code = query['code'];
      final issued = query['client_id'] ?? clientId;
      if (query.containsKey('error') ||
          incoming.uri.queryParametersAll['code']?.length != 1 ||
          (incoming.uri.queryParametersAll['client_id']?.length ?? 0) > 1 ||
          code == null ||
          code.isEmpty ||
          issued == _dynamicClient ||
          !RegExp(r'^[A-Za-z0-9._-]{1,200}$').hasMatch(issued) ||
          clientId != _dynamicClient && issued != clientId)
        return false;
      if (saved.isEmpty)
        await _save(state, {
          ...state,
          'profile': {'client_id': issued},
        });
      final grant = await _form(_tokenUrl, {
        'grant_type': 'authorization_code',
        'client_id': issued,
        'code': code,
        'code_verifier': verifier,
        'redirect_uri': redirect.toString(),
        'resource': _resource,
      });
      final identity = await _identity(grant['id_token'], issued, nonce);
      if (saved['subject'] case final String sub when sub != identity['sub'])
        return false;
      final next = _credentials(grant, {
        'client_id': issued,
        'subject': identity['sub'],
        'email': identity['email'] is String ? identity['email'] : 'ChatGPT',
        'id_token': grant['id_token'],
      });
      await _save(state, {...state, 'profile': next});
      await _respond(
        incoming,
        _allowed(next)
            ? 'Oh My System is connected. You can close this tab.'
            : 'Signed in. ChatGPT plan usage has not been granted.',
      );
      incoming = null;
      return _allowed(next);
    } finally {
      if (incoming != null) {
        await _respond(
          incoming,
          'Oh My System could not complete sign-in. Please return to the app.',
        );
      }
      await listener.cancel();
      await callback.close(force: true);
    }
  }

  Future<void> _respond(HttpRequest req, String text) async {
    req.response.headers.contentType = ContentType.text;
    req.response.headers.set('Cache-Control', 'no-store');
    req.response.headers.set('Referrer-Policy', 'no-referrer');
    req.response.write(text);
    try {
      await req.response.close().timeout(const Duration(seconds: 2));
    } on Exception catch (_) {}
  }

  Future<AiJson> _get(Uri url) async {
    final response = await http.get(url).timeout(_requestLimit);
    if (response.statusCode != 200)
      throw StateError('Authentication metadata unavailable');
    return _object(utf8.decode(response.bodyBytes));
  }

  Future<AiJson> _form(Uri url, Map<String, String> data) async {
    final client = http.Client();
    try {
      final request = http.Request('POST', url)
        ..followRedirects = false
        ..bodyFields = data;
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(_requestLimit);
      if (response.statusCode != 200)
        throw StateError('ChatGPT authorization failed');
      return response.bodyBytes.isEmpty
          ? {}
          : _object(utf8.decode(response.bodyBytes));
    } finally {
      client.close();
    }
  }

  Future<Uri> _authorityEndpoint(String key) async {
    final metadata = await _get(_metadataUrl);
    final uri = Uri.parse(metadata[key] as String);
    if (metadata['issuer'] != _issuer ||
        uri.origin != _issuer ||
        uri.userInfo.isNotEmpty)
      throw const FormatException('Unexpected OpenAI identity endpoint');
    return uri;
  }

  Future<AiJson> _identity(Object? token, String clientId, String nonce) async {
    if (token is! String) throw const FormatException('Missing ID token');
    final parts = token.split('.');
    if (parts.length != 3) throw const FormatException('Malformed ID token');
    final header = _object(utf8.decode(_decode(parts.first)));
    if (header['alg'] != 'RS256' || header['kid'] is! String)
      throw const FormatException('ID token algorithm');
    final jwks = await _get(await _authorityEndpoint('jwks_uri'));
    final key = (jwks['keys'] as List)
        .whereType<Map>()
        .where(
          (entry) =>
              entry['kid'] == header['kid'] &&
              entry['kty'] == 'RSA' &&
              (entry['use'] == null || entry['use'] == 'sig'),
        )
        .firstOrNull;
    if (key == null) throw const FormatException('Unknown ID-token key');
    BigInt number(String value) => BigInt.parse(
      _decode(value).map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
      radix: 16,
    );
    final rsa = RSAPublicKey(
      number(key['n'] as String),
      number(key['e'] as String),
    );
    final signer = Signer('SHA-256/RSA')
      ..init(false, PublicKeyParameter<RSAPublicKey>(rsa));
    if (!signer.verifySignature(
      Uint8List.fromList('${parts[0]}.${parts[1]}'.codeUnits),
      RSASignature(_decode(parts[2])),
    ))
      throw const FormatException('Invalid ID-token signature');
    final claims = _object(utf8.decode(_decode(parts[1])));
    final audience = claims['aud'];
    final validAudience =
        audience == clientId ||
        audience is List &&
            audience.contains(clientId) &&
            (audience.length == 1 || claims['azp'] == clientId);
    if (claims['iss'] != _issuer ||
        !validAudience ||
        claims['nonce'] != nonce ||
        claims['sub'] is! String ||
        (claims['sub'] as String).isEmpty ||
        claims['exp'] is! int ||
        (claims['exp'] as int) <= DateTime.now().millisecondsSinceEpoch ~/ 1000)
      throw const FormatException('Invalid ID-token claims');
    return claims;
  }

  AiJson _credentials(AiJson grant, AiJson previous) {
    final access = grant['access_token'];
    final refresh = grant['refresh_token'];
    final expires = grant['expires_in'];
    if (access is! String ||
        access.isEmpty ||
        expires is! int ||
        expires <= 0 ||
        (grant['token_type'] as String?)?.toLowerCase() != 'bearer' ||
        refresh is! String ||
        refresh.isEmpty)
      throw const FormatException('Incomplete ChatGPT credentials');
    return {
      ...previous,
      'access_token': access,
      'refresh_token': refresh,
      'expires': DateTime.now().millisecondsSinceEpoch + expires * 1000,
      'scope': grant['scope'] as String? ?? previous['scope'] ?? '',
    };
  }

  Future<String> token() => _serial((state) async {
    final profile = _profile(state);
    if (!_allowed(profile) || profile['access_token'] is! String)
      throw StateError('Connect ChatGPT in OMS');
    final expires = profile['expires'] as int? ?? 0;
    if (expires > DateTime.now().millisecondsSinceEpoch + 90000)
      return profile['access_token'] as String;
    final grant = await _form(_tokenUrl, {
      'grant_type': 'refresh_token',
      'client_id': profile['client_id'] as String,
      'refresh_token': profile['refresh_token'] as String,
      'resource': _resource,
    });
    final next = _credentials(grant, profile);
    await _save(state, {...state, 'profile': next});
    if (!_allowed(next))
      throw StateError('ChatGPT plan permission unavailable');
    return next['access_token'] as String;
  });

  Future<void> expire(String rejectedToken) => _serial((state) async {
    final profile = _profile(state);
    if (profile['access_token'] != rejectedToken) return;
    await _save(state, {
      ...state,
      'profile': {...profile, 'expires': 0},
    });
  });

  Future<bool> signOut() => _serial((state) async {
    final profile = _profile(state);
    var revoked = true;
    final refresh = profile['refresh_token'] as String?;
    if (refresh != null) {
      try {
        await _form(await _authorityEndpoint('revocation_endpoint'), {
          'token': refresh,
          'token_type_hint': 'refresh_token',
          'client_id': profile['client_id'] as String,
        });
      } catch (_) {
        revoked = false;
      }
    }
    await _save(state, {
      ...state,
      'profile': {
        for (final k in ['client_id', 'subject', 'email'])
          if (profile[k] != null) k: profile[k],
      },
    });
    return revoked;
  });
}
