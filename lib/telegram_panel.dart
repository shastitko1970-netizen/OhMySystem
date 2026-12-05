import 'optical.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'telegram.dart';
import 'preferences.dart';
import 'l10n.dart';
import 'codex_thread.dart';

class TelegramPanel extends StatefulWidget {
  const TelegramPanel(
    this.colors,
    this.close, {
    super.key,
    this.initial = 0,
    this.message,
    this.remote,
    this.connect,
  });
  final IslandColors colors;
  final VoidCallback close;
  final int initial;
  final int? message;
  final Future<Map> Function(List)? remote;
  final VoidCallback? connect;
  @override
  State<TelegramPanel> createState() => _TelegramPanelState();
}

class _TelegramPanelState extends State<TelegramPanel> {
  final search = TextEditingController(),
      input = TextEditingController(),
      api = TextEditingController(),
      secret = TextEditingController(),
      pass = TextEditingController();
  final drafts = <int, String>{};
  late int id = widget.initial;
  late int? replyTo = widget.message;
  Timer? timer;
  Map data = {};
  bool busy = false,
      failed = false,
      confirm = false,
      logout = false,
      watched = false,
      polling = false;
  int generation = 0;
  String? submitted;
  IslandColors get c => widget.colors;
  List get chats => data['chats'] ?? [];
  List get rows => data['rows'] ?? [];
  Map? get chat => chats.where((e) => e['id'] == id).firstOrNull;
  Map? get target =>
      rows.where((e) => e['id'] == replyTo).firstOrNull ??
      (replyTo == null ? rows.firstOrNull : null);
  Future<void> refresh([String op = 'poll', List extra = const []]) async {
    if (op == 'poll' && (busy || polling)) return;
    if (op == 'poll') {
      polling = true;
    } else {
      busy = true;
      failed = false;
    }
    if (op == 'reply') submitted = input.text;
    final n = ++generation;
    if (mounted && busy) setState(() {});
    try {
      final result = await (widget.remote ?? telegram.handle)([
        op,
        id,
        if (op == 'poll') data['revision'] ?? -1,
        ...extra,
      ]);
      if (!mounted || n != generation || result['same'] == true) return;
      final delivered =
          result['delivery'] == 'sent' &&
          (op == 'reply' || data['delivery'] == 'pending');
      setState(() {
        data = result;
        failed = false;
        if (delivered && input.text == submitted) {
          input.clear();
          drafts.remove(id);
          replyTo = null;
        }
        if (op == 'reply' || delivered) confirm = false;
      });
    } catch (_) {
      if (mounted && n == generation)
        setState(() {
          failed = true;
          confirm = false;
        });
    } finally {
      if (op == 'poll')
        polling = false;
      else if (mounted && n == generation)
        setState(() => busy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    refresh(id == 0 ? 'poll' : 'open');
    timer = Timer.periodic(const Duration(milliseconds: 950), (_) => refresh());
  }

  @override
  void dispose() {
    timer?.cancel();
    for (final t in [search, input, api, secret, pass]) {
      t.dispose();
    }
    super.dispose();
  }

  void choose(int value) {
    if (busy) return;
    drafts[id] = input.text;
    id = value;
    input.text = drafts[id] ?? '';
    replyTo = null;
    confirm = false;
    data = {...data, 'rows': [], 'delivery': '', 'revision': -1};
    refresh(id == 0 ? 'poll' : 'open');
    setState(() {});
  }

  void back() {
    if (confirm) {
      setState(() => confirm = false);
    } else if (id != 0) {
      choose(0);
    } else {
      widget.close();
    }
  }

  Widget label(String s, {bool dim = false, int? lines = 1}) => Text(
    s,
    maxLines: lines,
    overflow: lines == null ? null : TextOverflow.ellipsis,
    style: TextStyle(
      color: dim ? c.muted : c.text,
      fontSize: dim ? 12 : 14,
      fontWeight: dim ? FontWeight.w400 : FontWeight.w600,
    ),
  );
  Widget icon(
    IconData i,
    String tip,
    VoidCallback? fn, {
    bool active = false,
  }) => IconButton(
    tooltip: tip,
    onPressed: busy ? null : fn,
    icon: Icon(i, size: 19, color: active ? c.accent : c.muted),
  );
  Widget field(
    TextEditingController t,
    String hint, {
    bool hidden = false,
    bool compose = false,
  }) => TextField(
    controller: t,
    obscureText: hidden,
    autocorrect: false,
    enableSuggestions: false,
    minLines: 1,
    maxLines: compose ? 3 : 1,
    maxLength: compose ? 4096 : null,
    onChanged: (_) => setState(() {}),
    style: TextStyle(color: c.text, fontSize: 14),
    decoration: InputDecoration(
      counterText: '',
      hintText: hint,
      hintStyle: TextStyle(color: c.muted),
      filled: true,
      fillColor: c.text.withValues(alpha: .06),
      isDense: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
    ),
  );
  Future<void> auth(Future<void> Function() job) async {
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      await job();
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget setup() {
    if (widget.remote != null)
      return Center(
        child: FilledButton(
          onPressed: widget.connect,
          child: Text(
            tr(
              'Подключить Telegram',
              'Connect Telegram',
              'Підключити Telegram',
            ),
          ),
        ),
      );
    return ListenableBuilder(
      listenable: telegram,
      builder: (_, _) => ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (telegram.error.isNotEmpty) ...[
            label(
              tr(
                'Не удалось подключиться. Проверьте параметры и сеть.',
                'Connection failed. Check settings and network.',
                'Не вдалося підключитися. Перевірте параметри й мережу.',
              ),
              lines: null,
            ),
            TextButton(
              onPressed: () => auth(telegram.authorize),
              child: Text(tr('Повторить', 'Retry', 'Повторити')),
            ),
          ],
          if (telegram.wire != null &&
              !telegram.ready &&
              !busy &&
              telegram.state.startsWith('Wait'))
            TextButton(
              onPressed: () => auth(() async {
                await telegram.call('close');
              }),
              child: Text(
                tr(
                  'Изменить API ID и Hash',
                  'Change API ID and Hash',
                  'Змінити API ID та Hash',
                ),
              ),
            ),
          if (telegram.state == 'setup') ...[
            label(
              tr(
                'Подключение через TDLib',
                'Connect with TDLib',
                'Підключення через TDLib',
              ),
            ),
            const SizedBox(height: 8),
            label(
              tr(
                'Создайте Desktop-приложение. Ключи сохранятся на этом ПК с защитой Windows.',
                'Register a desktop app. Windows protects your keys locally.',
                'Створіть Desktop-застосунок. Windows захистить ключі на цьому ПК.',
              ),
              dim: true,
              lines: null,
            ),
            TextButton(
              onPressed: () =>
                  openCodexWebLink(Uri.https('my.telegram.org', '/apps')),
              child: const Text('my.telegram.org ↗'),
            ),
            field(api, 'API ID'),
            const SizedBox(height: 10),
            field(secret, 'API Hash', hidden: true),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: busy
                  ? null
                  : () => auth(() async {
                      await telegram.configure(
                        int.parse(api.text.trim()),
                        secret.text.trim(),
                      );
                      if (mounted) secret.clear();
                    }),
              child: Text(
                tr('Получить QR-код', 'Get QR code', 'Отримати QR-код'),
              ),
            ),
          ] else if (telegram.qr.isNotEmpty) ...[
            label(
              tr(
                'Telegram → Настройки → Устройства → Подключить устройство',
                'Telegram → Settings → Devices → Link desktop device',
                'Telegram → Налаштування → Пристрої → Підключити пристрій',
              ),
              lines: null,
            ),
            const SizedBox(height: 14),
            Center(
              child: QrImageView(
                data: telegram.qr,
                size: 220,
                backgroundColor: Colors.white,
                padding: const EdgeInsets.all(16),
              ),
            ),
          ] else if (telegram.state == 'WaitPassword') ...[
            field(
              pass,
              tr(
                'Облачный пароль Telegram',
                'Telegram two-step password',
                'Хмарний пароль Telegram',
              ),
              hidden: true,
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () => auth(() async {
                      final p = pass.text;
                      pass.clear();
                      await telegram.call('checkAuthenticationPassword', {
                        'password': p,
                      });
                    }),
              child: Text(tr('Войти', 'Sign in', 'Увійти')),
            ),
          ] else if (telegram.error.isEmpty)
            Center(child: label(telegram.state)),
        ],
      ),
    );
  }

  Widget inbox() {
    final q = search.text.toLowerCase().trim();
    final list = chats
        .where(
          (e) =>
              (!watched || e['watch'] == true) &&
              e['name'].toString().toLowerCase().contains(q),
        )
        .toList();
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: field(
                search,
                tr('Найти чат', 'Find a chat', 'Знайти чат'),
              ),
            ),
            icon(
              Icons.notifications_active_outlined,
              tr('Только выбранные', 'Watched chats', 'Лише вибрані'),
              () => setState(() => watched = !watched),
              active: watched,
            ),
            icon(
              data['preview'] == true ? Icons.visibility : Icons.visibility_off,
              tr(
                'Текст уведомлений',
                'Notification previews',
                'Текст сповіщень',
              ),
              () => refresh('preview'),
              active: data['preview'] == true,
            ),
            icon(
              data['muted'] == true ? Icons.notifications_off : Icons.snooze,
              tr('Тишина на час', 'Mute for one hour', 'Тиша на годину'),
              () => refresh('mute'),
              active: data['muted'] == true,
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: label(
              data['muted'] == true
                  ? tr(
                      'Уведомления приостановлены',
                      'Notifications paused',
                      'Сповіщення призупинено',
                    )
                  : tr(
                      'Включите колокольчик для уведомлений',
                      'Turn on the bell for chats you want to follow',
                      'Увімкніть дзвіночок для сповіщень',
                    ),
              dim: true,
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: list.length + 1,
            itemBuilder: (_, i) {
              if (i == list.length)
                return TextButton(
                  onPressed: busy ? null : () => refresh('more'),
                  child: Text(
                    tr('Загрузить ещё', 'Load more chats', 'Завантажити ще'),
                  ),
                );
              final e = list[i];
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 5),
                dense: true,
                onTap: () => choose(e['id']),
                leading: CircleAvatar(
                  radius: 17,
                  backgroundColor: c.accent.withValues(alpha: .15),
                  child: Text(
                    e['name'].toString().characters.take(1).toString(),
                    style: TextStyle(color: c.accent),
                  ),
                ),
                title: label(e['name']),
                subtitle: e['last'] == '' ? null : label(e['last'], dim: true),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (e['count'] > 0)
                      Text('${e["count"]}', style: TextStyle(color: c.accent)),
                    icon(
                      e['watch']
                          ? Icons.notifications_active
                          : Icons.notifications_none,
                      'Telegram · ${e["name"]}',
                      () async {
                        final fn = widget.remote ?? telegram.handle;
                        try {
                          await fn(['watch', e['id']]);
                          await refresh();
                        } catch (_) {
                          if (mounted) setState(() => failed = true);
                        }
                      },
                      active: e['watch'],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget conversation() {
    final pending = data['delivery'] == 'pending';
    final selected = target;
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            reverse: true,
            key: ValueKey(id),
            itemCount: rows.length + 1,
            itemBuilder: (_, i) {
              if (i == rows.length)
                return TextButton(
                  onPressed: busy ? null : () => refresh('older'),
                  child: Text(tr('Ранее', 'Earlier messages', 'Раніше')),
                );
              final m = rows[i];
              final out = m['out'] == true;
              final time = DateTime.fromMillisecondsSinceEpoch(m['time'] * 1000)
                  .toLocal()
                  .toString()
                  .substring(5, 16);
              return Align(
                alignment: out ? Alignment.centerRight : Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: .88,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.fromLTRB(12, 7, 6, 9),
                    decoration: BoxDecoration(
                      color: (out ? c.accent : c.text).withValues(
                        alpha: out ? .14 : .055,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: replyTo == m['id']
                          ? Border.all(color: c.accent)
                          : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: label('${m["who"]}   $time', dim: true),
                            ),
                            if (chat?['channel'] != true)
                              icon(
                                Icons.reply_rounded,
                                tr('Ответить', 'Reply', 'Відповісти'),
                                () => setState(() {
                                  replyTo = m['id'];
                                  confirm = false;
                                }),
                              ),
                          ],
                        ),
                        SelectableText(
                          m['text'],
                          style: TextStyle(
                            color: c.text,
                            fontSize: 14,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (data['delivery'] != '')
          label(switch (data['delivery']) {
            'sent' => tr('Отправлено', 'Sent', 'Надіслано'),
            'pending' => tr('Отправляется…', 'Sending…', 'Надсилання…'),
            'failed' => tr('Не отправлено', 'Send failed', 'Не надіслано'),
            _ => tr(
              'Проверьте отправку в Telegram',
              'Check delivery in Telegram',
              'Перевірте надсилання в Telegram',
            ),
          }, dim: true),
        if (chat?['channel'] != true) ...[
          if (selected != null) label('↩ ${selected["text"]}', dim: true),
          if (confirm) ...[
            label(
              tr('Отправить в', 'Send to', 'Надіслати в') +
                  ' · ${chat?["name"]}',
              lines: 2,
            ),
            label(input.text, lines: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => setState(() => confirm = false),
                  child: Text(tr('Отмена', 'Cancel', 'Скасувати')),
                ),
                FilledButton(
                  onPressed:
                      busy || pending || selected == null || !data['online']
                      ? null
                      : () => refresh('reply', [
                          selected['id'],
                          input.text,
                          '$id-${DateTime.now().microsecondsSinceEpoch}',
                        ]),
                  child: Text(tr('Отправить', 'Send', 'Надіслати')),
                ),
              ],
            ),
          ] else
            Row(
              children: [
                Expanded(
                  child: field(
                    input,
                    tr('Ответ…', 'Reply…', 'Відповідь…'),
                    compose: true,
                  ),
                ),
                icon(
                  Icons.send_rounded,
                  tr('Проверить ответ', 'Review reply', 'Перевірити відповідь'),
                  input.text.trim().isEmpty ||
                          selected == null ||
                          pending ||
                          !data['online']
                      ? null
                      : () => setState(() {
                          replyTo = selected['id'];
                          confirm = true;
                        }),
                  active: input.text.trim().isNotEmpty,
                ),
              ],
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => OpticalSurface(c,
    borderRadius: BorderRadius.circular(19),
    clipBehavior: Clip.antiAlias,
    child: CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): back},
      child: Focus(
        autofocus: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
          child: Column(
            children: [
              Row(
                children: [
                  icon(Icons.arrow_back, 'Esc', back),
                  Icon(Icons.send_rounded, color: c.accent, size: 18),
                  const SizedBox(width: 10),
                  Expanded(child: label(chat?['name'] ?? 'Telegram')),
                  if (data['ready'] == true) ...[
                    if (data['online'] != true)
                      label(tr('Нет сети', 'Offline', 'Офлайн'), dim: true),
                    if (id != 0)
                      icon(
                        Icons.done_all,
                        tr(
                          'Отметить прочитанным',
                          'Mark read',
                          'Позначити прочитаним',
                        ),
                        () => refresh('read'),
                      ),
                    if (id == 0 && widget.remote == null)
                      icon(
                        Icons.logout,
                        tr('Выйти', 'Sign out', 'Вийти'),
                        () => setState(() => logout = !logout),
                      ),
                  ],
                ],
              ),
              if (logout && data['ready'] == true)
                TextButton(
                  onPressed: () => auth(() async {
                    await telegram.call('logOut');
                    logout = false;
                  }),
                  child: Text(
                    tr(
                      'Отключить Telegram на этом ПК',
                      'Disconnect Telegram on this PC',
                      'Відключити Telegram на цьому ПК',
                    ),
                  ),
                ),
              if (busy) LinearProgressIndicator(color: c.accent, minHeight: 2),
              if (failed)
                label(
                  tr(
                    'Ошибка. Проверьте данные и сеть',
                    'Check input and connection',
                    'Перевірте дані та мережу',
                  ),
                  dim: true,
                ),
              Expanded(
                child: data['ready'] != true
                    ? setup()
                    : id == 0
                    ? inbox()
                    : conversation(),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
