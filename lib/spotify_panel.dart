import 'l10n.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'preferences.dart';
import 'spotify_client.dart';

typedef _Json = Map<String, dynamic>;
const _categories = ['tracks', 'albums', 'playlists'];

enum _Tab { search, playlists, liked, queue, devices }

_Json _map(dynamic value) => value is _Json ? value : {};
List<_Json> _items(dynamic value) =>
    value is List ? value.whereType<_Json>().toList() : [];
String _artists(_Json item) =>
    _items(item['artists'])
        .map((a) => a['name'])
        .whereType<String>()
        .join(', ');
String _time(int ms) =>
    '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';

class SpotifyPanel extends StatefulWidget {
  const SpotifyPanel({
    super.key,
    required this.accent,
    required this.onClose,
    this.client,
    this.codexStatus,
    this.preferences,
    this.startWithoutRepeat = false,
    this.onStartWithoutRepeat,
  });
  final bool startWithoutRepeat;
  final ValueChanged<bool>? onStartWithoutRepeat;
  final Color accent;
  final VoidCallback onClose;
  final SpotifyClient? client;
  final String? codexStatus;
  final IslandPreferences? preferences;
  @override
  State<SpotifyPanel> createState() => _SpotifyPanelState();
}

class _SpotifyPanelState extends State<SpotifyPanel> {
  // The desktop app owns one Connect session across panel closes. Reuse
  // its HTTP connection pool, access token and server-imposed rate limits.
  static final _desktopClient = SpotifyClient();
  late final api = widget.client ?? _desktopClient;
  final query = TextEditingController(), clientId = TextEditingController();
  bool busy = false, connected = false, configured = false, editing = false;
  bool visible = true, more = false;
  bool confirmingLogout = false;
  String? error, notice;
  String account = '', lastQuery = '';
  Timer? poll, feedback, clock, sync;
  final _transportQueue = <({String? key, Future<void> Function() send})>[];
  bool sending = false;
  bool? saved;
  int revision = 0, category = 0, offset = 0;
  int _libraryRevision = 0, _accountRevision = 0, _searchOffset = 0;
  bool browsing = false;
  final _pages = <_Tab, ({DateTime loaded, List<_Json> data})>{};
  final _fetches = <_Tab, Future<List<_Json>>>{};
  _Tab tab = _Tab.search;
  _Json player = {}, search = {};
  _Json? collection;
  List<_Json> rows = [], entries = [];
  double? dragging, adjusting;
  DateTime received = DateTime.now();
  IslandPreferences get _prefs =>
      widget.preferences ?? const IslandPreferences();
  Color get accent => widget.preferences?.colors.accent ?? widget.accent;
  Color get _quiet => _prefs.colors.muted;
  Color get _text => _prefs.colors.text;
  Color get _surface => _prefs.colors.panel;
  Color get _onAccent =>
      accent.computeLuminance() > 0.179 ? Colors.black : Colors.white;
  Color get _warning => _prefs.colors.background.computeLuminance() > 0.179
      ? const Color(0xffa42539)
      : const Color(0xffffb6b5);
  _Json get track => _map(player['item']);
  _Json get device => _map(player['device']);
  bool get playing => player['is_playing'] == true;
  int get duration => track['duration_ms'] as int? ?? 0;
  int get elapsed =>
      ((player['progress_ms'] as int? ?? 0) +
              (playing
                  ? DateTime.now().difference(received).inMilliseconds
                  : 0))
          .clamp(0, duration);

  @override
  void initState() {
    super.initState();
    _run(() async {
      configured = await api.configured();
      if (mounted && configured && await api.connected()) await _load();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    visible = TickerMode.valuesOf(context).enabled;
    _schedule();
  }

  void _schedule() {
    poll?.cancel();
    clock?.cancel();
    if (mounted &&
        visible &&
        connected &&
        !confirmingLogout &&
        error == null &&
        !busy) {
      poll = Timer(Duration(seconds: playing ? 12 : 20), _poll);
      if (playing) {
        clock = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted && !busy && dragging == null) setState(() {});
        });
      }
    }
  }

  Future<void> _poll() async {
    if (!mounted || !visible || !connected || sending || confirmingLogout)
      return;
    final snapshot = ++revision;
    try {
      final result = await api.current();
      if (mounted && snapshot == revision) setState(() => _update(result));
    } catch (e) {
      if (mounted && snapshot == revision) setState(() => _fail(e));
    } finally {
      if (snapshot == revision) _schedule();
    }
  }

  void _update(_Json data) {
    final previous = track['uri'];
    player = data;
    _stateRead = DateTime.now();
    received = DateTime.now();
    final uri = track['uri'];
    if (_pending != null && _pendingDevice != device['id']) {
      _pending = null;
      _say(
        tr(
          'Устройство изменилось. Выберите трек снова.',
          'Device changed. Select the track again.',
          'Пристрій змінився. Виберіть трек знову.',
        ),
      );
    }
    if (uri != previous) {
      saved = null;
      if (mounted && uri is String && track['type'] == 'track') {
        unawaited(_readSaved(uri));
      }
    }
  }

  Future<void> _readSaved(String uri) async {
    try {
      final value = await api.isSaved(uri);
      if (mounted && track['uri'] == uri && saved == null) {
        setState(() => saved = value);
      }
    } catch (_) {
      // The player remains usable without library access.
    }
  }

  void _fail(Object e) {
    error = e is SpotifyException
        ? e.message
        : tr(
            'Не удалось связаться со Spotify. Проверьте подключение.',
            'Could not reach Spotify. Check your connection.',
          );
    if (e is SpotifyException && e.status == 401) {
      _transportQueue.clear();
      connected = false;
      revision++;
      _clearLibrary();
      poll?.cancel();
      clock?.cancel();
      sync?.cancel();
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy || !mounted) return;
    poll?.cancel();
    feedback?.cancel();
    setState(() {
      busy = true;
      error = notice = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) _fail(e);
    } finally {
      if (mounted) {
        setState(() => busy = false);
        _schedule();
      }
    }
  }

  void _say(String text) {
    if (!mounted) return;
    feedback?.cancel();
    setState(() => notice = text);
    feedback = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => notice = null);
    });
  }

  Future<void> _load() async {
    if (!mounted) return;
    connected = true;
    // Library navigation does not depend on the profile or the current track.
    // An already linked account can browse while both requests are in flight.
    unawaited(_poll());
    unawaited(_profile(++_accountRevision));
  }

  Future<void> _profile(int snapshot) async {
    try {
      final user = await api.account();
      if (mounted && connected && snapshot == _accountRevision) {
        setState(
          () => account =
              user['display_name'] ??
              user['id'] ??
              tr('Мой аккаунт', 'My account'),
        );
      }
    } catch (e) {
      if (mounted && snapshot == _accountRevision) setState(() => _fail(e));
    }
  }

  void _clearLibrary() {
    _libraryRevision++;
    _accountRevision++;
    browsing = false;
    _pages.clear();
    _fetches.clear();
    account = lastQuery = '';
    player = {};
    _showRepeat = false;
    _pending = null;
    _stateRead = null;
    search = {};
    saved = null;
    collection = null;
    rows = [];
    entries = [];
    category = offset = _searchOffset = 0;
    tab = _Tab.search;
  }

  Future<void> _login() => _run(() async {
    if (!configured || editing) {
      final value = clientId.text.trim();
      if (value.isEmpty) {
        error = tr(
          'Введите Client ID приложения Spotify.',
          'Enter your Spotify app Client ID.',
        );
        return;
      }
      await api.configure(value);
      if (!mounted) return;
      configured = true;
      editing = false;
      clientId.clear();
    }
    await api.login();
    await _load();
  });

  Future<void> _logout() => _run(() async {
    revision++;
    sync?.cancel();
    _transportQueue.clear();
    _clearLibrary();
    connected = false;
    confirmingLogout = false;
    query.clear();
    await api.logout();
  });

  // The transport and the library are independent. Render absolute changes
  // immediately, order writes, then read Connect once after the burst.
  void _command(Future<void> Function() send, {String? key, _Json? patch}) {
    if (!mounted || !connected || confirmingLogout) return;
    if (key != null) _transportQueue.removeWhere((c) => c.key == key);
    if (_transportQueue.length >= 8) {
      _say(tr('Дождитесь ответа плеера', 'Wait for the player'));
      return;
    }
    final before = player;
    final beforeTime = received;
    revision++;
    poll?.cancel();
    sync?.cancel();
    feedback?.cancel();
    setState(() {
      notice = error = null;
      if (patch != null) {
        player = {...player, 'progress_ms': elapsed, ...patch};
        received = DateTime.now();
      }
      _transportQueue.add((key: key, send: send));
    });
    if (!sending) unawaited(_sendCommands(before, beforeTime));
  }

  Future<void> _sendCommands(_Json before, DateTime beforeTime) async {
    sending = true;
    try {
      while (mounted && _transportQueue.isNotEmpty) {
        final command = _transportQueue.removeAt(0);
        await command.send();
      }
    } catch (e) {
      _transportQueue.clear();
      if (mounted)
        setState(() {
          player = before;
          received = beforeTime;
          _fail(e);
        });
    } finally {
      if (mounted) setState(() => sending = false);
      if (mounted && connected) {
        _schedule();
        sync?.cancel();
        sync = Timer(const Duration(milliseconds: 350), _poll);
      }
    }
  }

  // Cache just the first library page for a minute, in this panel only.
  // If a user hops back before the first request finishes, share that read.
  Future<List<_Json>> _firstPage(_Tab next) async {
    final cached = _pages[next];
    if (cached != null &&
        DateTime.now().difference(cached.loaded) < const Duration(minutes: 1)) {
      return cached.data;
    }
    final read = _fetches[next] ??= next == _Tab.liked
        ? api.liked()
        : api.playlists();
    try {
      final data = await read;
      if (mounted && identical(read, _fetches[next])) {
        _pages[next] = (loaded: DateTime.now(), data: data);
      }
      return data;
    } finally {
      if (identical(read, _fetches[next])) _fetches.remove(next);
    }
  }

  void _selectTab(_Tab next) {
    if (next == _Tab.search) {
      setState(() {
        _libraryRevision++;
        browsing = false;
        error = notice = null;
        tab = next;
        collection = null;
        offset = _searchOffset;
      });
      return;
    }
    if (next == tab && collection == null) {
      if (browsing) return;
      _pages.remove(next); // Explicit re-selection refreshes the page.
    }
    _browse(next);
  }

  Future<void> _browse(_Tab next, {bool append = false, _Json? parent}) async {
    if (!mounted || !connected || (append && browsing)) return;
    final ticket = ++_libraryRevision;
    final start = append ? offset : 0;
    final text = query.text.trim();
    setState(() {
      error = notice = null;
      browsing = true;
      if (!append) {
        if (parent != null && collection == null) {
          _previousOffset = offset;
          _previousMore = more;
        }
        tab = next;
        collection = parent;
        more = false;
        offset = 0;
        if (parent != null) {
          entries = [];
        } else if (next != _Tab.search) {
          rows = [];
        }
      }
    });
    try {
      if (next == _Tab.search && parent == null && !append && text.isEmpty) {
        tab = next;
        collection = null;
        search = {};
        lastQuery = '';
        _searchOffset = category = 0;
        return;
      }
      List<_Json> data = [];
      bool hasMore = false;
      int count = 0;
      if (parent != null) {
        final album = parent['type'] == 'album';
        final id = parent['id'] as String;
        final result = album
            ? await api.album(id, offset: start)
            : await api.playlist(id, offset: start);
        final page = _map(result[album ? 'tracks' : 'items']);
        final raw = page['items'] as List? ?? [];
        count = raw.length;
        hasMore = page['next'] != null;
        for (final (index, value) in raw.indexed) {
          final row = _map(value);
          final item = album ? row : _map(row['item'] ?? row['track']);
          if (item.isNotEmpty) data.add({...item, '_index': start + index});
        }
      } else {
        switch (next) {
          case _Tab.search:
            final q = append ? lastQuery : text;
            final results = await api.search(q, offset: start);
            if (!mounted || ticket != _libraryRevision) return;
            if (!append) {
              category = 0;
              search = {};
            }
            lastQuery = q;
            for (final key in _categories) {
              final page = _map(results[key]);
              search[key] = {
                ...page,
                'items': [
                  if (append) ..._items(_map(search[key])['items']),
                  ..._items(page['items']),
                ],
              };
            }
            count = 10;
          case _Tab.playlists:
            data = append
                ? await api.playlists(offset: start)
                : await _firstPage(next);
            count = data.length;
            hasMore = count == 50;
          case _Tab.liked:
            data = append
                ? await api.liked(offset: start)
                : await _firstPage(next);
            count = data.length;
            hasMore = count == 50;
            data = data.where((x) => x.isNotEmpty).toList();
          case _Tab.queue:
            data = _items((await api.queue())['queue']);
          case _Tab.devices:
            data = await api.devices();
        }
      }
      if (!mounted || ticket != _libraryRevision) return;
      offset = start + count;
      more = hasMore;
      if (parent != null) {
        entries = [if (append) ...entries, ...data];
      } else if (next == _Tab.search) {
        _searchOffset = offset;
      } else {
        rows = [if (append) ...rows, ...data];
      }
    } catch (e) {
      if (mounted && ticket == _libraryRevision) setState(() => _fail(e));
    } finally {
      if (mounted && ticket == _libraryRevision)
        setState(() => browsing = false);
    }
  }

  int _previousOffset = 0;
  bool _previousMore = false;
  void _back() => setState(() {
    _libraryRevision++;
    browsing = false;
    collection = null;
    offset = _previousOffset;
    more = _previousMore;
  });

  @override
  void dispose() {
    poll?.cancel();
    clock?.cancel();
    feedback?.cancel();
    sync?.cancel();
    _transportQueue.clear();
    query.dispose();
    clientId.dispose();
    super.dispose();
  }

  Widget _label(
    String text, {
    double size = 13,
    Color? color,
    bool bold = false,
  }) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: color ?? _text,
      fontSize: size,
      height: 1.25,
      fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
    ),
  );

  Widget _button(
    IconData icon,
    String tip,
    VoidCallback? action, {
    bool selected = false,
    bool primary = false,
    bool transport = false,
  }) => IconButton(
    tooltip: tip,
    onPressed: busy && !transport ? null : action,
    style: IconButton.styleFrom(
      minimumSize: const Size.square(34),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      backgroundColor: primary
          ? accent
          : selected
          ? accent.withValues(alpha: 0.12)
          : Colors.transparent,
      foregroundColor: primary
          ? _onAccent
          : selected
          ? accent
          : _text,
      padding: const EdgeInsets.all(6),
    ),
    icon: Icon(icon, size: primary ? 22 : 19),
  );

  Widget _field(
    TextEditingController controller,
    String placeholder,
    IconData icon,
    VoidCallback submit,
  ) => TextField(
    controller: controller,
    enabled: !busy,
    onSubmitted: (_) => submit(),
    textInputAction: TextInputAction.search,
    style: TextStyle(fontSize: 14, color: _text),
    cursorColor: accent,
    decoration: InputDecoration(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      hintText: placeholder,
      hintStyle: TextStyle(color: _quiet, fontSize: 13),
      prefixIcon: Icon(icon, size: 18, color: _quiet),
      prefixIconConstraints: const BoxConstraints(minWidth: 38),
      filled: true,
      fillColor: _surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide.none,
      ),
    ),
  );

  Widget _setup() => ListView(
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
    children: [
      Icon(Icons.graphic_eq_rounded, size: 45, color: accent),
      const SizedBox(height: 8),
      Text(
        tr('Музыка в островке', 'Music on the island'),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 21,
          color: _text,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        tr(
          'Для управления нужен Spotify Premium и открытый плеер на одном из устройств.',
          'Control requires Spotify Premium and an open player on a device.',
        ),
        textAlign: TextAlign.center,
        style: TextStyle(color: _quiet, fontSize: 13),
      ),
      const SizedBox(height: 14),
      if (!configured || editing) ...[
        Row(
          children: [
            Expanded(
              child: _label(
                tr(
                  '1. Создайте приложение в Spotify',
                  '1. Create a Spotify app',
                ),
                bold: true,
              ),
            ),
            TextButton(
              onPressed: busy ? null : () => _run(api.openDashboard),
              child: Text(
                tr('Панель ↗', 'Dashboard ↗', 'Панель ↗'),
                style: TextStyle(color: accent),
              ),
            ),
          ],
        ),
        _label(
          tr(
            '2. Добавьте этот Redirect URI и сохраните настройки',
            '2. Add this Redirect URI and save',
          ),
          bold: true,
        ),
        Row(
          children: [
            Expanded(child: _label(SpotifyClient.redirectUri, color: _quiet)),
            _button(
              Icons.copy_rounded,
              tr('Скопировать Redirect URI', 'Copy Redirect URI'),
              () async {
                await Clipboard.setData(
                  const ClipboardData(text: SpotifyClient.redirectUri),
                );
                _say(tr('Адрес скопирован', 'Address copied'));
              },
            ),
          ],
        ),
        _field(
          clientId,
          tr('3. Вставьте Client ID', '3. Paste your Client ID'),
          Icons.key_rounded,
          _login,
        ),
        const SizedBox(height: 5),
        _label(
          tr(
            'Client Secret не нужен. Вход откроется в браузере.',
            'Client Secret is not required. Sign-in opens in the browser.',
          ),
          size: 12,
          color: _quiet,
        ),
      ],
      const SizedBox(height: 14),
      FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: _onAccent,
        ),
        onPressed: busy ? null : _login,
        child: Text(
          busy
              ? tr('Подождите…', 'Please wait…')
              : tr('Подключить Spotify', 'Connect Spotify'),
        ),
      ),
      if (configured)
        TextButton(
          onPressed: busy ? null : () => setState(() => editing = !editing),
          style: TextButton.styleFrom(foregroundColor: accent),
          child: Text(
            editing
                ? tr('Оставить прежний Client ID', 'Keep existing Client ID')
                : tr('Изменить Client ID', 'Change Client ID'),
          ),
        ),
    ],
  );

  Widget _cover(_Json item, {double size = 38}) {
    final images = _items(item['images'] ?? _map(item['album'])['images']);
    final url = images.isEmpty ? null : images.last['url'] as String?;
    final fallback = ColoredBox(
      color: accent.withValues(alpha: 0.09),
      child: Icon(
        item['type'] == 'playlist'
            ? Icons.queue_music_rounded
            : Icons.music_note_rounded,
        color: accent,
        size: 20,
      ),
    );
    return SizedBox.square(
      dimension: size,
      child: url != null && url.startsWith('https://')
          ? Image.network(
              url,
              fit: BoxFit.contain,
              cacheWidth: 110,
              errorBuilder: (_, _, _) => fallback,
            )
          : fallback,
    );
  }

  Widget _titles(String title, String subtitle) => Expanded(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(title, bold: true, size: 14),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 2),
          _label(subtitle, size: 12, color: _quiet),
        ],
      ],
    ),
  );

  bool _showRepeat = false;
  String? _pendingDevice;
  ({Future<void> Function() play, bool replace, bool askRepeat, String title})?
  _pending;
  DateTime? _stateRead;

  String _modeLabel(Object? mode) => switch (mode) {
    'off' => tr('Выкл.', 'Off', 'Вимк.'),
    'context' => tr('Список', 'List', 'Список'),
    'track' => tr('Один трек', 'One track', 'Один трек'),
    _ => '—',
  };

  void _repeat(String mode) {
    setState(() => _showRepeat = false);
    _command(
      () => api.repeat(mode),
      key: 'repeat',
      patch: {'repeat_state': mode},
    );
  }

  Widget _repeatOptions() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: _label(tr('Повтор', 'Repeat'), bold: true)),
            _button(
              Icons.close_rounded,
              tr('Назад', 'Back'),
              () => setState(() => _showRepeat = false),
            ),
          ],
        ),
        SizedBox(
          height: 36,
          child: Row(
            children: [
              for (final mode in ['off', 'context', 'track'])
                _pill(
                  _modeLabel(mode),
                  player['repeat_state'] == mode,
                  () => _repeat(mode),
                ),
            ],
          ),
        ),
        if (widget.onStartWithoutRepeat != null)
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: accent,
            title: Text(
              tr(
                'Начинать новый список без повтора',
                'Start new lists without repeat',
                'Починати новий список без повтору',
              ),
              style: TextStyle(color: _text, fontSize: 13),
            ),
            value: widget.startWithoutRepeat,
            onChanged: widget.onStartWithoutRepeat,
          ),
      ],
    ),
  );

  void _start(
    String title,
    Future<void> Function() play, {
    bool replace = false,
    bool loneTrack = false,
  }) {
    if (_pending != null) return;
    if (sending) {
      _say(tr('Дождитесь ответа плеера', 'Wait for the player'));
      return;
    }
    _command(() async {
      // Connect can also be controlled by a phone or another desktop.
      if (widget.startWithoutRepeat ||
          _stateRead == null ||
          DateTime.now().difference(_stateRead!) > const Duration(seconds: 6)) {
        final state = await api.current();
        if (!mounted || !connected) return;
        setState(() => _update(state));
      }
      final repeat = player['repeat_state'];
      final askRepeat =
          (repeat == 'track' || (loneTrack && repeat == 'context')) &&
          !widget.startWithoutRepeat;
      if (replace || askRepeat) {
        _pendingDevice = device['id'] as String?;
        setState(
          () => _pending = (
            play: play,
            replace: replace,
            askRepeat: askRepeat,
            title: title,
          ),
        );
        return;
      }
      await _playSelection(play, widget.startWithoutRepeat);
    }, key: 'start');
  }

  Future<void> _playSelection(Future<void> Function() play, bool clear) async {
    if (clear &&
        (player['repeat_state'] == 'track' ||
            player['repeat_state'] == 'context')) {
      await api.repeat('off');
      if (!mounted || !connected) return;
      setState(() => player = {...player, 'repeat_state': 'off'});
    }
    await play();
    if (mounted) _stateRead = null;
  }

  Widget _confirmPlay() {
    final request = _pending!;
    void proceed(bool clear) {
      setState(() => _pending = null);
      _command(() => _playSelection(request.play, clear), key: 'start');
    }

    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _label(request.title, bold: true, size: 16),
            const SizedBox(height: 8),
            if (request.replace)
              Text(
                tr(
                  'Начать новый список с этого трека? Текущая очередь Spotify может измениться.',
                  'Start a new list here? This may change your Spotify queue.',
                  'Почати новий список із цього треку? Черга Spotify може змінитися.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(color: _quiet, fontSize: 13),
              ),
            if (request.askRepeat)
              Text(
                tr(
                  'Эта песня будет повторяться.',
                  'This song will repeat.',
                  'Ця пісня повторюватиметься.',
                ),
                style: TextStyle(color: _text, fontSize: 13),
              ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              children: [
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: _onAccent,
                  ),
                  onPressed: () =>
                      proceed(request.askRepeat || widget.startWithoutRepeat),
                  child: Text(
                    request.askRepeat
                        ? tr(
                            'Без повтора',
                            'Play without repeat',
                            'Без повтору',
                          )
                        : tr('Начать список', 'Start list', 'Почати список'),
                  ),
                ),
                if (request.askRepeat)
                  TextButton(
                    onPressed: () => proceed(false),
                    child: _label(
                      tr('С повтором', 'Keep repeat', 'З повтором'),
                    ),
                  ),
                TextButton(
                  onPressed: () => setState(() => _pending = null),
                  child: _label(tr('Отмена', 'Cancel')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static final _trackPattern = RegExp(r'^spotify:track:[A-Za-z0-9]+$');
  static Iterable<String> _playable(Iterable<_Json> items) sync* {
    for (final item in items) {
      final uri = item['uri'];
      if (item['is_playable'] != false &&
          item['is_local'] != true &&
          uri is String &&
          _trackPattern.hasMatch(uri))
        yield uri;
    }
  }

  void _playRow(List<_Json> list, int index, bool canLoad) {
    final item = list[index];
    final uri = item['uri'] as String;
    final title = item['name'] as String? ?? tr('Слушать', 'Play');
    final parent = collection?['uri'] as String?;
    if (parent != null ||
        item['type'] == 'album' ||
        item['type'] == 'playlist') {
      _start(
        title,
        () => api.play(uri, contextUri: parent, offset: item['_index']),
      );
      return;
    }
    final source = tab;
    if (source == _Tab.queue && index == 0) {
      _command(() async {
        final latest = _items((await api.queue())['queue']);
        if (!mounted || !connected) return;
        if (latest.isEmpty || latest.first['uri'] != uri) {
          _say(
            tr(
              'Очередь изменилась. Выберите трек снова.',
              'Queue changed. Select the track again.',
              'Черга змінилася. Виберіть трек знову.',
            ),
          );
        } else {
          await api.next();
        }
        if (mounted && tab == _Tab.queue) await _browse(_Tab.queue);
      }, key: 'start');
      return;
    }
    final start = offset;
    final q = lastQuery;
    final uris = _playable(list.skip(index))
        .take(SpotifyClient.maxPlaybackTracks)
        .toList();
    if (uris.isEmpty || uris.first != uri) return;
    // For a repeating list wrap back to its first row, including when
    // playback starts at the last row. Never append skipped queue entries.
    final prefix = source == _Tab.queue
        ? const <String>[]
        : _playable(list.take(index))
              .take(SpotifyClient.maxPlaybackTracks)
              .toList();
    _start(
      title,
      () async {
        if (canLoad && uris.length < 3) {
          final page = source == _Tab.liked
              ? await api.liked(offset: start)
              : _items(
                  _map((await api.search(q, offset: start))['tracks'])['items'],
                );
          if (!mounted || !connected) return;
          uris.addAll(
            _playable(page).take(SpotifyClient.maxPlaybackTracks - uris.length),
          );
        }
        if (player['repeat_state'] == 'context' && !widget.startWithoutRepeat) {
          uris.addAll(
            prefix.take(SpotifyClient.maxPlaybackTracks - uris.length),
          );
        }
        await api.playTracks(uris);
        final count = uris.length;
        _say(
          tr(
            'В списке воспроизведения: $count',
            'Playback list: $count',
            'У списку відтворення: $count',
          ),
        );
        if (mounted && tab == _Tab.queue) await _browse(_Tab.queue);
      },
      replace: source == _Tab.queue,
      loneTrack: uris.length == 1 && prefix.isEmpty,
    );
  }

  Widget _row(List<_Json> list, int index, bool canLoad) {
    final item = list[index];
    final isDevice = tab == _Tab.devices;
    final type = item['type'];
    final group = type == 'album' || type == 'playlist';
    final uri = item['uri'] as String?;
    final enabled =
        uri != null &&
        (group ||
            collection != null ||
            (tab == _Tab.queue && index == 0) ||
            _trackPattern.hasMatch(uri)) &&
        item['is_playable'] != false &&
        item['is_local'] != true;
    final active =
        item['is_active'] == true ||
        (device['id'] != null && item['id'] == device['id']);
    final subtitle = isDevice
        ? (active
              ? tr('Сейчас играет здесь', 'Playing here')
              : item['type'] ?? tr('Устройство', 'Device'))
        : type == 'playlist'
        ? _map(item['owner'])['display_name'] ?? tr('Плейлист', 'Playlist')
        : _artists(item);
    void play() => _playRow(list, index, canLoad);
    void open() => _browse(tab, parent: item);
    final canOpen = group && item['id'] != null;
    final transfer =
        isDevice &&
        item['id'] != null &&
        !active &&
        item['is_restricted'] != true;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: busy
          ? null
          : isDevice
          ? transfer
                ? () => _command(() async {
                    await api.transfer(item['id']);
                    _stateRead = null;
                  })
                : null
          : canOpen
          ? open
          : enabled
          ? play
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
        child: Row(
          children: [
            if (isDevice)
              SizedBox.square(
                dimension: 38,
                child: Icon(
                  Icons.devices_rounded,
                  color: active ? accent : _quiet,
                ),
              )
            else
              _cover(item),
            const SizedBox(width: 10),
            _titles(item['name'] ?? tr('Без названия', 'Untitled'), subtitle),
            if (isDevice)
              Icon(
                active
                    ? Icons.check_circle_rounded
                    : transfer
                    ? Icons.speaker_rounded
                    : Icons.block_rounded,
                color: active ? accent : _quiet,
                size: 20,
              )
            else ...[
              if (!group && item['duration_ms'] is int)
                _label(_time(item['duration_ms']), size: 12, color: _quiet),
              const SizedBox(width: 5),
              if (group)
                _button(
                  Icons.chevron_right_rounded,
                  tr('Открыть', 'Open'),
                  canOpen ? open : null,
                )
              else
                _button(
                  Icons.add_to_queue_rounded,
                  tr('В очередь', 'Queue'),
                  enabled
                      ? () => _run(() async {
                          await api.addToQueue(uri);
                          _say(tr('Добавлено в очередь', 'Added to queue'));
                        })
                      : null,
                ),
              _button(
                Icons.play_arrow_rounded,
                tr('Слушать', 'Play'),
                enabled ? play : null,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _pill(String title, bool active, VoidCallback onTap) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: active ? accent.withValues(alpha: 0.15) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: busy ? null : onTap,
          child: Center(
            child: _label(
              title,
              color: active ? accent : _quiet,
              bold: active,
              size: 12,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _library() {
    final collectionUri = collection?['uri'] as String?;
    final searching = tab == _Tab.search && collection == null;
    final results = _map(search[_categories[category]]);
    final list = collection != null
        ? entries
        : searching
        ? _items(results['items'])
        : rows;
    final canLoad = searching ? results['next'] != null : more;
    final empty = switch (tab) {
      _Tab.search =>
        lastQuery.isEmpty
            ? tr(
                'Найдите трек, альбом или плейлист',
                'Find a track, album or playlist',
              )
            : tr(
                'Нет результатов в этой категории',
                'No results in this category',
              ),
      _Tab.playlists => tr('Плейлистов пока нет', 'No playlists yet'),
      _Tab.liked => tr(
        'Здесь появятся любимые треки',
        'Liked songs will appear here',
      ),
      _Tab.queue => tr('Очередь пуста', 'Queue is empty'),
      _Tab.devices => tr(
        'Откройте Spotify на устройстве и обновите список',
        'Open Spotify on a device and refresh',
      ),
    };
    return Column(
      children: [
        SizedBox(
          height: 32,
          child: Row(
            children: [
              for (final (index, name) in [
                tr('Поиск', 'Search'),
                tr('Плейлисты', 'Playlists'),
                tr('Любимые', 'Liked'),
                tr('Очередь', 'Queue'),
                tr('Устройства', 'Devices'),
              ].indexed)
                _pill(
                  name,
                  tab.index == index,
                  () => _selectTab(_Tab.values[index]),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (collection != null)
          Row(
            children: [
              _button(Icons.arrow_back_rounded, tr('Назад', 'Back'), _back),
              Expanded(
                child: _label(
                  collection!['name'] ?? tr('Треки', 'Tracks'),
                  bold: true,
                ),
              ),
              if (collectionUri != null)
                _button(
                  Icons.play_arrow_rounded,
                  tr('Слушать всё', 'Play all'),
                  () => _start(
                    collection?['name'] ?? tr('Слушать всё', 'Play all'),
                    () => api.play(collectionUri),
                  ),
                  primary: true,
                ),
            ],
          )
        else if (searching) ...[
          Row(
            children: [
              Expanded(
                child: _field(
                  query,
                  tr('Треки, альбомы, плейлисты', 'Tracks, albums, playlists'),
                  Icons.search_rounded,
                  () => _browse(_Tab.search),
                ),
              ),
              const SizedBox(width: 6),
              _button(
                Icons.arrow_forward_rounded,
                tr('Найти', 'Search'),
                () => _browse(_Tab.search),
                primary: true,
              ),
            ],
          ),
          if (lastQuery.isNotEmpty) ...[
            const SizedBox(height: 5),
            SizedBox(
              height: 29,
              child: Row(
                children: [
                  for (final (index, name) in [
                    tr('Треки', 'Tracks'),
                    tr('Альбомы', 'Albums'),
                    tr('Плейлисты', 'Playlists'),
                  ].indexed)
                    _pill(
                      name,
                      index == category,
                      () => setState(() => category = index),
                    ),
                ],
              ),
            ),
          ],
        ],
        const SizedBox(height: 5),
        Expanded(
          child: TweenAnimationBuilder<double>(
            key: ValueKey((tab, category, collection?['id'], lastQuery)),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            tween: Tween(begin: 0, end: 1),
            builder: (context, t, child) => Opacity(
              opacity: 0.65 + 0.35 * t,
              child: Transform.translate(
                offset: Offset(0, 5 * (1 - t)),
                child: child,
              ),
            ),
            child: browsing && list.isEmpty
                ? Center(
                    child: _label(tr('Загружаю…', 'Loading…'), color: _quiet),
                  )
                : list.isEmpty && !canLoad
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          searching
                              ? Icons.manage_search_rounded
                              : Icons.queue_music_rounded,
                          size: 31,
                          color: _quiet,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          collection != null
                              ? tr(
                                  'Нет доступных треков',
                                  'No tracks available',
                                )
                              : empty,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _quiet, fontSize: 13),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    key: ValueKey((
                      tab,
                      category,
                      lastQuery,
                      collection?['id'],
                    )),
                    padding: EdgeInsets.zero,
                    itemCount: list.length + (canLoad ? 1 : 0),
                    itemBuilder: (_, i) => i == list.length
                        ? TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: accent,
                            ),
                            onPressed: busy || browsing
                                ? null
                                : () => _browse(
                                    tab,
                                    append: true,
                                    parent: collection,
                                  ),
                            child: Text(tr('Показать ещё', 'Show more')),
                          )
                        : _row(list, i, canLoad),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _slider(
    double value,
    double max,
    ValueChanged<double> change,
    ValueChanged<double> commit,
  ) => SizedBox(
    height: 24,
    child: SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
      ),
      child: Slider(
        value: value.clamp(0, max),
        max: max,
        activeColor: accent,
        inactiveColor: _text.withValues(alpha: 0.14),
        onChanged: max == 0 ? null : change,
        onChangeEnd: commit,
      ),
    ),
  );

  Widget _transport() {
    if (track.isEmpty) {
      return Row(
        children: [
          _button(
            Icons.speaker_group_rounded,
            tr('Выбрать устройство', 'Choose device'),
            () => _browse(_Tab.devices),
            selected: true,
          ),
          const SizedBox(width: 8),
          _titles(
            device['name'] ?? tr('Нет активного плеера', 'No active player'),
            tr(
              'Откройте Spotify и выберите устройство',
              'Open Spotify and choose a device',
            ),
          ),
          _button(
            Icons.refresh_rounded,
            tr('Обновить плеер', 'Refresh player'),
            _poll,
          ),
        ],
      );
    }
    final random = player['shuffle_state'] == true;
    final repeat = player['repeat_state'];
    final volume = device['volume_percent'] as int?;
    final uri = track['uri'] as String?;
    final progress = dragging?.round() ?? elapsed;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            _cover(track),
            const SizedBox(width: 9),
            _titles(track['name'] ?? 'Spotify', _artists(track)),
            if (uri != null && track['type'] == 'track')
              _button(
                saved == true
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                saved == true
                    ? tr('Убрать из любимых', 'Remove from favorites')
                    : tr('Сохранить в любимых', 'Save to favorites'),
                () => _run(() async {
                  final add = saved != true;
                  await api.save(uri, add);
                  _pages.remove(_Tab.liked);
                  _fetches.remove(_Tab.liked);
                  if (track['uri'] == uri) saved = add;
                  if (!add && tab == _Tab.liked) {
                    rows.removeWhere((row) => row['uri'] == uri);
                    if (offset > 0) offset--;
                  }
                  _say(
                    add
                        ? tr('Трек в любимых', 'Track saved')
                        : tr('Трек убран из любимых', 'Track removed'),
                  );
                }),
                selected: saved == true,
              ),
            _button(
              Icons.devices_rounded,
              device['name'] ?? tr('Устройства', 'Devices'),
              () => _browse(_Tab.devices),
            ),
            if (volume != null && device['supports_volume'] != false)
              SizedBox(
                width: 80,
                child: _slider(
                  adjusting ?? volume.toDouble(),
                  100,
                  (v) => setState(() => adjusting = v),
                  (v) {
                    adjusting = null;
                    _command(
                      () => api.volume(v.round()),
                      key: 'volume',
                      patch: {
                        'device': {...device, 'volume_percent': v.round()},
                      },
                    );
                  },
                ),
              ),
          ],
        ),
        Row(
          children: [
            _label(_time(progress), size: 11, color: _quiet),
            Expanded(
              child: _slider(
                progress.toDouble(),
                duration.toDouble(),
                (v) => setState(() => dragging = v),
                (v) {
                  dragging = null;
                  _command(
                    () => api.seek(v.round()),
                    key: 'seek',
                    patch: {'progress_ms': v.round()},
                  );
                },
              ),
            ),
            _label(_time(duration), size: 11, color: _quiet),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _button(
              Icons.shuffle_rounded,
              tr('Перемешать', 'Shuffle'),
              () => _command(
                () => api.shuffle(!random),
                key: 'shuffle',
                patch: {'shuffle_state': !random},
              ),
              transport: true,
              selected: random,
            ),
            const SizedBox(width: 15),
            _button(
              Icons.skip_previous_rounded,
              tr('Предыдущий трек', 'Previous track'),
              () => _command(api.previous),
              transport: true,
            ),
            const SizedBox(width: 5),
            _button(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              playing ? tr('Пауза', 'Pause') : tr('Продолжить', 'Resume'),
              () => _command(
                playing ? api.pause : api.resume,
                key: 'playing',
                patch: {'is_playing': !playing},
              ),
              transport: true,
              primary: true,
            ),
            const SizedBox(width: 5),
            _button(
              Icons.skip_next_rounded,
              tr('Следующий трек', 'Next track'),
              () => _command(api.next),
              transport: true,
            ),
            const SizedBox(width: 15),
            _button(
              repeat == 'track'
                  ? Icons.repeat_one_rounded
                  : Icons.repeat_rounded,
              "${tr('Повтор', 'Repeat')} · ${_modeLabel(repeat)}",
              repeat == 'track' || repeat == 'context'
                  ? () => _repeat('off')
                  : () => setState(() => _showRepeat = !_showRepeat),
              transport: true,
              selected: repeat == 'track' || repeat == 'context',
            ),
            if (repeat == 'track' || repeat == 'context')
              Flexible(
                child: Text(
                  _modeLabel(repeat),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _quiet, fontSize: 11),
                ),
              ),
            _button(
              Icons.expand_more_rounded,
              tr('Настроить повтор', 'Repeat settings', 'Налаштувати повтор'),
              () => setState(() => _showRepeat = !_showRepeat),
              selected: _showRepeat,
            ),
          ],
        ),
      ],
    );
  }

  void _confirmLogout(bool show) {
    FocusScope.of(context).unfocus();
    setState(() => confirmingLogout = show);
    _schedule();
  }

  Widget _header() => Row(
    children: [
      Semantics(
        button: true,
        child: Material(
          color: accent.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: widget.onClose,
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              width: 126,
              height: 36,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.arrow_back_rounded, color: accent, size: 18),
                    const SizedBox(width: 5),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _label(
                          tr('К островку', 'Back to island'),
                          color: accent,
                          bold: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 14),
      Icon(Icons.graphic_eq_rounded, color: accent, size: 21),
      const SizedBox(width: 6),
      _titles('Spotify', connected ? account : ''),
      if (!confirmingLogout)
        _button(
          Icons.open_in_new_rounded,
          tr('Открыть приложение Spotify', 'Open Spotify app'),
          () => _run(api.openSpotify),
        ),
      if (widget.codexStatus case final String status) ...[
        const SizedBox(width: 6),
        Icon(Icons.circle, color: accent, size: 6),
        const SizedBox(width: 5),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: _label(status, color: _quiet, size: 12),
          ),
        ),
        const SizedBox(width: 4),
      ],
      if (connected && !confirmingLogout) ...[
        _button(
          Icons.refresh_rounded,
          tr('Обновить', 'Refresh'),
          sending ? null : () => _run(_load),
        ),
        _button(
          Icons.logout_rounded,
          tr('Выйти из Spotify', 'Sign out of Spotify'),
          sending ? null : () => _confirmLogout(true),
        ),
      ],
    ],
  );

  Widget _confirmation() => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.logout_rounded, color: _quiet, size: 30),
          const SizedBox(height: 14),
          Text(
            tr('Выйти из аккаунта Spotify?', 'Sign out of Spotify?'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _text,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'Для управления музыкой из Oh My System придётся войти снова. В самом Spotify вы останетесь в аккаунте.',
              'To control music from Oh My System you will need to sign in again. Spotify itself stays signed in.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(color: _quiet, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            children: [
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: _onAccent,
                ),
                onPressed: () => _confirmLogout(false),
                child: Text(tr('Отмена', 'Cancel')),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: _warning),
                onPressed: _logout,
                child: Text(tr('Выйти из аккаунта', 'Sign out')),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.25,
    child: Material(
      color: _prefs.colors.background,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        child: Column(
          children: [
            _header(),
            SizedBox(
              height: 6,
              child: busy || browsing || sending
                  ? Center(
                      child: LinearProgressIndicator(
                        minHeight: 2,
                        color: accent,
                      ),
                    )
                  : null,
            ),
            if (error != null || notice != null)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      error ?? notice!,
                      style: TextStyle(
                        color: error != null ? _warning : accent,
                        fontSize: 12,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _button(
                    Icons.close_rounded,
                    tr('Скрыть сообщение', 'Dismiss'),
                    () {
                      setState(() {
                        error = notice = null;
                      });
                      _schedule();
                    },
                  ),
                ],
              ),
            Expanded(
              child: confirmingLogout
                  ? _confirmation()
                  : connected
                  ? _pending != null
                        ? _confirmPlay()
                        : _showRepeat
                        ? _repeatOptions()
                        : _library()
                  : _setup(),
            ),
            if (connected && !confirmingLogout && _pending == null) ...[
              Divider(height: 13, color: _text.withValues(alpha: 0.14)),
              _transport(),
            ],
          ],
        ),
      ),
    ),
  );
}
