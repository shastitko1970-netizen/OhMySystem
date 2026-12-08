import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:island_bot/updates.dart';
import 'package:material_ui/material_ui.dart';

const bytes = [77, 90, 1, 2, 3, 4];
Map<String, Object> fixture(
  String version, {
  bool preview = true,
  bool draft = false,
  String? url,
  String? digest,
  int? size,
}) {
  final filename = 'OhMySystem-$version-windows-x64-setup.exe';
  return {
    'prerelease': preview,
    'draft': draft,
    'tag_name': 'v$version',
    'assets': [
      {
        'name': filename,
        'state': 'uploaded',
        'digest': digest ?? 'sha256:' + sha256.convert(bytes).toString(),
        'size': size ?? bytes.length,
        'browser_download_url':
            url ??
            'https://github.com/shastitko1970-netizen/OhMySystem/releases/download/v$version/$filename',
      },
    ],
  };
}

Future<void> settleRequest(WidgetTester t) async {
  // HTTP package streams may dispatch on the host event loop.
  await t.pump();
  for (
    var i = 0;
    i < 12 && find.byType(LinearProgressIndicator).evaluate().isNotEmpty;
    i++
  ) {
    await t.runAsync(() => Future<void>.delayed(Duration.zero));
    await t.pump(const Duration(milliseconds: 50));
  }
  await t.pump(const Duration(milliseconds: 500));
}

void main() {
  test('release selection is numeric and opt-out excludes previews', () {
    final nextMajor = int.parse(islandVersion.split('.').first) + 1;
    final all = [
      fixture('$nextMajor.0.9', preview: false),
      fixture('$nextMajor.0.10'),
      fixture('0.5.9'),
      fixture('$nextMajor.0.12', draft: true),
      fixture('$nextMajor.0.22-rc.latest'),
    ];
    expect(
      IslandRelease.newest(all, previews: true)!.version,
      '$nextMajor.0.10',
    );
    expect(
      IslandRelease.newest(all, previews: false)!.version,
      '$nextMajor.0.9',
    );
    expect(
      IslandRelease.newest([
        fixture(islandVersion),
        fixture('0.0.1'),
      ], previews: true),
      isNull,
    );
  });
  test('preview sequence sorts numerically and stable wins at the same core version', () {
    final nextMajor = int.parse(islandVersion.split('.').first) + 1;
    final core = '$nextMajor.0.0';
    final previews = [fixture('$core-alpha.2'), fixture('$core-alpha.10')];
    expect(
      IslandRelease.newest(previews, previews: true)!.version,
      '$core-alpha.10',
    );
    previews.addAll([
      fixture('$core-rc.1', preview: false),
      fixture('$core-beta.2'),
    ]);
    expect(
      IslandRelease.newest(previews, previews: true)!.version,
      '$core-rc.1',
    );
    expect(IslandRelease.newest(previews, previews: false), isNull);
    previews.add(fixture(core, preview: false));
    expect(IslandRelease.newest(previews, previews: true)!.version, core);
    expect(IslandRelease.newest(previews, previews: false)!.version, core);
  });
  test('noncanonical URL, missing digest and invalid sizes can only link to GitHub', () {
    for (final x in [
      fixture('1.0.0', url: 'https://example.org/alt.exe'),
      fixture('1.0.0', digest: ''),
      fixture('1.0.0', size: 999999999),
      fixture('1.0.0', size: 0),
    ]) {
      expect(IslandRelease.newest([x], previews: true)!.hash, isNull);
    }
  });
  test('does not leave a partial installer after mismatches', () async {
    final dir = await Directory.systemTemp.createTemp('island-check');
    try {
      final release = IslandRelease.newest([fixture('1.0.0')], previews: true)!;
      for (final value in [
        bytes.sublist(1),
        [...bytes, 1],
        [...bytes.take(5), 5],
      ]) {
        final updater = IslandUpdater(
          MockClient((request) async => http.Response.bytes(value, 200)),
        );
        await expectLater(
          updater.download(release, temp: dir),
          throwsA(UpdateFailure.integrity),
        );
        expect(await dir.list().isEmpty, isTrue);
      }
    } finally {
      await dir.delete();
    }
  });
  test(
    'real disk round trip follows only GitHub release asset redirects',
    () async {
      final release = IslandRelease.newest([fixture('1.0.0')], previews: true)!;
      final updater = IslandUpdater(
        MockClient((request) async {
          if (request.url == release.download)
            return http.Response(
              '',
              302,
              headers: {
                'location':
                    'https://release-assets.githubusercontent.com/asset',
              },
            );
          expect(request.url.host, 'release-assets.githubusercontent.com');
          return http.Response.bytes(bytes, 200);
        }),
      );
      final file = await updater.download(release);
      try {
        expect(await file.readAsBytes(), bytes);
      } finally {
        await IslandUpdater.discard(file);
      }
      expect(await file.parent.exists(), isFalse);
      final other = IslandUpdater(
        MockClient(
          (request) async => http.Response(
            '',
            302,
            headers: {'location': 'https://example.org/asset'},
          ),
        ),
      );
      await expectLater(
        other.download(release),
        throwsA(UpdateFailure.integrity),
      );
    },
  );
  testWidgets(
    'no automatic request or installation, preview switch and English layout',
    (t) async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        expect(request.url, IslandUpdater.feed);
        return http.Response(jsonEncode([fixture('1.2.10')]), 200);
      });
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 350,
              child: SingleChildScrollView(
                child: UpdatesPanel(english: true, client: client),
              ),
            ),
          ),
        ),
      );
      expect(calls, 0);
      await t.tap(find.text('Check for updates'));
      await settleRequest(t);
      expect(calls, 1);
      expect(find.text('No newer releases found.'), findsOneWidget);
      expect(find.textContaining('Download and install'), findsNothing);
      await t.tap(find.text('Include preview releases'));
      await settleRequest(t);
      await t.tap(find.text('Check for updates'));
      await settleRequest(t);
      expect(calls, 2);
      expect(find.textContaining('1.2.10'), findsOneWidget);
      expect(find.textContaining('Download and install'), findsOneWidget);
    },
  );
  testWidgets('RU check reports a rate limit without a false success', (
    t,
  ) async {
    final client = MockClient((request) async => http.Response('', 403));
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: UpdatesPanel(english: false, client: client)),
      ),
    );
    await t.tap(find.text('Проверить обновления'));
    await settleRequest(t);
    expect(find.textContaining('ограничил'), findsOneWidget);
    expect(find.text('Новых версий не найдено.'), findsNothing);
  });
}
