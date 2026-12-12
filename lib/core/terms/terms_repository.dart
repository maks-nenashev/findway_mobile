// =============================================================================
// FILE: lib/core/terms/terms_repository.dart
// PURPOSE: Load and cache localized legal documents from JSON assets.
// =============================================================================

import 'dart:convert';

import 'package:flutter/services.dart';

import 'data/terms_document.dart';

class TermsRepository {
  TermsRepository._();

  static final TermsRepository instance = TermsRepository._();

  static const String _defaultLocale = 'en';

  static const Map<String, String> _assetPaths = {
    'uk': 'assets/terms/UA.json',
    'pl': 'assets/terms/PL.json',
    'en': 'assets/terms/EN.json',
    'es': 'assets/terms/MX.json',
    'pt': 'assets/terms/PT.json',
    'de': 'assets/terms/DE.json',
    'fr': 'assets/terms/FR.json',
    'it': 'assets/terms/IT.json',
    'cz': 'assets/terms/CS.json',
    'sk': 'assets/terms/SK.json',
    'be_nl': 'assets/terms/BE_NL.json',
    'be_fr': 'assets/terms/BE_FR.json',
    'be_de': 'assets/terms/BE_DE.json',
    'ca': 'assets/terms/CA.json',
    'us': 'assets/terms/US.json',
    'mx': 'assets/terms/MX.json',
  };

  final Map<String, TermsDocument> _cache = {};

  /// Loads a legal document for the requested [locale], falling back to 'en'
  /// when a specific translation is not bundled yet.
  Future<TermsDocument> load({
    String? country,
    required String locale,
  }) async {
    final normalizedLocale = locale.trim().toLowerCase();
    final resolvedLocale = _assetPaths.containsKey(normalizedLocale)
        ? normalizedLocale
        : _defaultLocale;

    final cachedDocument = _cache[resolvedLocale];
    if (cachedDocument != null) {
      return cachedDocument;
    }

    final assetPath = _assetPaths[resolvedLocale]!;
    final jsonString = await rootBundle.loadString(assetPath);
    final decoded = jsonDecode(jsonString);

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Legal document JSON must contain an object.',
      );
    }

    final document = TermsDocument.fromJson(decoded);

    if (document.locale.trim().toLowerCase() != resolvedLocale) {
      throw const FormatException(
        'Legal document locale does not match the resolved asset.',
      );
    }

    _cache[resolvedLocale] = document;

    return document;
  }

  void clearCache() {
    _cache.clear();
  }
}