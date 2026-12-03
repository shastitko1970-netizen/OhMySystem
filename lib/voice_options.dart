enum VoiceTarget { cursor, clipboard, note, codex }

class VoiceOptions {
  const VoiceOptions({
    this.key = 'Ctrl+Alt+Space',
    this.repeat = 'Ctrl+Alt+J',
    this.hold = false,
    this.language = '',
    this.target = VoiceTarget.cursor,
    this.dictionary = '',
    this.history = true,
  });
  final String key, repeat, language, dictionary;
  final bool hold, history;
  final VoiceTarget target;

  VoiceOptions copyWith({
    String? key,
    String? repeat,
    bool? hold,
    String? language,
    VoiceTarget? target,
    String? dictionary,
    bool? history,
  }) => VoiceOptions(
    key: key ?? this.key,
    repeat: repeat ?? this.repeat,
    hold: hold ?? this.hold,
    language: language ?? this.language,
    target: target ?? this.target,
    dictionary: dictionary ?? this.dictionary,
    history: history ?? this.history,
  );
  Map<String, Object> toJson() => {
    'key': key,
    'repeat': repeat,
    'hold': hold,
    'language': language,
    'target': target.name,
    'dictionary': dictionary,
    'history': history,
  };
  static VoiceOptions read(Object? raw) {
    const defaults = VoiceOptions();
    if (raw is! Map) return defaults;
    String shortcut(Object? v, String fallback) =>
        v is String && RegExp(r'^[a-zA-Z0-9+]{0,48}$').hasMatch(v)
        ? v
        : fallback;
    final dictionary = raw['dictionary'];
    return VoiceOptions(
      key: shortcut(raw['key'], defaults.key),
      repeat: shortcut(raw['repeat'], defaults.repeat),
      hold: raw['hold'] == true,
      history: raw['history'] != false,
      language: const ['ru', 'uk', 'en'].contains(raw['language'])
          ? raw['language'] as String
          : '',
      target:
          VoiceTarget.values
              .where((t) => t.name == raw['target'])
              .firstOrNull ??
          VoiceTarget.cursor,
      dictionary: dictionary is String && dictionary.length <= 3000
          ? dictionary
          : '',
    );
  }

  // Literal, whole-word replacements in one pass, with longer phrases first.
  String apply(String text) {
    final entries = <String, String>{};
    for (final row in dictionary.split('\n')) {
      final cut = row.indexOf('=');
      if (cut < 1) continue;
      final from = row.substring(0, cut).trim().toLowerCase();
      final to = row.substring(cut + 1).trim();
      if (from.isNotEmpty &&
          to.isNotEmpty &&
          from.length <= 96 &&
          to.length <= 256)
        entries[from] = to;
    }
    if (entries.isEmpty) return text.trim();
    final words = entries.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final pattern = RegExp(
      r'(?<![\p{L}\p{N}_])(?:' +
          words.map(RegExp.escape).join('|') +
          r')(?![\p{L}\p{N}_])',
      unicode: true,
      caseSensitive: false,
    );
    return text.trim().replaceAllMapped(
      pattern,
      (m) => entries[m[0]!.toLowerCase()] ?? m[0]!,
    );
  }
}
