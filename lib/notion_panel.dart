part of 'notebook.dart';

class _NotionPanel extends StatefulWidget {
  const _NotionPanel(this.notes, this.c, this.back);
  final List<NotebookEntry> notes;
  final IslandColors c;
  final VoidCallback back;
  @override
  State<_NotionPanel> createState() => _NotionPanelState();
}

class _NotionPanelState extends State<_NotionPanel> {
  final keyField = TextEditingController(), url = TextEditingController();
  final s = notionSync;
  String? review;
  bool leaving = false;
  @override
  void dispose() {
    keyField.dispose();
    url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: s,
    builder: (_, _) {
      final c = widget.c;
      final linked = s.token.isNotEmpty;
      final notes = {
        for (final e in widget.notes)
          if (!e.isLink) e.id: e,
      };
      Widget button(String name, VoidCallback action) => TextButton(
        onPressed: s.busy ? null : action,
        style: TextButton.styleFrom(foregroundColor: c.accent),
        child: Text(name),
      );
      Widget field(
        String label,
        TextEditingController ctrl, {
        bool hide = false,
      }) => TextField(
        controller: ctrl,
        obscureText: hide,
        autocorrect: false,
        enableSuggestions: false,
        style: TextStyle(color: c.text),
        decoration: InputDecoration(
          hintText: label,
          hintStyle: TextStyle(color: c.muted),
        ),
      );
      Widget caption(String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(value, style: TextStyle(fontSize: 13, color: c.muted)),
      );
      return Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: widget.back,
                icon: Icon(Icons.arrow_back, color: c.text),
              ),
              Text(
                'Notion',
                style: TextStyle(
                  fontSize: 17,
                  color: c.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (linked) ...[
                button(
                  tr('Синхронизировать', 'Sync now', 'Синхронізувати'),
                  s.sync,
                ),
                IconButton(
                  tooltip: tr('Отключить', 'Disconnect', 'Від’єднати'),
                  onPressed: s.busy
                      ? null
                      : () => setState(() => leaving = !leaving),
                  icon: Icon(Icons.link_off, color: c.muted),
                ),
              ],
            ],
          ),
          if (s.busy) LinearProgressIndicator(minHeight: 2, color: c.accent),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                if (s.status.isNotEmpty) caption(s.status),
                if (!linked) ...[
                  caption(
                    tr(
                      'Создайте внутреннее подключение Notion. Дайте ему доступ к отдельной странице для заметок.',
                      'Create an internal Notion connection and grant access to a dedicated notes page.',
                      'Створіть внутрішнє підключення Notion і надайте доступ до окремої сторінки нотаток.',
                    ),
                  ),
                  button(
                    'Notion ↗',
                    () => _openBrowser(
                      Uri.https('www.notion.so', '/my-integrations'),
                    ),
                  ),
                  field(
                    'Notion · Internal Integration Secret',
                    keyField,
                    hide: true,
                  ),
                  field(
                    tr(
                      'Ссылка на родительскую страницу',
                      'Parent page URL',
                      'Посилання на батьківську сторінку',
                    ),
                    url,
                  ),
                  button(tr('Подключить', 'Connect', 'Підключити'), () async {
                    await s.connect(keyField.text, url.text);
                    if (mounted && s.token.isNotEmpty) {
                      keyField.clear();
                      url.clear();
                    }
                  }),
                ] else if (leaving) ...[
                  caption(
                    tr(
                      'Связи будут удалены с ПК. Обе копии заметок останутся.',
                      'Forget links on this PC? Both copies will remain.',
                      'Видалити зв’язки з ПК? Обидві копії залишаться.',
                    ),
                  ),
                  button(tr('Отключить', 'Disconnect', 'Від’єднати'), () {
                    setState(() => leaving = false);
                    s.disconnect();
                  }),
                ] else ...[
                  button(
                    tr(
                      'Открыть папку в Notion ↗',
                      'Open parent in Notion ↗',
                      'Відкрити сторінку в Notion ↗',
                    ),
                    () => _openBrowser(
                      Uri.https('www.notion.so', '/${s.parent}'),
                    ),
                  ),
                  caption(
                    tr(
                      'Только выбранные заметки · каждые 3 мин. Удаление не переносится.',
                      'Selected notes only · every 3 min. Deletions stay local.',
                      'Лише вибрані нотатки · кожні 3 хв. Видалення не синхронізуються.',
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: field(
                          tr(
                            'Ссылка на страницу для синхронизации',
                            'Page URL to sync',
                            'Посилання на сторінку для синхронізації',
                          ),
                          url,
                        ),
                      ),
                      button(tr('Импорт', 'Import', 'Імпорт'), () async {
                        await s.importPage(url.text);
                        if (mounted && s.status.isEmpty) url.clear();
                      }),
                    ],
                  ),
                  for (final id in {...s.links.keys, ...notes.keys}) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            notes[id]?.heading ??
                                tr(
                                  'Нет локальной копии',
                                  'Missing local copy',
                                  'Немає локальної копії',
                                ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: c.text),
                          ),
                        ),
                        if (s.links.containsKey(id)) ...[
                          IconButton(
                            onPressed: () => _openBrowser(
                              Uri.https(
                                'www.notion.so',
                                '/${s.links[id]!["page"]}',
                              ),
                            ),
                            icon: Icon(
                              Icons.open_in_new,
                              size: 17,
                              color: c.accent,
                            ),
                          ),
                          button(
                            tr('Отвязать', 'Unlink', 'Відв’язати'),
                            () => s.unlink(id),
                          ),
                        ] else
                          button(
                            tr('Просмотр', 'Preview', 'Перегляд'),
                            () => setState(
                              () => review = review == id ? null : id,
                            ),
                          ),
                      ],
                    ),
                    if (s.issues[id] != null) caption(s.issues[id]!),
                    if (s.conflicts[id] != null && notes[id] != null) ...[
                      caption(
                        tr(
                          'Конфликт · обе версии сохранены',
                          'Conflict · both versions retained',
                          'Конфлікт · обидві версії збережено',
                        ),
                      ),
                      caption('OMS\n${notes[id]!.copyText}'),
                      caption('Notion\n${s.conflicts[id]!.copyText}'),
                      button(
                        tr(
                          'Оставить обе · локальную в копию',
                          'Keep both · duplicate local',
                          'Зберегти обидві · локальну в копію',
                        ),
                        () => s.run(
                          () => s.reconcile(id, keepBoth: s.conflicts[id]),
                        ),
                      ),
                    ],
                    if (review == id &&
                        !s.links.containsKey(id) &&
                        notes[id] != null) ...[
                      caption(notes[id]!.copyText),
                      button(
                        tr(
                          'Создать страницу и синхронизировать',
                          'Create page and sync',
                          'Створити сторінку й синхронізувати',
                        ),
                        () {
                          setState(() => review = null);
                          s.publish(notes[id]!);
                        },
                      ),
                    ],
                  ],
                ],
              ],
            ),
          ),
        ],
      );
    },
  );
}
