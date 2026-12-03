import 'uk.dart';

/// One language for the OMS window and the activity isolate. Only UI labels
/// enter the catalog. User text and app names are never translated.
String _language = 'en';
String get uiLanguage => _language;
set uiLanguage(String value) {
  _language = switch (value) {
    'ru' || 'uk' => value,
    _ => 'en',
  };
}

bool get english => _language == 'en';
set english(bool value) => uiLanguage = value ? 'en' : 'ru';
bool get ukrainian => _language == 'uk';

String tr(String ru, String en, [String? uk]) => switch (_language) {
  'ru' => ru,
  'uk' => uk ?? ukrainianLabels[en] ?? en,
  _ => en,
};
