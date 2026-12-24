// =============================================================================
// FILE: lib/features/search/presentation/bloc/search_bloc.dart
// RESPONSIBILITY: BLoC поиска, объявления и пагинация Pagy.
// =============================================================================

import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:dio/dio.dart' show DioException;

import '../../../../injection_container.dart' as di;
import 'search_event.dart';
import 'search_state.dart';
import '../../domain/repositories/search_repository.dart';
import '../../data/models/filter_model.dart';

class SearchBloc extends Bloc<SearchEvent, SearchState> {
  final SearchRepository repository;

  String _currentLocale;
  String _activeCategory = '';

  Map<String, dynamic> _selectedValues = {};
  Map<String, dynamic> _translationsCache = {};

  List<dynamic> _cachedResults = [];
  List<FilterModel> _cachedFilters = [];

  int _currentPage = 1;
  int _lastPage = 1;
  int _totalCount = 0;
  int _loadRequestId = 0;

  // Shared generation for all search result requests.
  int _resultId = 0;

  // Independent generation for post detail requests.
  int _detailsRequestId = 0;

  // Synchronizes search with category metadata loading.
  Completer<bool>? _metadataReady;

  String get currentLocale => _currentLocale;
  String get activeCategory => _activeCategory;

  // ==========================================================
  // ACTIVE TAB — SINGLE SOURCE OF TRUTH
  // ==========================================================

  /// Derive the active tab from the current search filter.
  /// Supports integer and string Rails choice identifiers.
  /// Preserve the existing default tab when no filter is set.
  int get _activeTabIndex {
    final choiceId = _selectedValues['q[choice_id_eq]'];

    return choiceId?.toString() == '1' ? 0 : 1;
  }

  Map<String, dynamic> get selectedValues => _selectedValues;
  Map<String, dynamic> get cachedTranslations => _translationsCache;

  SearchBloc({
    required this.repository,
    required String initialLocale,
  })  : _currentLocale = initialLocale,
        _translationsCache =
            di.sl<di.LocaleRepository>().getCachedTranslations(initialLocale),
        super(SearchInitial(currentLocale: initialLocale)) {
    on<LoadFilters>(_onLoadFilters);
    on<ChangeLocale>(_onChangeLocale);
    on<UpdateFilterValue>(_onUpdateFilterValue);
    on<SearchFilterChanged>(_onSearchFilterChanged);
    on<UpdatePost>(_onUpdatePost);
    on<PerformSearch>(_onPerformSearch);
    on<ChangeTab>(_onChangeTab);
    on<LoadPostDetails>(_onLoadPostDetails);
    on<RestoreSearch>(_onRestoreSearch);
    on<CreatePost>(_onCreatePost);
    on<DeletePost>(_onDeletePost);
    on<ChangePage>(_onChangePage);
    on<PerformVisualSearch>(_onPerformVisualSearch);
    on<ResetVisualSearch>(_onResetVisualSearch);
  }

// ===========================================================================
  // LOAD FILTERS
  // ===========================================================================

  Future<void> _onLoadFilters(
    LoadFilters event,
    Emitter<SearchState> emit,
  ) async {
    final int requestId = ++_loadRequestId;

    final resultId = ++_resultId;

    final ready = Completer<bool>();

    _metadataReady = ready;

    try {
      final localeRepository = di.sl<di.LocaleRepository>();

      final targetLocale = localeRepository.normalizeLocale(
        event.locale.trim().isNotEmpty ? event.locale : _currentLocale,
      );
      final targetCategory = event.category;
      final bool isLocaleChange = targetLocale != _currentLocale;

      final Map<String, dynamic> targetCached = isLocaleChange
          ? di.sl<di.LocaleRepository>().getCachedTranslations(targetLocale)
          : _translationsCache;
      final Map<String, dynamic> loadingTranslations =
          Map<String, dynamic>.from(targetCached);

      _activeCategory = targetCategory;
      _selectedValues = {};
      _currentPage = 1;

      emit(
        SearchLoading(
          currentLocale: targetLocale,
          uiTranslations: loadingTranslations,
        ),
      );

      // 🛡 СИНХРОНИЗАЦИЯ ЛОКАЛИ: Фиксируем выбранный язык в SharedPreferences
      await di.sl<di.LocaleRepository>().setLocale(targetLocale);
      if (requestId != _loadRequestId) return;

      final data = await repository.getFiltersData(
        category: targetCategory,
        locale: targetLocale,
      );
      if (requestId != _loadRequestId) return;

      final incoming = (data['translations'] ?? {}) as Map<String, dynamic>;

      // ✅ ФИКС: Источник истины — выбранная пользователем локаль (targetLocale).
      // Предотвращает перезапись 'be_fr' / 'be_nl' на 'be', если бэкенд отдал короткий код.
      _currentLocale = targetLocale;

      if (isLocaleChange) {
        if (incoming.isNotEmpty) {
          _translationsCache = Map<String, dynamic>.from(incoming);
        } else {
          _translationsCache = Map<String, dynamic>.from(targetCached);
        }
      } else if (incoming.isNotEmpty) {
        _translationsCache = {
          ..._translationsCache,
          ...incoming,
        };
      }

      if (incoming.isNotEmpty) {
        unawaited(
          di.sl<di.LocaleRepository>().setCachedTranslations(
                _currentLocale,
                _translationsCache,
              ),
        );
      }

      _cachedFilters = (data['filters'] as List?)?.cast<FilterModel>() ?? [];

      // Metadata is now available to pending searches.
      ready.complete(true);
      _metadataReady = null;

      // A newer search may already be waiting.
      if (resultId != _resultId || emit.isDone) return;

      final searchResponse = await _executeSearch(
        category: targetCategory,
        filters: _selectedValues,
        locale: _currentLocale, // Теперь строго 'be_fr' / 'be_nl'
      );
      if (requestId != _loadRequestId) return;

      if (resultId != _resultId || emit.isDone) return;

      _cachedResults = searchResponse.results;
      _currentPage = searchResponse.currentPage;
      _lastPage = searchResponse.lastPage;
      _totalCount = searchResponse.totalCount;

      emit(
        FiltersLoaded(
          filters: _cachedFilters,
          uiTranslations: _translationsCache,
          currentCategory: targetCategory,
          results: _cachedResults,
          selectedValues: _selectedValues,
          currentLocale: _currentLocale,
          currentPage: _currentPage,
          lastPage: _lastPage,
          totalCount: _totalCount,
        ),
      );
    } catch (e) {
      if (requestId != _loadRequestId || emit.isDone) return;

      if (ready.isCompleted && resultId != _resultId) return;
      emit(
        SearchError(
          e.toString(),
          currentLocale: _currentLocale,
          uiTranslations: _translationsCache,
        ),
      );
    } finally {
      if (!ready.isCompleted) {
        ready.complete(false);
      }

      if (identical(_metadataReady, ready)) {
        _metadataReady = null;
      }
    }
  }

  // ===========================================================================
  // CHANGE LOCALE
  // ===========================================================================
  Future<void> _onChangeLocale(
    ChangeLocale event,
    Emitter<SearchState> emit,
  ) async {
    add(
      LoadFilters(
        category: _activeCategory,
        locale: event.locale,
      ),
    );
  }

  // ===========================================================================
  // UPDATE FILTER VALUE
  // ===========================================================================
  void _onUpdateFilterValue(
    UpdateFilterValue event,
    Emitter<SearchState> emit,
  ) {
    _selectedValues = Map<String, dynamic>.from(_selectedValues);
    if (event.value == null) {
      _selectedValues.remove(event.filterId);
    } else {
      _selectedValues[event.filterId] = event.value;
    }

    if (state is FiltersLoaded) {
      emit(
        (state as FiltersLoaded).copyWith(
          selectedValues: _selectedValues,
        ),
      );
    } else if (state is SearchSuccess) {
      emit(
        (state as SearchSuccess).copyWith(
          selectedValues: _selectedValues,
        ),
      );
    }

    if (event.filterId == 'sort' ||
        event.filterId == 'sort_by' ||
        event.filterId == 'order') {
      add(const PerformSearch());
    }
  }

  // ===========================================================================
  // SEARCH FILTER CHANGED
  // ===========================================================================

  void _onSearchFilterChanged(
    SearchFilterChanged event,
    Emitter<SearchState> emit,
  ) {
    _selectedValues = Map<String, dynamic>.from(_selectedValues);

    if (event.lat != null) {
      _selectedValues['search_lat'] = event.lat;
    }

    if (event.lng != null) {
      _selectedValues['search_lng'] = event.lng;
    }

    if (event.radiusKm != null) {
      _selectedValues['radius_km'] = event.radiusKm;
    }

    if (state is FiltersLoaded) {
      emit(
        (state as FiltersLoaded).copyWith(
          selectedValues: _selectedValues,
        ),
      );
    } else if (state is SearchSuccess) {
      emit(
        (state as SearchSuccess).copyWith(
          selectedValues: _selectedValues,
        ),
      );
    }

    add(const PerformSearch());
  }

  // ===========================================================================
  // UPDATE POST
  // ===========================================================================

  final Set<String> _updatingPostKeys = {};

  Future<void> _onUpdatePost(
    UpdatePost event,
    Emitter<SearchState> emit,
  ) async {
    // IDs may overlap between different Rails categories.
    final operationKey = '${event.category.toLowerCase()}:${event.postId}';

    // Ignore duplicate operations while this record is pending.
    if (!_updatingPostKeys.add(operationKey)) return;

    try {
      await repository.updatePost(
        postId: event.postId,
        category: event.category,
        title: event.title,
        text: event.text,
        localId: event.localId,
        choiceId: event.choiceId,
        catId: event.catId,
        latitude: event.latitude,
        longitude: event.longitude,
        address: event.address,
        animalMetadata: event.animalMetadata,
        thingMetadata: event.thingMetadata,
        locale: event.locale,
        existingImages: event.existingImages,
        newImagePaths: event.newImagePaths,
      );

      emit(const PostUpdateSuccess());
    } catch (e) {
      emit(PostUpdateError(e.toString()));
    } finally {
      // Release the record after success or failure.
      _updatingPostKeys.remove(operationKey);
    }
  }

  // ===========================================================================
  // PERFORM SEARCH
  // ===========================================================================

  Future<void> _onPerformSearch(
    PerformSearch event,
    Emitter<SearchState> emit,
  ) async {
    // Every new search invalidates older search results.
    final resultId = ++_resultId;

    final pending = _metadataReady;

    // Wait until current category metadata is available.
    if (pending != null && !(await pending.future)) {
      return;
    }

    if (resultId != _resultId || emit.isDone) return;

    // Reset pagination without mutating previous states.
    _selectedValues = {
      ..._selectedValues,
      'page': 1,
    };
    _currentPage = 1;

    emit(
      ResultsLoading(
        tabIndex: _activeTabIndex,
        currentLocale: _currentLocale,
        uiTranslations: _translationsCache,
        filters: _cachedFilters,
        selectedValues: _selectedValues,
        results: _cachedResults,
      ),
    );

    try {
      final searchResponse = await _executeSearch(
        category: _activeCategory.isNotEmpty ? _activeCategory : 'people',
        filters: _selectedValues,
        locale: _currentLocale,
      );

      if (resultId != _resultId || emit.isDone) return;

      _cachedResults = searchResponse.results;
      _currentPage = searchResponse.currentPage;
      _lastPage = searchResponse.lastPage;
      _totalCount = searchResponse.totalCount;

      emit(
        SearchSuccess(
          _cachedResults,
          tabIndex: _activeTabIndex,
          currentLocale: _currentLocale,
          uiTranslations: _translationsCache,
          filters: _cachedFilters,
          selectedValues: _selectedValues,
          currentPage: _currentPage,
          lastPage: _lastPage,
          totalCount: _totalCount,
        ),
      );
    } catch (e) {
      if (resultId != _resultId || emit.isDone) return;

      emit(
        SearchError(
          e.toString(),
          currentLocale: _currentLocale,
          uiTranslations: _translationsCache,
        ),
      );
    }
  }

  // ===========================================================================
  // CHANGE TAB
  // ===========================================================================

  void _onChangeTab(
    ChangeTab event,
    Emitter<SearchState> emit,
  ) {
    final choiceId = event.index == 0 ? 1 : 2;

    // Preserve previously emitted BLoC states.
    _selectedValues = {
      ..._selectedValues,
      'q[choice_id_eq]': choiceId,
      'page': 1,
    };

    if (state is FiltersLoaded) {
      emit(
        (state as FiltersLoaded).copyWith(
          tabIndex: event.index,
          selectedValues: _selectedValues,
        ),
      );
    } else if (state is SearchSuccess) {
      emit(
        (state as SearchSuccess).copyWith(
          tabIndex: event.index,
          selectedValues: _selectedValues,
        ),
      );
    }

    add(const PerformSearch());
  }

  // ===========================================================================
  // LOAD POST DETAILS
  // ===========================================================================

  Future<void> _onLoadPostDetails(
    LoadPostDetails event,
    Emitter<SearchState> emit,
  ) async {
    // Invalidate all previously requested post details.
    final detailsId = ++_detailsRequestId;

    // Opening post details invalidates pending search results.
    // Prevent stale searches from replacing the active post.
    final searchId = ++_resultId;

    bool isStale() =>
        detailsId != _detailsRequestId || searchId != _resultId || emit.isDone;

    emit(
      PostDetailsLoading(
        currentLocale: event.locale,
        uiTranslations: _translationsCache,
      ),
    );

    try {
      final data = await repository.getPostDetails(
        id: event.id,
        category: event.category,
        locale: event.locale,
      );

      // Reject stale responses before mutating cache.
      if (isStale()) return;

      final incoming = (data['translations'] ?? {}) as Map<String, dynamic>;

      _translationsCache = {
        ..._translationsCache,
        ...incoming,
      };

      emit(
        PostDetailsLoaded(
          currentLocale: event.locale,
          post: data['record'],
          uiTranslations: _translationsCache,
          searchResults: _cachedResults,
          filters: _cachedFilters,
        ),
      );
    } catch (e) {
      // Ignore failures from superseded requests.
      if (isStale()) return;

      emit(
        SearchError(
          e.toString(),
          currentLocale: event.locale,
          uiTranslations: _translationsCache,
        ),
      );
    }
  }

  // ===========================================================================
  // RESTORE SEARCH
  // ===========================================================================

  void _onRestoreSearch(
    RestoreSearch event,
    Emitter<SearchState> emit,
  ) {
    // Returning to search invalidates pending post details.
    _detailsRequestId++;

    emit(
      SearchSuccess(
        _cachedResults,
        tabIndex: _activeTabIndex,
        currentLocale: _currentLocale,
        uiTranslations: _translationsCache,
        filters: _cachedFilters,
        selectedValues: _selectedValues,
        currentPage: _currentPage,
        lastPage: _lastPage,
        totalCount: _totalCount,
      ),
    );
  }

  // ===========================================================================
  // CREATE POST
  // ===========================================================================

  bool _isCreatingPost = false;

  Future<void> _onCreatePost(
    CreatePost event,
    Emitter<SearchState> emit,
  ) async {
    // At most one publication may be active in this BLoC.
    if (_isCreatingPost) return;

    _isCreatingPost = true;

    try {
      final result = await repository.createPost(
        category: event.category,
        title: event.title,
        text: event.text,
        localId: event.localId,
        choiceId: event.choiceId,
        catId: event.catId,
        latitude: event.latitude,
        longitude: event.longitude,
        address: event.address,
        animalMetadata: event.animalMetadata,
        thingMetadata: event.thingMetadata,
        locale: event.locale,
        imagePaths: event.imagePaths,
      );

      if (result['success'] == true) {
        emit(
          PostCreateSuccess(
            postId: result['id'],
            category: event.category,
            currentLocale: _currentLocale,
          ),
        );
      } else {
        emit(
          PostCreateError(
            error: (result['errors'] as List?)?.join(', ') ?? 'Creation failed',
            currentLocale: _currentLocale,
          ),
        );
      }
    } catch (e) {
      String message = e.toString();

      // Preserve Rails validation errors from an unsuccessful HTTP response.
      if (e is DioException && e.response?.statusCode == 422) {
        final data = e.response?.data;

        if (data is Map && data['errors'] is List) {
          final errors = (data['errors'] as List)
              .whereType<String>()
              .where((error) => error.trim().isNotEmpty)
              .toList();

          if (errors.isNotEmpty) {
            message = errors.join(', ');
          }
        }
      }

      emit(
        PostCreateError(
          error: message,
          currentLocale: _currentLocale,
        ),
      );
    } finally {
      // Always release the guard after success or failure.
      _isCreatingPost = false;
    }
  }

  // ===========================================================================
  // DELETE POST
  // ===========================================================================

  final Set<String> _deletingPostKeys = {};

  Future<void> _onDeletePost(
    DeletePost event,
    Emitter<SearchState> emit,
  ) async {
    // IDs may overlap between different Rails categories.
    final operationKey = '${event.category.toLowerCase()}:${event.postId}';

    // Ignore duplicate operations while this record is pending.
    if (!_deletingPostKeys.add(operationKey)) return;

    try {
      await repository.deletePost(event.postId, event.category);

      emit(
        PostDeleteSuccess(
          currentLocale: _currentLocale,
          uiTranslations: _translationsCache,
        ),
      );
    } catch (e) {
      emit(
        SearchError(
          e.toString(),
          currentLocale: _currentLocale,
          uiTranslations: _translationsCache,
        ),
      );
    } finally {
      // Release the record after success or failure.
      _deletingPostKeys.remove(operationKey);
    }
  }

  // ===========================================================================
  // CHANGE PAGE
  // ===========================================================================

  Future<void> _onChangePage(
    ChangePage event,
    Emitter<SearchState> emit,
  ) async {
    // Every new search invalidates older search results.
    final resultId = ++_resultId;

    final pending = _metadataReady;

    // Wait until current category metadata is available.
    if (pending != null && !(await pending.future)) {
      return;
    }

    if (resultId != _resultId || emit.isDone) return;

    _selectedValues = Map<String, dynamic>.from(_selectedValues);
    _selectedValues['page'] = event.page;

    emit(
      ResultsLoading(
        tabIndex: _activeTabIndex,
        currentLocale: _currentLocale,
        uiTranslations: _translationsCache,
        filters: _cachedFilters,
        selectedValues: _selectedValues,
        results: _cachedResults,
      ),
    );

    try {
      final searchResponse = await _executeSearch(
        category: _activeCategory.isNotEmpty ? _activeCategory : 'people',
        filters: _selectedValues,
        locale: _currentLocale,
      );

      if (resultId != _resultId || emit.isDone) return;

      _cachedResults = searchResponse.results;
      _currentPage = searchResponse.currentPage;
      _lastPage = searchResponse.lastPage;
      _totalCount = searchResponse.totalCount;

      emit(
        SearchSuccess(
          _cachedResults,
          tabIndex: _activeTabIndex,
          currentLocale: _currentLocale,
          uiTranslations: _translationsCache,
          filters: _cachedFilters,
          selectedValues: _selectedValues,
          currentPage: _currentPage,
          lastPage: _lastPage,
          totalCount: _totalCount,
        ),
      );
    } catch (e) {
      if (resultId != _resultId || emit.isDone) return;

      emit(
        SearchError(
          e.toString(),
          currentLocale: _currentLocale,
          uiTranslations: _translationsCache,
        ),
      );
    }
  }

  Map<String, dynamic> get _vsTranslations {
    final raw = _translationsCache['visual_search'];
    return raw is Map ? Map<String, dynamic>.from(raw) : const {};
  }

  Future<void> _onPerformVisualSearch(PerformVisualSearch event, Emitter<SearchState> emit) async {
    final resultId = ++_resultId;
    final vsTr = _vsTranslations;
    final errorsTr = vsTr['errors'] is Map ? Map<String, dynamic>.from(vsTr['errors'] as Map) : const <String, dynamic>{};
    emit(ResultsLoading(tabIndex: _activeTabIndex, currentLocale: _currentLocale, uiTranslations: _translationsCache, filters: _cachedFilters, selectedValues: _selectedValues, results: _cachedResults));
    void restore(String msg) => emit(SearchSuccess(_cachedResults, tabIndex: _activeTabIndex, currentLocale: _currentLocale, uiTranslations: _translationsCache, filters: _cachedFilters, selectedValues: _selectedValues, currentPage: _currentPage, lastPage: _lastPage, totalCount: _totalCount, isVisualSearch: false, visualSearchNotice: msg));
    try {
      final data = await repository.visualSearch(imagePath: event.imagePath, domain: event.domain, subtype: event.subtype, locale: _currentLocale);
      if (resultId != _resultId || emit.isDone) return;
      final status = data['status']?.toString() ?? 'unknown';
      if (status != 'ok') {
        final tpl = vsTr['no_object_detected']?.toString() ?? 'No object detected (%{status}).';
        restore(tpl.replaceAll('%{status}', status));
        return;
      }
      final vsResults = data['results'] is List ? data['results'] as List<dynamic> : <dynamic>[];
      if (vsResults.isEmpty) {
        restore(vsTr['no_matches']?.toString() ?? 'No matching listings found in this country.');
        return;
      }
      emit(SearchSuccess(vsResults, tabIndex: _activeTabIndex, currentLocale: _currentLocale, uiTranslations: _translationsCache, filters: _cachedFilters, selectedValues: _selectedValues, currentPage: 1, lastPage: 1, totalCount: vsResults.length, isVisualSearch: true, visualSearchSubtype: event.subtype, visualSearchMetric: data['metric']?.toString()));
    } on DioException catch (e) {
      if (resultId != _resultId || emit.isDone) return;
      final respData = e.response?.data;
      final code = e.response?.statusCode;
      final errKey = respData is Map ? respData['error']?.toString() : null;
      if (errKey != null && errorsTr[errKey] != null) {
        restore(errorsTr[errKey].toString());
      } else if (code != null) {
        final tpl = vsTr['request_failed']?.toString() ?? 'Request failed (%{status}).';
        restore(tpl.replaceAll('%{status}', code.toString()));
      } else {
        restore(vsTr['network_error']?.toString() ?? 'Network error during visual search.');
      }
    } catch (_) {
      if (resultId != _resultId || emit.isDone) return;
      restore(vsTr['network_error']?.toString() ?? 'Network error during visual search.');
    }
  }

  void _onResetVisualSearch(ResetVisualSearch event, Emitter<SearchState> emit) {
    emit(SearchSuccess(_cachedResults, tabIndex: _activeTabIndex, currentLocale: _currentLocale, uiTranslations: _translationsCache, filters: _cachedFilters, selectedValues: _selectedValues, currentPage: _currentPage, lastPage: _lastPage, totalCount: _totalCount, isVisualSearch: false));
  }

  // ===========================================================================
  // SEARCH RESPONSE ADAPTER
  // ===========================================================================

  Future<_SearchResponseDTO> _executeSearch({
    required String category,
    required Map<String, dynamic> filters,
    required String locale,
  }) async {
    // Create an independent snapshot of outgoing filters.
    // Preserve local UI preferences and previously emitted states.
    final requestFilters = Map<String, dynamic>.from(filters);

    // A geographic search requires both coordinates.
    // Zero and negative coordinates remain valid.
    final hasLatitude = requestFilters['search_lat'] != null;
    final hasLongitude = requestFilters['search_lng'] != null;

    // Never submit an orphaned radius or incomplete coordinates.
    if (!hasLatitude || !hasLongitude) {
      requestFilters.remove('search_lat');
      requestFilters.remove('search_lng');
      requestFilters.remove('radius_km');
    }

    final dynamic rawResult = await repository.search(
      category: category,
      filters: requestFilters,
      locale: locale,
    );

    if (rawResult is Map) {
      final resultsList =
          (rawResult['results'] ?? rawResult['records'] ?? []) as List<dynamic>;

      final pagination =
          (rawResult['pagination'] as Map?)?.cast<String, dynamic>() ?? {};

      return _SearchResponseDTO(
        results: resultsList,
        currentPage: int.tryParse(
              pagination['page']?.toString() ?? '1',
            ) ??
            1,
        lastPage: int.tryParse(
              pagination['last_page']?.toString() ??
                  pagination['pages']?.toString() ??
                  '1',
            ) ??
            1,
        totalCount: int.tryParse(
              (pagination['total'] ?? pagination['count'] ?? resultsList.length)
                  .toString(),
            ) ??
            resultsList.length,
      );
    }

    if (rawResult is List) {
      return _SearchResponseDTO(
        results: rawResult,
        currentPage: int.tryParse(filters['page']?.toString() ?? '1') ?? 1,
        lastPage: 1,
        totalCount: rawResult.length,
      );
    }

    return _SearchResponseDTO(
      results: [],
      currentPage: 1,
      lastPage: 1,
      totalCount: 0,
    );
  }
}

class _SearchResponseDTO {
  final List<dynamic> results;
  final int currentPage;
  final int lastPage;
  final int totalCount;

  const _SearchResponseDTO({
    required this.results,
    required this.currentPage,
    required this.lastPage,
    required this.totalCount,
  });
}
