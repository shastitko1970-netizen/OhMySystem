import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'codex_thread.dart';
import 'desktop.dart';
import 'island_storage.dart';
import 'l10n.dart';
import 'notebook.dart';
import 'preferences.dart';
import 'session_board.dart';

Uri? projectPreview(String address) {
  final u = notebookWebUri(address);
  if (u == null || !['localhost', '127.0.0.1', '::1'].contains(u.host))
    return null;
  return u;
}

class Projects extends StatefulWidget {
  final VoidCallback? onSession;
  const Projects({
    this.onSession,
    super.key,
    required this.colors,
    required this.journal,
  });
  final IslandColors colors;
  final SessionJournal journal;
  @override
  State<Projects> createState() => _ProjectsState();
}

class _Project {
  const _Project(this.key, this.name, this.path, this.saved, this.updated);
  final String key, name;
  final String? path;
  final Map<String, String>? saved;
  final DateTime? updated;
  bool get pinned => saved?['pinned'] == '1';
}

class _ProjectsState extends State<Projects> {
  final store = IslandStorage.instance;
  final url = TextEditingController(), notes = TextEditingController();
  List<Map<String, String>> rows = [];
  String? selected;
  String query = '', message = '';
  int revision = 0;
  bool loading = true, busy = false, dirty = false, failed = false;
  bool? online;
  IslandColors get c => widget.colors;

  static String name(String path) =>
      path.split(RegExp(r'[/\\]')).where((e) => e.isNotEmpty).lastOrNull ??
      path;

  List<_Project> library() {
    final observed = widget.journal.observedProjects;
    final folders = {
      for (final r in rows) projectDirectoryKey(r['path']!): r['path']!,
      for (final p in observed)
        if (p.path != null) projectDirectoryKey(p.path!): p.path!,
    };
    final keysByName = <String, Set<String>>{};
    for (final folder in folders.entries) {
      (keysByName[name(folder.value).toLowerCase()] ??= {}).add(folder.key);
    }
    final saved = {for (final r in rows) projectDirectoryKey(r['path']!): r};
    final projects = <String, _Project>{};
    for (final p in observed.reversed) {
      final keys = keysByName[p.name.toLowerCase()];
      final key = p.path != null
          ? projectDirectoryKey(p.path!)
          : keys?.length == 1
          ? keys!.single
          : 'label:${p.name.toLowerCase()}';
      final old = projects[key];
      projects[key] = _Project(
        key,
        p.name,
        saved[key]?['path'] ?? folders[key],
        saved[key],
        old == null || p.updated.isAfter(old.updated!)
            ? p.updated
            : old.updated,
      );
    }
    for (final entry in saved.entries) {
      final r = entry.value;
      projects.putIfAbsent(
        entry.key,
        () => _Project(entry.key, name(r['path']!), r['path'], r, null),
      );
    }
    return projects.values.toList()..sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      if (a.updated == null && b.updated == null)
        return a.name.compareTo(b.name);
      if (a.updated == null) return 1;
      if (b.updated == null) return -1;
      return b.updated!.compareTo(a.updated!);
    });
  }

  @override
  void initState() {
    super.initState();
    widget.journal.addListener(refresh);
    load();
  }

  @override
  void didUpdateWidget(covariant Projects oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.journal != oldWidget.journal) {
      oldWidget.journal.removeListener(refresh);
      widget.journal.addListener(refresh);
      refresh();
    }
  }

  @override
  void dispose() {
    widget.journal.removeListener(refresh);
    url.dispose();
    notes.dispose();
    super.dispose();
  }

  void refresh() {
    if (!mounted || loading) return;
    final items = library();
    if (!dirty && !items.any((p) => p.key == selected)) {
      choose(items.firstOrNull);
    } else {
      setState(() {});
    }
  }

  Future<void> load({String? key}) async {
    try {
      final data = await store.projects();
      if (!mounted) return;
      rows = data;
      loading = false;
      failed = false;
      final items = library();
      choose(
        items.where((p) => p.key == (key ?? selected)).firstOrNull ??
            items.firstOrNull,
      );
    } catch (_) {
      if (mounted)
        setState(() {
          loading = false;
          failed = true;
        });
    }
  }

  void choose(_Project? project) {
    setState(() {
      selected = project?.key;
      dirty = false;
      online = null;
      revision++;
      url.text = project?.saved?['url'] ?? '';
      notes.text = project?.saved?['notes'] ?? '';
    });
  }

  Future<void> check() async {
    final u = projectPreview(url.text);
    if (u == null) return;
    final token = ++revision;
    setState(() => online = null);
    bool ok = false;
    try {
      final socket = await Socket.connect(
        u.host,
        u.port,
        timeout: const Duration(seconds: 2),
      );
      socket.destroy();
      ok = true;
    } catch (_) {}
    if (mounted && token == revision) setState(() => online = ok);
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await action();
    } catch (_) {
      if (mounted)
        setState(
          () => message = tr(
            'Не удалось выполнить действие',
            'Action failed',
            'Не вдалося виконати дію',
          ),
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> add() async {
    final path = await Desktop.channel.invokeMethod<String>(
      'pickStorageFolder',
    );
    if (!mounted || path == null || path.isEmpty) return;
    await store.updateProject(path, const {});
    if (mounted) await load(key: projectDirectoryKey(path));
  }

  Future<void> save(String path) async {
    if (url.text.trim().isNotEmpty && projectPreview(url.text) == null) {
      setState(
        () => message = tr(
          'Укажите локальный адрес',
          'Use a loopback URL',
          'Вкажіть локальну адресу',
        ),
      );
      return;
    }
    await store.updateProject(path, {
      'url': url.text.trim(),
      'notes': notes.text,
    });
    if (mounted) await load(key: selected);
  }

  Future<void> remove(String path) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          tr(
            'Убрать сохранённую карточку и её заметки? Папка останется.',
            'Remove the saved card and its notes? The folder stays.',
            'Прибрати збережену картку та нотатки? Папка залишиться.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Отмена', 'Cancel', 'Скасувати')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Убрать', 'Remove', 'Прибрати')),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    await store.updateProject(path, null);
    if (mounted) await load();
  }

  Future<void> openFolder(String path) => run(() async {
    if (!await Directory(path).exists()) {
      if (mounted)
        setState(
          () => message = tr(
            'Папка недоступна',
            'Folder unavailable',
            'Папка недоступна',
          ),
        );
      return;
    }
    await Process.start('explorer.exe', [
      Directory(path).path.replaceAll('/', '\\'),
    ], mode: ProcessStartMode.detached);
  });

  void openSession(ProjectSession item, {bool history = false}) {
    final uri = codexThreadUri(item.thread);
    if (uri != null && !history) {
      run(() => openCodexThread(uri));
    } else {
      widget.journal.requested = item.id;
      widget.onSession?.call();
    }
  }

  Widget projectList(List<_Project> items) {
    if (items.isEmpty)
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          query.trim().isEmpty
              ? tr(
                  'Добавьте папку или запустите агента в проекте.',
                  'Add a folder or start an agent in a project.',
                  'Додайте папку або запустіть агента в проєкті.',
                )
              : tr(
                  'Ничего не найдено',
                  'No matching projects',
                  'Нічого не знайдено',
                ),
          style: TextStyle(color: c.muted),
        ),
      );
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (_, i) {
        final item = items[i];
        return ListTile(
          dense: true,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          selected: selected == item.key,
          selectedTileColor: c.panel,
          leading: Icon(
            item.pinned ? Icons.push_pin_outlined : Icons.folder_outlined,
            size: 18,
            color: c.accent,
          ),
          title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            item.path ?? tr('Из журнала', 'From session history', 'З журналу'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: busy || dirty
              ? null
              : () {
                  message = '';
                  choose(item);
                },
        );
      },
    );
  }

  Widget details(_Project item, List<_Project> items) {
    final path = item.path;
    final sameName = items
        .where(
          (p) =>
              p.path != null && p.name.toLowerCase() == item.name.toLowerCase(),
        )
        .length;
    final sessions = widget.journal.projectAgents(
      item.name,
      directory: path,
      matchLabel: path == null || sameName < 2,
      labelsOnly: path == null,
    );
    final canEdit = path != null && !busy;
    return ListView(
      key: ValueKey(item.key),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                item.name,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: c.text,
                ),
              ),
            ),
            if (path != null) ...[
              IconButton(
                tooltip: tr('Открыть папку', 'Open folder', 'Відкрити папку'),
                onPressed: busy ? null : () => openFolder(path),
                icon: const Icon(Icons.folder_open_outlined),
              ),
              IconButton(
                tooltip: item.pinned
                    ? tr(
                        'Открепить проект',
                        'Unpin project',
                        'Відкріпити проєкт',
                      )
                    : tr('Закрепить проект', 'Pin project', 'Закріпити проєкт'),
                onPressed: busy || dirty
                    ? null
                    : () => run(() async {
                        await store.updateProject(path, {
                          'pinned': item.pinned ? '0' : '1',
                        });
                        if (mounted) await load(key: item.key);
                      }),
                icon: Icon(
                  item.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                ),
              ),
            ],
          ],
        ),
        if (path != null)
          SelectableText(path, style: TextStyle(color: c.muted, fontSize: 12)),
        const SizedBox(height: 12),
        Text(
          tr(
            'Последняя сессия каждого агента',
            'Latest session by agent',
            'Остання сесія кожного агента',
          ),
          style: TextStyle(color: c.muted, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        if (sessions.isEmpty)
          Text(
            sameName > 1
                ? tr(
                    'Сессии без точного пути показаны отдельно.',
                    'Sessions without a verified folder are listed separately.',
                    'Сесії без точного шляху показано окремо.',
                  )
                : tr('Сессий пока нет', 'No sessions yet', 'Сесій поки немає'),
            style: TextStyle(color: c.muted),
          ),
        for (final session in sessions)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ListTile(
              dense: true,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              tileColor: c.panel,
              leading: Icon(Icons.terminal_rounded, color: c.accent),
              title: Text(session.agent),
              subtitle: Text(
                '${session.status} · ${MaterialLocalizations.of(context).formatShortDate(session.updated.toLocal())}',
              ),
              trailing: session.thread == null
                  ? const Icon(Icons.history_rounded)
                  : IconButton(
                      tooltip: tr(
                        'Открыть в журнале',
                        'Open in session history',
                        'Відкрити в журналі',
                      ),
                      onPressed: busy
                          ? null
                          : () => openSession(session, history: true),
                      icon: const Icon(Icons.history_rounded),
                    ),
              onTap: busy ? null : () => openSession(session),
            ),
          ),
        if (item.saved?['driveUrl'] case final String drive)
          TextButton.icon(
            onPressed: () => run(() => openCodexWebLink(Uri.parse(drive))),
            icon: const Icon(Icons.cloud_outlined),
            label: Text(
              item.saved?['driveName'] ?? 'Drive',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        if (path != null)
          ExpansionTile(
            key: ValueKey('details:${item.key}'),
            initiallyExpanded: dirty,
            tilePadding: EdgeInsets.zero,
            title: Text(
              tr(
                'Заметки и превью',
                'Notes and preview',
                'Нотатки та перегляд',
              ),
            ),
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: url,
                      enabled: canEdit,
                      onChanged: (_) => setState(() {
                        dirty = true;
                        online = null;
                        revision++;
                      }),
                      decoration: InputDecoration(
                        labelText: tr(
                          'Локальное превью',
                          'Local preview',
                          'Локальний перегляд',
                        ),
                        hintText: 'http://localhost:3000',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr(
                      'Проверить адрес',
                      'Check address',
                      'Перевірити адресу',
                    ),
                    onPressed: projectPreview(url.text) == null ? null : check,
                    icon: const Icon(Icons.refresh),
                  ),
                  IconButton(
                    tooltip: tr(
                      'Открыть превью',
                      'Open preview',
                      'Відкрити перегляд',
                    ),
                    onPressed: projectPreview(url.text) == null
                        ? null
                        : () => run(
                            () => openCodexWebLink(projectPreview(url.text)!),
                          ),
                    icon: const Icon(Icons.open_in_browser),
                  ),
                ],
              ),
              if (online != null)
                Text(
                  online!
                      ? tr('Доступно', 'Online', 'Доступно')
                      : tr('Нет связи', 'Offline', 'Недоступно'),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: notes,
                enabled: canEdit,
                onChanged: (_) => setState(() => dirty = true),
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: tr(
                    'Заметки проекта',
                    'Project notes',
                    'Нотатки проєкту',
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
              if (item.saved != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: busy || dirty
                        ? null
                        : () => run(() => remove(path)),
                    child: Text(
                      tr(
                        'Убрать из сохранённых',
                        'Remove saved project',
                        'Прибрати зі збережених',
                      ),
                    ),
                  ),
                ),
            ],
          ),
        if (dirty && path != null)
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                onPressed: busy ? null : () => choose(item),
                child: Text(tr('Отменить', 'Revert', 'Скасувати')),
              ),
              FilledButton(
                onPressed: busy ? null : () => run(() => save(path)),
                child: Text(tr('Сохранить', 'Save', 'Зберегти')),
              ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (failed)
      return Center(
        child: TextButton.icon(
          onPressed: () => load(),
          icon: const Icon(Icons.refresh),
          label: Text(
            tr(
              'Повторить загрузку проектов',
              'Retry loading projects',
              'Повторити завантаження проєктів',
            ),
          ),
        ),
      );
    final items = library();
    final term = query.trim().toLowerCase();
    final visible = items
        .where(
          (p) =>
              p.name.toLowerCase().contains(term) ||
              p.path?.toLowerCase().contains(term) == true,
        )
        .toList();
    final item = items.where((p) => p.key == selected).firstOrNull;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                onChanged: (value) => setState(() => query = value),
                onSubmitted: (_) {
                  if (visible.isNotEmpty && !busy && !dirty)
                    choose(visible.first);
                },
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintText: tr(
                    'Проект или папка',
                    'Project or folder',
                    'Проєкт або папка',
                  ),
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: busy || dirty ? null : () => run(add),
              icon: const Icon(Icons.create_new_folder_outlined),
              label: Text(tr('Добавить папку', 'Add folder', 'Додати папку')),
            ),
          ],
        ),
        if (message.isNotEmpty)
          Text(message, style: TextStyle(color: c.accent)),
        const SizedBox(height: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (_, bounds) {
              if (item == null) return projectList(visible);
              if (bounds.maxWidth < 560)
                return Column(
                  children: [
                    SizedBox(height: 118, child: projectList(visible)),
                    const Divider(height: 10),
                    Expanded(child: details(item, items)),
                  ],
                );
              return Row(
                children: [
                  SizedBox(width: 222, child: projectList(visible)),
                  VerticalDivider(
                    width: 14,
                    color: c.muted.withValues(alpha: .25),
                  ),
                  Expanded(child: details(item, items)),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
