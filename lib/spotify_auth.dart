part of 'spotify_client.dart';

String _nonce() {
  final random = Random.secure();
  return base64Url
      .encode(List.generate(48, (_) => random.nextInt(256)))
      .replaceAll('=', '');
}

Future<void> _launch(Uri uri) async {
  if (!Platform.isWindows)
    throw SpotifyException(tr('Нужна Windows.', 'Windows required.'));
  final system = Platform.environment['SystemRoot'] ?? r'C:\Windows';
  try {
    final result = await Process.run('$system\\System32\\rundll32.exe', [
      'url.dll,FileProtocolHandler',
      uri.toString(),
    ], runInShell: false).timeout(const Duration(seconds: 12));
    if (result.exitCode == 0) return;
  } on ProcessException {
    // The shell handler is unavailable.
  } on TimeoutException {
    // Do not launch a second browser or Spotify window.
  }
  throw SpotifyException(
    tr(
      'Не удалось открыть приложение. Проверьте настройки Windows.',
      'Could not open the app. Check Windows settings.',
    ),
  );
}

Future<String> _authorize(
  String clientId,
  String verifier,
  Future<void> Function(Uri) launch,
) async {
  final state = _nonce();
  final challenge = base64Url
      .encode(sha256.convert(ascii.encode(verifier)).bytes)
      .replaceAll('=', '');
  final redirect = Uri.parse(SpotifyClient.redirectUri);
  final HttpServer server;
  try {
    server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      redirect.port,
      shared: false,
    );
  } on SocketException {
    throw SpotifyException(
      tr(
        'Порт 43821 занят. Закройте второй вход в Spotify.',
        'Port 43821 in use. Close the other Spotify sign-in.',
      ),
    );
  }
  final result = Completer<String>();
  final subscription = server.listen(
    (request) async {
      final response = request.response;
      response.headers
        ..contentType = ContentType.text
        ..set('Cache-Control', 'no-store')
        ..set('Referrer-Policy', 'no-referrer');
      final params = request.uri.queryParametersAll;
      final codes = params['code'];
      final valid =
          !result.isCompleted &&
          request.method == 'GET' &&
          request.headers.value('host') == redirect.authority &&
          request.uri.path == redirect.path &&
          params['state']?.length == 1 &&
          params['state']!.single == state &&
          (params.containsKey('error') ||
              (codes?.length == 1 && codes!.single.isNotEmpty));
      if (!valid) {
        response.statusCode = HttpStatus.badRequest;
        response.write(tr('Неверный запрос.', 'Invalid request.'));
      } else {
        response.write(
          tr(
            'Вернитесь в Oh My System. Это окно можно закрыть.',
            'Return to Oh My System. You can close this window.',
          ),
        );
      }
      try {
        await response.close();
      } on IOException {
        // The user may have closed the browser tab.
      }
      if (valid && !result.isCompleted) {
        result.complete(params.containsKey('error') ? '' : codes!.single);
      }
    },
    onError: (Object _) {
      if (!result.isCompleted) result.complete('');
    },
  );
  try {
    await launch(
      Uri.https('accounts.spotify.com', '/authorize', {
        'client_id': clientId,
        'response_type': 'code',
        'redirect_uri': SpotifyClient.redirectUri,
        'state': state,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'scope':
            'user-read-private user-read-playback-state user-read-currently-playing '
            'user-modify-playback-state playlist-read-private playlist-read-collaborative '
            'user-library-read user-library-modify playlist-modify-public',
      }),
    );
    final code = await result.future.timeout(
      const Duration(minutes: 3),
      onTimeout: () => throw SpotifyException(
        tr(
          'Время входа истекло. Попробуйте снова.',
          'Sign-in timed out. Try again.',
        ),
      ),
    );
    if (code.isEmpty)
      throw SpotifyException(tr('Вход отменён.', 'Sign-in canceled.'));
    return code;
  } finally {
    await server.close(force: true);
    await subscription.cancel();
  }
}
