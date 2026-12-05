import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/phone_status.dart';

void main() {
  test(
    'Phone Link selects the most recent linked phone and excludes the PC',
    () {
      Map row(String os, String name, int day, {bool linked = true}) => {
        'IsLinked': linked,
        'Metadata': {
          'LastSeenTime': '2026-12-0${day}T01:02:03Z',
          'Metadata': {'DisplayName': name, 'OsName': os},
        },
      };
      final items = linkedPhones({
        'DeviceMetadatas': {
          'group': [
            row('Windows', 'PC', 5),
            row('Android', 'Old', 1),
            row('Android', 'Removed', 4, linked: false),
            row('iOS', 'Latest', 2),
          ],
        },
      });
      expect(items.map((e) => e.name), ['Latest', 'Old']);
      expect(items.first.seen!.toUtc(), DateTime.utc(2026, 12, 2, 1, 2, 3));
      expect(
        linkedPhones({
          'DeviceMetadatas': [null, {}, 123],
        }),
        isEmpty,
      );
    },
  );
}
