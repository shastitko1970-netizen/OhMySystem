import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:island_bot/l10n.dart';
import 'package:island_bot/launcher_math.dart';

void main() {
  setUp(() => uiLanguage = 'en');
  tearDown(() => uiLanguage = 'en');
  test(
    'rate lookup tolerates damaged cache and a malformed response',
    () async {
      final dir = await Directory.systemTemp.createTemp('oms-rates-recovery');
      addTearDown(() => dir.delete(recursive: true));
      final file = File.fromUri(dir.uri.resolve('launcher-rates-v1.json'));
      await file.writeAsString('null');
      final c = CalculatorService(
        directory: dir,
        client: MockClient((_) async => http.Response('[{"bad":true}]', 200)),
      );
      await c.ensureRates();
      expect(c.evaluate('5 GBP to EUR'), isNull);
      expect(c.ratesDate, isNull);
      expect(c.evaluate('1+1'), '2');
    },
  );

  test(
    'arithmetic has precedence, powers, decimals, percentages and functions',
    () {
      final c = CalculatorService();
      expect(c.evaluate('2 + 3 × (4 - 1)'), '11');
      expect(c.evaluate('2^3^2'), '512');
      expect(c.evaluate('-2^2'), '-4');
      expect(c.evaluate('2^-2'), '0.25');
      expect(c.evaluate('= 42'), '42');
      expect(c.evaluate('0,1 + 0.2'), '0.3');
      expect(c.evaluate('sqrt(81) + abs(-5)'), '14');
      expect(c.evaluate('20% of 150'), '30');
      expect(c.evaluate('1e-3 * 500'), '0.5');
      expect(c.evaluate('10 ÷ 2'), '5');
    },
  );
  test(
    'invalid, incomplete or unsafe inputs fall through to standard search',
    () {
      final c = CalculatorService();
      for (final q in [
        '',
        '42',
        '25',
        '1/0',
        '2+',
        'sqrt(-1)',
        'xyz',
        '2 + (3',
        '9^99999',
        '5 m to kg',
        '1 2',
        'app.exe',
        '1+' * 5000,
      ]) {
        expect(c.evaluate(q), isNull, reason: q);
        expect(c.needsRates(q), isFalse, reason: q);
      }
    },
  );
  test(
    'unit dimensions, SI and binary data, distances, temperatures and speed',
    () {
      final c = CalculatorService();
      for (final pair in {
        '1 mi to m': '1609.344 m',
        '1 in to cm': '2.54 cm',
        '1.5kg in g': '1500 g',
        '2h  min': '120 min',
        '1 L → ml': '1000 mL',
        '0°C to °F': '32 °F',
        '32°F -> C': '0 °C',
        '-40 F to c': '-40 °C',
        '0K to C': '-273.15 °C',
        '1 GB to MB': '1000 MB',
        '1 GiB to MiB': '1024 MiB',
        '36 km/h to m/s': '10 m/s',
        '1 m² to ft²': '10.7639104167 ft²',
      }.entries) {
        expect(c.evaluate(pair.key), pair.value, reason: pair.key);
      }
    },
  );
  test(
    'queries accept Russian and Ukrainian alongside English in every locale',
    () {
      final c = CalculatorService();
      uiLanguage = 'uk';
      expect(c.evaluate('1,5 км у м'), '1500 m');
      expect(c.evaluate('30 хв в годин'), '0,5 h');
      expect(c.evaluate('20% від 25'), '5');
      uiLanguage = 'ru';
      expect(c.evaluate('25 см в м'), '0,25 m');
      expect(c.evaluate('5% от 120'), '6');
      expect(c.evaluate('1.5 km to m'), '1500 m');
    },
  );
  test(
    'currency is opt-in per complete expression and does not send query data',
    () async {
      final dir = await Directory.systemTemp.createTemp('oms-rates');
      addTearDown(() => dir.delete(recursive: true));
      var now = DateTime.utc(2026, 12, 3, 14);
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        expect(
          request.url.toString(),
          'https://api.frankfurter.dev/v2/rates?base=USD',
        );
        expect(request.body, isEmpty);
        if (calls > 1) return http.Response('unavailable', 503);
        return http.Response(
          jsonEncode([
            {'date': '2026-12-02', 'base': 'USD', 'quote': 'EUR', 'rate': .8},
            {'date': '2026-12-03', 'base': 'USD', 'quote': 'UAH', 'rate': 40},
            {'date': '2026-12-03', 'base': 'USD', 'quote': 'RUB', 'rate': 80},
            {'date': 'invalid', 'base': 'USD', 'quote': 'JPY', 'rate': -5},
          ]),
          200,
        );
      });
      CalculatorService create() =>
          CalculatorService(directory: dir, client: client, now: () => now);
      final c = create();
      expect(c.needsRates('100 USD в грн'), isTrue);
      expect(c.needsRates('100 USD'), isFalse);
      expect(c.needsRates('write USD to EUR'), isFalse);
      expect(c.needsRates('100 zzx to usd'), isFalse);
      expect(c.evaluate('100 USD в грн'), isNull);
      expect(calls, 0);
      await Future.wait([c.ensureRates(), c.ensureRates()]);
      await c.ensureRates();
      expect(calls, 1);
      expect(c.evaluate('100 USD в грн'), '4000.00 UAH');
      expect(c.evaluate('50 € to usd'), '62.50 USD');
      expect(c.evaluate(r'$20 to eur'), '16.00 EUR');
      expect(c.evaluate('10 EUR to UAH'), '500.00 UAH');
      expect(c.ratesDate, '2026-12-02');
      expect(c.ratesSource, 'Frankfurter');
      expect(c.evaluate('4 USD to jpy'), isNull);
      expect(c.ratesDate, isNull);
      final cached = create();
      await cached.ensureRates();
      expect(calls, 1);
      now = now.add(const Duration(hours: 7));
      await cached.ensureRates();
      await cached.ensureRates();
      expect(calls, 2);
      uiLanguage = 'ru';
      expect(cached.evaluate('2 доллара в рубли'), '160,00 RUB');
      expect(cached.ratesDate, '2026-12-03');
    },
  );
}
