import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'agents.dart';
import 'ai_actions.dart';
import 'codex_thread.dart';
import 'l10n.dart';
import 'preferences.dart';

class Recipe {
  const Recipe(
    this.id,
    this.name,
    this.instruction, {
    this.source = 'text',
    this.destination = 'preview',
    this.model = '',
    this.effort = '',
  });
  final String id, name, instruction, source, destination, model, effort;
  static const sources = ['text', 'clipboard', 'voice'];
  static final targets = [
    'preview',
    'copy',
    'note',
    'search',
    'dots',
    for (final a in Assistant.values) a.name,
  ];
  Map<String, String> json() => {
    'name': name,
    'instruction': instruction,
    'source': source,
    'destination': destination,
    'model': model,
    'effort': effort,
  };
  static List<Recipe> read(Map data) {
    final items = data['recipes'];
    if (items is! Map) return [];
    final out = <Recipe>[];
    for (final e in items.entries) {
      final m = e.value;
      if (m is! Map ||
          e.key is! String ||
          !m.values.every((v) => v is String) ||
          !sources.contains(m['source']) ||
          !targets.contains(m['destination']) ||
          (m['name'] ?? '').trim().isEmpty ||
          (m['instruction'] ?? '').trim().isEmpty)
        continue;
      out.add(
        Recipe(
          e.key,
          m['name'],
          m['instruction'],
          source: m['source'],
          destination: m['destination'],
          model: m['model'] ?? '',
          effort: m['effort'] ?? '',
        ),
      );
    }
    return out;
  }

  bool get handoff =>
      destination == 'dots' ||
      Assistant.values.any((a) => a.name == destination);
  String prompt(String body, String ref) {
    final header = handoff
        ? '[OMS-$ref]\nReturn the exact ID [OMS-$ref] on the first line of your response.\n'
        : '';
    return '$header$instruction\n\n<text>\n$body\n</text>';
  }

  static String? matchReply(String ref, String text) {
    if (ref.isEmpty || !text.trimLeft().startsWith(ref)) return null;
    final answer = text.trimLeft().substring(ref.length).trim();
    if (answer.isEmpty || answer.startsWith('Return the exact ID')) return null;
    return answer;
  }
}

class CommandStudio extends StatefulWidget {
  const CommandStudio({
    super.key,
    required this.colors,
    required this.dir,
    required this.initial,
    required this.source,
    required this.close,
    required this.search,
    required this.bridge,
    this.client,
  });
  final IslandColors colors;
  final Directory? dir;
  final String initial, source;
  final VoidCallback close;
  final ValueChanged<String> search;
  final Future<String?> Function(String, String) bridge;
  final OmsAi? client;
  @override
  State<CommandStudio> createState() => _Studio();
}

class _Studio extends State<CommandStudio> {
  late final store = SearchPrefs(widget.dir);
  final title = TextEditingController(),
      instruction = TextEditingController(),
      body = TextEditingController();
  String id = '',
      source = 'text',
      dest = 'preview',
      model = '',
      effort = '',
      status = '',
      preview = '',
      result = '';
  bool editing = true, busy = false, loaded = false, remove = false;
  Map<String, List<String>> models = {};
  OmsAi? job;
  IslandColors get c => widget.colors;
  List<Recipe> get entries => Recipe.read(store.data);
  Recipe get recipe => Recipe(
    id,
    title.text.trim(),
    instruction.text.trim(),
    source: source,
    destination: dest,
    model: model,
    effort: effort,
  );
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      await store.read();
      if (!mounted) return;
      choose(
        entries.where((e) => e.id == widget.initial).firstOrNull ??
            entries.firstOrNull,
      );
      setState(() => loaded = true);
      final all = await (widget.client ?? OmsAi()).models();
      if (mounted) setState(() => models = all);
    } catch (_) {
      if (mounted)
        setState(
          () => status = loaded
              ? tr(
                  'Каталог недоступен',
                  'Catalog unavailable',
                  'Каталог недоступний',
                )
              : tr('Ошибка чтения', 'Read failed', 'Помилка читання'),
        );
    }
  }

  void choose(Recipe? r) {
    setState(() {
      id = r?.id ?? '';
      title.text = r?.name ?? '';
      instruction.text = r?.instruction ?? '';
      source = r?.source ?? 'text';
      dest = r?.destination ?? 'preview';
      model = r?.model ?? '';
      effort = r?.effort ?? '';
      body.text = source == 'text' ? widget.source : '';
      editing = r == null;
      remove = false;
      status = preview = result = '';
    });
  }

  @override
  void dispose() {
    job?.cancel();
    for (final t in [title, instruction, body]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> perform(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = '';
    });
    try {
      await action();
    } catch (_) {
      if (job?.stopped == true) {
        status = tr('Отменено', 'Cancelled', 'Скасовано');
        job = null;
        return;
      }
      if (mounted)
        status = tr(
          'Не удалось выполнить. Проверьте источник и подключение ChatGPT в OMS.',
          'Action failed. Check the source and the ChatGPT connection in OMS.',
          'Помилка. Перевірте джерело та підключення ChatGPT в OMS.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void save({bool deleting = false}) => perform(() async {
    final key = id.isEmpty
        ? DateTime.now().microsecondsSinceEpoch.toString()
        : id;
    await store.read();
    final items = Map<String, dynamic>.from(store.data['recipes'] ?? {});
    if (deleting) {
      (store.data['handoffs'] as Map?)?.remove(key);
      items.remove(key);
    } else {
      if (recipe.name.isEmpty ||
          recipe.instruction.isEmpty ||
          entries.any(
            (r) =>
                r.id != key &&
                r.name.toLowerCase() == recipe.name.toLowerCase(),
          )) {
        status = tr(
          'Нужны уникальное имя и инструкция',
          'Enter a unique name and instruction',
          'Введіть унікальну назву та інструкцію',
        );
        return;
      }
      items[key] = recipe.json();
    }
    store.data['recipes'] = items;
    await store.save();
    if (mounted)
      choose(
        deleting ? entries.firstOrNull : entries.firstWhere((r) => r.id == key),
      );
  });
  void review() {
    if (busy || editing || body.text.trim().isEmpty) return;
    setState(() {
      status = result = '';
      preview = recipe.prompt(
        body.text,
        DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      );
    });
  }

  void run() => perform(() async {
    if (preview.isEmpty) return;
    if (recipe.handoff) {
      final ref = preview.split('\n').first;
      await store.read();
      final refs = Map<String, dynamic>.from(store.data['handoffs'] ?? {});
      refs[id] = ref;
      store.data['handoffs'] = refs;
      await store.save();
      if (!mounted) return;
      await Clipboard.setData(ClipboardData(text: preview));
      if (!mounted) return;
      status = tr(
        'Задание скопировано. Вставьте и отправьте сами.',
        'Copied. Paste and send the task yourself.',
        'Скопійовано. Вставте й надішліть самостійно.',
      );
      if (dest == 'dots') {
        await openCodexWebLink(Uri.https('chatgpt.com', '/dots'));
      }
      if (dest == 'codex') {
        final uri = codexThreadUri(await widget.bridge('thread', ''));
        if (uri != null && mounted) await openCodexThread(uri);
      }
      return;
    }
    final current = job = widget.client ?? OmsAi();
    final value = await current.run(preview, model: model, effort: effort);
    if (mounted && !current.stopped) result = value;
  });
  String label(String k) => switch (k) {
    'text' => tr('Текст Launcher', 'Launcher text', 'Текст Launcher'),
    'clipboard' => tr('Буфер', 'Clipboard', 'Буфер'),
    'voice' => tr('Последняя диктовка', 'Last dictation', 'Остання диктовка'),
    'preview' => tr('Предпросмотр', 'Preview', 'Перегляд'),
    'copy' => tr('Копировать', 'Copy', 'Копіювати'),
    'note' => tr('Создать заметку', 'Create note', 'Створити нотатку'),
    'search' => tr('Поиск в OMS', 'Search OMS', 'Пошук в OMS'),
    'dots' => 'ChatGPT Dots',
    '' => 'Auto',
    _ => Assistant.values.where((a) => a.name == k).firstOrNull?.label ?? k,
  };
  Widget pick(
    String caption,
    String v,
    List<String> options,
    ValueChanged<String> change,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(caption, style: TextStyle(color: c.muted, fontSize: 12)),
      DropdownButton<String>(
        value: v,
        isExpanded: true,
        dropdownColor: c.panel,
        style: TextStyle(color: c.text, fontSize: 14),
        items: [
          for (final x in {...options, v})
            DropdownMenuItem(
              value: x,
              child: Text(label(x), overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: busy ? null : (x) => setState(() => change(x!)),
      ),
    ],
  );
  Widget field(TextEditingController t, String hint, int lines) => TextField(
    controller: t,
    enabled: !busy,
    minLines: lines,
    maxLines: lines == 1 ? 1 : 10,
    style: TextStyle(color: c.text, fontSize: 14, height: 1.4),
    cursorColor: c.accent,
    decoration: InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: c.muted),
      filled: true,
      fillColor: c.panel,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
    ),
    onChanged: (_) => setState(() {
      status = '';
    }),
  );
  Widget pair(Widget a, Widget b) => Row(
    children: [
      Expanded(child: a),
      const SizedBox(width: 14),
      Expanded(child: b),
    ],
  );
  void back() {
    if (busy) {
      job?.cancel();
      return;
    }
    if (preview.isNotEmpty) {
      setState(() {
        preview = result = status = '';
      });
    } else if (editing && entries.isNotEmpty) {
      choose(entries.where((r) => r.id == id).firstOrNull ?? entries.first);
    } else {
      widget.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = recipe;
    final entriesNow = entries;
    final ref = store.data['handoffs']?[id] as String? ?? '';
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): back,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
          if (!busy && loaded && preview.isEmpty) {
            if (editing) {
              save();
            } else {
              review();
            }
          }
        },
      },
      child: Material(
        color: c.background,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        textStyle: TextStyle(
          color: c.text,
          fontFamily: 'Segoe UI',
          fontSize: 14,
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                children: [
                  IconButton(
                    onPressed: back,
                    icon: Icon(Icons.arrow_back_rounded, color: c.muted),
                  ),
                  Expanded(
                    child: Text(
                      tr('Мои команды', 'My commands', 'Мої команди'),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (entriesNow.isNotEmpty)
                    Expanded(
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: id.isEmpty ? null : id,
                          isExpanded: true,
                          dropdownColor: c.panel,
                          style: TextStyle(color: c.text),
                          items: [
                            for (final e in entriesNow)
                              DropdownMenuItem(
                                value: e.id,
                                child: Text(
                                  e.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (x) => choose(
                                  entriesNow.firstWhere((e) => e.id == x),
                                ),
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: tr('Новая команда', 'New command', 'Нова команда'),
                    onPressed: busy || !loaded ? null : () => choose(null),
                    icon: Icon(Icons.add, color: c.accent),
                  ),
                  if (!editing && preview.isEmpty)
                    IconButton(
                      onPressed: busy
                          ? null
                          : () => setState(() => editing = true),
                      icon: Icon(Icons.tune, color: c.muted),
                    ),
                ],
              ),
            ),
            if (busy || !loaded)
              LinearProgressIndicator(color: c.accent, minHeight: 2)
            else
              Divider(height: 1, color: c.panel),
            Expanded(
              child: ListView(
                key: ValueKey(
                  '$id-$editing-${preview.isEmpty}-${result.isEmpty}',
                ),
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                children: [
                  if (editing) ...[
                    field(
                      title,
                      tr('Название команды', 'Command name', 'Назва команди'),
                      1,
                    ),
                    const SizedBox(height: 12),
                    pair(
                      pick(
                        tr('Источник', 'Source', 'Джерело'),
                        source,
                        Recipe.sources,
                        (v) => source = v,
                      ),
                      pick(
                        tr(
                          'Результат или агент',
                          'Output or agent',
                          'Результат або агент',
                        ),
                        dest,
                        Recipe.targets,
                        (v) => dest = v,
                      ),
                    ),
                    const SizedBox(height: 10),
                    field(
                      instruction,
                      tr(
                        'Что сделать с текстом?',
                        'What should happen to this text?',
                        'Що зробити з текстом?',
                      ),
                      3,
                    ),
                    const SizedBox(height: 12),
                    if (!r.handoff)
                      pair(
                        pick(
                          tr('Модель', 'Model', 'Модель'),
                          model,
                          ['', ...models.keys],
                          (v) {
                            model = v;
                            effort = '';
                          },
                        ),
                        pick(
                          tr('Рассуждение', 'Reasoning', 'Міркування'),
                          effort,
                          [
                            '',
                            ...(models[model] ?? ['low', 'medium', 'high']),
                          ],
                          (v) => effort = v,
                        ),
                      ),
                    if (id.isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: busy
                              ? null
                              : () {
                                  if (remove) {
                                    save(deleting: true);
                                  } else {
                                    setState(() => remove = true);
                                  }
                                },
                          child: Text(
                            remove
                                ? tr(
                                    'Подтвердить удаление',
                                    'Confirm deletion',
                                    'Підтвердити видалення',
                                  )
                                : tr('Удалить', 'Delete', 'Видалити'),
                          ),
                        ),
                      ),
                  ] else ...[
                    Text(
                      '${label(source)}  →  ${label(dest)}${r.handoff ? "" : "  ·  ${label(model)}"}',
                      style: TextStyle(
                        color: c.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (preview.isEmpty) ...[
                      if (r.handoff && ref.isNotEmpty)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            icon: const Icon(
                              Icons.content_paste_rounded,
                              size: 16,
                            ),
                            label: Text(
                              '${tr("Ответ из буфера", "Import clipboard reply", "Відповідь із буфера")} · $ref',
                            ),
                            onPressed: busy
                                ? null
                                : () => perform(() async {
                                    final raw =
                                        (await Clipboard.getData(
                                          Clipboard.kTextPlain,
                                        ))?.text ??
                                        '';
                                    final reply = Recipe.matchReply(ref, raw);
                                    if (reply == null) {
                                      status = tr(
                                        'В начале ответа нужен ID задания',
                                        'Reply must start with the task ID',
                                        'На початку відповіді потрібен ID завдання',
                                      );
                                      return;
                                    }
                                    preview = ref;
                                    result = reply;
                                  }),
                          ),
                        ),
                      Text(instruction.text, style: TextStyle(color: c.muted)),
                      const SizedBox(height: 10),
                      if (source != 'text')
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            icon: const Icon(Icons.download_rounded),
                            label: Text(label(source)),
                            onPressed: busy
                                ? null
                                : () => perform(() async {
                                    final value = source == 'clipboard'
                                        ? (await Clipboard.getData(
                                            Clipboard.kTextPlain,
                                          ))?.text
                                        : await widget.bridge('voice', '');
                                    if (!mounted) return;
                                    if (value == null || value.trim().isEmpty) {
                                      status = tr(
                                        'Нет текста',
                                        'No text',
                                        'Немає тексту',
                                      );
                                      return;
                                    }
                                    body.text = value;
                                  }),
                          ),
                        ),
                      field(
                        body,
                        tr(
                          'Текст для команды',
                          'Command input',
                          'Текст для команди',
                        ),
                        5,
                      ),
                    ] else
                      SelectableText(
                        result.isEmpty ? preview : result,
                        style: TextStyle(color: c.text, height: 1.45),
                      ),
                  ],
                ],
              ),
            ),
            if (status.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  status,
                  style: TextStyle(color: c.accent, fontSize: 12),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      editing
                          ? 'Ctrl + Enter'
                          : r.handoff
                          ? tr(
                              'Без автоотправки',
                              'Manual handoff',
                              'Без автонадсилання',
                            )
                          : preview.isEmpty
                          ? 'Ctrl + Enter'
                          : 'ChatGPT',
                      style: TextStyle(fontSize: 12, color: c.muted),
                    ),
                  ),
                  if (busy)
                    TextButton(
                      onPressed: job?.cancel,
                      child: Text(tr('Отмена', 'Cancel', 'Скасувати')),
                    )
                  else if (result.isNotEmpty) ...[
                    if (r.handoff || dest == 'note' || dest == 'search')
                      TextButton(
                        onPressed: () => perform(() async {
                          if (dest == 'search') {
                            widget.search(result.split('\n').first);
                            return;
                          }
                          await widget.bridge('note', result);
                          status = tr(
                            'Заметка создана',
                            'Note created',
                            'Нотатку створено',
                          );
                        }),
                        child: Text(label(r.handoff ? 'note' : dest)),
                      ),
                    IconButton(
                      icon: Icon(Icons.copy, color: c.accent),
                      onPressed: () => perform(() async {
                        await Clipboard.setData(ClipboardData(text: result));
                        status = tr('Скопировано', 'Copied', 'Скопійовано');
                      }),
                    ),
                  ] else
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: c.accent,
                        foregroundColor: c.background,
                      ),
                      onPressed: !loaded
                          ? null
                          : editing
                          ? () => save()
                          : preview.isEmpty
                          ? (body.text.trim().isEmpty ? null : review)
                          : run,
                      child: Text(
                        editing
                            ? tr('Сохранить', 'Save', 'Зберегти')
                            : preview.isEmpty
                            ? tr('Проверить', 'Review', 'Перевірити')
                            : r.handoff
                            ? (dest == 'dots'
                                  ? tr(
                                      'Копировать и открыть Dots',
                                      'Copy and open Dots',
                                      'Скопіювати й відкрити Dots',
                                    )
                                  : tr(
                                      'Копировать задание',
                                      'Copy task',
                                      'Копіювати завдання',
                                    ))
                            : tr(
                                'Отправить в ChatGPT',
                                'Send to ChatGPT',
                                'Надіслати в ChatGPT',
                              ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
