import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'google_api.dart';
import 'codex_thread.dart';
import 'island_storage.dart';
import 'notebook.dart';
import 'l10n.dart';
import 'preferences.dart';

const _vault = MethodChannel('island/vault');
File _file(String key) =>
    File('${Platform.environment['LOCALAPPDATA']}/IslandBot/google-$key.dpapi');
Future<Map?> _read(String key) async {
  final f = _file(key);
  if (!await f.exists()) return null;
  final bytes = await _vault.invokeMethod<Uint8List>(
    'unprotect',
    await f.readAsBytes(),
  );
  return jsonDecode(utf8.decode(bytes!)) as Map;
}

Future<void> _persist(Map? data) async {
  final f = _file('session');
  if (data == null) {
    if (await f.exists()) await f.delete();
    return;
  }
  final bytes = await _vault.invokeMethod<Uint8List>(
    'protect',
    utf8.encode(jsonEncode(data)),
  );
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsBytes(bytes!, flush: true);
  await tmp.rename(f.path);
}

Future<GoogleApi> _init() async {
  final client = (await _read('client'))?['installed'];
  if (client == null) throw GoogleError('config');
  return GoogleApi(client, _persist)..session = await _read('session');
}

Future<GoogleApi>? _api;
Future<GoogleApi> googleApi() => _api ??= _init();
GooglePart selectedGoogle = GooglePart.gmail;
final googleReminder = ValueNotifier<String>('');
Timer? _check, _hide;
String lastEvent = '';
void stopReminders() {
  _check?.cancel();
  _hide?.cancel();
  googleReminder.value = '';
  lastEvent = '';
}

Future<void> startReminders() async {
  stopReminders();
  if (!await _file('alerts').exists()) return;
  try {
    final api = await googleApi();
    if (!api.has(GooglePart.calendar)) return;
    Future<void> poll() async {
      try {
        final data = await api.list(GooglePart.calendar, '');
        if (_check?.isActive != true || !api.has(GooglePart.calendar)) return;
        for (final item in data) {
          final time = DateTime.tryParse(item['start']?['dateTime'] ?? '');
          if (time == null) continue;
          final delta = time.difference(DateTime.now()).inSeconds;
          if (delta > 0 && delta <= 300 && item['id'] != lastEvent) {
            lastEvent = item['id'];
            googleReminder.value = item['summary'] ?? 'Calendar';
            _hide?.cancel();
            _hide = Timer(
              const Duration(seconds: 20),
              () => googleReminder.value = '',
            );
            break;
          }
        }
      } catch (_) {}
    }

    _check = Timer.periodic(const Duration(minutes: 3), (_) => poll());
    await poll();
  } catch (_) {}
}

class GooglePanel extends StatefulWidget {
  const GooglePanel(this.colors, {super.key});
  final IslandColors colors;
  @override
  State<GooglePanel> createState() => _GooglePanelState();
}

class _GooglePanelState extends State<GooglePanel> {
  GoogleApi? api;
  GooglePart part = selectedGoogle;
  Set<GooglePart> parts = GooglePart.values.toSet();
  final query = TextEditingController(),
      draft = TextEditingController(),
      title = TextEditingController();
  bool busy = false, config = false, alerts = false;
  String message = '';
  List<Map> items = [];
  Map? thread;
  DateTime? when;
  String? eventId;
  IslandColors get c => widget.colors;
  @override
  void initState() {
    super.initState();
    run(() async {
      api = await googleApi();
      alerts = await _file('alerts').exists();
      if (api!.account.isNotEmpty) {
        parts = GooglePart.values.where(api!.has).toSet();
        await fetch();
      } else {
        config = true;
      }
    });
  }

  @override
  void dispose() {
    query.dispose();
    draft.dispose();
    title.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await action();
    } catch (e) {
      if (mounted)
        message = switch (e is GoogleError ? e.code : '') {
          'config' => tr(
            'Установите OAuth-клиент Google для OMS',
            'Install the OMS Google desktop client configuration',
            'Налаштуйте OAuth-клієнт Google',
          ),
          'scope' => tr(
            'Нужен доступ к сервису',
            'Grant access to this service',
            'Потрібен доступ до сервісу',
          ),
          'denied' ||
          'login' => tr('Повторите вход', 'Sign in again', 'Увійдіть повторно'),
          'revoke' => tr(
            'Локально отключено. Отзовите доступ в Google',
            'Disconnected locally. Revoke access in Google',
            'Відключено локально. Відкличте доступ у Google',
          ),
          _ => tr(
            'Не удалось завершить. Проверьте подключение',
            'Could not complete. Check your connection',
            'Не вдалося завершити. Перевірте з’єднання',
          ),
        };
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> fetch() async {
    thread = null;
    when = null;
    items = [];
    final data = await api!.list(part, query.text.trim());
    if (mounted) items = data;
  }

  void reset() {
    items = [];
    thread = null;
    when = null;
    draft.clear();
    query.clear();
  }

  Widget btn(String label, VoidCallback? action) => TextButton(
    onPressed: busy ? null : action,
    child: Text(label, style: TextStyle(color: c.accent)),
  );
  Future<void> previewEvent(String subject) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      firstDate: DateUtils.dateOnly(now),
      lastDate: DateTime(now.year + 4),
      initialDate: now,
    );
    if (!mounted || date == null) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))),
    );
    if (!mounted || t == null) return;
    when = DateTime(date.year, date.month, date.day, t.hour, t.minute);
    eventId = nonce().codeUnits.map((n) => n.toRadixString(16)).join();
    title.text = subject;
  }

  Future<void> create() async {
    final start = when!;
    await api!.request(
      GooglePart.calendar,
      '/calendar/v3/calendars/primary/events',
      {},
      event: {
        'id': eventId,
        'summary': title.text.trim(),
        'start': {'dateTime': start.toUtc().toIso8601String()},
        'end': {
          'dateTime': start
              .add(const Duration(minutes: 30))
              .toUtc()
              .toIso8601String(),
        },
      },
    );
    when = null;
    message = tr('Событие создано', 'Event created', 'Подію створено');
  }

  Future<void> link(Map file) async {
    final projects = await IslandStorage.instance.projects();
    if (!mounted) return;
    if (projects.isEmpty) {
      message = tr(
        'Сначала добавьте проект',
        'Add a project first',
        'Спочатку додайте проєкт',
      );
      return;
    }
    final path = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(tr('Проект', 'Project', 'Проєкт')),
        children: [
          for (final p in projects)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, p['path']),
              child: Text(p['path']!),
            ),
        ],
      ),
    );
    if (path == null) return;
    await IslandStorage.instance.linkDrive(
      path,
      file['name'],
      file['webViewLink'],
    );
    message = tr('Ссылка сохранена', 'Link saved', 'Посилання збережено');
  }

  Widget row(Map item) {
    final mail = part == GooglePart.gmail;
    final msg = mail ? item['messages'].last : null;
    final name = mail
        ? mailHeader(msg, 'Subject')
        : item['name'] ?? item['summary'] ?? '—';
    final date =
        item['start']?['dateTime'] ??
        item['start']?['date'] ??
        item['modifiedTime'] ??
        '';
    final url = notebookWebUri(item['webViewLink'] ?? item['htmlLink'] ?? '');
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(
        name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: c.text),
      ),
      subtitle: Text(
        mail
            ? mailHeader(msg, 'From')
            : (DateTime.tryParse(date)?.toLocal().toString().split('.').first ??
                  date),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: c.muted),
      ),
      trailing: part == GooglePart.drive && url != null
          ? IconButton(
              icon: Icon(Icons.add_link, color: c.accent),
              onPressed: busy ? null : () => run(() => link(item)),
            )
          : null,
      onTap: busy
          ? null
          : () => run(() async {
              if (mail) {
                draft.clear();
                thread = await api!.request(
                  part,
                  '/gmail/v1/users/me/threads/${item['id']}',
                  {'format': 'full', 'fields': 'messages(payload,snippet)'},
                );
              } else if (url != null) {
                await openCodexWebLink(url);
              }
            }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = api;
    final messages = thread?['messages'] as List?;
    final search = tr('Поиск', 'Search', 'Пошук');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                a?.account.isNotEmpty == true ? a!.account : 'Google',
                style: TextStyle(color: c.text, fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              icon: Icon(
                config ? Icons.arrow_back : Icons.manage_accounts,
                color: c.accent,
              ),
              onPressed: busy || a == null || a.account.isEmpty
                  ? null
                  : () => setState(() => config = !config),
            ),
          ],
        ),
        if (busy) LinearProgressIndicator(color: c.accent),
        if (message.isNotEmpty)
          Text(message, style: TextStyle(color: c.accent)),
        if (a != null && config) ...[
          for (final p in GooglePart.values)
            CheckboxListTile(
              dense: true,
              value: parts.contains(p),
              title: Text(p.title),
              subtitle: Text(
                p == GooglePart.gmail
                    ? tr('Только чтение', 'Read only', 'Лише читання')
                    : p == GooglePart.drive
                    ? tr('Метаданные', 'Metadata', 'Метадані')
                    : tr(
                        'Свои события · чтение и запись',
                        'Own calendars · read and write',
                        'Власні події · читання й запис',
                      ),
              ),
              onChanged: busy
                  ? null
                  : (v) => setState(() {
                      if (v == true) {
                        parts.add(p);
                      } else {
                        parts.remove(p);
                      }
                    }),
            ),
          btn(
            tr(
              'Войти через Google',
              'Sign in with Google',
              'Увійти через Google',
            ),
            parts.isEmpty
                ? null
                : () => run(() async {
                    await a.login({...parts}, openCodexWebLink);
                    reset();
                    stopReminders();
                    if (await _file('alerts').exists())
                      await _file('alerts').delete();
                    alerts = false;
                    if (!mounted) return;
                    part = GooglePart.values.firstWhere(
                      a.has,
                      orElse: () => part,
                    );
                    config = false;
                    await fetch();
                  }),
          ),
          if (a.account.isNotEmpty)
            btn(
              tr('Отключить Google', 'Disconnect Google', 'Відключити Google'),
              () => run(() async {
                reset();
                stopReminders();
                if (await _file('alerts').exists())
                  await _file('alerts').delete();
                alerts = false;
                await a.disconnect();
              }),
            ),
        ] else if (a != null && a.account.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            children: [
              for (final p in GooglePart.values)
                ChoiceChip(
                  selected: part == p,
                  label: Text(p.title),
                  selectedColor: c.accent.withValues(alpha: .2),
                  onSelected: busy
                      ? null
                      : (_) => run(() async {
                          reset();
                          part = p;
                          selectedGoogle = p;
                          await fetch();
                        }),
                ),
            ],
          ),
          if (when != null) ...[
            TextField(controller: title, onChanged: (_) => setState(() {})),
            Text(
              '${when.toString().substring(0, 16)} · ${when!.timeZoneName} UTC${when!.timeZoneOffset} · 30 min',
            ),
            btn(
              tr('Создать событие', 'Create event', 'Створити подію'),
              when!.isAfter(DateTime.now()) && title.text.trim().isNotEmpty
                  ? () => run(create)
                  : null,
            ),
            btn(
              tr('Отмена', 'Cancel', 'Скасувати'),
              () => setState(() => when = null),
            ),
          ] else if (messages != null && messages.isNotEmpty) ...[
            btn(
              tr('К письмам', 'Back to mail', 'До листів'),
              () => setState(() => thread = null),
            ),
            SelectableText(mailHeader(messages.last, 'Subject')),
            for (final m in messages) ...[
              const Divider(),
              Text(mailHeader(m, 'From'), style: TextStyle(color: c.accent)),
              SelectableText(
                plainMail(m['payload']).trim().isEmpty
                    ? m['snippet'] ?? ''
                    : plainMail(m['payload']),
              ),
            ],
            TextField(
              controller: draft,
              minLines: 2,
              maxLines: 6,
              decoration: InputDecoration(
                labelText: tr(
                  'Локальный черновик',
                  'Local draft',
                  'Локальна чернетка',
                ),
              ),
            ),
            btn(
              tr('Сохранить в заметки', 'Save to notes', 'Зберегти в нотатки'),
              () => run(() async {
                if (draft.text.trim().isNotEmpty) {
                  await const NotebookStore().addVoice(
                    'Re: ${mailHeader(messages.last, 'Subject')}\n${draft.text}',
                  );
                  draft.clear();
                  message = tr('Сохранено', 'Saved', 'Збережено');
                }
              }),
            ),
            if (a.has(GooglePart.calendar))
              btn(
                tr('В календарь', 'Add to calendar', 'До календаря'),
                () => run(
                  () => previewEvent(mailHeader(messages.last, 'Subject')),
                ),
              ),
          ] else ...[
            TextField(
              controller: query,
              enabled: !busy,
              onSubmitted: (_) => run(fetch),
              decoration: InputDecoration(
                hintText: part == GooglePart.gmail
                    ? tr(
                        'Непрочитанные · поиск',
                        'Unread · search',
                        'Непрочитані · пошук',
                      )
                    : search,
                suffixIcon: IconButton(
                  icon: const Icon(Icons.search),
                  onPressed: () => run(fetch),
                ),
              ),
            ),
            if (part == GooglePart.calendar && a.has(part))
              SwitchListTile(
                value: alerts,
                dense: true,
                title: Text(
                  tr(
                    'Напоминания в островке',
                    'Island reminders',
                    'Нагадування в острівці',
                  ),
                ),
                onChanged: busy
                    ? null
                    : (v) => run(() async {
                        if (v) {
                          await _file('alerts').writeAsString('1');
                          unawaited(startReminders());
                        } else {
                          stopReminders();
                          await _file('alerts').delete();
                        }
                        alerts = v;
                      }),
              ),
            if (items.isEmpty && !busy && message.isEmpty)
              Text(tr('Нет результатов', 'No results', 'Немає результатів')),
            for (final i in items) row(i),
          ],
        ],
      ],
    );
  }
}
