import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'l10n.dart';
import 'launcher.dart' show LauncherEntry, CommandGroup, commands;
import 'notebook.dart' show notebookWebUri;
import 'preferences.dart';

const _limit = 512 * 1024;
const _example = '''{
  "version": 1,
  "name": "Writing desk",
  "commands": [
    {"title": "Draft an idea", "target": "notes"},
    {"title": "Writing sprint", "target": "timer25"},
    {"title": "Dictionary", "target": "https://www.wiktionary.org/"}
  ]
}''';

String _label(Object? s) {
  if (s is! String ||
      s.trim().isEmpty ||
      s.length > 96 ||
      RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(s))
    throw const FormatException();
  return s.trim();
}

class _Action {
  const _Action(this.title, this.target);
  final String title, target;
  bool get link => target.startsWith('http:') || target.startsWith('https:');
  Map toJson() => {'title': title, 'target': target};
  static _Action read(Object? data, {required bool local}) {
    if (data is! Map || data.length != 2) throw const FormatException();
    final title = _label(data['title']), value = data['target'];
    if (value is! String || value.length > 8192) throw const FormatException();
    final uri = notebookWebUri(value);
    if (uri != null) return _Action(title, uri.toString());
    if ((local && value.startsWith('app:') && value.length > 4) ||
        commands('OMS', true).any((e) => e.id == value))
      return _Action(title, value);
    throw const FormatException();
  }
}

class _Pack {
  const _Pack(this.name, this.actions, {this.enabled = true});
  final String name;
  final List<_Action> actions;
  final bool enabled;
  bool get plugin => name.isNotEmpty;

  static _Pack manifest(String source) {
    if (source.length > 65536) throw const FormatException();
    final data = jsonDecode(source);
    if (data is! Map || data['version'] != 1 || data.length != 3)
      throw const FormatException();
    return read(data, importing: true);
  }

  static _Pack read(Object? data, {bool importing = false}) {
    if (data is! Map) throw const FormatException();
    final name = !importing && data['name'] == '' ? '' : _label(data['name']);
    final rows = data['commands'];
    if (rows is! List || rows.isEmpty || rows.length > (name.isEmpty ? 1 : 32))
      throw const FormatException();
    final actions = [
      for (final row in rows) _Action.read(row, local: name.isEmpty),
    ];
    if (actions.map((a) => a.title.toLowerCase()).toSet().length !=
        actions.length)
      throw const FormatException();
    return _Pack(name, actions, enabled: importing || data['enabled'] == true);
  }

  Map toJson() => {'name': name, 'enabled': enabled, 'commands': actions};
}

class LauncherCustom extends ChangeNotifier {
  LauncherCustom({this.directory});
  final Directory? directory;
  bool _notes = false,
      _clipboard = false,
      _busy = false,
      _disposed = false,
      _ready = false;
  bool get notes => _notes;
  bool get clipboard => _clipboard;
  bool get ready => _ready;
  List<_Pack> _packs = [];
  Map<String, _Action> _active = {};
  List<LauncherEntry> _entries = const [];
  List<LauncherEntry> get entries => _entries;
  String? target(String id) => _active[id]?.target;

  static File _file(Directory? base) {
    final local = Platform.environment['LOCALAPPDATA'];
    if (base == null && (local == null || local.isEmpty))
      throw const FileSystemException();
    base ??= Directory('$local/IslandBot');
    return File.fromUri(base.uri.resolve('launcher.json'));
  }

  static Future<Map> _read(Directory? dir) async {
    final f = _file(dir);
    if (!await f.exists()) return {'version': 1, 'packs': []};
    if (await f.length() > _limit) throw const FormatException();
    final data = jsonDecode(await f.readAsString());
    if (data is! Map || data['version'] != 1 || data['packs'] is! List)
      throw const FormatException();
    return data;
  }

  static Future<({bool notes, bool clipboard})> permissions({
    Directory? directory,
  }) async {
    try {
      final data = await _read(directory);
      return (
        notes: data['notes'] == true,
        clipboard: data['clipboard'] == true,
      );
    } on Exception {
      return (notes: false, clipboard: false);
    }
  }

  Future<void> load() async {
    if (_busy || _disposed) return;
    _busy = true;
    try {
      final data = await _read(directory);
      _apply(
        [for (final p in data['packs'] as List) _Pack.read(p)],
        data['notes'] == true,
        data['clipboard'] == true,
      );
    } on Exception {
      _apply([], false, false);
      _ready = false;
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _apply(List<_Pack> packs, bool notes, bool clipboard) {
    _notes = notes;
    _clipboard = clipboard;
    _packs = packs;
    _ready = true;
    _active = {};
    final entries = <LauncherEntry>[];
    for (final p in packs.where((p) => p.enabled)) {
      for (final a in p.actions) {
        final id = 'custom:' + jsonEncode([p.name, a.title]);
        _active[id] = a;
        entries.add(
          LauncherEntry(
            id,
            a.title,
            p.plugin
                ? Icons.extension_outlined
                : a.link
                ? Icons.link_rounded
                : Icons.bolt_rounded,
            CommandGroup.island,
            p.name + (a.link ? ' ' + Uri.parse(a.target).host : ''),
          ),
        );
      }
    }
    _entries = List.unmodifiable(entries);
  }

  Future<void> _save(List<_Pack> packs, bool notes, bool clipboard) async {
    if (!_ready || _busy || _disposed) throw const FileSystemException();
    if (packs.length > 128 || packs.expand((p) => p.actions).length > 256)
      throw const FormatException();
    final seen = <String>{};
    for (final p in packs) {
      if (!seen.add(
        (p.plugin ? 'pack:' + p.name : 'user:' + p.actions.single.title)
            .toLowerCase(),
      ))
        throw const FormatException();
    }
    final bytes = utf8.encode(
      jsonEncode({
        'version': 1,
        'packs': packs,
        'notes': notes,
        'clipboard': clipboard,
      }),
    );
    if (bytes.length > _limit) throw const FormatException();
    _busy = true;
    File? tmp;
    try {
      final f = _file(directory);
      await f.parent.create(recursive: true);
      tmp = File(
        f.path +
            '.$pid.' +
            DateTime.now().microsecondsSinceEpoch.toString() +
            '.tmp',
      );
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(f.path);
      _apply(packs, notes, clipboard);
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
      try {
        if (tmp != null && await tmp.exists()) await tmp.delete();
      } on FileSystemException {
        /* Original settings are untouched. */
      }
    }
  }

  Future<void> setPermissions({bool? notes, bool? clipboard}) =>
      _save(_packs, notes ?? _notes, clipboard ?? _clipboard);
  Future<void> put(String title, String target, {int? index}) async {
    final pack = _Pack('', [
      _Action.read({'title': title, 'target': target}, local: true),
    ]);
    final packs = [..._packs];
    if (index == null) {
      packs.add(pack);
    } else {
      packs[index] = pack;
    }
    await _save(packs, notes, clipboard);
  }

  Future<void> install(String manifest) async =>
      _save([..._packs, _Pack.manifest(manifest)], notes, clipboard);
  Future<void> enable(int i, bool enabled) {
    final p = _packs[i];
    return _save(
      [..._packs]..[i] = _Pack(p.name, p.actions, enabled: enabled),
      notes,
      clipboard,
    );
  }

  Future<void> remove(int i) =>
      _save([..._packs]..removeAt(i), notes, clipboard);
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

enum _Page { home, link, command, plugin, review }

class CustomPanel extends StatefulWidget {
  const CustomPanel({
    super.key,
    required this.controller,
    required this.targets,
    required this.colors,
    required this.onClose,
  });
  final LauncherCustom controller;
  final List<LauncherEntry> targets;
  final IslandColors colors;
  final VoidCallback onClose;
  @override
  State<CustomPanel> createState() => _CustomPanelState();
}

class _CustomPanelState extends State<CustomPanel> {
  LauncherCustom get model => widget.controller;
  IslandColors get c => widget.colors;
  final title = TextEditingController(), value = TextEditingController();
  _Page page = _Page.home;
  int? editing, deleting;
  String selected = '', error = '';
  bool saving = false;
  _Pack? pack;
  @override
  void dispose() {
    title.dispose();
    value.dispose();
    super.dispose();
  }

  void go(_Page next, [int? index]) {
    setState(() {
      error = '';
      deleting = null;
      editing = index;
      page = next;
      pack = index == null ? null : model._packs[index];
      final entry = pack?.actions.first;
      title.text = entry?.title ?? '';
      value.text = next == _Page.link ? entry?.target ?? '' : '';
      selected = next == _Page.command ? entry?.target ?? '' : '';
    });
  }

  void back() {
    if (saving) return;
    if (page == _Page.home) {
      widget.onClose();
      return;
    }
    if (page == _Page.review && editing == null) {
      setState(() {
        page = _Page.plugin;
        error = '';
      });
      return;
    }
    go(_Page.home);
  }

  Future<void> save(
    Future<void> Function() action, {
    bool close = false,
  }) async {
    if (saving) return;
    setState(() {
      saving = true;
      error = '';
      deleting = null;
    });
    try {
      await action();
      if (mounted && close) go(_Page.home);
    } on FormatException {
      error = tr(
        'Проверьте название и адрес. Названия должны быть уникальными.',
        'Check the name and target. Names must be unique.',
        'Перевірте назву й адресу. Назви мають бути унікальними.',
      );
    } on FileSystemException {
      error = tr(
        'Не удалось сохранить изменения',
        'Could not save changes',
        'Не вдалося зберегти зміни',
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  String get link => tr('Быстрая ссылка', 'Quicklink', 'Швидке посилання');
  String get command => tr('Своя команда', 'Custom command', 'Власна команда');
  String get extension => tr('Расширение', 'Extension', 'Розширення');
  String get heading => switch (page) {
    _Page.home => tr(
      'Настройка поиска',
      'Customize launcher',
      'Налаштування пошуку',
    ),
    _Page.link => link,
    _Page.command => command,
    _Page.plugin => extension,
    _Page.review => pack!.name,
  };

  Widget text(
    String s, {
    bool dim = false,
    bool strong = false,
    int? lines = 1,
  }) => Text(
    s,
    maxLines: lines,
    overflow: lines == null ? null : TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: dim ? 12 : 14,
      color: dim ? c.muted : c.text,
      fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
    ),
  );

  Widget button(
    String s,
    VoidCallback action, {
    IconData? icon,
    bool primary = false,
  }) => TextButton(
    onPressed: saving ? null : action,
    style: TextButton.styleFrom(
      foregroundColor: primary ? c.background : c.text,
      backgroundColor: primary ? c.accent : c.text.withValues(alpha: .065),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: primary ? c.background : c.accent),
          const SizedBox(width: 6),
        ],
        Text(s, style: const TextStyle(fontSize: 13)),
      ],
    ),
  );

  Widget line(
    IconData icon,
    String name, {
    String? subtitle,
    Widget? end,
    VoidCallback? tap,
    bool active = false,
    bool wrap = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Material(
      color: active
          ? c.accent.withValues(alpha: .12)
          : c.panel.withValues(alpha: .6),
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: saving ? null : tap,
        borderRadius: BorderRadius.circular(11),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
          child: Row(
            children: [
              Icon(icon, size: 19, color: active ? c.accent : c.muted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    text(name, strong: true),
                    if (subtitle != null)
                      text(subtitle, dim: true, lines: wrap ? null : 1),
                  ],
                ),
              ),
              if (end != null) end,
            ],
          ),
        ),
      ),
    ),
  );

  Widget toggle(bool enabled, Future<void> Function(bool) update) => SizedBox(
    width: 46,
    height: 31,
    child: FittedBox(
      child: Switch(
        value: enabled,
        activeThumbColor: c.accent,
        activeTrackColor: c.accent.withValues(alpha: .25),
        onChanged: saving ? null : (v) => save(() => update(v)),
      ),
    ),
  );

  Widget field(
    TextEditingController control,
    String hint, {
    int lines = 1,
    bool autofocus = false,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? submit,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: control,
      autofocus: autofocus,
      onChanged: onChanged,
      onSubmitted: submit,
      maxLines: lines,
      style: TextStyle(
        color: c.text,
        fontSize: 14,
        fontFamily: lines > 1 ? 'Consolas' : null,
      ),
      cursorColor: c.accent,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: c.muted),
        filled: true,
        fillColor: c.panel,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
      ),
    ),
  );

  Widget caption(String s) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: text(s, dim: true, strong: true, lines: null),
  );
  String label(String id) =>
      widget.targets.where((e) => e.id == id).firstOrNull?.title ?? id;

  Widget item(int i) {
    final p = model._packs[i], a = p.actions.first;
    final confirm = deleting == i;
    return line(
      p.plugin
          ? Icons.extension_outlined
          : a.link
          ? Icons.link_rounded
          : Icons.bolt_rounded,
      p.plugin ? p.name : a.title,
      subtitle: p.plugin
          ? '$extension · ' + p.actions.length.toString()
          : label(a.target),
      tap: () => go(
        p.plugin
            ? _Page.review
            : a.link
            ? _Page.link
            : _Page.command,
        i,
      ),
      end: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (p.plugin && !confirm)
            toggle(p.enabled, (v) => model.enable(i, v)),
          if (confirm)
            IconButton(
              onPressed: () => setState(() => deleting = null),
              tooltip: tr('Отмена', 'Cancel', 'Скасувати'),
              icon: Icon(Icons.close_rounded, color: c.muted, size: 18),
            ),
          IconButton(
            onPressed: saving
                ? null
                : () {
                    if (confirm) {
                      save(() => model.remove(i));
                    } else {
                      setState(() => deleting = i);
                    }
                  },
            tooltip: confirm
                ? tr(
                    'Подтвердить удаление',
                    'Confirm removal',
                    'Підтвердити видалення',
                  )
                : tr('Удалить', 'Remove', 'Видалити'),
            icon: Icon(
              confirm ? Icons.check_rounded : Icons.delete_outline_rounded,
              color: confirm ? const Color(0xffff8d80) : c.muted,
              size: 18,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> home() => [
    Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        button(link, () => go(_Page.link), icon: Icons.add_rounded),
        button(command, () => go(_Page.command), icon: Icons.bolt_rounded),
        button(
          extension,
          () => go(_Page.plugin),
          icon: Icons.extension_outlined,
        ),
      ],
    ),
    caption(
      tr(
        'Искать в личных данных на этом компьютере',
        'Search private content on this PC',
        'Пошук в особистих даних на цьому ПК',
      ),
    ),
    line(
      Icons.edit_note_rounded,
      tr('Текст заметок', 'Note contents', 'Текст нотаток'),
      end: toggle(model.notes, (v) => model.setPermissions(notes: v)),
    ),
    line(
      Icons.content_paste_rounded,
      tr('История буфера', 'Clipboard history', 'Історія буфера'),
      end: toggle(model.clipboard, (v) => model.setPermissions(clipboard: v)),
    ),
    caption(
      tr(
        'Мои команды и расширения',
        'My commands and extensions',
        'Мої команди й розширення',
      ),
    ),
    if (model._packs.isEmpty)
      text(
        tr(
          'Добавьте ссылку или задайте короткое имя для приложения или действия OMS.',
          'Add a link or give an app or OMS action a shorter name.',
          'Додайте посилання або задайте коротку назву для програми чи дії OMS.',
        ),
        dim: true,
        lines: null,
      ),
    for (var i = 0; i < model._packs.length; i++) item(i),
  ];

  void submit() {
    final target = page == _Page.link ? value.text.trim() : selected;
    if (page == _Page.link && notebookWebUri(target) == null) {
      setState(
        () => error = tr(
          'Введите адрес HTTP или HTTPS',
          'Enter an HTTP or HTTPS URL',
          'Введіть адресу HTTP або HTTPS',
        ),
      );
      return;
    }
    if (page == _Page.command && !widget.targets.any((e) => e.id == target)) {
      setState(
        () => error = tr(
          'Выберите приложение или действие',
          'Choose an app or action',
          'Виберіть програму чи дію',
        ),
      );
      return;
    }
    save(
      () => model.put(title.text.trim(), target, index: editing),
      close: true,
    );
  }

  List<Widget> editor() => [
    field(
      title,
      tr('Название для поиска', 'Name to search for', 'Назва для пошуку'),
      autofocus: true,
    ),
    if (page == _Page.link)
      field(value, 'https://…', submit: (_) => submit())
    else ...[
      field(
        value,
        tr(
          'Найти действие или приложение',
          'Find an action or app',
          'Знайти дію чи програму',
        ),
        onChanged: (_) => setState(() {}),
      ),
      if (selected.isNotEmpty)
        line(Icons.check_rounded, label(selected), active: true),
    ],
    Align(
      alignment: Alignment.centerRight,
      child: button(tr('Сохранить', 'Save', 'Зберегти'), submit, primary: true),
    ),
    if (page == _Page.command)
      for (final e
          in widget.targets
              .where(
                (e) =>
                    e.id != selected &&
                    e.terms.contains(value.text.trim().toLowerCase()),
              )
              .take(40))
        line(
          e.icon,
          e.title,
          subtitle: e.label,
          tap: () => setState(() => selected = e.id),
        ),
  ];

  void preview() {
    try {
      pack = _Pack.manifest(value.text);
      setState(() {
        error = '';
        page = _Page.review;
      });
    } on FormatException {
      setState(
        () => error = tr(
          'Проверьте формат JSON, названия и действия расширения.',
          'Check the JSON format, command names and targets.',
          'Перевірте формат JSON, назви та дії розширення.',
        ),
      );
    }
  }

  List<Widget> plugin() => [
    text(
      tr(
        'Вставьте JSON с командами OMS или веб-ссылками. Перед добавлением проверьте каждое действие.',
        'Paste JSON containing OMS commands or web links. Review each action before adding it.',
        'Вставте JSON із командами OMS або вебпосиланнями. Перед додаванням перевірте кожну дію.',
      ),
      dim: true,
      lines: null,
    ),
    const SizedBox(height: 10),
    field(
      value,
      'JSON',
      lines: 7,
      autofocus: true,
      onChanged: (_) => setState(() {}),
    ),
    Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        if (value.text.isEmpty)
          button(
            tr('Вставить пример', 'Use example', 'Вставити приклад'),
            () => setState(() => value.text = _example),
          ),
        button(tr('Проверить', 'Review', 'Перевірити'), preview, primary: true),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (_, _) => Material(
      color: Colors.transparent,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 7, 18, 7),
            child: Row(
              children: [
                IconButton(
                  tooltip: tr('Назад', 'Back', 'Назад'),
                  onPressed: back,
                  icon: Icon(
                    Icons.arrow_back_rounded,
                    color: c.muted,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    heading,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.text,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (saving)
                  SizedBox.square(
                    dimension: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: c.accent,
                    ),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: c.text.withValues(alpha: .09)),
          if (error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
              child: Text(
                error,
                style: const TextStyle(fontSize: 13, color: Color(0xffff988a)),
              ),
            ),
          Expanded(
            child: ListView(
              key: ValueKey(page),
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              children: !model.ready
                  ? [
                      text(
                        tr(
                          'Настройки поиска недоступны',
                          'Launcher settings unavailable',
                          'Налаштування пошуку недоступні',
                        ),
                      ),
                      button(tr('Повторить', 'Retry', 'Повторити'), model.load),
                    ]
                  : switch (page) {
                      _Page.home => home(),
                      _Page.command || _Page.link => editor(),
                      _Page.plugin => plugin(),
                      _Page.review => [
                        for (final a in pack!.actions)
                          line(
                            a.link ? Icons.link_rounded : Icons.bolt_rounded,
                            a.title,
                            subtitle: label(a.target),
                            wrap: true,
                          ),
                        if (editing == null)
                          Align(
                            alignment: Alignment.centerRight,
                            child: button(
                              tr(
                                'Добавить расширение',
                                'Add extension',
                                'Додати розширення',
                              ),
                              () => save(
                                () => model.install(value.text),
                                close: true,
                              ),
                              primary: true,
                            ),
                          ),
                      ],
                    },
            ),
          ),
        ],
      ),
    ),
  );
}
