import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'island_storage.dart';
import 'preferences.dart';

/// The same check is used at edit time and immediately before launching a URL.
Uri? notebookWebUri(String input) {
  final value = input.trim();
  if (value.length > 8192 ||
      !RegExp(r'^https?://', caseSensitive: false).hasMatch(value) ||
      RegExp(r'[\x00-\x20\x7F"<>\\]').hasMatch(value))
    return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.authority.contains('@') ||
      (uri.scheme != 'https' && uri.scheme != 'http'))
    return null;
  if (uri.hasPort && (uri.port <= 0 || uri.port > 65535)) return null;
  return uri;
}

typedef _Wide = ffi.Pointer<ffi.Uint16>;
typedef _NativeOpen = ffi.IntPtr Function(
  ffi.IntPtr,
  _Wide,
  _Wide,
  _Wide,
  _Wide,
  ffi.Int32,
);
typedef _Open = int Function(int, _Wide, _Wide, _Wide, _Wide, int);

/// Pass the validated address as lpFile with no arguments or command line.
Future<void> _openBrowser(Uri uri) async {
  if (!Platform.isWindows || notebookWebUri(uri.toString()) == null) {
    throw const FormatException();
  }
  final ole = ffi.DynamicLibrary.open('ole32.dll');
  final allocate = ole
      .lookupFunction<
        ffi.Pointer<ffi.Void> Function(ffi.UintPtr),
        ffi.Pointer<ffi.Void> Function(int)
      >('CoTaskMemAlloc');
  final free = ole
      .lookupFunction<
        ffi.Void Function(ffi.Pointer<ffi.Void>),
        void Function(ffi.Pointer<ffi.Void>)
      >('CoTaskMemFree');
  final launch = ffi.DynamicLibrary.open('shell32.dll')
      .lookupFunction<_NativeOpen, _Open>('ShellExecuteW');
  final units = [...uri.toString().codeUnits, 0];
  final memory = allocate(units.length * 2);
  if (memory == ffi.nullptr) throw StateError('Недостаточно памяти');
  try {
    final address = memory.cast<ffi.Uint16>();
    address.asTypedList(units.length).setAll(0, units);
    if (launch(0, ffi.nullptr, address, ffi.nullptr, ffi.nullptr, 1) <= 32) {
      throw StateError('Нет браузера по умолчанию');
    }
  } finally {
    free(memory);
  }
}

class NotebookEntry {
  const NotebookEntry({
    required this.id,
    required this.title,
    required this.body,
    this.link = '',
    this.pinned = false,
  });
  final String id, title, body, link;
  final bool pinned;
  bool get isLink => link.isNotEmpty;
  String get heading => title.isNotEmpty
      ? title
      : isLink
      ? notebookWebUri(link)?.host ?? link
      : body.split('\n').first;
  String get subtitle => isLink
      ? link
      : title.isEmpty
      ? body.split('\n').skip(1).join(' ').trim()
      : body;
  String get copyText =>
      isLink ? link : [title, body].where((s) => s.isNotEmpty).join('\n');
  NotebookEntry pin() => NotebookEntry(
    id: id,
    title: title,
    body: body,
    link: link,
    pinned: !pinned,
  );
  Map<String, Object> toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'link': link,
    'pinned': pinned,
  };

  static NotebookEntry parse(dynamic raw) {
    if (raw is! Map<String, dynamic> ||
        raw['id'] is! String ||
        raw['title'] is! String ||
        raw['body'] is! String ||
        raw['link'] is! String ||
        raw['pinned'] is! bool) {
      throw const FormatException();
    }
    final item = NotebookEntry(
      id: raw['id'],
      title: raw['title'],
      body: raw['body'],
      link: raw['link'],
      pinned: raw['pinned'],
    );
    if (item.id.isEmpty ||
        item.copyText.trim().isEmpty ||
        (item.isLink && notebookWebUri(item.link) == null))
      throw const FormatException();
    return item;
  }
}

class NotebookStore {
  const NotebookStore({this.directory, this.storage});
  final Directory? directory;
  final IslandStorage? storage;
  IslandStorage get _storage => storage ?? IslandStorage.instance;

  Future<T> _use<T>(Future<T> Function(File) action) {
    Future<T> apply(Directory folder) =>
        action(File.fromUri(folder.uri.resolve('notebook.json')));
    return directory == null ? _storage.run(apply) : apply(directory!);
  }

  Future<List<NotebookEntry>> load() => _use((file) async {
    String data;
    try {
      data = await file.readAsString();
    } on PathNotFoundException {
      return [];
    }
    final raw = jsonDecode(data);
    if (raw is! Map<String, dynamic> ||
        raw['version'] != 1 ||
        raw['entries'] is! List) {
      throw const FormatException();
    }
    final entries = (raw['entries'] as List).map(NotebookEntry.parse).toList();
    if (entries.map((e) => e.id).toSet().length != entries.length)
      throw const FormatException();
    return entries;
  });

  Future<void> save(List<NotebookEntry> entries) async {
    await _use((file) async {
      await file.parent.create(recursive: true);
      final temp = File(
        '${file.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      try {
        await temp.writeAsString(
          jsonEncode({'version': 1, 'entries': entries}),
          flush: true,
        );
        await temp.rename(file.path);
      } finally {
        try {
          if (await temp.exists()) await temp.delete();
        } on FileSystemException {
          // Never remove the previous notebook when replacing it failed.
        }
      }
    });
    if (directory == null) _storage.notesChanged();
  }
}

enum _Filter { all, notes, links }

// Panels are disposed on tab changes. Keep just the draft values for each
// notebook in memory, without retaining any widget, focus node or controller.
final _drafts = Expando<_Draft>();

class _Draft {
  _Draft(this.id, this.link, this.pinned, this.title, this.body, this.address);
  final String? id;
  final bool link, pinned;
  final TextEditingValue title, body, address;
  Future<void>? pendingSave;
}

class Notebook extends StatefulWidget {
  const Notebook({
    super.key,
    required this.colors,
    this.directory,
    this.store,
    this.openUrl,
  });
  final IslandColors colors;
  final Directory? directory;
  final NotebookStore? store;
  final Future<void> Function(Uri)? openUrl;
  @override
  State<Notebook> createState() => _NotebookState();
}

class _NotebookState extends State<Notebook> {
  late final store = widget.store ?? NotebookStore(directory: widget.directory);
  late final Object draftOwner =
      widget.store ?? widget.directory ?? IslandStorage.instance;
  final search = TextEditingController(),
      title = TextEditingController(),
      body = TextEditingController(),
      address = TextEditingController();
  final bodyFocus = FocusNode(), addressFocus = FocusNode();
  List<NotebookEntry> records = [];
  final removed = <({int index, NotebookEntry entry})>[];
  _Filter filter = _Filter.all;
  bool loading = true,
      failed = false,
      saving = false,
      editing = false,
      link = false,
      pinned = false;
  NotebookEntry? original;
  String? notice, error;
  Timer? dismiss;
  IslandColors get c => widget.colors;
  Color get onAccent =>
      c.accent.computeLuminance() > 0.18 ? Colors.black : Colors.white;
  bool get valid => link
      ? notebookWebUri(address.text) != null
      : title.text.trim().isNotEmpty || body.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      // A save can finish after navigation but before the new panel opens.
      final pending = _drafts[draftOwner]?.pendingSave;
      if (pending != null) await pending;
      if (!mounted) return;
      final entries = await store.load();
      if (mounted)
        setState(() {
          records = entries;
          loading = failed = false;
          final draft = _drafts[draftOwner];
          if (draft != null) {
            original = entries.where((e) => e.id == draft.id).firstOrNull;
            editing = true;
            link = draft.link;
            pinned = draft.pinned;
            title.value = draft.title;
            body.value = draft.body;
            address.value = draft.address;
          }
        });
    } catch (_) {
      if (mounted)
        setState(() {
          loading = false;
          failed = true;
        });
    }
  }

  _Draft _remember() => _drafts[draftOwner] = _Draft(
    original?.id,
    link,
    pinned,
    title.value.copyWith(composing: TextRange.empty),
    body.value.copyWith(composing: TextRange.empty),
    address.value.copyWith(composing: TextRange.empty),
  );

  @override
  void dispose() {
    dismiss?.cancel();
    for (final field in [search, title, body, address]) {
      field.dispose();
    }
    bodyFocus.dispose();
    addressFocus.dispose();
    super.dispose();
  }

  void _say(String value) {
    if (!mounted) return;
    dismiss?.cancel();
    setState(() {
      error = null;
      notice = value;
    });
    dismiss = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => notice = null);
    });
  }

  Future<void> _persist(
    List<NotebookEntry> next,
    VoidCallback success, {
    _Draft? draft,
  }) async {
    if (saving || failed || loading) return;
    setState(() {
      saving = true;
      error = notice = null;
    });
    try {
      await store.save(next);
      if (draft != null && identical(_drafts[draftOwner], draft)) {
        _drafts[draftOwner] = null;
      }
      if (mounted)
        setState(() {
          records = next;
          success();
        });
    } catch (_) {
      if (mounted)
        setState(
          () => error = 'Не удалось сохранить. Проверьте доступ к папке.',
        );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void _edit({NotebookEntry? item, bool asLink = false}) {
    if (saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      original = item;
      editing = true;
      link = item?.isLink ?? asLink;
      pinned = item?.pinned ?? false;
      title.text = item?.title ?? '';
      address.text = item?.link ?? '';
      body.text = item?.body ?? '';
      error = notice = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && editing) (link ? addressFocus : bodyFocus).requestFocus();
    });
  }

  void _save() {
    if (!valid || !editing || saving) return;
    final item = NotebookEntry(
      id: original?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      title: title.text.trim(),
      body: body.text.trim(),
      link: link ? address.text.trim() : '',
      pinned: pinned,
    );
    final draft = _remember();
    draft.pendingSave = _persist(
      [item, ...records.where((e) => e.id != item.id)],
      () {
        editing = false;
        original = null;
        search.clear();
        if ((filter == _Filter.links && !item.isLink) ||
            (filter == _Filter.notes && item.isLink)) {
          filter = _Filter.all;
        }
      },
      draft: draft,
    );
  }

  void _remove(NotebookEntry item) {
    final index = records.indexOf(item);
    if (index < 0) return;
    _persist([...records]..removeAt(index), () {
      removed.add((index: index, entry: item));
      if (removed.length > 30) removed.removeAt(0);
    });
  }

  void _undo() {
    if (removed.isEmpty) return;
    final last = removed.last;
    _persist(
      [...records]..insert(last.index.clamp(0, records.length), last.entry),
      () {
        removed.removeLast();
        filter = _Filter.all;
        search.clear();
      },
    );
  }

  Future<void> _copy(NotebookEntry item) async {
    try {
      await Clipboard.setData(ClipboardData(text: item.copyText));
      _say(item.isLink ? 'Ссылка скопирована' : 'Заметка скопирована');
    } catch (_) {
      if (mounted) setState(() => error = 'Не удалось скопировать');
    }
  }

  Future<void> _open(NotebookEntry item) async {
    final url = notebookWebUri(item.link);
    if (url == null) {
      setState(() => error = 'Нужен адрес HTTP или HTTPS');
      return;
    }
    try {
      await (widget.openUrl ?? _openBrowser)(url);
    } catch (_) {
      if (mounted) setState(() => error = 'Не удалось открыть браузер');
    }
  }

  Widget _label(
    String text, {
    Color? color,
    double size = 13,
    bool bold = false,
    int lines = 1,
  }) => Text(
    text,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: color ?? c.text,
      fontSize: size,
      height: 1.25,
      fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
    ),
  );

  Widget _icon(
    String tip,
    IconData icon,
    VoidCallback? action, {
    bool active = false,
  }) => IconButton(
    tooltip: tip,
    onPressed: saving ? null : action,
    style: IconButton.styleFrom(
      foregroundColor: active ? c.accent : c.muted,
      backgroundColor: active
          ? c.accent.withValues(alpha: 0.10)
          : Colors.transparent,
      disabledForegroundColor: c.muted.withValues(alpha: 0.50),
      minimumSize: const Size.square(31),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.all(6),
    ),
    icon: Icon(icon, size: 17),
  );

  Widget _action(
    String name,
    IconData icon,
    VoidCallback? action, {
    bool solid = false,
  }) => Material(
    color: solid
        ? (action == null ? c.muted.withValues(alpha: 0.22) : c.accent)
        : c.panel,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: saving ? null : action,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: action == null
                      ? c.muted
                      : solid
                      ? onAccent
                      : c.accent,
                ),
                const SizedBox(width: 5),
                _label(
                  name,
                  color: action == null
                      ? c.muted
                      : solid
                      ? onAccent
                      : c.text,
                  bold: true,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _field(
    TextEditingController ctrl,
    String hint, {
    IconData? icon,
    FocusNode? focus,
    bool multiline = false,
    Widget? suffix,
  }) => TextField(
    controller: ctrl,
    focusNode: focus,
    enabled: !saving,
    maxLines: multiline ? null : 1,
    minLines: multiline ? null : 1,
    expands: multiline,
    keyboardType: multiline ? TextInputType.multiline : TextInputType.text,
    textAlignVertical: multiline
        ? TextAlignVertical.top
        : TextAlignVertical.center,
    cursorColor: c.accent,
    style: TextStyle(fontSize: 14, color: c.text, height: 1.35),
    onChanged: (_) => setState(() {
      if (editing && ctrl != search) _remember();
      error = null;
    }),
    decoration: InputDecoration(
      filled: true,
      fillColor: c.panel,
      isDense: true,
      hintText: hint,
      hintStyle: TextStyle(fontSize: 13, color: c.muted),
      prefixIcon: icon == null ? null : Icon(icon, size: 18, color: c.muted),
      prefixIconConstraints: const BoxConstraints(minWidth: 36),
      suffixIcon: suffix,
      suffixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 30),
      contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.accent.withValues(alpha: 0.65)),
      ),
    ),
  );

  Widget _editPage() => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.enter, control: true): _save,
    },
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 35,
          child: Row(
            children: [
              _icon('Назад без сохранения', Icons.arrow_back_rounded, () {
                FocusScope.of(context).unfocus();
                setState(() {
                  _drafts[draftOwner] = null;
                  editing = false;
                  error = null;
                });
              }),
              const SizedBox(width: 7),
              Expanded(
                child: _label(
                  original == null
                      ? (link ? 'Новая ссылка' : 'Новая заметка')
                      : (link ? 'Изменить ссылку' : 'Изменить заметку'),
                  size: 16,
                  bold: true,
                ),
              ),
              _icon(
                pinned ? 'Открепить' : 'Закрепить',
                pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                () => setState(() {
                  pinned = !pinned;
                  _remember();
                }),
                active: pinned,
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        if (link) ...[
          _field(
            address,
            'https://example.com',
            icon: Icons.link_rounded,
            focus: addressFocus,
          ),
          if (address.text.isNotEmpty && !valid)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4),
              child: _label(
                'Нужна ссылка HTTP или HTTPS без логина и пароля',
                size: 12,
                color: c.accent,
              ),
            ),
          const SizedBox(height: 8),
        ],
        _field(
          title,
          'Название (необязательно)',
          icon: Icons.short_text_rounded,
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _field(
            body,
            link ? 'Описание или теги' : 'Напишите заметку…',
            focus: bodyFocus,
            multiline: true,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 37,
          child: Row(
            children: [
              Expanded(
                child: _label(
                  error ??
                      (saving ? 'Сохраняю…' : 'Ctrl + Enter для сохранения'),
                  color: error == null ? c.muted : c.accent,
                  size: 12,
                  lines: 2,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 138,
                child: _action(
                  'Сохранить',
                  Icons.check_rounded,
                  valid ? _save : null,
                  solid: true,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _record(NotebookEntry item) {
    final subtitle = item.subtitle;
    return Material(
      key: ValueKey(item.id),
      color: c.panel,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(5, 6, 6, 6),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                label: 'Изменить запись',
                child: InkWell(
                  onTap: saving ? null : () => _edit(item: item),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 5, 6),
                    child: Row(
                      children: [
                        Container(
                          width: 33,
                          height: 33,
                          decoration: BoxDecoration(
                            color: c.accent.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            item.isLink
                                ? Icons.link_rounded
                                : Icons.notes_rounded,
                            color: c.accent,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _label(item.heading, size: 14, bold: true),
                              if (subtitle.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                _label(subtitle, color: c.muted, size: 12),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (item.isLink)
              _icon(
                'Открыть в браузере',
                Icons.open_in_new_rounded,
                () => _open(item),
                active: true,
              ),
            _icon(
              item.pinned ? 'Открепить' : 'Закрепить',
              item.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              () => _persist([
                for (final e in records)
                  if (e.id == item.id) e.pin() else e,
              ], () {}),
              active: item.pinned,
            ),
            _icon('Копировать', Icons.copy_rounded, () => _copy(item)),
            _icon('Изменить', Icons.edit_outlined, () => _edit(item: item)),
            _icon('Удалить', Icons.delete_outline_rounded, () => _remove(item)),
          ],
        ),
      ),
    );
  }

  Widget _chip(_Filter type, String name) {
    final selected = filter == type;
    return Material(
      color: selected ? c.accent.withValues(alpha: 0.14) : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => filter = type),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Center(
            child: _label(
              name,
              bold: selected,
              color: selected ? c.accent : c.muted,
              size: 12,
            ),
          ),
        ),
      ),
    );
  }

  Widget _message(String title, String subtitle, IconData icon) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            color: c.accent.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Icon(icon, color: c.accent, size: 28),
        ),
        const SizedBox(height: 13),
        _label(title, bold: true, size: 16),
        const SizedBox(height: 5),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: 13, height: 1.4),
        ),
      ],
    ),
  );

  Widget _browse() {
    final needle = search.text.trim().toLowerCase();
    final filtered = records.where((item) {
      if (filter == _Filter.links && !item.isLink ||
          filter == _Filter.notes && item.isLink)
        return false;
      return needle.isEmpty ||
          [
            item.title,
            item.body,
            item.link,
          ].any((s) => s.toLowerCase().contains(needle));
    }).toList();
    final visible = [
      ...filtered.where((e) => e.pinned),
      ...filtered.where((e) => !e.pinned),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 40,
          child: Row(
            children: [
              Expanded(
                child: _field(
                  search,
                  'Поиск',
                  icon: Icons.search_rounded,
                  suffix: search.text.isEmpty
                      ? null
                      : _icon(
                          'Очистить поиск',
                          Icons.close_rounded,
                          () => setState(search.clear),
                        ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 106,
                child: _action(
                  'Заметка',
                  Icons.add_rounded,
                  () => _edit(),
                  solid: true,
                ),
              ),
              const SizedBox(width: 7),
              SizedBox(
                width: 97,
                child: _action(
                  'Ссылка',
                  Icons.add_link_rounded,
                  () => _edit(asLink: true),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 29,
          child: Row(
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    height: 29,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _chip(_Filter.all, 'Все'),
                        _chip(_Filter.notes, 'Заметки'),
                        _chip(_Filter.links, 'Ссылки'),
                      ],
                    ),
                  ),
                ),
              ),
              const Spacer(),
              _label(
                '${visible.length} / ${records.length}',
                color: c.muted,
                size: 12,
              ),
              const SizedBox(width: 5),
            ],
          ),
        ),
        const SizedBox(height: 9),
        Expanded(
          child: visible.isEmpty
              ? records.isEmpty
                    ? _message(
                        'Всё под рукой',
                        'Добавьте первую заметку или ссылку.\nЗаписи хранятся на этом устройстве.',
                        Icons.edit_note_rounded,
                      )
                    : _message(
                        'Ничего не найдено',
                        'Измените запрос или выберите «Все».',
                        Icons.search_off_rounded,
                      )
              : ListView.separated(
                  key: ValueKey((filter, needle)),
                  padding: const EdgeInsets.only(right: 6),
                  itemCount: visible.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, i) => _record(visible[i]),
                ),
        ),
        if (error != null || notice != null || removed.isNotEmpty) ...[
          const SizedBox(height: 6),
          SizedBox(
            height: 34,
            child: Row(
              children: [
                const SizedBox(width: 4),
                Expanded(
                  child: _label(
                    error ??
                        notice ??
                        (removed.length > 1
                            ? 'Удалено записей: ${removed.length}'
                            : 'Запись удалена'),
                    size: 12,
                    color: error != null ? c.accent : c.muted,
                  ),
                ),
                if (removed.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 112,
                    child: _action('Отменить', Icons.undo_rounded, _undo),
                  ),
                ],
                _icon(
                  'Скрыть сообщение',
                  Icons.close_rounded,
                  () => setState(() {
                    if (error == null && notice == null) removed.clear();
                    error = notice = null;
                  }),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final Widget page;
    if (loading) {
      page = Center(
        child: reduced
            ? _label('Загружаю…')
            : CircularProgressIndicator(color: c.accent),
      );
    } else if (failed) {
      page = Column(
        children: [
          Expanded(
            child: _message(
              'Не удалось прочитать записи',
              'Файл оставлен без изменений. Проверьте его\nсодержимое и права доступа.',
              Icons.folder_off_outlined,
            ),
          ),
          SizedBox(
            height: 38,
            width: 172,
            child: _action('Повторить', Icons.refresh_rounded, () {
              setState(() => loading = true);
              _read();
            }),
          ),
        ],
      );
    } else {
      page = editing ? _editPage() : _browse();
    }
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Material(
        type: MaterialType.transparency,
        child: TweenAnimationBuilder<double>(
          key: ValueKey((loading, failed, editing)),
          tween: Tween(begin: reduced ? 1.0 : 0.0, end: 1.0),
          duration: reduced ? Duration.zero : const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          builder: (_, value, child) => Opacity(
            opacity: value,
            child: Transform.translate(
              offset: Offset(0, (1 - value) * 6),
              child: child,
            ),
          ),
          child: page,
        ),
      ),
    );
  }
}
