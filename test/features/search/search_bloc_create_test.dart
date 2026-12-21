import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/injection_container.dart' as di;
import 'package:findway_mobile/features/search/domain/repositories/search_repository.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_state.dart';

// =============================================================================
// ISOLATED SEARCH REPOSITORY
// =============================================================================

class FakeCreateRepository extends Fake implements SearchRepository {
  int calls = 0;

  Map<String, dynamic> arguments = {};

  Map<String, dynamic> response = {
    'success': true,
    'id': 101,
  };

  Object? failure;

  Completer<Map<String, dynamic>>? pending;

  final started = Completer<void>();

  @override
  Future<Map<String, dynamic>> createPost({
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
    required List<String> imagePaths,
  }) async {
    calls++;

    arguments = {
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
      'imagePaths': imagePaths,
    };

    if (!started.isCompleted) {
      started.complete();
    }

    final error = failure;

    if (error != null) {
      throw error;
    }

    if (pending != null) {
      return pending!.future;
    }

    return response;
  }
}

// =============================================================================
// SEARCH BLOC — ACTIVE POST CREATION
// =============================================================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeCreateRepository repository;
  late SearchBloc bloc;

  const timeout = Duration(seconds: 3);

  const event = CreatePost(
    category: 'things',
    title: 'Lost item',
    text: 'Item description',
    localId: 25,
    choiceId: 1,
    catId: 7,
    latitude: 51.7592,
    longitude: 19.456,
    address: 'Lodz',
    animalMetadata: {
      'chip_number': '001234567890123',
    },
    thingMetadata: {
      'serial_number': 'SN001',
      'imei': '001234567890123',
    },
    locale: 'pl',
    imagePaths: ['first.jpg', 'second.jpg'],
  );

  setUp(() async {
    await di.sl.reset();

    SharedPreferences.setMockInitialValues({
      'locale': 'pl',
    });

    final prefs = await SharedPreferences.getInstance();

    di.sl.registerSingleton<di.LocaleRepository>(
      di.LocaleRepository(prefs),
    );

    repository = FakeCreateRepository();

    bloc = SearchBloc(
      repository: repository,
      initialLocale: 'pl',
    );
  });

  tearDown(() async {
    final pending = repository.pending;

    if (pending != null && !pending.isCompleted) {
      pending.complete({
        'success': true,
        'id': 101,
      });
    }

    await bloc.close();
    await di.sl.reset();
  });

  Future<SearchState> create([
    CreatePost request = event,
  ]) {
    final completed = bloc.stream
        .firstWhere(
          (state) => state is PostCreateSuccess || state is PostCreateError,
        )
        .timeout(timeout);

    bloc.add(request);

    return completed;
  }

  // ==========================================================================
  // SUCCESSFUL CREATION
  // ==========================================================================

  group('SearchBloc CreatePost — success', () {
    test('Successful creation emits PostCreateSuccess', () async {
      final state = await create();

      expect(state, isA<PostCreateSuccess>());
      expect(repository.calls, 1);
    });

    test('Success preserves post ID, category and locale', () async {
      final state = await create() as PostCreateSuccess;

      expect(state.postId, 101);
      expect(state.category, 'things');
      expect(state.currentLocale, 'pl');
    });

    test('All publication parameters reach repository', () async {
      await create();

      expect(repository.arguments, {
        'category': 'things',
        'title': 'Lost item',
        'text': 'Item description',
        'localId': 25,
        'choiceId': 1,
        'catId': 7,
        'latitude': 51.7592,
        'longitude': 19.456,
        'address': 'Lodz',
        'animalMetadata': {
          'chip_number': '001234567890123',
        },
        'thingMetadata': {
          'serial_number': 'SN001',
          'imei': '001234567890123',
        },
        'locale': 'pl',
        'imagePaths': ['first.jpg', 'second.jpg'],
      });
    });

    test('Optional fields remain absent when not provided', () async {
      await create(
        const CreatePost(
          category: 'people',
          title: 'Record',
          text: 'Description',
          localId: 25,
          choiceId: 1,
          locale: 'pl',
          imagePaths: [],
        ),
      );

      for (final field in [
        'catId',
        'latitude',
        'longitude',
        'address',
        'animalMetadata',
        'thingMetadata',
      ]) {
        expect(repository.arguments[field], isNull);
      }

      expect(repository.arguments['imagePaths'], isEmpty);
    });
  });

  // ==========================================================================
  // RAILS VALIDATION AND ERROR HANDLING
  // ==========================================================================

  group('SearchBloc CreatePost — errors', () {
    test('Rails validation errors are preserved', () async {
      repository.response = {
        'success': false,
        'errors': [
          'Title is required',
          'Location is required',
        ],
      };

      final state = await create() as PostCreateError;

      expect(
        state.error,
        'Title is required, Location is required',
      );

      expect(state.currentLocale, 'pl');
    });

    test('Missing error list uses existing fallback', () async {
      repository.response = {
        'success': false,
      };

      final state = await create() as PostCreateError;

      expect(state.error, 'Creation failed');
    });

    test('Repository exception emits PostCreateError', () async {
      repository.failure = Exception('Network failure');

      final state = await create();

      expect(state, isA<PostCreateError>());
    });

    test('Response without post ID cannot report success', () async {
      repository.response = {
        'success': true,
      };

      final state = await create();

      expect(state, isA<PostCreateError>());
    });

    test('Successful retry after creation failure', () async {
      repository.failure = Exception('Temporary error');

      expect(await create(), isA<PostCreateError>());

      repository.failure = null;

      final result = await create();

      expect(result, isA<PostCreateSuccess>());
      expect(repository.calls, 2);
    });

    test('HTTP 422 preserves original Rails validation errors', () async {
      final options = RequestOptions(
        path: '/api/v1/posts',
      );

      repository.failure = DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(
          requestOptions: options,
          statusCode: 422,
          data: {
            'errors': [
              'Title is required',
              'Location is required',
            ],
          },
        ),
        error: 'Failed to create post (HTTP 422)',
      );

      final state = await create() as PostCreateError;

      expect(
        state.error,
        'Title is required, Location is required',
      );
    });
  });

  // ==========================================================================
  // CONCURRENCY — DUPLICATE PUBLICATION
  // ==========================================================================

  group('SearchBloc CreatePost — concurrency', () {
    test('New publication is allowed after successful completion', () async {
      final first = await create() as PostCreateSuccess;

      expect(first.postId, 101);

      repository.response = {
        'success': true,
        'id': 102,
      };

      final second = await create() as PostCreateSuccess;

      expect(second.postId, 102);
      expect(repository.calls, 2);
    });

    test('Pending creation must not start a duplicate request', () async {
      repository.pending = Completer<Map<String, dynamic>>();

      final completed = create();

      await repository.started.future.timeout(timeout);

      // Simulate a second submission while the first is pending.
      bloc.add(event);

      await Future<void>.delayed(Duration.zero);

      repository.pending!.complete({
        'success': true,
        'id': 101,
      });

      await completed;

      await Future<void>.delayed(Duration.zero);

      expect(
        repository.calls,
        1,
        reason: 'One pending publication must not create two posts',
      );

      expect(bloc.state, isA<PostCreateSuccess>());
    });
  });
}
