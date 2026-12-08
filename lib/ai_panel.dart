import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ai_actions.dart';
import 'l10n.dart';
import 'oms_theme.dart';
import 'preferences.dart';

class ActionPanel extends StatefulWidget {
  const ActionPanel({
    super.key,
    required this.dir,
    this.transcript,
    this.builder,
    this.client,
    this.colors = const IslandColors(),
    required this.source,
    required this.scope,
    required this.saved,
    required this.close,
    required this.search,
  });
  final Future<String?> Function()? transcript;
  final OmsAi? client;
  final ValueChanged<String>? builder;
  final IslandColors colors;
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
    instruction.text =
        p['instruction'] != null && p['instruction'] != prompts[i]
        ? p['instruction']
        : uiLanguage == 'en'
        ? prompts[i]
        : [
            tr('Ответь на вопрос', 'Ask', 'Дай відповідь на запитання'),
            tr('Кратко изложи суть', 'Summarize', 'Стисло виклади суть'),
            tr('Переведи на английский', 'Translate', 'Переклади англійською'),
            tr(
              'Исправь ошибки и пунктуацию, сохрани смысл',
              'Proofread',
              'Виправ помилки та пунктуацію, збережи зміст',
            ),
            tr(
              'Объясни простыми словами',
              'Explain',
              'Поясни простими словами',
            ),
            tr('Выдели список задач', 'Tasks', 'Склади список завдань'),
            tr(
              'Сформулируй задачу для Codex с критериями готовности',
              'Improve prompt',
              'Сформулюй завдання для Codex з критеріями готовності',
            ),
            tr(
              'Верни только одну короткую поисковую фразу на языке оригинала без кавычек',
              'Search',
              'Поверни лише одну коротку пошукову фразу мовою оригіналу без лапок',
            ),
          ][i];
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
        await refresh();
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
        job = widget.client ?? OmsAi();
        final result = await job!.run(
          '${instruction.text}\n\n<text>\n${input.text}\n</text>',
          model: model.text.trim(),
          effort: effort,
        );
        if (mounted && !job!.stopped) {
          setState(() => answer = result);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && scroll.hasClients) scroll.jumpTo(0);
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
  Widget build(BuildContext context) =>
      widget.saved ? savedView() : studio(context);
  Widget savedView() => CallbackShortcuts(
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
                Text(connected == true ? 'ChatGPT  ✓    ' : 'ChatGPT    '),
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
                  ],
                ],
              ),
            ),
        ],
      ),
    ),
  );
  IslandColors get c => widget.colors;
  bool settings = false, loading = false;
  Map<String, List<String>> catalog = {};
  Future<void> refresh({bool login = false}) async {
    if (loading) return;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final cli = widget.client ?? OmsAi();
      if (login) await cli.login();
      final ok = await cli.connected();
      if (!mounted) return;
      setState(() => connected = ok);
      if (ok) {
        final next = await cli.models();
        if (mounted) setState(() => catalog = next);
      }
    } catch (_) {
      if (mounted)
        setState(
          () => error = tr(
            'Проверьте ChatGPT в настройках OMS → Сервисы',
            'Check ChatGPT under OMS Settings → Services',
            'Перевірте ChatGPT у налаштуваннях OMS → Сервіси',
          ),
        );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  static const icons = [
    Icons.chat_bubble_outline,
    Icons.short_text,
    Icons.translate,
    Icons.spellcheck,
    Icons.lightbulb_outline,
    Icons.checklist,
    Icons.auto_awesome_outlined,
    Icons.manage_search,
  ];
  String get auto => tr('Авто', 'Auto', 'Авто');
  String display(String id) => OmsAi.efforts.contains(id)
      ? (switch (id) {
          'low' => tr('Низкий', 'Low', 'Низький'),
          'medium' => tr('Средний', 'Medium', 'Середній'),
          'high' => tr('Высокий', 'High', 'Високий'),
          'xhigh' => tr('Очень высокий', 'Extra high', 'Дуже високий'),
          _ => id.toUpperCase(),
        })
      : id.isEmpty
      ? auto
      : id
            .replaceFirst('gpt-', 'GPT-')
            .replaceAll('-', ' ')
            .replaceFirst('GPT ', 'GPT-');
  void back() {
    if (settings) {
      setState(() {
        settings = false;
        error = '';
      });
    } else {
      widget.close();
    }
  }

  Widget field(TextEditingController ctl, String hint, {bool expand = false}) =>
      TextField(
        controller: ctl,
        autofocus: expand,
        enabled: !busy,
        expands: expand,
        minLines: expand ? null : 2,
        maxLines: expand ? null : 4,
        textAlignVertical: TextAlignVertical.top,
        onChanged: (_) => setState(() {
          error = '';
          answer = '';
        }),
        cursorColor: c.accent,
        style: TextStyle(color: c.text, fontSize: 15, height: 1.45),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: c.muted),
          filled: true,
          fillColor: OmsTheme(c).field,
          contentPadding: const EdgeInsets.all(14),
          border: OutlineInputBorder(
            borderRadius: OmsTheme.controlRadius,
            borderSide: BorderSide(color: OmsTheme(c).line),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: OmsTheme.controlRadius,
            borderSide: BorderSide(color: c.accent),
          ),
        ),
      );
  Widget picker(
    String title,
    String value,
    List<String> values,
    ValueChanged<String> change,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: TextStyle(fontSize: 12, color: c.muted)),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: c.text.withValues(alpha: .07),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            isExpanded: true,
            dropdownColor: c.panel,
            style: TextStyle(
              fontFamily: 'Segoe UI',
              color: c.text,
              fontSize: 14,
            ),
            value: value,
            items: [
              for (final id in {'', ...values, value})
                DropdownMenuItem(
                  value: id,
                  child: Text(display(id), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => change(v!)),
          ),
        ),
      ),
    ],
  );
  Widget studio(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 580;
    final ui = OmsTheme(c);
    final line = ui.line;
    final send =
        ready &&
        connected == true &&
        allow &&
        input.text.trim().isNotEmpty &&
        !busy;
    final status = connected == null
        ? tr('Проверка…', 'Checking…', 'Перевірка…')
        : connected == true
        ? tr('Подключён', 'Connected', 'Підключено')
        : tr('Войти', 'Sign in', 'Увійти');
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): back,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
          if (send && !settings) save(run: true);
        },
      },
      child: Material(
        color: c.background,
        textStyle: TextStyle(
          color: c.text,
          fontFamily: 'Segoe UI',
          fontSize: 14,
        ),
        child: ColoredBox(
          color: c.background,
          child: Column(
            children: [
              SizedBox(
                height: 58,
                child: Row(
                  children: [
                    const SizedBox(width: 6),
                    IconButton(
                      onPressed: back,
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: c.muted,
                        size: 20,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        settings
                            ? tr(
                                'Настройки действия',
                                'Action settings',
                                'Налаштування дії',
                              )
                            : 'AI Actions',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: busy
                          ? null
                          : () => setState(() => settings = true),
                      icon: Icon(
                        Icons.circle,
                        size: 7,
                        color: connected == true ? c.accent : c.muted,
                      ),
                      label: Text(
                        narrow ? 'ChatGPT' : 'ChatGPT  ·  $status',
                        style: TextStyle(color: c.text, fontSize: 13),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Настройки', 'Settings', 'Налаштування'),
                      onPressed: busy
                          ? null
                          : () => setState(() => settings = !settings),
                      icon: Icon(
                        Icons.tune_rounded,
                        color: settings ? c.accent : c.muted,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                ),
              ),
              Divider(height: 1, color: line),
              if (busy || !ready)
                LinearProgressIndicator(minHeight: 2, color: c.accent),
              Expanded(
                child: Row(
                  children: [
                    SizedBox(
                      width: narrow ? 58 : 188,
                      child: ListView(
                        padding: const EdgeInsets.all(8),
                        children: [
                          if (widget.builder != null)
                            Tooltip(
                              message:
                                  tr(
                                    'Мои команды',
                                    'My commands',
                                    'Мої команди',
                                  ) +
                                  '  Ctrl+B',
                              child: InkWell(
                                onTap: busy
                                    ? null
                                    : () => widget.builder!(
                                        answer.isEmpty ? input.text : answer,
                                      ),
                                borderRadius: BorderRadius.circular(10),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                    horizontal: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.add_rounded,
                                        size: 18,
                                        color: c.accent,
                                      ),
                                      if (!narrow) ...[
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            tr(
                                              'Мои команды',
                                              'My commands',
                                              'Мої команди',
                                            ),
                                            style: TextStyle(color: c.accent),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          for (int i = 0; i < 8; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Tooltip(
                                message: labels[i],
                                child: Material(
                                  color: task == i
                                      ? ui.selected
                                      : Colors.transparent,
                                  borderRadius: OmsTheme.controlRadius,
                                  child: InkWell(
                                    borderRadius: OmsTheme.controlRadius,
                                    overlayColor: ui.overlay(c.text),
                                    onTap: busy || !ready
                                        ? null
                                        : () => setState(() => select(i)),
                                    child: SizedBox(
                                      height: 37,
                                      child: Row(
                                        children: [
                                          const SizedBox(width: 11),
                                          Icon(
                                            icons[i],
                                            size: 18,
                                            color: i == task
                                                ? c.accent
                                                : c.muted,
                                          ),
                                          if (!narrow) ...[
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                labels[i],
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: task == i
                                                      ? c.text
                                                      : c.muted,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    VerticalDivider(width: 1, color: line),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: settings
                            ? ListView(
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'ChatGPT',
                                          style: TextStyle(
                                            color: c.text,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      if (connected == false)
                                        TextButton(
                                          onPressed: loading
                                              ? null
                                              : () => refresh(login: true),
                                          child: const Text('Continue with ChatGPT'),
                                        ),
                                      IconButton(
                                        onPressed: loading
                                            ? null
                                            : () => refresh(),
                                        icon: Icon(
                                          Icons.refresh,
                                          color: c.muted,
                                          size: 18,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    loading
                                        ? tr(
                                            'Загрузка…',
                                            'Loading…',
                                            'Завантаження…',
                                          )
                                        : connected == true
                                        ? tr(
                                            'Используется подписка ChatGPT',
                                            'Using your ChatGPT plan',
                                            'Використовується підписка ChatGPT',
                                          )
                                        : tr(
                                            'Подключите подписку ChatGPT к OMS',
                                            'Connect your ChatGPT plan to OMS',
                                            'Підключіть підписку ChatGPT до OMS',
                                          ),
                                    style: TextStyle(
                                      color: c.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Row(
                                    children: [
                                      Expanded(
                                        flex: 3,
                                        child: picker(
                                          tr('Модель', 'Model', 'Модель'),
                                          model.text,
                                          catalog.keys.toList(),
                                          (v) {
                                            model.text = v;
                                            effort = '';
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        flex: 2,
                                        child: picker(
                                          tr(
                                            'Рассуждение',
                                            'Reasoning',
                                            'Міркування',
                                          ),
                                          effort,
                                          catalog[model.text] ??
                                              ['low', 'medium', 'high'],
                                          (v) => effort = v,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (!loading && catalog.isEmpty)
                                    Text(
                                      tr(
                                        'Каталог недоступен. Повторите обновление.',
                                        'Catalog unavailable. Refresh to retry.',
                                        'Каталог недоступний. Оновіть ще раз.',
                                      ),
                                    ),
                                  const SizedBox(height: 16),
                                  Text(
                                    labels[task],
                                    style: TextStyle(color: c.muted),
                                  ),
                                  const SizedBox(height: 6),
                                  field(
                                    instruction,
                                    tr(
                                      'Инструкция',
                                      'Instruction',
                                      'Інструкція',
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          labels[task],
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 16,
                                          ),
                                        ),
                                      ),
                                      if (widget.transcript != null)
                                        IconButton(
                                          tooltip: tr(
                                            'Последняя диктовка',
                                            'Last dictation',
                                            'Остання диктовка',
                                          ),
                                          icon: Icon(
                                            Icons.mic_none_rounded,
                                            color: c.muted,
                                            size: 19,
                                          ),
                                          onPressed: busy
                                              ? null
                                              : () async {
                                                  final raw = await widget
                                                      .transcript!();
                                                  if (!mounted) return;
                                                  if (raw == null ||
                                                      raw.isEmpty) {
                                                    setState(
                                                      () => error = tr(
                                                        'Нет диктовки',
                                                        'No dictation yet',
                                                        'Немає диктування',
                                                      ),
                                                    );
                                                    return;
                                                  }
                                                  setState(() {
                                                    final selection =
                                                        input.selection;
                                                    final change =
                                                        selection.isValid &&
                                                            !selection
                                                                .isCollapsed
                                                        ? voiceEdit(
                                                            raw,
                                                            selection
                                                                .textInside(
                                                                  input.text,
                                                                ),
                                                          )
                                                        : null;
                                                    if (change != null) {
                                                      answer = input.text
                                                          .replaceRange(
                                                            selection.start,
                                                            selection.end,
                                                            change,
                                                          );
                                                    } else {
                                                      select(3);
                                                      input.text = raw;
                                                    }
                                                    allow = false;
                                                  });
                                                },
                                        ),
                                      Flexible(
                                        child: TextButton(
                                          onPressed: busy
                                              ? null
                                              : () => setState(
                                                  () => settings = true,
                                                ),
                                          child: Text(
                                            display(model.text),
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(color: c.accent),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Expanded(
                                    child: answer.isEmpty
                                        ? field(
                                            input,
                                            tr(
                                              'Введите текст или задайте вопрос…',
                                              'Enter text or ask a question…',
                                              'Введіть текст або поставте запитання…',
                                            ),
                                            expand: true,
                                          )
                                        : SingleChildScrollView(
                                            controller: scroll,
                                            child: SelectableText(
                                              answer,
                                              style: TextStyle(
                                                color: c.text,
                                                height: 1.5,
                                              ),
                                            ),
                                          ),
                                  ),
                                  if (answer.isNotEmpty)
                                    Wrap(
                                      children: [
                                        TextButton(
                                          onPressed: () =>
                                              setState(() => answer = ''),
                                          child: Text(
                                            tr(
                                              'Исходник',
                                              'Original',
                                              'Оригінал',
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          onPressed: () => Clipboard.setData(
                                            ClipboardData(text: answer),
                                          ),
                                          icon: const Icon(
                                            Icons.copy,
                                            size: 17,
                                          ),
                                        ),
                                        if (task == 7)
                                          TextButton(
                                            onPressed: () => widget.search(
                                              answer.split('\n').first,
                                              widget.scope,
                                            ),
                                            child: Text(
                                              tr('Искать', 'Search', 'Шукати'),
                                            ),
                                          ),
                                      ],
                                    ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              if (error.isNotEmpty)
                Text(error, style: TextStyle(color: c.accent)),
              Divider(height: 1, color: line),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    if (!settings) ...[
                      Checkbox(
                        activeColor: c.accent,
                        value: allow,
                        onChanged: busy
                            ? null
                            : (v) => setState(() => allow = v!),
                      ),
                      Expanded(
                        child: InkWell(
                          onTap: busy
                              ? null
                              : () => setState(() => allow = !allow),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Text(
                              tr(
                                'Отправить в ChatGPT за счёт подписки',
                                'Use my ChatGPT plan to send',
                                'Надіслати в ChatGPT коштом підписки',
                              ),
                              style: TextStyle(fontSize: 12, color: c.muted),
                            ),
                          ),
                        ),
                      ),
                    ] else
                      Expanded(
                        child: Text(
                          labels[task],
                          style: TextStyle(color: c.muted),
                        ),
                      ),
                    if (!settings && !busy && !narrow)
                      Text(
                        'Ctrl + Enter   ',
                        style: TextStyle(color: c.muted, fontSize: 12),
                      ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: c.accent,
                        foregroundColor: ui.onAccent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      onPressed: busy
                          ? () => job?.cancel()
                          : settings
                          ? (ready ? () => save() : null)
                          : connected == false
                          ? () => setState(() => settings = true)
                          : send
                          ? () => save(run: true)
                          : null,
                      child: Text(
                        busy
                            ? tr('Отмена', 'Cancel', 'Скасувати')
                            : settings
                            ? tr('Сохранить', 'Save', 'Зберегти')
                            : connected == false
                            ? status
                            : tr('Отправить', 'Send', 'Надіслати'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
