import 'dart:convert';
import 'dart:io';

import 'l10n.dart';

/// Best-effort, read-only Phone Link cache. Last seen is not presence.
typedef LinkedPhone = ({String name, DateTime? seen});

List<LinkedPhone> linkedPhones(Object? root) {
  final rows = <LinkedPhone>[];
  void visit(Object? node, int depth) {
    if (depth > 4 || rows.length >= 16) return;
    if (node is List) {
      for (final item in node) {
        visit(item, depth + 1);
      }
    } else if (node is Map) {
      if (node.containsKey('IsLinked')) {
        if (node['IsLinked'] != true) return;
        final entry = node['Metadata'];
        if (entry is! Map) return;
        final data = entry['Metadata'];
        if (data is! Map || data['IsEnabled'] == false) return;
        final os = data['OsName']?.toString().toLowerCase();
        if (!const {'android', 'ios', 'iphoneos', 'iphone'}.contains(os))
          return;
        final name = data['DisplayName'];
        final stamp = entry['LastSeenTime'];
        final time = stamp is String
            ? DateTime.tryParse(stamp)?.toLocal()
            : null;
        final title = name is String
            ? name.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), ' ').trim()
            : '';
        rows.add((
          name: title.isEmpty || title.length > 100
              ? data['OsName'].toString()
              : title,
          seen: time != null && time.year > 2000 ? time : null,
        ));
        return;
      }
      for (final child in node.values) {
        visit(child, depth + 1);
      }
    }
  }

  if (root is Map) visit(root['DeviceMetadatas'], 0);
  rows.sort(
    (a, b) => (b.seen?.millisecondsSinceEpoch ?? 0).compareTo(
      a.seen?.millisecondsSinceEpoch ?? 0,
    ),
  );
  return rows;
}

Future<List<LinkedPhone>> readLinkedPhones() async {
  final dir = Platform.environment['LOCALAPPDATA'];
  if (dir == null || !Platform.isWindows) return [];
  try {
    final file = File(
      '$dir/Packages/Microsoft.YourPhone_8wekyb3d8bbwe/LocalCache/DeviceMetadataStorage.json',
    );
    if (await file.length() > 1024 * 1024) return [];
    return linkedPhones(jsonDecode(await file.readAsString()));
  } on Exception {
    return [];
  }
}

String lastContact(DateTime? seen) {
  if (seen == null) return tr('Привязан', 'Linked', 'Пов’язано');
  String n(int x) => x.toString().padLeft(2, '0');
  return '${tr("Был на связи", "Last seen", "Був на зв’язку")} ${n(seen.day)}.${n(seen.month)} ${n(seen.hour)}:${n(seen.minute)}';
}
