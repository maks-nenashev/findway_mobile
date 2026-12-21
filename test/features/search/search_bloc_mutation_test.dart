import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/injection_container.dart' as di;
import 'package:findway_mobile/features/search/domain/repositories/search_repository.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_state.dart';

// =============================================================================
// ISOLATED MUTATION REPOSITORY
// =============================================================================

class FakeMutationRepository extends Fake implements SearchRepository {
  int updateCalls = 0;
  int deleteCalls = 0;

  Map<String, dynamic> updateArguments = {};
  Map<String, dynamic> deleteArguments = {};

  Object? updateFailure;
  Object? deleteFailure;

  Completer<void>? updatePending;
  Completer<void>? deletePending;

  final updateStarted = Completer<void>();
  final deleteStarted = Completer<void>();

  @override
  Future<void> updatePost({
    required int postId,
    required String category,
    required String title,
    required String text,
    required int localId,
    required int choiceId,
    int? catId,
    double? latitude,
    double? longitude,
    String? address,
    Map<String, dynamic>? animalMetadata,
    Map<String, dynamic>? thingMetadata,
    required String locale,
    required List<String> existingImages,
    required List<String> newImagePaths,
  }) async {
    updateCalls++;

    updateArguments = {
      'postId': postId,
      'category': category,
      'title': title,
      'text': text,
      'localId': localId,
      'choiceId': choiceId,
      'catId': catId,
      'latitude': latitude,
      'longitude': longitude,
      'address': address,
      'animalMetadata': animalMetadata,
      'thingMetadata': thingMetadata,
      'locale': locale,
      'existingImages': existingImages,
      'newImagePaths': newImagePaths,
    };

    if (!updateStarted.isCompleted) {
      updateStarted.complete();
    }

    final failure = updateFailure;

    if (failure != null) {
      throw failure;
    }

    if (updatePending != null) {
      await updatePending!.future;
    }
  }

  @override
  Future<void> deletePost(
    int postId,
    String category,
  ) async {
    deleteCalls++;

    deleteArguments = {
      'postId': postId,
      'category': category,
    };

    if (!deleteStarted.isCompleted) {
      deleteStarted.complete();
    }

    final failure = deleteFailure;

    if (failure != null) {
      throw failure;
    }

    if (deletePending != null) {
      await deletePending!.future;
    }
  }
}

// =============================================================================
// SEARCH BLOC MUTATION TESTS
// =============================================================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeMutationRepository repository;
  late SearchBloc bloc;

  const timeout = Duration(seconds: 3);

  const updateEvent = UpdatePost(
    postId: 101,
    category: 'things',
    title: 'Updated title',
    text: 'Updated description',
    localId: 25,
    choiceId: 2,
    catId: 7,
    latitude: 51.7592,
    longitude: 19.456,
    address: 'Lodz',
    animalMetadata: {
      'chip_number': '001234567890123',
    },
    thingMetadata: {
      'serial_number': 'SN001',
    },
    locale: 'pl',
    existingImages: ['old.jpg'],
    newImagePaths: ['new.jpg'],
  );

  const deleteEvent = DeletePost(
    postId: 101,
    category: 'things',
  );

  setUp(() async {
    await di.sl.reset();

    SharedPreferences.setMockInitialValues({
      'locale': 'pl',
      'ui_translations_pl':
          '{"search.title":"Wyszukiwanie","locale_code":"pl"}',
    });

    final prefs = await SharedPreferences.getInstance();

    di.sl.registerSingleton<di.LocaleRepository>(
      di.LocaleRepository(prefs),
    );

    repository = FakeMutationRepository();

    bloc = SearchBloc(
      repository: repository,
      initialLocale: 'pl',
    );
  });

  tearDown(() async {
    final updatePending = repository.updatePending;
    final deletePending = repository.deletePending;

    if (updatePending != null && !updatePending.isCompleted) {
      updatePending.complete();
    }

    if (deletePending != null && !deletePending.isCompleted) {
      deletePending.complete();
    }

    await bloc.close();
    await di.sl.reset();
  });

  Future<SearchState> update([
    UpdatePost event = updateEvent,
  ]) {
    final completed = bloc.stream
        .firstWhere(
          (state) => state is PostUpdateSuccess || state is PostUpdateError,
        )
        .timeout(timeout);

    bloc.add(event);

    return completed;
  }

  Future<SearchState> delete([
    DeletePost event = deleteEvent,
  ]) {
    final completed = bloc.stream
        .firstWhere(
          (state) => state is PostDeleteSuccess || state is SearchError,
        )
        .timeout(timeout);

    bloc.add(event);

    return completed;
  }

  // ==========================================================================
  // UPDATE POST — BUSINESS CONTRACT
  // ==========================================================================

  group('SearchBloc UpdatePost — business contract', () {
    test('Successful update emits PostUpdateSuccess', () async {
      final result = await update();

      expect(result, isA<PostUpdateSuccess>());
      expect(repository.updateCalls, 1);
    });

    test('All update parameters reach repository', () async {
      await update();

      expect(repository.updateArguments, {
        'postId': 101,
        'category': 'things',
        'title': 'Updated title',
        'text': 'Updated description',
        'localId': 25,
        'choiceId': 2,
        'catId': 7,
        'latitude': 51.7592,
        'longitude': 19.456,
        'address': 'Lodz',
        'animalMetadata': {
          'chip_number': '001234567890123',
        },
        'thingMetadata': {
          'serial_number': 'SN001',
        },
        'locale': 'pl',
        'existingImages': ['old.jpg'],
        'newImagePaths': ['new.jpg'],
      });
    });

    test('Empty collections are forwarded without modification', () async {
      await update(
        const UpdatePost(
          postId: 101,
          category: 'things',
          title: 'Record',
          text: 'Description',
          localId: 25,
          choiceId: 1,
          locale: 'pl',
          animalMetadata: {},
          thingMetadata: {},
          existingImages: [],
          newImagePaths: [],
        ),
      );

      expect(
        repository.updateArguments['animalMetadata'],
        isEmpty,
      );

      expect(
        repository.updateArguments['thingMetadata'],
        isEmpty,
      );

      expect(
        repository.updateArguments['existingImages'],
        isEmpty,
      );

      expect(
        repository.updateArguments['newImagePaths'],
        isEmpty,
      );
    });

    test('Update failure emits PostUpdateError', () async {
      repository.updateFailure = Exception('Update failed');

      expect(await update(), isA<PostUpdateError>());
    });

    test('Successful retry after failed update', () async {
      repository.updateFailure = Exception('Temporary error');

      expect(await update(), isA<PostUpdateError>());

      repository.updateFailure = null;

      expect(await update(), isA<PostUpdateSuccess>());
      expect(repository.updateCalls, 2);
    });
  });

  // ==========================================================================
  // DELETE POST — BUSINESS CONTRACT
  // ==========================================================================

  group('SearchBloc DeletePost — business contract', () {
    test('Successful deletion emits PostDeleteSuccess', () async {
      final result = await delete();

      expect(result, isA<PostDeleteSuccess>());
      expect(repository.deleteCalls, 1);
    });

    test('Correct post ID and category reach repository', () async {
      await delete();

      expect(repository.deleteArguments, {
        'postId': 101,
        'category': 'things',
      });
    });

    test('Deletion preserves active locale and translations', () async {
      final result = await delete() as PostDeleteSuccess;

      expect(result.currentLocale, 'pl');

      expect(
        result.uiTranslations['search.title'],
        'Wyszukiwanie',
      );
    });

    test('Delete failure emits SearchError', () async {
      repository.deleteFailure = Exception('Delete failed');

      final result = await delete();

      expect(result, isA<SearchError>());
      expect(bloc.currentLocale, 'pl');
    });

    test('Successful retry after failed deletion', () async {
      repository.deleteFailure = Exception('Temporary error');

      expect(await delete(), isA<SearchError>());

      repository.deleteFailure = null;

      expect(await delete(), isA<PostDeleteSuccess>());
      expect(repository.deleteCalls, 2);
    });
  });

  // ==========================================================================
  // CONCURRENCY — DUPLICATE MUTATION PROTECTION
  // ==========================================================================

  group('SearchBloc mutations — concurrency', () {
    test('Pending update prevents duplicate update request', () async {
      repository.updatePending = Completer<void>();

      final completed = update();

      await repository.updateStarted.future.timeout(timeout);

      bloc.add(updateEvent);

      await Future<void>.delayed(Duration.zero);

      repository.updatePending!.complete();

      await completed;
      await Future<void>.delayed(Duration.zero);

      expect(
        repository.updateCalls,
        1,
        reason: 'One pending update must not execute twice',
      );

      expect(bloc.state, isA<PostUpdateSuccess>());
    });

    test('Pending deletion prevents duplicate delete request', () async {
      repository.deletePending = Completer<void>();

      final completed = delete();

      await repository.deleteStarted.future.timeout(timeout);

      bloc.add(deleteEvent);

      await Future<void>.delayed(Duration.zero);

      repository.deletePending!.complete();

      await completed;
      await Future<void>.delayed(Duration.zero);

      expect(
        repository.deleteCalls,
        1,
        reason: 'One pending deletion must not execute twice',
      );

      expect(bloc.state, isA<PostDeleteSuccess>());
    });
  });
}
