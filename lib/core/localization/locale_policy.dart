// =============================================================================
// FINDWAY — CANONICAL LOCALE POLICY
// =============================================================================
//
// Pure locale normalization, independent of Flutter widgets,
// SharedPreferences, network clients and dependency injection.
//
class LocalePolicy {
  const LocalePolicy._();

  static const String fallbackLocale = 'en';

  static const Map<String, String> legacyAliases = {
    'cz': 'cs',
  };

  static const Set<String> supportedLocales = {
    'en',
    'uk',
    'pl',
    'nl',
    'de',
    'fr',
    'it',
    'es',
    'pt',
    'cs',
    'sk',
    'ro',
    'be_nl',
    'be_fr',
    'be_de',
    'ca',
    'us',
    'mx'
  };

  static String normalize(
    String locale, {
    bool allowRegionalFallback = false,
  }) {
    final raw = locale.trim().toLowerCase();

    final normalized = legacyAliases[raw] ?? raw;

    // Preserve FindWay-specific backend codes before splitting.
    // Examples: be_fr, be_nl, be_de, ca, us, mx.
    if (supportedLocales.contains(normalized)) {
      return normalized;
    }

    // Preserve existing language-only API compatibility.
    if (allowRegionalFallback) {
      final base = raw.split(RegExp('[-_]')).first;
      final normalizedBase = legacyAliases[base] ?? base;

      if (supportedLocales.contains(normalizedBase)) {
        return normalizedBase;
      }
    }

    return fallbackLocale;
  }
}
