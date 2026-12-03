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
    this.background = const Color(0xff0e0e11),
    this.panel = const Color(0xff202126),
    this.accent = const Color(0xffa7efcd),
    this.text = const Color(0xffffffff),
    this.muted = const Color(0xffaaaab5),
  });

  final Color background, panel, accent, text, muted;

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
    this.idleSeconds = 60,
    this.desktopStatus = true,
    this.clipboardEnabled = false,
    this.customColors,
  });

  final String accent;
  final int idleSeconds;
  final bool desktopStatus;
  final bool clipboardEnabled;
  final IslandColors? customColors;
  IslandColors get colors =>
      customColors ??
      IslandColors(accent: legacyAccents[accent] ?? legacyAccents['mint']!);

  IslandPreferences copyWith({
    String? accent,
    int? idleSeconds,
    bool? desktopStatus,
    bool? clipboardEnabled,
    IslandColors? colors,
    bool resetColors = false,
  }) => IslandPreferences(
    accent: resetColors ? 'mint' : accent ?? this.accent,
    idleSeconds: idleSeconds ?? this.idleSeconds,
    desktopStatus: desktopStatus ?? this.desktopStatus,
    clipboardEnabled: clipboardEnabled ?? this.clipboardEnabled,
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
      if (file == null || await file.length() > 4096) return defaults;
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
        desktopStatus: data['desktopStatus'] != false,
        clipboardEnabled: data['clipboardEnabled'] == true,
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
          'desktopStatus': desktopStatus,
          'clipboardEnabled': clipboardEnabled,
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
