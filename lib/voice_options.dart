enum VoiceTarget { cursor, clipboard, note, codex }

class VoiceOptions {
  const VoiceOptions({
    this.key = 'Ctrl+Alt+Space',
    this.repeat = 'Ctrl+Alt+J',
    this.hold = false,
    this.language = '',
    this.microphone = '',
    this.copy = true,
    this.productNames = true,
    this.target = VoiceTarget.cursor,
    this.dictionary = '',
    this.history = true,
    this.aiPolish = false,
    this.aiPolishSeconds = 0,
  });
  final String key, repeat, language, dictionary, microphone;
  final bool hold, history, copy, productNames, aiPolish;
  final VoiceTarget target;
  final int aiPolishSeconds;
  static const polishTimeouts = [0, 30, 60, 90, 120];
  static const maxPolishSeconds = 120;

  Duration polishTimeout(String transcript) {
    final seconds = aiPolishSeconds == 0
        ? 20 + 2 * (transcript.length / 80).ceil()
        : aiPolishSeconds;
    return Duration(seconds: seconds.clamp(20, maxPolishSeconds));
  }

  VoiceOptions copyWith({
    String? key,
    String? repeat,
    bool? hold,
    String? language,
    String? microphone,
    bool? copy,
    bool? productNames,
    VoiceTarget? target,
    String? dictionary,
    bool? history,
    bool? aiPolish,
    int? aiPolishSeconds,
  }) => VoiceOptions(
    key: key ?? this.key,
    repeat: repeat ?? this.repeat,
    hold: hold ?? this.hold,
    language: language ?? this.language,
    microphone: microphone ?? this.microphone,
    copy: copy ?? this.copy,
    productNames: productNames ?? this.productNames,
    target: target ?? this.target,
    dictionary: dictionary ?? this.dictionary,
    history: history ?? this.history,
    aiPolish: aiPolish ?? this.aiPolish,
    aiPolishSeconds: aiPolishSeconds ?? this.aiPolishSeconds,
  );
  Map<String, Object> toJson() => {
    'key': key,
    'repeat': repeat,
    'hold': hold,
    'language': language,
    'microphone': microphone,
    'copy': copy,
    'productNames': productNames,
    'target': target.name,
    'dictionary': dictionary,
    'history': history,
    'aiPolish': aiPolish,
    'aiPolishSeconds': aiPolishSeconds,
  };
  static VoiceOptions read(Object? raw) {
    const defaults = VoiceOptions();
    if (raw is! Map) return defaults;
    String shortcut(Object? v, String fallback) =>
        v is String && RegExp(r'^[a-zA-Z0-9+]{0,48}$').hasMatch(v)
        ? v
        : fallback;
    final dictionary = raw['dictionary'];
    final mic = raw['microphone'];
    return VoiceOptions(
      key: shortcut(raw['key'], defaults.key),
      repeat: shortcut(raw['repeat'], defaults.repeat),
      hold: raw['hold'] == true,
      history: raw['history'] != false,
      aiPolish: raw['aiPolish'] == true,
      aiPolishSeconds: switch (raw['aiPolishSeconds']) {
        final int seconds when polishTimeouts.contains(seconds) => seconds,
        _ => defaults.aiPolishSeconds,
      },
      copy: raw['copy'] != false,
      productNames: raw['productNames'] != false,
      microphone: mic is String && mic.length <= 2048 ? mic : '',
      language:
          const ['ru', 'uk', 'en', 'ru-en', 'uk-en'].contains(raw['language'])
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

  String? templateFor(String text) {
    final trigger = text
        .trim()
        .replaceFirst(RegExp(r'[.!?]+$'), '')
        .toLowerCase();
    for (final row in dictionary.split('\n')) {
      final cut = row.indexOf('=');
      if (cut < 1 || !row.trimLeft().startsWith('@')) continue;
      final phrase = row
          .substring(0, cut)
          .trim()
          .substring(1)
          .trim()
          .toLowerCase();
      final body = row.substring(cut + 1).trim();
      if (phrase.isNotEmpty && phrase == trigger && body.isNotEmpty)
        return body.replaceAll(r'\n', '\n');
    }
    return null;
  }

  // Literal, whole-word replacements in one pass, with longer phrases first.
  String apply(String text) => templateFor(text) ?? normalize(text);

  String normalize(String text) {
    final entries = <String, String>{
      if (productNames && language == 'uk-en') ...{
        'гітхаб': 'GitHub',
        'гіт хаб': 'GitHub',
        'ґітхаб': 'GitHub',
        'гітхабі': 'GitHub',
        'гітлаб': 'GitLab',
        'гітлабі': 'GitLab',
        'спотіфай': 'Spotify',
        'спотіфаї': 'Spotify',
        'флаттер': 'Flutter',
        'флаттері': 'Flutter',
        'чат джіпіті': 'ChatGPT',
        'чатгпт': 'ChatGPT',
        'опен ей ай': 'OpenAI',
        'опенейай': 'OpenAI',
        'тайні аср': 'TinyASR',
        'оу май систем': 'Oh My System',
      },
      if (productNames && language == 'ru-en') ...{
        'гитхаб': 'GitHub',
        'гит хаб': 'GitHub',
        'гитхабе': 'GitHub',
        'гитлаб': 'GitLab',
        'гитлабе': 'GitLab',
        'спотифай': 'Spotify',
        'спотифае': 'Spotify',
        'флаттер': 'Flutter',
        'флаттере': 'Flutter',
        'чат джипити': 'ChatGPT',
        'чатгпт': 'ChatGPT',
        'опен эй ай': 'OpenAI',
        'опенэйай': 'OpenAI',
        'тайни аср': 'TinyASR',
        'оу май систем': 'Oh My System',
      },
    };
    for (final row in dictionary.split('\n')) {
      final cut = row.indexOf('=');
      if (cut < 1 || row.trimLeft().startsWith('@')) continue;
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
