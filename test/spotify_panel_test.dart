import 'package:island_bot/l10n.dart' show uiLanguage;
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/spotify_client.dart';
import 'package:island_bot/spotify_panel.dart';
import 'package:material_ui/material_ui.dart';

typedef Json = Map<String, dynamic>;
const song = <String, dynamic>{
  'type': 'track',
  'name': 'Маяк',
  'uri': 'spotify:track:1',
  'duration_ms': 183000,
  'artists': [
    {'name': 'Любимый исполнитель'},
  ],
};

class _Fake implements SpotifyClient {
  bool ready = true;
  final calls = <String>[];
  @override
  Future<bool> configured() async => ready;
  @override
  Future<bool> connected() async => ready;
  @override
  Future<void> configure(String value) async {
    calls.add('configured');
    ready = true;
  }

  @override
  Future<void> login() async => calls.add('login');
  @override
  Future<void> logout() async => calls.add('logout');
  @override
  Future<Json> account() async => {'display_name': 'Аня'};
  @override
  Future<Json> current() async => {
    'item': {...song, 'name': 'Сейчас звучит'},
    'device': {'volume_percent': 50, 'name': 'Desktop'},
    'is_playing': true,
    'progress_ms': 18000,
    'repeat_state': 'off',
  };
  @override
  Future<Json> search(String query, {int offset = 0, int limit = 10}) async {
    calls.add('search $query');
    return {
      'tracks': {
        'items': [song, null],
      },
      'albums': {
        'items': [
          {
            'name': 'Утро',
            'type': 'album',
            'id': 'a',
            'uri': 'spotify:album:a',
          },
        ],
      },
    };
  }

  @override
  Future<Json> album(String id, {int offset = 0, int limit = 50}) async => {
    'tracks': {
      'items': [song],
    },
  };
  @override
  Future<void> play(String uri, {String? contextUri, int? offset}) async =>
      calls.add('play $uri $contextUri $offset');
  @override
  Future<void> addToQueue(String uri) async => calls.add('queue $uri');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<List<Json>> liked({int offset = 0, int limit = 50}) async => [song];
  @override
  Future<List<Json>> devices() async => [
    {'name': 'Телефон', 'type': 'Smartphone', 'id': 'phone'},
  ];
  @override
  Future<void> transfer(String id) async => calls.add('transfer $id');
  @override
  Future<Json> queue() async =>
      throw const SpotifyException('Лимит запросов', 429);
  @override
  Future<bool> isSaved(String uri) async => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Slow extends _Fake {
  final profile = Completer<Json>();
  final playlistsPage = Completer<List<Json>>();
  final pauseRequest = Completer<void>();
  final stale = Completer<Json>();
  int currentReads = 0, playlistReads = 0, likedReads = 0;
  bool slowPoll = false;
  @override
  Future<Json> account() => profile.future;
  @override
  Future<Json> current() {
    currentReads++;
    if (slowPoll) return stale.future;
    return super.current();
  }

  @override
  Future<List<Json>> playlists({int offset = 0, int limit = 50}) {
    playlistReads++;
    return playlistsPage.future;
  }

  @override
  Future<List<Json>> liked({int offset = 0, int limit = 50}) async {
    likedReads++;
    return [song];
  }

  @override
  Future<void> pause() {
    calls.add('pause');
    return pauseRequest.future;
  }

  @override
  Future<void> resume() async => calls.add('resume');
  @override
  Future<void> next() async => calls.add('next');
  @override
  Future<void> openSpotify() async => calls.add('launch');
  @override
  Future<void> openItem(String uri) async => calls.add('item $uri');
}

Future<void> mount(
  WidgetTester t,
  _Fake api, {
  VoidCallback? onClose,
  IslandPreferences? preferences,
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Center(
        child: SizedBox(
          width: 500,
          height: 490,
          child: SpotifyPanel(
            accent: const Color(0xff90dfbc),
            client: api,
            codexStatus: 'Codex · 00:05',
            onClose: onClose ?? () {},
            preferences: preferences,
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
  await t.pumpAndSettle();
}

void main() {
  setUp(() => uiLanguage = 'ru');
  testWidgets(
    'slow profile and playlists do not stall tabs or open the desktop app',
    (t) async {
      final api = _Slow();
      await mount(t, api);
      expect(api.currentReads, 1);
      expect(api.profile.isCompleted, isFalse);
      await t.tap(find.text('Плейлисты'));
      await t.pump(const Duration(milliseconds: 16));
      expect(api.playlistReads, 1);
      expect(find.text('Загружаю…'), findsOneWidget);
      await t.tap(find.text('Любимые'));
      await t.pump(const Duration(milliseconds: 16));
      expect(find.text('Маяк'), findsOneWidget);
      await t.tap(find.text('Плейлисты'));
      await t.pump(const Duration(milliseconds: 16));
      expect(api.playlistReads, 1);
      await t.tap(find.text('Любимые'));
      await t.pump(const Duration(milliseconds: 16));
      expect(api.likedReads, 1);
      await t.pump(const Duration(seconds: 2));
      api.playlistsPage.complete([
        {'name': 'Понедельник', 'type': 'playlist', 'id': 'abc'},
      ]);
      api.profile.complete({'display_name': 'Ира'});
      await t.pumpAndSettle();
      expect(find.text('Понедельник'), findsNothing);
      expect(find.text('Маяк'), findsOneWidget);
      expect(find.text('Ира'), findsOneWidget);
      await t.tap(find.text('Плейлисты'));
      await t.pump(const Duration(milliseconds: 16));
      expect(find.text('Понедельник'), findsOneWidget);
      expect(api.playlistReads, 1);
      await t.tap(find.text('Spotify'));
      await t.pump();
      expect(api.calls, isEmpty);
      await tap(t, find.byTooltip('Открыть приложение Spotify'));
      expect(api.calls, ['launch']);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'transport responds in the next frame and reconciles once after quick taps',
    (t) async {
      final api = _Slow();
      await mount(t, api);
      await t.tap(find.byTooltip('Пауза'));
      await t.pump(const Duration(milliseconds: 16));
      expect(find.byTooltip('Продолжить'), findsOneWidget);
      expect(api.calls, ['pause']);
      await t.tap(find.byTooltip('Продолжить'));
      await t.pump(const Duration(milliseconds: 16));
      expect(find.byTooltip('Пауза'), findsOneWidget);
      await t.tap(find.byTooltip('Следующий трек'));
      await t.pump(const Duration(milliseconds: 16));
      expect(api.currentReads, 1);
      await t.tap(find.text('Любимые'));
      await t.pump(const Duration(milliseconds: 16));
      expect(find.text('Маяк'), findsOneWidget);
      api.pauseRequest.complete();
      await t.pump();
      expect(api.calls, ['pause', 'resume', 'next']);
      expect(api.currentReads, 1);
      await t.pump(const Duration(milliseconds: 360));
      expect(api.currentReads, 2);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('late player results cannot undo optimistic controls', (t) async {
    final api = _Slow();
    await mount(t, api);
    api.slowPoll = true;
    await t.pump(const Duration(seconds: 13));
    expect(api.currentReads, 2);
    await t.tap(find.byTooltip('Пауза'));
    await t.pump();
    api.stale.complete({'is_playing': true, 'item': song});
    await t.pump();
    expect(find.byTooltip('Продолжить'), findsOneWidget);
    api.pauseRequest.completeError(
      const SpotifyException('Ошибка управления', 404),
    );
    await t.pump();
    expect(find.byTooltip('Пауза'), findsOneWidget);
    expect(find.text('Ошибка управления'), findsOneWidget);
    expect(api.calls, ['pause']);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Setup requires explicit input, permits login and logout', (
    t,
  ) async {
    final api = _Fake()..ready = false;
    await mount(t, api);
    expect(find.text(SpotifyClient.redirectUri), findsOneWidget);
    await tap(t, find.text('Подключить Spotify'));
    expect(api.calls, isEmpty);
    await t.enterText(find.byType(TextField), 'test-client');
    await tap(t, find.text('Подключить Spotify'));
    expect(api.calls, ['configured', 'login']);
    expect(find.text('Аня'), findsOneWidget);
    expect(find.text('Codex · 00:05'), findsOneWidget);
    await tap(t, find.byTooltip('Выйти из Spotify'));
    expect(find.text('Выйти из аккаунта Spotify?'), findsOneWidget);
    expect(find.text('К островку'), findsOneWidget);
    expect(api.calls, ['configured', 'login']);
    await tap(t, find.text('Отмена'));
    expect(api.calls, ['configured', 'login']);
    expect(find.text('Сейчас звучит'), findsOneWidget);
    await tap(t, find.byTooltip('Выйти из Spotify'));
    await tap(t, find.text('Выйти из аккаунта'));
    expect(find.text('Подключить Spotify'), findsOneWidget);
    expect(api.calls.last, 'logout');
  });

  testWidgets('return button is always available and never logs out', (
    t,
  ) async {
    var closed = 0;
    final api = _Fake()..ready = false;
    await mount(t, api, onClose: () => closed++);
    await tap(t, find.text('К островку'));
    expect(closed, 1);
    expect(api.calls, isEmpty);
    await t.pumpWidget(const SizedBox());
    api.ready = true;
    await mount(t, api, onClose: () => closed++);
    await tap(t, find.text('К островку'));
    await tap(t, find.byTooltip('Выйти из Spotify'));
    await tap(t, find.text('К островку'));
    expect(closed, 3);
    expect(api.calls, isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('custom palette is applied to Spotify and its status', (t) async {
    const colors = IslandColors(
      background: Color(0xfffff6ec),
      panel: Color(0xffeee4dc),
      accent: Color(0xff014a38),
      text: Color(0xff181116),
      muted: Color(0xff665351),
    );
    await mount(
      t,
      _Fake(),
      preferences: const IslandPreferences(customColors: colors),
    );
    expect(t.widget<Text>(find.text('К островку')).style?.color, colors.accent);
    expect(t.widget<Text>(find.text('Spotify')).style?.color, colors.text);
    expect(
      t.widget<Text>(find.text('Codex · 00:05')).style?.color,
      colors.muted,
    );
    expect(
      t.widget<TextField>(find.byType(TextField)).decoration?.fillColor,
      colors.panel,
    );
    expect(
      t
          .widgetList<Material>(find.byType(Material))
          .any((m) => m.color == colors.background),
      isTrue,
    );
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'Search is explicit, selects album context, supports queue, devices and playback',
    (t) async {
      final api = _Fake();
      await mount(t, api);
      await t.enterText(find.byType(TextField), 'Маяк');
      expect(api.calls, isEmpty);
      await tap(t, find.byTooltip('Найти'));
      expect(api.calls, ['search Маяк']);
      await tap(t, find.byTooltip('В очередь'));
      expect(api.calls.last, 'queue spotify:track:1');
      await tap(t, find.text('Альбомы'));
      await tap(t, find.text('Утро'));
      await tap(t, find.text('Маяк'));
      expect(api.calls.last, 'play spotify:track:1 spotify:album:a 0');
      await tap(t, find.byTooltip('Назад'));
      expect(find.text('Утро'), findsOneWidget);
      await tap(t, find.text('Любимые'));
      expect(find.text('Маяк'), findsOneWidget);
      await tap(t, find.byTooltip('Пауза'));
      expect(api.calls.last, 'pause');
      await tap(t, find.text('Устройства'));
      await tap(t, find.text('Телефон'));
      expect(api.calls.last, 'transfer phone');
      await tap(t, find.text('Очередь'));
      expect(find.text('Лимит запросов'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
