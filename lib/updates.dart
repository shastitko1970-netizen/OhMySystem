import 'l10n.dart' as l10n;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'codex_thread.dart' show openCodexWebLink;

const islandVersion = '0.7.0-alpha.4';
const _repository = 'shastitko1970-netizen/OhMySystem';
const _releases = 'https://github.com/$_repository/releases';
const _maxSetup = 128 * 1024 * 1024;
final _version = RegExp(
  r'^(0|[1-9]\d{0,4})\.(0|[1-9]\d{0,4})\.(0|[1-9]\d{0,4})(?:-(alpha|beta|rc)\.([1-9]\d{0,6}))?$',
);
final _digest = RegExp(r'^sha256:([a-f0-9]{64})$');

int _compare(RegExpMatch a, RegExpMatch b) {
  for (var i = 1; i <= 3; i++) {
    final c = int.parse(a[i]!).compareTo(int.parse(b[i]!));
    if (c != 0) return c;
  }
  const stages = ['alpha', 'beta', 'rc', null];
  final stage = stages.indexOf(a[4]).compareTo(stages.indexOf(b[4]));
  return stage != 0
      ? stage
      : int.parse(a[5] ?? '0').compareTo(int.parse(b[5] ?? '0'));
}

class IslandRelease {
  const IslandRelease._(this.version, this.preview, this.hash, this.size);
  final String version;
  final bool preview;
  final String? hash;
  final int size;
  String get filename => 'OhMySystem-$version-windows-x64-setup.exe';
  Uri get page => Uri.parse('$_releases/tag/v$version');
  Uri get download => Uri.parse('$_releases/download/v$version/$filename');

  /// A newer release without a trusted installer links to its GitHub page.
  /// Neither the file name nor its URL is taken from the response.
  static IslandRelease? newest(Object? releases, {required bool previews}) {
    if (releases is! List) throw const FormatException();
    IslandRelease? best;
    var highest = _version.firstMatch(islandVersion)!;
    for (final r in releases) {
      if (r is! Map || r['draft'] != false || r['prerelease'] is! bool)
        continue;
      final tag = r['tag_name'];
      if (tag is! String || !tag.startsWith('v')) continue;
      final version = tag.substring(1);
      final parsed = _version.firstMatch(version);
      if (parsed == null || parsed.end != version.length) continue;
      final preview = r['prerelease'] == true || parsed[4] != null;
      if ((preview && !previews) || _compare(parsed, highest) <= 0) continue;
      highest = parsed;
      best = IslandRelease._(version, preview, null, 0);
      final assets = r['assets'];
      if (assets is! List) continue;
      for (final a in assets) {
        if (a is! Map ||
            a['name'] != best!.filename ||
            a['state'] != 'uploaded' ||
            a['browser_download_url'] != best.download.toString())
          continue;
        final size = a['size'], digest = a['digest'];
        if (size is! int || size < 2 || size > _maxSetup || digest is! String)
          continue;
        final hash = _digest.firstMatch(digest)?.group(1);
        if (hash == null) continue;
        best = IslandRelease._(version, preview, hash, size);
        break;
      }
    }
    return best;
  }
}

enum UpdateFailure { network, integrity, rateLimit, launch }

class IslandUpdater {
  IslandUpdater(this.client);
  final http.Client client;
  static final feed = Uri.https(
    'api.github.com',
    '/repos/$_repository/releases',
    {'per_page': '100'},
  );
  Future<http.StreamedResponse> _get(Uri url, {bool asset = false}) async {
    for (var count = 0; count < 5; count++) {
      final request = http.Request('GET', url)..followRedirects = false;
      request.headers['User-Agent'] = 'OhMySystem/$islandVersion';
      if (!asset) request.headers['Accept'] = 'application/vnd.github+json';
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 18));
      if (response.statusCode == 200) return response;
      await response.stream.listen(null).cancel();
      if (response.statusCode == 403 || response.statusCode == 429)
        throw UpdateFailure.rateLimit;
      final location = response.headers['location'];
      if (!asset ||
          location == null ||
          ![301, 302, 303, 307, 308].contains(response.statusCode))
        throw UpdateFailure.network;
      final next = Uri.parse(location);
      if (next.scheme != 'https' ||
          next.port != 443 ||
          next.userInfo.isNotEmpty ||
          !const {
            'release-assets.githubusercontent.com',
            'objects.githubusercontent.com',
          }.contains(next.host)) {
        throw UpdateFailure.integrity;
      }
      url = next;
    }
    throw UpdateFailure.network;
  }

  Future<IslandRelease?> check({required bool previews}) async {
    final response = await _get(feed);
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 15),
    )) {
      if (bytes.length + chunk.length > 4 * 1024 * 1024)
        throw const FormatException();
      bytes.add(chunk);
    }
    return IslandRelease.newest(
      jsonDecode(utf8.decode(bytes.takeBytes())),
      previews: previews,
    );
  }

  Future<File> download(
    IslandRelease release, {
    Directory? temp,
    void Function(double)? progress,
  }) async {
    if (release.hash == null) throw UpdateFailure.integrity;
    final dir = await (temp ?? Directory.systemTemp).createTemp('IslandBot-');
    final file = File.fromUri(dir.uri.resolve(release.filename));
    try {
      final response = await _get(release.download, asset: true);
      var count = 0;
      final sink = await file.open(mode: FileMode.writeOnly);
      try {
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 20),
        )) {
          count += chunk.length;
          if (count > release.size) throw UpdateFailure.integrity;
          await sink.writeFrom(chunk);
          progress?.call(count / release.size);
        }
      } finally {
        await sink.close();
      }
      if (count != release.size ||
          (await sha256.bind(file.openRead()).single).toString() !=
              release.hash)
        throw UpdateFailure.integrity;
      if (Platform.isWindows) {
        // Retain Windows' normal Internet Zone checks when the shell opens setup.
        await File(file.path + ':Zone.Identifier')
            .writeAsString('[ZoneTransfer]\r\nZoneId=3\r\n');
      }
      return file;
    } catch (_) {
      await discard(file);
      rethrow;
    }
  }

  static Future<void> discard(File file) async {
    try {
      if (await file.exists()) await file.delete();
      await file.parent.delete();
    } on FileSystemException {
      // The installer may already be running. Never delete recursively.
    }
  }
}

typedef _Wide = ffi.Pointer<ffi.Uint16>;
void _openSetup(File file) {
  if (!Platform.isWindows) throw UpdateFailure.launch;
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
  final shell = ffi.DynamicLibrary.open('shell32.dll')
      .lookupFunction<
        ffi.IntPtr Function(ffi.IntPtr, _Wide, _Wide, _Wide, _Wide, ffi.Int32),
        int Function(int, _Wide, _Wide, _Wide, _Wide, int)
      >('ShellExecuteW');
  final units = [...file.path.codeUnits, 0];
  final address = allocate(units.length * 2);
  if (address == ffi.nullptr) throw UpdateFailure.launch;
  try {
    final name = address.cast<ffi.Uint16>();
    name.asTypedList(units.length).setAll(0, units);
    if (shell(0, ffi.nullptr, name, ffi.nullptr, ffi.nullptr, 1) <= 32)
      throw UpdateFailure.launch;
  } finally {
    free(address);
  }
}

class UpdatesPanel extends StatefulWidget {
  const UpdatesPanel({super.key, required this.english, this.client});
  final bool english;
  final http.Client? client;
  @override
  State<UpdatesPanel> createState() => _UpdatesState();
}

class _UpdatesState extends State<UpdatesPanel> {
  String tr(String ru, String en) => widget.english
      ? en
      : l10n.ukrainian
      ? l10n.tr(ru, en)
      : ru;
  bool previews = false, busy = false, checked = false, launched = false;
  double? progress;
  IslandRelease? offer;
  UpdateFailure? failure;
  late final updater = IslandUpdater(widget.client ?? http.Client());
  @override
  void dispose() {
    if (widget.client == null) updater.client.close();
    super.dispose();
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      failure = null;
      launched = false;
    });
    try {
      await task();
    } catch (e) {
      failure = e is UpdateFailure ? e : UpdateFailure.network;
    } finally {
      if (mounted)
        setState(() {
          busy = false;
          progress = null;
        });
    }
  }

  Future<void> check() => run(() async {
    checked = false;
    offer = null;
    offer = await updater.check(previews: previews);
    checked = true;
  });
  Future<void> install(IslandRelease release) => run(() async {
    progress = 0;
    final file = await updater.download(
      release,
      progress: (v) {
        if (mounted && ((v - progress!).abs() >= .01 || v == 1))
          setState(() => progress = v);
      },
    );
    try {
      if (!mounted) return;
      _openSetup(file);
      launched = true;
    } finally {
      if (!launched) await IslandUpdater.discard(file);
    }
  });
  @override
  Widget build(BuildContext context) {
    final release = offer;
    final colors = Theme.of(context).colorScheme;
    final error = switch (failure) {
      UpdateFailure.rateLimit => tr(
        'GitHub ограничил частоту запросов. Попробуйте позже.',
        'GitHub rate limit reached. Try again later.',
      ),
      UpdateFailure.integrity => tr(
        'Проверка файла не пройдена. Установка отменена.',
        'Verification failed. Installation cancelled.',
      ),
      UpdateFailure.launch => tr(
        'Не удалось запустить установщик. Откройте выпуск на GitHub.',
        'Setup could not start. Open the release on GitHub.',
      ),
      UpdateFailure.network => tr(
        'Не удалось получить обновление. Проверьте сеть и повторите попытку.',
        'Could not retrieve the update. Check the connection and retry.',
      ),
      null => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Oh My System  $islandVersion  ·  Windows x64',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(
            tr('Включать предварительные версии', 'Include preview releases'),
          ),
          value: previews,
          onChanged: busy
              ? null
              : (v) => setState(() {
                  previews = v;
                  offer = null;
                  checked = false;
                  failure = null;
                  launched = false;
                }),
        ),
        Text(
          tr(
            'Проверка обращается к GitHub только по нажатию. По умолчанию показаны стабильные версии.',
            'Checks GitHub only on request. Stable releases are shown by default.',
          ),
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
        ),
        const SizedBox(height: 14),
        if (busy) ...[
          LinearProgressIndicator(value: progress),
          const SizedBox(height: 8),
          Text(
            progress == null
                ? tr('Проверяем GitHub…', 'Checking GitHub…')
                : tr(
                        'Загрузка и проверка SHA-256',
                        'Downloading and verifying SHA-256',
                      ) +
                      ' · ' +
                      (progress! * 100).floor().toString() +
                      '%',
          ),
        ] else ...[
          if (error != null) Text(error, style: TextStyle(color: colors.error)),
          if (checked && release == null)
            Text(tr('Новых версий не найдено.', 'No newer releases found.')),
          if (release != null) ...[
            Text(
              tr('Доступна версия ', 'Version ') +
                  release.version +
                  (release.preview
                      ? tr(' · предварительная', ' · preview')
                      : ''),
              style: TextStyle(
                color: colors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              launched
                  ? tr(
                      'Установщик открыт. Следуйте инструкциям Windows.',
                      'Setup opened. Follow the Windows prompts.',
                    )
                  : release.hash == null
                  ? tr(
                      'Для этого выпуска нет проверяемого установщика. Откройте GitHub для ручной загрузки.',
                      'No verifiable installer is available for this release. Open GitHub for a manual download.',
                    )
                  : tr(
                      'Сохраните заметки и файлы. После сверки SHA-256 запустится мастер установки. Версия из ZIP останется в своей папке.',
                      'Save notes and files first. Setup starts after SHA-256 verification. ZIP installations stay in their original folder.',
                    ),
              style: const TextStyle(fontSize: 13),
            ),
            if (release.hash != null && !launched)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: FilledButton(
                  onPressed: () => install(release),
                  child: Text(
                    tr('Скачать и установить', 'Download and install') +
                        ' · ' +
                        (release.size / 1048576).toStringAsFixed(1) +
                        ' MB',
                  ),
                ),
              ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              OutlinedButton(
                onPressed: check,
                child: Text(tr('Проверить обновления', 'Check for updates')),
              ),
              TextButton(
                onPressed: () => run(
                  () => openCodexWebLink(release?.page ?? Uri.parse(_releases)),
                ),
                child: Text(tr('Выпуски на GitHub', 'GitHub releases')),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
