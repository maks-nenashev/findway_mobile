import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

// --- CORE NETWORK IMPORTS ---
import 'core/network/auth_interceptor.dart';

// --- FEATURE IMPORTS ---

// Search
import 'features/search/domain/repositories/search_repository.dart';
import 'features/search/data/repositories/search_repository_impl.dart';
import 'features/search/data/datasources/search_remote_data_source.dart';
import 'features/search/presentation/bloc/search_bloc.dart';

// Comments
import 'features/comments/data/datasources/comment_remote_data_source.dart';
import 'features/comments/domain/repositories/comment_repository.dart';
import 'features/comments/presentation/bloc/comments_bloc.dart';

// Chat
import 'features/chat/data/repositories/chat_repository.dart';
import 'features/chat/presentation/bloc/chat_bloc.dart';
import 'features/chat/presentation/bloc/notification_bloc.dart';

// Profile
import 'features/profile/data/repositories/profile_repository.dart';
import 'features/profile/presentation/bloc/profile_bloc.dart';

// Auth
import 'package:findway_mobile/features/auth/data/repositories/auth_repository.dart';
import 'package:findway_mobile/features/auth/presentation/bloc/auth_bloc.dart';

final sl = GetIt.instance;

Future<void> init() async {
  // =========================================================
  // 1. CORE DEPENDENCIES
  // =========================================================

  final sharedPreferences = await SharedPreferences.getInstance();

  sl.registerLazySingleton<SharedPreferences>(
    () => sharedPreferences,
  );

  final localeRepository = LocaleRepository(sl<SharedPreferences>());
  await localeRepository.ensureInitialized();

  sl.registerLazySingleton<LocaleRepository>(
    () => localeRepository,
  );

  // =========================================================
  // 2. NETWORK (TOKEN-BASED API)
  // =========================================================

  sl.registerLazySingleton<Dio>(() {
    final dio = Dio(
      BaseOptions(
        baseUrl: getBaseUrl(),
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
        validateStatus: (status) => status != null && status < 500,
      ),
    );

    // Dynamic Accept-Language Header Interceptor
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final locale = sl<LocaleRepository>().getCachedLocale();
          options.headers['Accept-Language'] = locale;
          return handler.next(options);
        },
      ),
    );

    // Automatically attaches the saved Rails auth token and handles 401.
    dio.interceptors.add(
      AuthInterceptor(
        prefs: sl<SharedPreferences>(),
        onUnauthenticated: () {
          sl<AuthBloc>().add(SessionExpired());
        },
      ),
    );

    // Log request/response metadata without sensitive headers or bodies.
    dio.interceptors.add(
      LogInterceptor(
        requestHeader: false,
        requestBody: false,
        responseBody: false,
        responseHeader: false,
      ),
    );

    return dio;
  });

  // =========================================================
  // 3. SEARCH
  // =========================================================

  sl.registerFactory(
    () => SearchBloc(
      repository: sl<SearchRepository>(),
      initialLocale: sl<LocaleRepository>().getCachedLocale(),
    ),
  );

  sl.registerLazySingleton<SearchRepository>(
    () => SearchRepositoryImpl(
      remoteDataSource: sl<SearchRemoteDataSource>(),
    ),
  );

  sl.registerLazySingleton<SearchRemoteDataSource>(
    () => SearchRemoteDataSourceImpl(
      client: sl<Dio>(),
    ),
  );

  // =========================================================
  // 4. COMMENTS
  // =========================================================

  sl.registerFactoryParam<CommentsBloc, int, String>(
    (parentId, type) => CommentsBloc(
      repository: sl<CommentRepository>(),
      parentId: parentId,
      type: type,
    ),
  );

  sl.registerLazySingleton<CommentRepository>(
    () => CommentRepository(
      remoteDataSource: sl<CommentRemoteDataSource>(),
    ),
  );

  sl.registerLazySingleton<CommentRemoteDataSource>(
    () => CommentRemoteDataSourceImpl(
      client: sl<Dio>(),
    ),
  );

  // =========================================================
  // 5. CHAT AND NOTIFICATIONS
  // =========================================================

  sl.registerFactory(
    () => ChatBloc(
      repository: sl<ChatRepository>(),
    ),
  );

  sl.registerLazySingleton<NotificationBloc>(
    () => NotificationBloc(
      repository: sl<ChatRepository>(),
    ),
  );

  sl.registerLazySingleton<ChatRepository>(
    () => ChatRepository(
      client: sl<Dio>(),
    ),
  );

  // =========================================================
  // 6. PROFILE
  // =========================================================

  sl.registerFactory(
    () => ProfileBloc(
      repository: sl<ProfileRepository>(),
    ),
  );

  sl.registerLazySingleton<ProfileRepository>(
    () => ProfileRepository(
      client: sl<Dio>(),
    ),
  );

  // =========================================================
  // 7. AUTHENTICATION
  // =========================================================

  sl.registerLazySingleton<AuthBloc>(
    () => AuthBloc(
      repository: sl<AuthRepository>(),
    ),
  );

  sl.registerLazySingleton<AuthRepository>(
    () => AuthRepository(
      client: sl<Dio>(),
      prefs: sl<SharedPreferences>(),
    ),
  );
}

// ===========================================================
// HELPER FUNCTIONS (UNIFIED NETWORK CONFIG)
// ===========================================================
String getBaseUrl() {
  const String customUrl = String.fromEnvironment('BASE_URL');
  if (customUrl.isNotEmpty) {
    return customUrl;
  }

  if (kReleaseMode) {
    return 'https://findway.pro';
  }

  if (kIsWeb) {
    return 'http://localhost:3000';
  }

  if (Platform.isAndroid) {
    return 'http://10.0.2.2:3000';
  }

  return 'http://127.0.0.1:3000';
}

// ===========================================================
// LOCALE REPOSITORY
// ===========================================================

class LocaleRepository {
  final SharedPreferences prefs;

  static const String _localeKey = 'locale';
  static const String _translationsCachePrefix = 'ui_translations_';
  static const String fallbackLocale = 'en';

static const Set<String> supportedLocales = {'en', 'uk', 'pl', 'nl', 'de', 
'fr', 'it', 'es', 'pt', 'cs', 'sk', 'ro',
 'be_nl', 'be_fr', 'be_de', 'ca', 'us', 'mx'};
  
  LocaleRepository(this.prefs);

  /// Инициализирует и фиксирует локаль при первом запуске на основе языка ОС.
  /// Если пользователь уже выбирал локаль ранее, сохранённое значение сохраняется.
  static const Map<String, String> _legacyLocaleAliases = {'cz': 'cs'};

  Future<void> ensureInitialized() async {
    final rawSaved = prefs.getString(_localeKey)?.trim().toLowerCase();
    final saved = _legacyLocaleAliases[rawSaved] ?? rawSaved;
    if (saved != null && saved.isNotEmpty && supportedLocales.contains(saved)) {
      if (rawSaved != saved) {
        await prefs.setString(_localeKey, saved);
      }
      return;
    }

    final resolved = resolveSystemLocale(PlatformDispatcher.instance.locale);
    await setLocale(resolved);
    debugPrint('[LocaleRepository] Initialized locale from OS: $resolved');
  }

  /// Маппит системную локаль ОС на поддерживаемый список FindWay с fallback на 'en'.
  String resolveSystemLocale(Locale systemLocale) {
    final lang = systemLocale.languageCode.trim().toLowerCase();
    final country = (systemLocale.countryCode ?? '').trim().toUpperCase();

    if (lang.isEmpty || lang == 'und') {
      return fallbackLocale;
    }

    // Региональные локали из LocaleSelector
    if (country == 'BE' && (lang == 'nl' || lang == 'fr' || lang == 'de')) {
      return 'be_$lang';
    }
    if (country == 'US' && lang == 'en') {
      return 'us';
    }
    if (country == 'CA' && (lang == 'en' || lang == 'fr')) {
      return 'ca';
    }
    if (country == 'MX' && lang == 'es') {
      return 'mx';
    }

    if (supportedLocales.contains(lang)) {
      return lang;
    }

    return fallbackLocale;
  }

  String getCachedLocale() {
    final rawSaved = prefs.getString(_localeKey)?.trim().toLowerCase();
    final saved = _legacyLocaleAliases[rawSaved] ?? rawSaved;
    if (saved != null && saved.isNotEmpty && supportedLocales.contains(saved)) {
      return saved;
    }
    return fallbackLocale;
  }

  Future<void> setLocale(String locale) async {
    final raw = locale.trim().toLowerCase();
    final normalized = _legacyLocaleAliases[raw] ?? raw;
    final target = supportedLocales.contains(normalized)
        ? normalized
        : fallbackLocale;
    await prefs.setString(_localeKey, target);
  }

  String _normalizeLocale(String locale) {
    final raw = locale.trim().toLowerCase();
    final normalized = _legacyLocaleAliases[raw] ?? raw;
    return supportedLocales.contains(normalized) ? normalized : fallbackLocale;
  }

  Map<String, dynamic> getCachedTranslations(String locale) {
    final key = '$_translationsCachePrefix${_normalizeLocale(locale)}';
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (e) {
      debugPrint(
        '[LocaleRepository] Failed to decode cached translations for $key: $e',
      );
    }
    return {};
  }

  Future<void> setCachedTranslations(
    String locale,
    Map<String, dynamic> translations,
  ) async {
    if (translations.isEmpty) return;
    final key = '$_translationsCachePrefix${_normalizeLocale(locale)}';
    try {
      await prefs.setString(key, jsonEncode(translations));
    } catch (e) {
      debugPrint(
        '[LocaleRepository] Failed to cache translations for $key: $e',
      );
    }
  }
}