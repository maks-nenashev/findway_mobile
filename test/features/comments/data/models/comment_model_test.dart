import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/comments/data/models/comment_model.dart';

void main() {
  // ==========================================================================
  // RAILS JSON CONTRACT
  // ==========================================================================

  group('CommentModel — Rails JSON contract', () {
    test('Parses complete Rails comment', () {
      final model = CommentModel.fromJson({
        'id': 101,
        'body': 'Test comment',
        'user': {
          'username': 'FindWayUser',
          'avatar_url': 'https://example.com/avatar.jpg',
        },
        'created_at_formatted': '21.12.2026',
        'permissions': {
          'can_edit': true,
          'can_delete': false,
        },
      });

      expect(model.id, 101);
      expect(model.body, 'Test comment');
      expect(model.username, 'FindWayUser');
      expect(
        model.avatarUrl,
        'https://example.com/avatar.jpg',
      );
      expect(model.createdAt, '21.12.2026');
      expect(model.canEdit, isTrue);
      expect(model.canDelete, isFalse);
    });

    test('String identifiers are supported', () {
      final model = CommentModel.fromJson({
        'id': '101',
      });

      expect(model.id, 101);
    });

    test('Missing fields use existing defaults', () {
      final model = CommentModel.fromJson({});

      expect(model.id, 0);
      expect(model.body, isEmpty);
      expect(model.username, 'User #?');
      expect(model.avatarUrl, isNull);
      expect(model.createdAt, isEmpty);
      expect(model.canEdit, isFalse);
      expect(model.canDelete, isFalse);
    });

    test('Invalid identifier uses existing fallback', () {
      final model = CommentModel.fromJson({
        'id': 'invalid',
      });

      expect(model.id, 0);
    });

    test('Unicode and multiline comment text are preserved', () {
      const body = 'Polska\nУкраїна\nČeská republika';

      final model = CommentModel.fromJson({
        'body': body,
      });

      expect(model.body, body);
    });
  });

  // ==========================================================================
  // AUTHOR COMPATIBILITY
  // ==========================================================================

  group('CommentModel — author metadata', () {
    test('Supports nested user', () {
      final model = CommentModel.fromJson({
        'user': {
          'username': 'CurrentUser',
        },
      });

      expect(model.username, 'CurrentUser');
    });

    test('Supports nested author fallback', () {
      final model = CommentModel.fromJson({
        'author': {
          'username': 'FallbackAuthor',
        },
      });

      expect(model.username, 'FallbackAuthor');
    });

    test('Nested user has priority over nested author', () {
      final model = CommentModel.fromJson({
        'user': {'username': 'CurrentUser'},
        'author': {'username': 'PreviousAuthor'},
      });

      expect(model.username, 'CurrentUser');
    });

    test('Malformed user object allows author fallback', () {
      final model = CommentModel.fromJson({
        'user': 'invalid',
        'author': {'username': 'ValidAuthor'},
      });

      expect(model.username, 'ValidAuthor');
    });

    test('Missing username falls back to user ID', () {
      final model = CommentModel.fromJson({
        'user_id': 75,
      });

      expect(model.username, 'User #75');
    });

    test('Username and avatar whitespace are trimmed', () {
      final model = CommentModel.fromJson({
        'user': {
          'username': '  TestUser  ',
          'avatar_url': '  https://example.com/avatar.jpg  ',
        },
      });

      expect(model.username, 'TestUser');

      expect(
        model.avatarUrl,
        'https://example.com/avatar.jpg',
      );
    });

    test('Supports legacy avatarUrl field', () {
      final model = CommentModel.fromJson({
        'author': {
          'username': 'User',
          'avatarUrl': 'https://example.com/legacy.jpg',
        },
      });

      expect(
        model.avatarUrl,
        'https://example.com/legacy.jpg',
      );
    });

    test('Blank avatar becomes null', () {
      final model = CommentModel.fromJson({
        'user': {
          'username': 'User',
          'avatar_url': '   ',
        },
      });

      expect(model.avatarUrl, isNull);
    });

    test('Blank username uses user ID fallback', () {
      final model = CommentModel.fromJson({
        'user_id': 42,
        'user': {
          'username': '   ',
        },
      });

      expect(model.username, 'User #42');
    });
  });

  // ==========================================================================
  // DATE COMPATIBILITY
  // ==========================================================================

  group('CommentModel — timestamps', () {
    test('Formatted timestamp has priority', () {
      final model = CommentModel.fromJson({
        'created_at_formatted': '21.12.2026',
        'created_at': '2026-12-21T12:00:00Z',
        'createdAt': 'legacy',
      });

      expect(model.createdAt, '21.12.2026');
    });

    test('Raw Rails timestamp remains supported', () {
      final model = CommentModel.fromJson({
        'created_at': '2026-12-21T12:00:00Z',
      });

      expect(
        model.createdAt,
        '2026-12-21T12:00:00Z',
      );
    });

    test('Legacy createdAt remains supported', () {
      final model = CommentModel.fromJson({
        'createdAt': 'Legacy date',
      });

      expect(model.createdAt, 'Legacy date');
    });
  });

  // ==========================================================================
  // PERMISSIONS
  // ==========================================================================

  group('CommentModel — permission contract', () {
    test('Supports canonical Rails permission fields', () {
      final model = CommentModel.fromJson({
        'permissions': {
          'can_edit': true,
          'can_delete': true,
        },
      });

      expect(model.canEdit, isTrue);
      expect(model.canDelete, isTrue);
    });

    test('Supports legacy camelCase permissions', () {
      final model = CommentModel.fromJson({
        'permissions': {
          'canEdit': true,
          'canDelete': true,
        },
      });

      expect(model.canEdit, isTrue);
      expect(model.canDelete, isTrue);
    });

    test('String true must not grant permissions', () {
      final model = CommentModel.fromJson({
        'permissions': {
          'can_edit': 'true',
          'can_delete': 'true',
        },
      });

      expect(model.canEdit, isFalse);
      expect(model.canDelete, isFalse);
    });

    test('Numeric values must not grant permissions', () {
      final model = CommentModel.fromJson({
        'permissions': {
          'can_edit': 1,
          'can_delete': 1,
        },
      });

      expect(model.canEdit, isFalse);
      expect(model.canDelete, isFalse);
    });

    test('Malformed permissions deny access', () {
      final model = CommentModel.fromJson({
        'permissions': 'invalid',
      });

      expect(model.canEdit, isFalse);
      expect(model.canDelete, isFalse);
    });
  });

  // ==========================================================================
  // CONFLICTING PERMISSIONS — FAIL CLOSED
  // ==========================================================================

  group('CommentModel — permission integrity', () {
    test('Null canonical permissions deny access', () {
      final model = CommentModel.fromJson({
        'permissions': {
          'can_edit': null,
          'canEdit': true,
          'can_delete': null,
          'canDelete': true,
        },
      });

      expect(model.canEdit, isFalse);
      expect(model.canDelete, isFalse);
    });

    test('Malformed canonical permissions deny access', () {
      for (final value in ['true', 1, [], {}]) {
        final model = CommentModel.fromJson({
          'permissions': {
            'can_edit': value,
            'canEdit': true,
            'can_delete': value,
            'canDelete': true,
          },
        });

        expect(model.canEdit, isFalse);
        expect(model.canDelete, isFalse);
      }
    });

    test('Explicit Rails edit denial overrides legacy permission', () {
      final model = CommentModel.fromJson({
        'permissions': {
          'can_edit': false,
          'canEdit': true,
        },
      });

      expect(model.canEdit, isFalse);
    });

    test('Explicit Rails delete denial overrides legacy permission', () {
      final model = CommentModel.fromJson({
        'permissions': {
          'can_delete': false,
          'canDelete': true,
        },
      });

      expect(model.canDelete, isFalse);
    });
  });
}
