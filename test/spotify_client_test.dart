import 'package:island_bot/l10n.dart' show uiLanguage;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:island_bot/spotify_client.dart';

class _MemoryStorage implements SpotifyStorage {
  final values = <String, String>{};

  @override
  Future<String?> read({required String key}) async => values[key];

  @override
  Future<void> write({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<void> delete({required String key}) async {
    values.remove(key);
  }
}

void main() {
  setUp(() => uiLanguage = 'ru');
  const id = '12345678901234567890123456789012';
  late Directory profile;
  final requests = <http.Request>[];
  final launches = <String>[];
  late SpotifyClient client;
  late _MemoryStorage storage;
  late http.Response Function(http.Request) respond;
  const key = 'islandbot.spotify.refresh.$id';
  setUp(() async {
    profile = await Directory.systemTemp.createTemp('island-spotify-test-');
    requests.clear();
    launches.clear();
    storage = _MemoryStorage();
    storage.values[key] = 'fake-refresh';
    respond = (_) => http.Response('{}', 200);
    client = SpotifyClient(
      storage: storage,
      settingsDirectory: profile,
      launcher: (uri) async {
        launches.add(uri.toString());
      },
      transport: MockClient((r) async {
        requests.add(r);
        if (r.url.host == 'accounts.spotify.com') {
          expect(r.bodyFields['grant_type'], 'refresh_token');
          expect(r.bodyFields['refresh_token'], 'fake-refresh');
          return http.Response(
            '{"access_token":"fake-access","expires_in":3600}',
            200,
          );
        }
        expect(r.url.host, 'api.spotify.com');
        expect(r.headers['Authorization'], 'Bearer fake-access');
        return respond(r);
      }),
    );
    await client.configure(id);
  });
  tearDown(() => profile.delete(recursive: true));

  test(
    'opening Spotify falls back to the web player without account access',
    () async {
      final fallback = SpotifyClient(
        launcher: (uri) async {
          launches.add(uri.toString());
          if (uri.scheme == 'spotify')
            throw const SpotifyException('Unavailable');
        },
      );
      await fallback.openSpotify();
      expect(launches, ['spotify:', 'https://open.spotify.com/']);
    },
  );

  test('PKCE and state use only a synthetic loopback callback', () async {
    storage.values.clear();
    String? challenge;
    final fake = SpotifyClient(
      storage: storage,
      settingsDirectory: profile,
      launcher: (uri) async {
        final params = uri.queryParameters;
        expect(uri.host, 'accounts.spotify.com');
        expect(params['redirect_uri'], SpotifyClient.redirectUri);
        expect(params['code_challenge_method'], 'S256');
        challenge = params['code_challenge'];
        final callback = Uri.parse(SpotifyClient.redirectUri);
        final state = params['state']!;
        final browser = HttpClient()..findProxy = (_) => 'DIRECT';
        try {
          Future<int> visit(String path, String nonce) async {
            final req = await browser.getUrl(
              callback.replace(
                path: path,
                queryParameters: {'state': nonce, 'code': 'synthetic'},
              ),
            );
            final res = await req.close();
            await res.drain<void>();
            return res.statusCode;
          }

          expect(await visit('/wrong', state), 400);
          expect(await visit('/callback', 'invalid'), 400);
          expect(await visit('/callback', state), 200);
        } finally {
          browser.close(force: true);
        }
      },
      transport: MockClient((r) async {
        expect(r.url.toString(), 'https://accounts.spotify.com/api/token');
        expect(r.bodyFields['client_id'], id);
        expect(r.bodyFields['code'], 'synthetic');
        expect(r.bodyFields.containsKey('client_secret'), isFalse);
        final verifier = r.bodyFields['code_verifier']!;
        expect(
          base64Url
              .encode(sha256.convert(ascii.encode(verifier)).bytes)
              .replaceAll('=', ''),
          challenge,
        );
        return http.Response(
          '{"access_token":"fake-access","refresh_token":"fake-refresh"}',
          200,
        );
      }),
    );
    expect(await fake.connected(), false);
    await fake.login();
    expect(storage.values, {key: 'fake-refresh'});
    expect(await fake.connected(), true);
    expect(
      jsonDecode(
        await File.fromUri(profile.uri.resolve('spotify.json')).readAsString(),
      ),
      {'clientId': id},
    );
    await fake.logout();
    expect(storage.values, isEmpty);
    expect(await fake.connected(), false);
  });

  test(
    'accepts non-JSON player acknowledgements but still validates reads',
    () async {
      respond = (r) => http.Response('OK', 200);
      await client.repeat('off');
      await client.playTracks(['spotify:track:a', 'spotify:track:b']);
      await expectLater(client.current(), throwsA(isA<SpotifyException>()));
    },
  );

  test(
    'shares refresh, uses current library routes and search limit',
    () async {
      respond = (r) => switch (r.url.path) {
        '/v1/me/library/contains' => http.Response('[true]', 200),
        '/v1/me/tracks' => http.Response(
          '{"items":[{"track":{"id":"a"}},{"track":null}]}',
          200,
        ),
        _ => http.Response('{}', 200),
      };
      await Future.wait([
        client.account(),
        client.search('лоу фай', offset: 10, limit: 30),
      ]);
      expect(
        requests.where((r) => r.url.host == 'accounts.spotify.com'),
        hasLength(1),
      );
      expect(
        requests
            .firstWhere((r) => r.url.path == '/v1/search')
            .url
            .queryParameters['limit'],
        '10',
      );
      expect((await client.liked()).first['id'], 'a');
      await client.playlist('abc');
      expect(requests.last.url.path, '/v1/playlists/abc/items');
      expect(await client.isSaved('spotify:track:a'), true);
      await client.save('spotify:track:a', false);
      expect(requests.last.method, 'DELETE');
      expect(requests.last.url.queryParameters['uris'], 'spotify:track:a');
      expect(launches, isEmpty);
    },
  );

  test('liked pagination counts missing and unavailable Spotify rows', () async {
    respond = (_) => http.Response(
      '{"items":[null,{"track":null},{"track":{"id":"x","is_playable":false}},'
      '{"track":{"id":"b"}},{}]}',
      200,
    );
    final page = await client.liked(offset: 50, limit: 5);
    expect(page.map((row) => row['id']), [null, null, 'x', 'b', null]);
    expect(page[2]['is_playable'], isFalse);
    await client.liked(offset: 50 + page.length, limit: 5);
    expect(requests.last.url.queryParameters, {'offset': '55', 'limit': '5'});
  });

  test(
    'playTracks sends one ordered snapshot with duplicates and no offset',
    () async {
      final uris = ['spotify:track:b', 'spotify:track:c', 'spotify:track:b'];
      final original = [...uris];
      final playing = client.playTracks(uris);
      uris.clear();
      await playing;
      final play = requests
          .where((r) => r.url.host == 'api.spotify.com')
          .single;
      expect(play.method, 'PUT');
      expect(play.url.path, '/v1/me/player/play');
      expect(jsonDecode(play.body), {'uris': original});
      expect(launches, isEmpty);
    },
  );

  test('playTracks supports the first and last valid batch sizes', () async {
    for (final count in [1, 100]) {
      final uris = List.generate(count, (i) => 'spotify:track:t$i');
      await client.playTracks(uris);
      expect(jsonDecode(requests.last.body), {'uris': uris});
    }
  });

  test('invalid lists fail before any Spotify request', () async {
    for (final uris in <List<String>>[
      [],
      List.filled(101, 'spotify:track:b'),
      ['spotify:track:b', 'spotify:album:c'],
      ['spotify:episode:c'],
      ['spotify:track:'],
      ['spotify:track:x?query'],
      ['spotify:local:a:b:c:1'],
    ]) {
      await expectLater(
        client.playTracks(uris),
        throwsA(isA<SpotifyException>()),
      );
    }
    expect(requests, isEmpty);
  });

  test(
    'inactive playback never opens the app, polls devices or repeats play',
    () async {
      respond = (_) => http.Response('{}', 404);
      final missing = throwsA(
        isA<SpotifyException>().having((e) => e.status, 'status', 404),
      );
      await expectLater(
        client.play(
          'spotify:track:song',
          contextUri: 'spotify:album:abc',
          offset: 2,
        ),
        missing,
      );
      expect(jsonDecode(requests.last.body), {
        'context_uri': 'spotify:album:abc',
        'offset': {'position': 2},
      });
      await expectLater(client.resume(), missing);
      expect(
        requests
            .where((r) => r.url.host == 'api.spotify.com')
            .map((r) => r.url.path),
        ['/v1/me/player/play', '/v1/me/player/play'],
      );
      expect(launches, isEmpty);
      await client.openSpotify();
      expect(launches, ['spotify:']);
    },
  );

  test(
    'rate limit and permission errors do not launch apps or replay actions',
    () async {
      respond = (_) => http.Response('{}', 403);
      await expectLater(
        client.resume(),
        throwsA(isA<SpotifyException>().having((e) => e.status, 'status', 403)),
      );
      respond = (_) =>
          http.Response('{}', 429, headers: {'retry-after': '120'});
      await expectLater(client.next(), throwsA(isA<SpotifyException>()));
      final count = requests.length;
      await expectLater(client.current(), throwsA(isA<SpotifyException>()));
      expect(requests, hasLength(count));
      expect(launches, isEmpty);
    },
  );
}
