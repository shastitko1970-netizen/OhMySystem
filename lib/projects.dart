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

class _ProjectsState extends State<Projects> {
  final store = IslandStorage.instance;
  final url = TextEditingController(), notes = TextEditingController();
  List<Map<String, String>> rows = [];
  int index = 0, revision = 0;
  bool busy = true, dirty = false, failed = false;
  String message = '';
  bool? online;
  String name(String path) =>
      path.split(RegExp(r'[/\\]')).where((e) => e.isNotEmpty).lastOrNull ??
      path;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    url.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final data = await store.projects();
      if (!mounted) return;
      rows = data;
      busy = false;
      choose(0);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  void choose(int i) {
    setState(() {
      index = i;
      dirty = false;
      message = '';
      online = null;
      revision++;
      url.text = rows.isEmpty ? '' : rows[i]['url'] ?? '';
      notes.text = rows.isEmpty ? '' : rows[i]['notes'] ?? '';
    });
    if (url.text.isNotEmpty) check();
  }

  Future<void> check() async {
    final u = projectPreview(url.text);
    if (u == null) return;
    final token = ++revision;
    setState(() => online = null);
    bool ok = false;
    try {
      final s = await Socket.connect(
        u.host,
        u.port,
        timeout: const Duration(seconds: 2),
      );
      s.destroy();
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

  Future<void> commit(List<Map<String, String>> data, int i) async {
    await store.saveProjects(data);
    if (!mounted) return;
    rows = data;
    choose(i);
  }

  Future<void> add() async {
    final path = await Desktop.channel.invokeMethod<String>(
      'pickStorageFolder',
    );
    if (!mounted || path == null || path.isEmpty) return;
    final i = rows.indexWhere(
      (r) => r['path']!.toLowerCase() == path.toLowerCase(),
    );
    if (i >= 0) {
      choose(i);
      return;
    }
    await commit([
      ...rows,
      {'path': path},
    ], rows.length);
  }

  Future<void> save() async {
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
    final data = [...rows];
    data[index] = {...data[index], 'url': url.text.trim(), 'notes': notes.text};
    await commit(data, index);
  }

  Future<void> remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          tr(
            'Убрать карточку и её заметки? Папка останется.',
            'Remove card and notes? The folder stays.',
            'Прибрати картку та нотатки? Папка залишиться.',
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
    if (mounted && ok == true) await commit([...rows]..removeAt(index), 0);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final path = rows.isEmpty ? '' : rows[index]['path']!;
    final title = name(path);
    final uri = projectPreview(url.text);
    if (failed)
      return Center(
        child: Text(
          tr(
            'Не удалось прочитать проекты',
            'Cannot load projects',
            'Не вдалося прочитати проєкти',
          ),
        ),
      );
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (int i = 0; i < rows.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Tooltip(
                          message: rows[i]['path']!,
                          child: ChoiceChip(
                            selectedColor: c.accent.withValues(alpha: .22),
                            label: Text(name(rows[i]['path']!)),
                            selected: i == index,
                            onSelected: busy || dirty ? null : (_) => choose(i),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            TextButton.icon(
              onPressed: busy || dirty ? null : () => run(add),
              icon: const Icon(Icons.create_new_folder_outlined),
              label: Text(tr('Добавить', 'Add folder', 'Додати')),
            ),
          ],
        ),
        if (message.isNotEmpty)
          Text(message, style: TextStyle(color: c.accent)),
        if (rows.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                tr(
                  'Выберите папку проекта',
                  'Choose a project folder',
                  'Виберіть папку проєкту',
                ),
              ),
            ),
          )
        else
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        onPressed: busy
                            ? null
                            : () => run(() async {
                                if (!await Directory(path).exists())
                                  throw const FileSystemException();
                                await Process.start('explorer.exe', [
                                  path,
                                ], mode: ProcessStartMode.detached);
                              }),
                        icon: const Icon(Icons.folder_open),
                        label: Text(path, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                    IconButton(
                      onPressed: busy ? null : () => run(remove),
                      icon: Icon(Icons.delete_outline, color: c.muted),
                    ),
                  ],
                ),
                if (rows[index]['driveUrl'] case final String drive)
                  TextButton.icon(
                    onPressed: () =>
                        run(() => openCodexWebLink(Uri.parse(drive))),
                    icon: const Icon(Icons.cloud_outlined),
                    label: Text(
                      rows[index]['driveName'] ?? 'Drive',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ListenableBuilder(
                  listenable: widget.journal,
                  builder: (_, child) {
                    final duplicate =
                        rows
                            .where(
                              (r) =>
                                  name(r['path']!).toLowerCase() ==
                                  title.toLowerCase(),
                            )
                            .length >
                        1;
                    final sessions = widget.journal.projectAgents(title);
                    if (!duplicate && sessions.isNotEmpty)
                      return Column(
                        children: [
                          for (final item in sessions)
                            ListTile(
                              dense: true,
                              tileColor: c.panel,
                              leading: Icon(Icons.terminal, color: c.accent),
                              title: Text(
                                '${item.agent} · ${tr("Последняя сессия", "Latest session", "Остання сесія")}',
                              ),
                              subtitle: Text(item.status),
                              trailing: Icon(
                                item.thread == null
                                    ? Icons.history
                                    : Icons.open_in_new,
                              ),
                              onTap: () {
                                final uri = codexThreadUri(item.thread);
                                if (uri != null) {
                                  run(() => openCodexThread(uri));
                                } else {
                                  widget.journal.requested = item.id;
                                  widget.onSession?.call();
                                }
                              },
                            ),
                        ],
                      );

                    return ListTile(
                      dense: true,
                      tileColor: c.panel,
                      leading: Icon(Icons.terminal, color: c.accent),
                      title: Text(
                        tr(
                          'Последняя сессия',
                          'Latest session',
                          'Остання сесія',
                        ),
                      ),
                      subtitle: Text(
                        duplicate
                            ? tr(
                                'Совпадают имена папок',
                                'Ambiguous folder name',
                                'Однакові назви папок',
                              )
                            : tr('Нет сессий', 'No sessions', 'Немає сесій'),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: url,
                        enabled: !busy,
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
                    if (online != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          online!
                              ? tr('Доступно', 'Online', 'Доступно')
                              : tr('Нет связи', 'Offline', 'Недоступно'),
                          style: TextStyle(color: online! ? c.accent : c.muted),
                        ),
                      ),
                    IconButton(
                      onPressed: uri == null ? null : check,
                      icon: const Icon(Icons.refresh),
                    ),
                    IconButton(
                      onPressed: online == true && uri != null
                          ? () => run(() => openCodexWebLink(uri))
                          : null,
                      icon: const Icon(Icons.open_in_browser),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notes,
                  enabled: !busy,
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
              ],
            ),
          ),
        if (dirty)
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: busy ? null : () => choose(index),
                child: Text(tr('Отменить', 'Revert', 'Скасувати')),
              ),
              FilledButton(
                onPressed: busy ? null : () => run(save),
                child: Text(tr('Сохранить', 'Save', 'Зберегти')),
              ),
            ],
          ),
      ],
    );
  }
}
