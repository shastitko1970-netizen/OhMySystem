import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/google_api.dart';
import '../lib/island_storage.dart';

void main() {
  test('PKCE S256 RFC 7636', () {
    expect(
      challenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
      'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
    );
    expect(nonce(), isNot(nonce()));
  });
  test(
    'missing scopes fail before network and unrelated permissions stay off',
    () async {
      final api = GoogleApi({}, (_) async {})
        ..session = {'scope': GooglePart.drive.scope};
      expect(api.has(GooglePart.drive), true);
      expect(api.has(GooglePart.calendar), false);
      await expectLater(
        api.list(GooglePart.gmail, ''),
        throwsA(isA<GoogleError>()),
      );
    },
  );
  test('mail preview skips attachments and HTML', () {
    final body = {'data': base64Url.encode(utf8.encode('Привіт'))};
    expect(
      plainMail({
        'parts': [
          {'mimeType': 'text/html', 'body': body},
          {'mimeType': 'text/plain', 'body': body},
          {'filename': 'private.txt', 'mimeType': 'text/plain', 'body': body},
        ],
      }),
      'Привіт',
    );
    expect(
      mailHeader({
        'payload': {
          'headers': [
            {'name': 'subject', 'value': 'Test'},
          ],
        },
      }, 'Subject'),
      'Test',
    );
    expect(driveLiteral("it's"), r"it\'s");
  });
  test(
    'project stores only the selected Drive link and retains notes',
    () async {
      final d = await Directory.systemTemp.createTemp('oms-link');
      addTearDown(() => d.delete(recursive: true));
      final db = IslandStorage(local: d);
      await db.saveProjects([
        {'path': d.path, 'notes': 'keep'},
      ]);
      await db.linkDrive(
        d.path,
        'sheet',
        'https://docs.google.com/spreadsheets/d/demo',
      );
      await expectLater(
        db.linkDrive(d.path, 'bad', 'https://docs.google.com.example/'),
        throwsFormatException,
      );
      final card = (await db.projects()).single;
      expect(card['notes'], 'keep');
      expect(card['driveName'], 'sheet');
    },
  );
}
