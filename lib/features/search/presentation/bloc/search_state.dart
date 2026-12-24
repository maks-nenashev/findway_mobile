// =============================================================================
// FILE: lib/features/search/presentation/bloc/search_state.dart
// LAYER: Presentation Layer (BLoC State)
// RESPONSIBILITY: Immutable state classes representing UI search pipeline states,
//                 including Pagy pagination metadata for initial filter loads.
// =============================================================================

import 'package:equatable/equatable.dart';
import '../../data/models/filter_model.dart';
import '../../data/models/post_detail_model.dart';

abstract class SearchState extends Equatable {
  final String currentLocale;
  const SearchState({this.currentLocale = ''});

  @override
  List<Object?> get props => [currentLocale];
}

class SearchInitial extends SearchState {
  const SearchInitial({super.currentLocale});
}

// ================= LOADING =================
class SearchLoading extends SearchState {
  final Map<String, dynamic> uiTranslations;
  const SearchLoading({super.currentLocale, this.uiTranslations = const {}});

  @override
  List<Object?> get props => [...super.props, uiTranslations];
}

// ================= POST DETAILS LOADING =================
class PostDetailsLoading extends SearchState {
  final Map<String, dynamic> uiTranslations;
  const PostDetailsLoading({super.currentLocale, this.uiTranslations = const {}});

  @override
  List<Object?> get props => [...super.props, uiTranslations];
}

// ================= POST DETAILS LOADED =================
class PostDetailsLoaded extends SearchState {
  final PostDetailModel post;
  final Map<String, dynamic> uiTranslations;
  final List<dynamic> searchResults;
  final List<FilterModel> filters;

  const PostDetailsLoaded({
    super.currentLocale,
    required this.post,
    required this.uiTranslations,
    this.searchResults = const [],
    this.filters = const [],
  });

  @override
  List<Object?> get props =>
      [...super.props, post, uiTranslations, searchResults, filters];
}

// ================= RESULTS LOADING =================
class ResultsLoading extends SearchState {
  final int tabIndex;
  final List<FilterModel> filters;
  final Map<String, dynamic> selectedValues;
  final Map<String, dynamic> uiTranslations;
  final List<dynamic> results;

  const ResultsLoading({
    super.currentLocale,
    this.tabIndex = 1,
    required this.filters,
    required this.selectedValues,
    required this.uiTranslations,
    required this.results,
  });

  @override
  List<Object?> get props => [
        ...super.props,
        tabIndex,
        filters,
        selectedValues,
        uiTranslations,
        results
      ];

  ResultsLoading copyWith({
    int? tabIndex,
    String? currentLocale,
    Map<String, dynamic>? selectedValues,
  }) =>
      ResultsLoading(
        currentLocale: currentLocale ?? this.currentLocale,
        tabIndex: tabIndex ?? this.tabIndex,
        filters: filters,
        selectedValues: selectedValues ?? this.selectedValues,
        uiTranslations: uiTranslations,
        results: results,
      );
}

// ================= FILTERS LOADED =================
class FiltersLoaded extends SearchState {
  final int tabIndex;
  final List<FilterModel> filters;
  final Map<String, dynamic> selectedValues;
  final Map<String, dynamic> uiTranslations;
  final String currentCategory;
  final List<dynamic> results;
  final int currentPage;
  final int lastPage;
  final int totalCount;

  const FiltersLoaded({
    super.currentLocale,
    this.tabIndex = 1,
    required this.filters,
    required this.selectedValues,
    required this.uiTranslations,
    required this.currentCategory,
    required this.results,
    this.currentPage = 1,
    this.lastPage = 1,
    this.totalCount = 0,
  });

  @override
  List<Object?> get props => [
        ...super.props,
        tabIndex,
        filters,
        selectedValues,
        uiTranslations,
        currentCategory,
        results,
        currentPage,
        lastPage,
        totalCount,
      ];

  FiltersLoaded copyWith({
    int? tabIndex,
    List<FilterModel>? filters,
    Map<String, dynamic>? selectedValues,
    Map<String, dynamic>? uiTranslations,
    String? currentCategory,
    String? currentLocale,
    List<dynamic>? results,
    int? currentPage,
    int? lastPage,
    int? totalCount,
  }) =>
      FiltersLoaded(
        currentLocale: currentLocale ?? this.currentLocale,
        tabIndex: tabIndex ?? this.tabIndex,
        filters: filters ?? this.filters,
        selectedValues: selectedValues ?? this.selectedValues,
        uiTranslations: uiTranslations ?? this.uiTranslations,
        currentCategory: currentCategory ?? this.currentCategory,
        results: results ?? this.results,
        currentPage: currentPage ?? this.currentPage,
        lastPage: lastPage ?? this.lastPage,
        totalCount: totalCount ?? this.totalCount,
      );
}

// ================= SEARCH SUCCESS =================
class SearchSuccess extends SearchState {
  final int tabIndex;
  final List<dynamic> results;
  final Map<String, dynamic> uiTranslations;
  final List<FilterModel> filters;
  final Map<String, dynamic> selectedValues;
  final int currentPage;
  final int lastPage;
  final int totalCount;
  final bool isVisualSearch;
  final String? visualSearchSubtype;
  final String? visualSearchMetric;
  final String? visualSearchNotice;

  const SearchSuccess(
    this.results, {
    super.currentLocale,
    this.tabIndex = 1,
    required this.uiTranslations,
    required this.filters,
    required this.selectedValues,
    this.currentPage = 1,
    this.lastPage = 1,
    this.totalCount = 0,
    this.isVisualSearch = false,
    this.visualSearchSubtype,
    this.visualSearchMetric,
    this.visualSearchNotice,
  });

  @override
  List<Object?> get props => [
        ...super.props,
        tabIndex,
        results,
        uiTranslations,
        filters,
        selectedValues,
        currentPage,
        lastPage,
        totalCount,
        isVisualSearch,
        visualSearchSubtype,
        visualSearchMetric,
        visualSearchNotice,
      ];

  SearchSuccess copyWith({
    int? tabIndex,
    String? currentLocale,
    List<dynamic>? results,
    Map<String, dynamic>? uiTranslations,
    List<FilterModel>? filters,
    Map<String, dynamic>? selectedValues,
    int? currentPage,
    int? lastPage,
    int? totalCount,
    bool? isVisualSearch,
    String? visualSearchSubtype,
    String? visualSearchMetric,
    String? visualSearchNotice,
  }) =>
      SearchSuccess(
        results ?? this.results,
        currentLocale: currentLocale ?? this.currentLocale,
        tabIndex: tabIndex ?? this.tabIndex,
        uiTranslations: uiTranslations ?? this.uiTranslations,
        filters: filters ?? this.filters,
        selectedValues: selectedValues ?? this.selectedValues,
        currentPage: currentPage ?? this.currentPage,
        lastPage: lastPage ?? this.lastPage,
        totalCount: totalCount ?? this.totalCount,
        isVisualSearch: isVisualSearch ?? this.isVisualSearch,
        visualSearchSubtype: visualSearchSubtype ?? this.visualSearchSubtype,
        visualSearchMetric: visualSearchMetric ?? this.visualSearchMetric,
        visualSearchNotice: visualSearchNotice,
      );
}

// ================= ERROR =================
class SearchError extends SearchState {
  final String message;
  final Map<String, dynamic> uiTranslations;

  const SearchError(this.message,
      {super.currentLocale, this.uiTranslations = const {}});

  @override
  List<Object?> get props =>
      [...super.props, message, uiTranslations];
}

// ================= CREATE =================
class PostCreateSuccess extends SearchState {
  final int postId;
  final String category;

  const PostCreateSuccess({
    required this.postId,
    required this.category,
    required super.currentLocale,
  });

  @override
  List<Object?> get props => [...super.props, postId, category];
}

class PostCreateError extends SearchState {
  final String error;

  const PostCreateError({
    required this.error,
    required super.currentLocale,
  });

  @override
  List<Object?> get props => [...super.props, error];
}

// ================= DELETE =================
class PostDeleteSuccess extends SearchState {
  final Map<String, dynamic> uiTranslations;

  const PostDeleteSuccess({
    required super.currentLocale,
    this.uiTranslations = const {},
  });

  @override
  List<Object?> get props => [...super.props, uiTranslations];
}

//  ================= UPDATE =================

class PostUpdateSuccess extends SearchState {
  const PostUpdateSuccess();
  
  @override
  List<Object> get props => [];
}

class PostUpdateError extends SearchState {
  final String error;

  const PostUpdateError(this.error);

  @override
  List<Object> get props => [error];
}