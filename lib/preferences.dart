import 'voice_options.dart';
import 'agents.dart';
import 'widget_layout.dart';
import 'system_events.dart';
import 'launcher_layout.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Color;

const legacyAccents = {
  'mint': Color(0xffa7efcd),
  'sky': Color(0xff95ceff),
  'lilac': Color(0xffc7adff),
  'rose': Color(0xffffa9ca),
  'peach': Color(0xffffb18f),
  'honey': Color(0xffffd776),
};

class IslandColors {
  const IslandColors({
    this.background = const Color(0xff000000),
    this.panel = const Color(0xff202126),
    this.accent = const Color(0xffa7efcd),
    this.text = const Color(0xffffffff),
    this.muted = const Color(0xffaaaab5),
  });

  final Color background, panel, accent, text, muted;
  static const paper = IslandColors(
    background: Color(0xfff7f5ef),
    panel: Color(0xffe7e5df),
    accent: Color(0xff00664e),
    text: Color(0xff1c2521),
    muted: Color(0xff505c57),
  );
  static const daylight = IslandColors(
    background: Color(0xfff7f9fd),
    panel: Color(0xffe8eef8),
    accent: Color(0xff255a9c),
    text: Color(0xff192435),
    muted: Color(0xff495971),
  );

  IslandColors copyWith({
    Color? background,
    Color? panel,
    Color? accent,
    Color? text,
    Color? muted,
  }) => IslandColors(
    background: background ?? this.background,
    panel: panel ?? this.panel,
    accent: accent ?? this.accent,
    text: text ?? this.text,
    muted: muted ?? this.muted,
  );

  Map<String, int> toJson() => {
    'background': background.toARGB32() & 0xffffff,
    'panel': panel.toARGB32() & 0xffffff,
    'accent': accent.toARGB32() & 0xffffff,
    'text': text.toARGB32() & 0xffffff,
    'muted': muted.toARGB32() & 0xffffff,
  };

  static IslandColors? fromJson(Object? data) {
    if (data is! Map<String, dynamic>) return null;
    Color? read(String key) {
      final value = data[key];
      if (value is! int || value < 0 || value > 0xffffff) return null;
      return Color(0xff000000 | value);
    }

    final bg = read('background'),
        panel = read('panel'),
        accent = read('accent'),
        text = read('text'),
        muted = read('muted');
    if (bg == null ||
        panel == null ||
        accent == null ||
        text == null ||
        muted == null) {
      return null;
    }
    return IslandColors(
      background: bg,
      panel: panel,
      accent: accent,
      text: text,
      muted: muted,
    );
  }
}

class IslandPreferences {
  const IslandPreferences({
    this.accent = 'mint',
    String? language,
    bool english = true,
    this.launcherWin = false,
    this.launcherReady = false,
    this.launcherAttached = false,
    this.launcherSize = 1,
    this.launcherEdgeSize = 2,
    this.islandHotkey = true,
    this.dropStyle = 0,
    this.dropMinWidth = 0,
    this.dropClock = false,
    this.dropBattery = false,
    this.dropMedia = true,
    this.dropTelegram = true,
    this.dropHover = true,
    this.gameDrop = false,
    this.autoGameDrop = false,
    this.phoneCard = false,
    this.favorites = const [],
    this.launcherLayout = const LauncherLayout(),
    this.copilotApp = '',
    this.horizontal = true,
    this.pinsOnLeft = false,
    this.dropInfo = true,
    this.quietAgent = true,
    this.trackPeek = false,
    this.agentPeek = true,
    this.telegramPeek = true,
    this.voiceBar = false,
    this.voice = const VoiceOptions(),
    this.agent = Assistant.codex,
    this.backgroundAgents = const {},
    this.idleSeconds = 60,
    this.desktopStatus = true,
    this.startWithoutRepeat = true,
    this.clipboardEnabled = false,
    this.tiles = starterTiles,
    this.pins = const [],
    this.events = const EventPreferences(),
    this.clipboardShortcut = 'auto',
    this.clipboardPersistent = false,
    this.customColors,
  }) : language = language ?? (english ? 'en' : 'ru');

  final String accent, language, copilotApp;
  bool get english => language == 'en';
  final bool launcherReady,
      launcherAttached,
      launcherWin,
      horizontal,
      dropInfo,
      quietAgent,
      trackPeek,
      voiceBar;
  final VoiceOptions voice;
  final bool pinsOnLeft;
  final Assistant agent;
  final Set<Assistant> backgroundAgents;
  static const dropWidths = [0, 160, 240, 384];
  final int idleSeconds, launcherSize, dropStyle, dropMinWidth;
  final bool dropClock,
      dropBattery,
      dropMedia,
      dropTelegram,
      dropHover,
      gameDrop,
      autoGameDrop;
  final bool agentPeek, telegramPeek;
  final bool phoneCard;
  final bool islandHotkey;
  final int launcherEdgeSize;
  final List<String> favorites;
  final LauncherLayout launcherLayout;
  final bool desktopStatus;
  final bool startWithoutRepeat;
  final bool clipboardEnabled;
  final List<TileSpec> tiles;
  final List<TileKind> pins;
  final EventPreferences events;

  IslandPreferences pin(TileKind k) {
    final next = [...pins];
    if (!next.remove(k)) {
      if (next.length >= 3) return this;
      next.add(k);
    }
    return copyWith(pins: next);
  }

  IslandPreferences movePin(TileKind kind, int delta) {
    final old = pins.indexOf(kind);
    final next = old + delta;
    if (old < 0 || next < 0 || next >= pins.length) return this;
    return copyWith(
      pins: [...pins]
        ..removeAt(old)
        ..insert(next, kind),
    );
  }

  final String clipboardShortcut;
  final bool clipboardPersistent;
  final IslandColors? customColors;
  IslandColors get colors =>
      customColors ??
      IslandColors(accent: legacyAccents[accent] ?? legacyAccents['mint']!);

  IslandPreferences copyWith({
    String? accent,
    bool? english,
    String? language,
    String? copilotApp,
    bool? launcherReady,
    bool? launcherAttached,
    int? launcherSize,
    int? launcherEdgeSize,
    bool? islandHotkey,
    int? dropStyle,
    int? dropMinWidth,
    bool? dropClock,
    bool? dropBattery,
    bool? dropMedia,
    bool? dropTelegram,
    bool? dropHover,
    bool? gameDrop,
    bool? autoGameDrop,
    bool? phoneCard,
    List<String>? favorites,
    LauncherLayout? launcherLayout,
    bool? launcherWin,
    bool? horizontal,
    bool? pinsOnLeft,
    bool? dropInfo,
    bool? quietAgent,
    bool? trackPeek,
    bool? agentPeek,
    bool? telegramPeek,
    bool? voiceBar,
    VoiceOptions? voice,
    Assistant? agent,
    Set<Assistant>? backgroundAgents,
    int? idleSeconds,
    bool? desktopStatus,
    bool? startWithoutRepeat,
    bool? clipboardEnabled,
    List<TileSpec>? tiles,
    List<TileKind>? pins,
    EventPreferences? events,
    String? clipboardShortcut,
    bool? clipboardPersistent,
    IslandColors? colors,
    bool resetColors = false,
  }) => IslandPreferences(
    language:
        language ??
        (english == null
            ? this.language
            : english
            ? 'en'
            : 'ru'),
    launcherReady: launcherReady ?? this.launcherReady,
    launcherAttached: launcherAttached ?? this.launcherAttached,
    launcherSize: launcherSize ?? this.launcherSize,
    launcherEdgeSize: launcherEdgeSize ?? this.launcherEdgeSize,
    islandHotkey: islandHotkey ?? this.islandHotkey,
    dropStyle: dropStyle ?? this.dropStyle,
    dropMinWidth: dropMinWidth ?? this.dropMinWidth,
    dropClock: dropClock ?? this.dropClock,
    dropBattery: dropBattery ?? this.dropBattery,
    dropMedia: dropMedia ?? this.dropMedia,
    dropTelegram: dropTelegram ?? this.dropTelegram,
    dropHover: dropHover ?? this.dropHover,
    gameDrop: gameDrop ?? this.gameDrop,
    autoGameDrop: autoGameDrop ?? this.autoGameDrop,
    phoneCard: phoneCard ?? this.phoneCard,
    favorites: favorites ?? this.favorites,
    launcherLayout: launcherLayout ?? this.launcherLayout,
    launcherWin: launcherWin ?? this.launcherWin,
    copilotApp: copilotApp ?? this.copilotApp,
    horizontal: horizontal ?? this.horizontal,
    pinsOnLeft: pinsOnLeft ?? this.pinsOnLeft,
    dropInfo: dropInfo ?? this.dropInfo,
    quietAgent: quietAgent ?? this.quietAgent,
    trackPeek: trackPeek ?? this.trackPeek,
    agentPeek: agentPeek ?? this.agentPeek,
    telegramPeek: telegramPeek ?? this.telegramPeek,
    voiceBar: voiceBar ?? this.voiceBar,
    voice: voice ?? this.voice,
    agent: agent ?? this.agent,
    backgroundAgents: backgroundAgents ?? this.backgroundAgents,
    accent: resetColors ? 'mint' : accent ?? this.accent,
    idleSeconds: idleSeconds ?? this.idleSeconds,
    desktopStatus: desktopStatus ?? this.desktopStatus,
    startWithoutRepeat: startWithoutRepeat ?? this.startWithoutRepeat,
    clipboardEnabled: clipboardEnabled ?? this.clipboardEnabled,
    tiles: tiles ?? this.tiles,
    pins: pins ?? this.pins,
    events: events ?? this.events,
    clipboardShortcut: clipboardShortcut ?? this.clipboardShortcut,
    clipboardPersistent: clipboardPersistent ?? this.clipboardPersistent,
    customColors: resetColors ? null : colors ?? customColors,
  );

  static final _accentName = RegExp(r'^[a-z]{1,24}$');
  static const _timeouts = {0, 15, 60, 180};

  static File? _file(Directory? directory) {
    final local = Platform.environment['LOCALAPPDATA'];
    if (directory == null) {
      if (local == null || local.isEmpty) return null;
      directory = Directory('$local${Platform.pathSeparator}IslandBot');
    }
    return File.fromUri(directory.uri.resolve('preferences.json'));
  }

  static Future<IslandPreferences> load({Directory? directory}) async {
    const defaults = IslandPreferences();
    try {
      final file = _file(directory);
      if (file == null || await file.length() > 65536) return defaults;
      final data = jsonDecode(await file.readAsString());
      if (data is! Map<String, dynamic> ||
          (data.containsKey('version') && data['version'] != 1)) {
        return defaults;
      }
      final accent = data['accent'];
      final idle = data['idleSeconds'];
      if (accent is! String ||
          !_accentName.hasMatch(accent) ||
          idle is! int ||
          !_timeouts.contains(idle)) {
        return defaults;
      }
      return IslandPreferences(
        accent: accent,
        idleSeconds: idle,
        language: switch (data['language']) {
          'uk' => 'uk',
          'ru' => 'ru',
          _ => 'en',
        },
        launcherReady: data['launcherReady'] == true,
        launcherAttached: data['launcherAttached'] == true,
        launcherSize:
            const [0, 1, 2].contains(data['launcherSize']) &&
                data['launcherSize'] is int
            ? data['launcherSize']
            : 1,
        launcherEdgeSize: switch (data['launcherEdgeSize']) {
          final int size when size >= 0 && size <= 3 => size,
          _ => 2,
        },
        islandHotkey: data['islandHotkey'] != false,
        dropStyle:
            const [0, 1, 2].contains(data['dropStyle']) &&
                data['dropStyle'] is int
            ? data['dropStyle']
            : 0,
        dropMinWidth:
            data['dropMinWidth'] is int &&
                dropWidths.contains(data['dropMinWidth'])
            ? data['dropMinWidth']
            : 0,
        dropClock: data['dropClock'] == true,
        dropBattery: data['dropBattery'] == true,
        dropMedia: data['dropMedia'] != false,
        dropTelegram: data['dropTelegram'] != false,
        dropHover: data['dropHover'] != false,
        gameDrop: data['gameDrop'] == true,
        autoGameDrop: data['autoGameDrop'] == true,
        phoneCard: data['phoneCard'] == true,
        launcherLayout: LauncherLayout.read(data['launcherLayout']),
        favorites: data['favorites'] is List
            ? (data['favorites'] as List)
                  .whereType<String>()
                  .where((s) => s.isNotEmpty && s.length <= 2048)
                  .toSet()
                  .take(24)
                  .toList()
            : const [],
        launcherWin: data['launcherWin'] == true,
        copilotApp:
            data['copilotApp'] is String &&
                (data['copilotApp'] as String).length <= 2048
            ? data['copilotApp'] as String
            : '',
        horizontal: data['horizontal'] != false,
        pinsOnLeft: data['pinsOnLeft'] == true,
        dropInfo: data['dropInfo'] != false,
        quietAgent: data['quietAgent'] != false,
        trackPeek: data['trackPeek'] == true,
        agentPeek: data['agentPeek'] != false,
        telegramPeek: data['telegramPeek'] != false,
        voiceBar: data['voiceBar'] == true,
        voice: VoiceOptions.read(data['voice']),
        agent: Assistant.read(data['agent']),
        backgroundAgents: {
          for (final a in Assistant.values)
            if (data['backgroundAgents'] is List &&
                (data['backgroundAgents'] as List).contains(a.name))
              a,
        },
        desktopStatus: data['desktopStatus'] != false,
        startWithoutRepeat: data['startWithoutRepeat'] != false,
        clipboardEnabled: data['clipboardEnabled'] == true,
        tiles: readTiles(data['tiles']),
        events: EventPreferences.read(data['events']),
        pins: data['pins'] is List
            ? (data['pins'] as List)
                  .map(
                    (v) =>
                        TileKind.values.where((k) => k.name == v).firstOrNull,
                  )
                  .whereType<TileKind>()
                  .toSet()
                  .take(3)
                  .toList()
            : const [],
        clipboardShortcut:
            const [
              'Ctrl+Alt+V',
              'Ctrl+Alt+Shift+V',
              'Ctrl+Alt+B',
              'Ctrl+Shift+V',
            ].contains(data['clipboardShortcut'])
            ? data['clipboardShortcut'] as String
            : 'auto',
        clipboardPersistent: data['clipboardPersistent'] == true,
        customColors: IslandColors.fromJson(data['colors']),
      );
    } on FileSystemException {
      return defaults;
    } on FormatException {
      return defaults;
    }
  }

  Future<void> save({Directory? directory}) async {
    if (!_accentName.hasMatch(accent) || !_timeouts.contains(idleSeconds)) {
      return;
    }
    File? temp;
    try {
      final file = _file(directory);
      if (file == null) return;
      await file.parent.create(recursive: true);
      temp = File(
        '${file.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      await temp.writeAsString(
        jsonEncode({
          'version': 1,
          'accent': accent,
          'idleSeconds': idleSeconds,
          'language': language,
          'launcherReady': launcherReady,
          'launcherAttached': launcherAttached,
          'launcherSize': launcherSize,
          'launcherEdgeSize': launcherEdgeSize,
          'islandHotkey': islandHotkey,
          'dropStyle': dropStyle,
          'dropMinWidth': dropMinWidth,
          'dropClock': dropClock,
          'dropBattery': dropBattery,
          'dropMedia': dropMedia,
          'dropTelegram': dropTelegram,
          'dropHover': dropHover,
          'gameDrop': gameDrop,
          'autoGameDrop': autoGameDrop,
          'phoneCard': phoneCard,
          'favorites': favorites,
          'launcherLayout': launcherLayout.toJson(),
          'launcherWin': launcherWin,
          'copilotApp': copilotApp,
          'horizontal': horizontal,
          'pinsOnLeft': pinsOnLeft,
          'dropInfo': dropInfo,
          'quietAgent': quietAgent,
          'trackPeek': trackPeek,
          'agentPeek': agentPeek,
          'telegramPeek': telegramPeek,
          'voiceBar': voiceBar,
          'voice': voice.toJson(),
          'agent': agent.name,
          'backgroundAgents': [for (final a in backgroundAgents) a.name],
          'desktopStatus': desktopStatus,
          'startWithoutRepeat': startWithoutRepeat,
          'clipboardEnabled': clipboardEnabled,
          'tiles': tiles.map((e) => e.toJson()).toList(),
          'events': events.toJson(),
          'pins': pins.map((k) => k.name).toList(),
          'clipboardShortcut': clipboardShortcut,
          'clipboardPersistent': clipboardPersistent,
          if (customColors != null) 'colors': customColors!.toJson(),
        }),
        flush: true,
      );
      await temp.rename(file.path);
    } on FileSystemException {
      // Keep the previous preferences if writing or replacing the file failed.
      try {
        await temp?.delete();
      } on FileSystemException {
        // The directory may be read-only or unavailable.
      }
    }
  }
}
