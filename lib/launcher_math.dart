import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import 'l10n.dart';

/// Only currency lookups need the network. The request is identical for every
/// pair and amount. No search text ever leaves the process.
class CalculatorService {
  CalculatorService({
    Directory? directory,
    http.Client? client,
    DateTime Function()? now,
  }) : _file = _cache(directory),
       _client = client,
       _now = now ?? DateTime.now;

  final File? _file;
  final http.Client? _client;
  final DateTime Function() _now;
  final _rates = <String, (double, String)>{};
  DateTime? _checked, _attempt;
  Future<void>? _request;
  bool _loaded = false;
  String? _date;

  /// Earliest reference date used in the last successful conversion.
  String? get ratesDate => _date;
  String? get ratesSource => _date == null ? null : 'Frankfurter';
  static File? _cache(Directory? directory) {
    final local = Platform.environment['LOCALAPPDATA'];
    if (directory == null) {
      if (local == null || local.isEmpty) return null;
      directory = Directory('$local/IslandBot');
    }
    return File.fromUri(directory.uri.resolve('launcher-rates-v1.json'));
  }

  bool needsRates(String query) => _currency(query) != null;

  String? evaluate(String query) {
    _date = null;
    if (query.isEmpty || query.length > 160) return null;
    final pair = _currency(query);
    if (pair != null) {
      final (amount, from, to) = pair;
      final a = _rates[from], b = _rates[to];
      if (a == null || b == null) return null;
      final result = amount * (b.$1 / a.$1);
      if (!result.isFinite) return null;
      _date = a.$2.compareTo(b.$2) < 0 ? a.$2 : b.$2;
      return '${_format(result, money: true)} $to';
    }
    final text = _normalize(query);
    final conversion = _unitsPattern.firstMatch(text);
    if (conversion != null) {
      final n = double.tryParse(conversion[1]!);
      final from = _units[conversion[2]], to = _units[conversion[3]];
      if (n == null || from == null || to == null || from.kind != to.kind)
        return null;
      final result = (n * from.factor + from.offset - to.offset) / to.factor;
      if (!result.isFinite) return null;
      return '${_format(result.abs() < 1e-10 && from.kind == "temp" ? 0 : result)} ${to.label}';
    }
    try {
      return _format(_Expression(text.replaceAll(_of, '*')).parse());
    } on FormatException {
      return null;
    }
  }

  Future<void> ensureRates() =>
      _request ??= _load().whenComplete(() => _request = null);

  bool _recent(DateTime? time, Duration ttl) {
    if (time == null) return false;
    final elapsed = _now().difference(time);
    return !elapsed.isNegative && elapsed < ttl;
  }

  Future<void> _load() async {
    final file = _file;
    if (!_loaded && file != null) {
      _loaded = true;
      try {
        if (await file.length() < 131072) {
          final data = jsonDecode(await file.readAsString());
          if (data case {'checked': String timestamp, 'rows': List rows}) {
            final checked = DateTime.tryParse(timestamp);
            if (checked != null && _accept(rows)) _checked = checked;
          }
        }
      } on Exception {
        // The optional cache may be missing, corrupt or on a read-only drive.
      }
    }
    if (_recent(_checked, const Duration(hours: 6)) ||
        _recent(_attempt, const Duration(minutes: 2)))
      return;
    _attempt = _now();
    final client = _client ?? http.Client();
    try {
      final response = await client
          .get(Uri.https('api.frankfurter.dev', '/v2/rates', {'base': 'USD'}))
          .timeout(const Duration(seconds: 5));
      if (response.statusCode != 200 || response.bodyBytes.length > 131072)
        return;
      final rows = jsonDecode(utf8.decode(response.bodyBytes));
      if (!_accept(rows)) return;
      _checked = _now().toUtc();
      if (file != null) {
        await file.parent.create(recursive: true);
        final temp = File('${file.path}.$pid.tmp');
        await temp.writeAsString(
          jsonEncode({'checked': _checked!.toIso8601String(), 'rows': rows}),
          flush: true,
        );
        await temp.rename(file.path);
      }
    } on Exception {
      // Keep the dated snapshot during an outage.
    } finally {
      if (_client == null) client.close();
    }
  }

  bool _accept(Object? rows) {
    if (rows is! List) return false;
    final next = <String, (double, String)>{};
    for (final row in rows) {
      if (row case {
        'base': 'USD',
        'quote': String code,
        'rate': num rate,
        'date': String date,
      }) {
        if (!_codes.contains(code) ||
            code == 'USD' ||
            !rate.isFinite ||
            rate <= 0 ||
            date.length != 10)
          continue;
        final day = DateTime.tryParse(date);
        if (day == null || day.toIso8601String().substring(0, 10) != date)
          continue;
        next[code] = (rate.toDouble(), date);
      }
    }
    if (!next.containsKey('EUR')) return false;
    next['USD'] = (
      1.0,
      next.values.map((r) => r.$2).reduce((a, b) => a.compareTo(b) > 0 ? a : b),
    );
    _rates
      ..clear()
      ..addAll(next);
    return true;
  }
}

String _normalize(String s) => s
    .trim()
    .toLowerCase()
    .replaceAll(',', '.')
    .replaceAll('−', '-')
    .replaceAll('×', '*')
    .replaceAll('÷', '/');

String _format(double n, {bool money = false}) {
  if (n == 0) n = 0;
  String result;
  if (money && (n == 0 || n.abs() >= 0.01) && n.abs() < 1e12) {
    result = n.toStringAsFixed(2);
  } else {
    final value = double.parse(n.toStringAsPrecision(12));
    result = value.toString().replaceFirst(RegExp(r'\.0$'), '');
  }
  return english ? result : result.replaceAll('.', ',');
}

final _of = RegExp(r'\s+(?:of|от|від)\s+');
const _number = r'[+-]?(?:\d+(?:\.\d+)?|\.\d+)';
const _separator = r'(?:\s*(?:->|→|=)\s*|\s+(?:to|in|в|у|до|на)\s+|\s+)';
const _symbol = r'[a-zа-яёїіє°²³/]+';
final _unitsPattern = RegExp(
  '^($_number)\\s*($_symbol)$_separator($_symbol)'
  r'$',
);
const _currencyName = r'[a-zа-яёїіє₽€£₴$¥]+';
final _currencyPattern = RegExp(
  '^($_number)\\s*($_currencyName)$_separator($_currencyName)'
  r'$',
);
final _prefix = RegExp(
  '^($_currencyName)\\s*($_number)$_separator($_currencyName)'
  r'$',
);
final _codes =
    ('AED AFN ALL AMD ANG AOA ARS AUD AWG AZN BAM BBD BDT BHD BIF BMD BND BOB BRL BSD BTN BWP BYN BZD CAD CDF CHF CLP CNH CNY COP CRC CUP CVE CZK DJF DKK DOP DZD EGP ERN ETB EUR FJD FKP GBP GEL GGP GHS GIP GMD GNF GTQ GYD HKD HNL HTG HUF IDR ILS IMP INR IQD IRR ISK JEP JMD JOD JPY KES KGS KHR KMF KPW KRW KWD KYD KZT LAK LBP LKR LRD LSL LYD MAD MDL MGA MKD MMK MNT MOP MRU MUR MVR MWK MXN MYR MZN NAD NGN NIO NOK NPR NZD OMR PAB PEN PGK PHP PKR PLN PYG QAR RON RSD RUB RWF SAR SBD SCR SDG SEK SGD SHP SLE SOS SRD SSP STN SVC SYP SZL THB TJS TMT TND TOP TRY TTD TWD TZS UAH UGX USD UYU UZS VES VND VUV WST XAF XCD XCG XDR XOF XPF YER ZAR ZMW ZWG')
        .split(' ')
        .toSet();
final _aliases = <String, String>{
  for (final entry in {
    'USD': r'$ dollar dollars дол доллар доллара долларов долар долара доларів',
    'EUR': '€ euro euros евро євро',
    'RUB': '₽ руб рублей рубль рубля рубли рублі рублів',
    'UAH': '₴ грн гривна гривны гривен гривня гривні гривень',
    'GBP': '£ pound pounds фунт фунтов фунтів',
    'JPY': '¥ yen',
    'PLN': 'злотых злотих',
    'KZT': 'тенге',
  }.entries)
    for (final name in entry.value.split(' ')) name: entry.key,
};

(double, String, String)? _currency(String query) {
  if (query.length < 3 || query.length > 160) return null;
  final text = _normalize(query);
  final suffix = _currencyPattern.firstMatch(text);
  final match = suffix ?? _prefix.firstMatch(text);
  if (match == null) return null;
  String code(String s) => _aliases[s] ?? s.toUpperCase();
  final from = code(match[suffix == null ? 1 : 2]!);
  final to = code(match[3]!);
  if (!_codes.contains(from) || !_codes.contains(to) || from == to) return null;
  return (double.parse(match[suffix == null ? 2 : 1]!), from, to);
}

class _Unit {
  _Unit(this.kind, this.label, this.factor, this.offset);
  final String kind, label;
  final double factor, offset;
}

final _units = _makeUnits();
Map<String, _Unit> _makeUnits() {
  final units = <String, _Unit>{};
  void add(String group, String names, double factor, [double offset = 0]) {
    final keys = names.split(' ');
    final unit = _Unit(group, keys.first, factor, offset);
    for (final k in keys) {
      units[k.toLowerCase()] = unit;
    }
  }

  add('length', 'mm мм', .001);
  add('length', 'cm см', .01);
  add('length', 'm м meter meters metre metres метр метри метров метрів', 1);
  add(
    'length',
    'km км kilometer kilometers kilometre kilometres километров кілометрів',
    1000,
  );
  add('length', 'in inch inches дюйм дюймов дюймів', .0254);
  add('length', 'ft foot feet фут футов футів', .3048);
  add('length', 'yd yard yards ярд', .9144);
  add('length', 'mi mile miles миль мили милі', 1609.344);
  add('mass', 'mg мг', .000001);
  add('mass', 'g г gram grams', .001);
  add('mass', 'kg кг kilogram kilograms', 1);
  add('mass', 't т tonne tonnes', 1000);
  add('mass', 'lb lbs pound pounds фунт фунтов фунтів', .45359237);
  add('mass', 'oz ounce ounces', .028349523125);
  add('volume', 'mL мл', .001);
  add('volume', 'L л liters litres', 1);
  add('volume', 'm³ м³', 1000);
  add('volume', 'gal gallon gallons', 3.785411784);
  add('area', 'm² м²', 1);
  add('area', 'km² км²', 1e6);
  add('area', 'ha га', 1e4);
  add('area', 'ft²', .09290304);
  add('area', 'acre acres', 4046.8564224);
  add('time', 'ms мс', .001);
  add('time', 's sec second seconds с сек секунд', 1);
  add('time', 'min minute minutes мин хв минут хвилин', 60);
  add('time', 'h hr hour hours ч год часов годин', 3600);
  add('time', 'd day days д дней днів', 86400);
  add('speed', 'm/s м/с', 1);
  add('speed', 'km/h kph kmh км/ч км/год', 1 / 3.6);
  add('speed', 'mph', .44704);
  add('data', 'B byte bytes байт', 1);
  add('data', 'bit bits бит біт', .125);
  add('data', 'KB кб', 1e3);
  add('data', 'MB мб', 1e6);
  add('data', 'GB гб', 1e9);
  add('data', 'TB тб', 1e12);
  add('data', 'KiB киб кіб', 1024);
  add('data', 'MiB миб міб', 1048576);
  add('data', 'GiB гиб гіб', 1073741824);
  add('temp', '°C c °с сelsius celsius', 1);
  add('temp', '°F f fahrenheit', 5 / 9, -32 * 5 / 9);
  add('temp', 'K kelvin', 1, -273.15);
  return units;
}

// Small expression grammar. No eval, shell, scripting engine or unbounded
// backtracking. Input length is capped before parsing.
class _Expression {
  _Expression(this.text);
  final String text;
  int cursor = 0;
  bool operation = false;
  static final _numeric = RegExp(r'(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?');

  double parse() {
    operation = take('=');
    final result = sum();
    if (!operation || cursor != text.length || !result.isFinite)
      throw const FormatException();
    return result;
  }

  bool take(String token) {
    while (cursor < text.length && text.codeUnitAt(cursor) <= 32) {
      cursor++;
    }
    if (!text.startsWith(token, cursor)) return false;
    cursor += token.length;
    return true;
  }

  double sum() {
    var value = product();
    while (true) {
      if (take('+')) {
        value += product();
      } else if (take('-')) {
        value -= product();
      } else {
        return value;
      }
      operation = true;
    }
  }

  double product() {
    var value = unary();
    while (true) {
      if (take('*')) {
        value *= unary();
      } else if (take('/')) {
        value /= unary();
      } else {
        return value;
      }
      operation = true;
    }
  }

  double unary() {
    if (take('-')) return -unary();
    if (take('+')) return unary();
    var value = primary();
    if (take('%')) {
      value /= 100;
      operation = true;
    }
    if (take('^')) {
      value = math.pow(value, unary()).toDouble();
      operation = true;
    }
    if (!value.isFinite) throw const FormatException();
    return value;
  }

  double primary() {
    if (take('pi') || take('π')) {
      operation = true;
      return math.pi;
    }
    final sqrt = take('sqrt') || take('√');
    final abs = !sqrt && take('abs');
    if (take('(')) {
      final n = sum();
      if (!take(')')) throw const FormatException();
      operation = true;
      return sqrt
          ? math.sqrt(n)
          : abs
          ? n.abs()
          : n;
    }
    if (sqrt || abs) throw const FormatException();
    final m = _numeric.matchAsPrefix(text, cursor);
    if (m == null) throw const FormatException();
    cursor = m.end;
    return double.parse(m[0]!);
  }
}
