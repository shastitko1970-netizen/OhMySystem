import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ai_actions.dart';
import 'l10n.dart';

class ActionPanel extends StatefulWidget {
  const ActionPanel({
    super.key,
    required this.dir,
    required this.source,
    required this.scope,
    required this.saved,
    required this.close,
    required this.search,
  });
  final Directory? dir;
  final String source, scope;
  final bool saved;
  final VoidCallback close;
  final void Function(String, String) search;
  @override
  State<ActionPanel> createState() => _Actions();
}

class _Actions extends State<ActionPanel> {
  late final store = SearchPrefs(widget.dir);
  late final input = TextEditingController(text: widget.source);
  final scroll = ScrollController();
  final name = TextEditingController(),
      model = TextEditingController(),
      instruction = TextEditingController();
  final prompts = [
    'Answer the question',
    'Summarize briefly',
    'Translate to English',
    'Correct grammar and punctuation, preserving meaning',
    'Explain in plain language',
    'Extract action items',
    'Rewrite as a precise Codex task with acceptance criteria',
    'Return only one short literal local search phrase in the original language, no quotes or commentary. Remove filler and keep distinctive keywords.',
  ];
  List<String> get labels => [
    tr('Спросить', 'Ask', 'Запитати'),
    tr('Кратко', 'Summarize', 'Стисло'),
    tr('Перевод', 'Translate', 'Переклад'),
    tr('Исправить', 'Proofread', 'Виправити'),
    tr('Объяснить', 'Explain', 'Пояснити'),
    tr('Задачи', 'Tasks', 'Завдання'),
    tr('Улучшить промпт', 'Improve prompt', 'Покращити запит'),
    tr('ИИ-поиск', 'AI search', 'ШІ-пошук'),
  ];
  int task = 0;
  String effort = '', answer = '', error = '';
  bool ready = false, allow = false, busy = false;
  bool? connected;
  OmsAi? job;
  Map get searches =>
      store.data.putIfAbsent('saved', () => <String, dynamic>{}) as Map;
  void select(int i) {
    task = i;
    final p = store.data['task$i'] as Map? ?? {};
    model.text = p['model'] ?? '';
    effort = p['effort'] ?? '';
    instruction.text = p['instruction'] ?? prompts[i];
    answer = error = '';
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      await store.read();
      if (!mounted) return;
      select(0);
      setState(() => ready = true);
      if (!widget.saved) {
        final ok = await OmsAi().connected();
        if (mounted) setState(() => connected = ok);
      }
    } catch (_) {
      if (mounted)
        setState(
          () => error = tr(
            'Не удалось прочитать настройки',
            'Cannot read settings',
            'Не вдалося прочитати налаштування',
          ),
        );
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    job?.cancel();
    for (final t in [name, input, model, instruction]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> save({bool run = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
      if (run) answer = '';
    });
    try {
      if (!widget.saved)
        store.data['task$task'] = {
          'model': model.text.trim(),
          'effort': effort,
          'instruction': instruction.text,
        };
      await store.save();
      if (!mounted) return;
      if (run && allow && connected == true) {
        job = OmsAi();
        final result = await job!.run(
          '${instruction.text}\n\n<text>\n${input.text}\n</text>',
          model: model.text.trim(),
          effort: effort,
        );
        if (mounted && !job!.stopped) {
          setState(() => answer = result);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && scroll.hasClients)
              scroll.jumpTo(scroll.position.maxScrollExtent);
          });
        }
      } else if (!widget.saved && mounted) {
        setState(() => error = tr('Сохранено', 'Saved', 'Збережено'));
      }
    } catch (_) {
      if (mounted && job?.stopped != true)
        setState(
          () => error = tr(
            'Проверьте вход, модель и настройки',
            'Check sign-in, model and settings',
            'Перевірте вхід, модель і налаштування',
          ),
        );
    } finally {
      if (mounted)
        setState(() {
          busy = false;
          job = null;
        });
    }
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {const SingleActivator(LogicalKeyboardKey.escape): widget.close},
    child: Material(
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: widget.close,
                icon: const Icon(Icons.arrow_back),
              ),
              Text(
                widget.saved
                    ? tr(
                        'Сохранённые запросы',
                        'Saved searches',
                        'Збережені запити',
                      )
                    : 'ChatGPT  /  AI Actions',
              ),
              const Spacer(),
              if (!widget.saved)
                Text(connected == true ? 'Codex  ✓    ' : 'Codex    '),
            ],
          ),
          if (busy) const LinearProgressIndicator(),
          if (error.isNotEmpty) Text(error),
          if (ready)
            Expanded(
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 6,
                ),
                children: [
                  if (widget.saved) ...[
                    Text(
                      '${widget.scope}  ·  ${widget.source}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    TextField(
                      controller: name,
                      onSubmitted: (value) {
                        final key = value.trim().toLowerCase();
                        for (final e in searches.entries) {
                          if (e.key.toString().toLowerCase().startsWith(key)) {
                            widget.search(e.value[0], e.value[1]);
                            return;
                          }
                        }
                      },
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: tr('Название', 'Search name', 'Назва'),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.bookmark_add_outlined),
                          onPressed: busy || widget.source.isEmpty
                              ? null
                              : () {
                                  final key = name.text.trim().isEmpty
                                      ? widget.source
                                      : name.text.trim();
                                  searches[key] = [widget.source, widget.scope];
                                  name.clear();
                                  save();
                                },
                        ),
                      ),
                    ),
                    for (final entry in searches.entries)
                      ListTile(
                        title: Text(entry.key),
                        subtitle: Text(entry.value[0]),
                        onTap: () =>
                            widget.search(entry.value[0], entry.value[1]),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: busy
                              ? null
                              : () {
                                  searches.remove(entry.key);
                                  save();
                                },
                        ),
                      ),
                  ] else ...[
                    if (connected == false)
                      ListTile(
                        title: Text(
                          tr(
                            'Войдите через ChatGPT в Codex и обновите',
                            'Sign in with ChatGPT in Codex and refresh',
                            'Увійдіть через ChatGPT у Codex і оновіть',
                          ),
                        ),
                        subtitle: const Text('codex login'),
                        trailing: IconButton(
                          onPressed: load,
                          icon: const Icon(Icons.refresh),
                        ),
                      ),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (int i = 0; i < labels.length; i++)
                          ChoiceChip(
                            label: Text(labels[i]),
                            selected: task == i,
                            onSelected: busy
                                ? null
                                : (_) => setState(() => select(i)),
                          ),
                      ],
                    ),
                    TextField(
                      controller: input,
                      enabled: !busy,
                      autofocus: true,
                      minLines: 2,
                      maxLines: 4,
                      onChanged: (_) => setState(() => answer = ''),
                      decoration: InputDecoration(
                        labelText: tr(
                          'Текст для ChatGPT',
                          'Text sent to ChatGPT',
                          'Текст для ChatGPT',
                        ),
                      ),
                    ),
                    ExpansionTile(
                      title: Text(
                        '${model.text.isEmpty ? "Auto" : model.text}  ·  ${labels[task]}',
                      ),
                      children: [
                        TextField(
                          controller: instruction,
                          onChanged: (_) => setState(() => answer = ''),
                          enabled: !busy,
                          maxLines: 3,
                          decoration: InputDecoration(
                            labelText: tr(
                              'Инструкция',
                              'Instruction',
                              'Інструкція',
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                enabled: !busy,
                                controller: model,
                                decoration: const InputDecoration(
                                  labelText: 'Codex model ID · Auto',
                                ),
                              ),
                            ),
                            DropdownButton<String>(
                              value: effort,
                              items: [
                                for (final v in ['', 'low', 'medium', 'high'])
                                  DropdownMenuItem(
                                    value: v,
                                    child: Text(v.isEmpty ? 'Auto' : v),
                                  ),
                              ],
                              onChanged: busy
                                  ? null
                                  : (v) => setState(() => effort = v!),
                            ),
                            TextButton(
                              onPressed: busy ? null : () => save(),
                              child: Text(tr('Сохранить', 'Save', 'Зберегти')),
                            ),
                          ],
                        ),
                      ],
                    ),
                    CheckboxListTile(
                      value: allow,
                      onChanged: busy
                          ? null
                          : (v) => setState(() => allow = v!),
                      title: Text(
                        tr(
                          'Разрешаю использовать лимит ChatGPT',
                          'Allow use of my ChatGPT plan',
                          'Дозволяю використати ліміт ChatGPT',
                        ),
                      ),
                    ),
                    if (busy)
                      TextButton(
                        onPressed: () => job?.cancel(),
                        child: Text(tr('Отмена', 'Cancel', 'Скасувати')),
                      )
                    else
                      FilledButton(
                        onPressed:
                            allow &&
                                connected == true &&
                                input.text.trim().isNotEmpty
                            ? () => save(run: true)
                            : null,
                        child: Text(tr('Отправить', 'Send', 'Надіслати')),
                      ),
                    if (answer.isNotEmpty) ...[
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.copy),
                            onPressed: () =>
                                Clipboard.setData(ClipboardData(text: answer)),
                          ),
                          if (task == 7)
                            TextButton(
                              onPressed: () => widget.search(
                                answer.split('\n').first,
                                widget.scope,
                              ),
                              child: Text(
                                tr(
                                  'Искать локально',
                                  'Search locally',
                                  'Шукати локально',
                                ),
                              ),
                            ),
                        ],
                      ),
                      SelectableText(answer),
                    ],
                  ],
                ],
              ),
            ),
        ],
      ),
    ),
  );
}
