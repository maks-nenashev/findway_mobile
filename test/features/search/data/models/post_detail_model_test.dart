import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/search/data/models/post_detail_model.dart';

void main() {
  // ==========================================================================
  // ROOT MODEL — RAILS API CONTRACT
  // ==========================================================================

  group('PostDetailModel — Rails JSON contract', () {
    test('Parses complete Rails response', () {
      final model = PostDetailModel.fromJson({
        'id': 101,
        'title': 'Missing person',
        'text': 'Description',
        'category': 'people',
        'created_at_formatted': '21.12.2026',
        'local': 'Lodz',
        'address': 'Piotrkowska',
        'lat': 51.7592,
        'lng': 19.456,
        'images': ['https://example.com/image.jpg'],
        'author': {
          'id': 7,
          'username': 'TestUser',
          'avatar_url': 'https://example.com/avatar.jpg',
        },
        'comments': [
          {
            'id': 201,
            'body': 'Test comment',
            'user': {'username': 'CommentUser'},
          },
        ],
        'permissions': {
          'can_edit': true,
          'can_delete': false,
        },
      });

      expect(model.id, 101);
      expect(model.title, 'Missing person');
      expect(model.text, 'Description');
      expect(model.category, 'people');
      expect(model.createdAt, '21.12.2026');
      expect(model.local, 'Lodz');
      expect(model.address, 'Piotrkowska');
      expect(model.lat, 51.7592);
      expect(model.lng, 19.456);
      expect(model.images, hasLength(1));
      expect(model.author.id, 7);
      expect(model.author.username, 'TestUser');
      expect(model.comments.single.id, 201);
      expect(model.permissions.canEdit, isTrue);
      expect(model.permissions.canDelete, isFalse);
    });

    test('Missing fields use safe defaults', () {
      final model = PostDetailModel.fromJson({});

      expect(model.id, 0);
      expect(model.title, isEmpty);
      expect(model.text, isEmpty);
      expect(model.category, isNull);
      expect(model.createdAt, isEmpty);
      expect(model.local, isEmpty);
      expect(model.address, isEmpty);
      expect(model.lat, isNull);
      expect(model.lng, isNull);
      expect(model.images, isEmpty);
      expect(model.comments, isEmpty);
      expect(model.animalMetadata, isEmpty);
      expect(model.thingMetadata, isEmpty);
      expect(model.author.username, 'Guest');
      expect(model.permissions.canEdit, isFalse);
      expect(model.permissions.canDelete, isFalse);
    });

    test('Explicit null optional fields are supported', () {
      final model = PostDetailModel.fromJson({
        'images': null,
        'comments': null,
        'author': null,
        'permissions': null,
        'animal_metadata': null,
        'thing_metadata': null,
      });

      expect(model.images, isEmpty);
      expect(model.comments, isEmpty);
      expect(model.author.username, 'Guest');
      expect(model.permissions.canEdit, isFalse);
      expect(model.animalMetadata, isEmpty);
      expect(model.thingMetadata, isEmpty);
    });

    test('Preserves multiline text and international characters', () {
      const text = 'Zaginiona osoba\nЗникла людина\nČeská republika';

      final model = PostDetailModel.fromJson({'text': text});

      expect(model.text, text);
    });
  });

  // ==========================================================================
  // ALTERNATIVE RAILS FIELD NAMES
  // ==========================================================================

  group('PostDetailModel — legacy API compatibility', () {
    test('Category has priority over alternative keys', () {
      final model = PostDetailModel.fromJson({
        'category': 'people',
        'type': 'animals',
        'commentable_type': 'things',
      });

      expect(model.category, 'people');
    });

    test('Supports type as category fallback', () {
      final model = PostDetailModel.fromJson({
        'type': 'animals',
      });

      expect(model.category, 'animals');
    });

    test('Supports commentable_type as category fallback', () {
      final model = PostDetailModel.fromJson({
        'commentable_type': 'Thing',
      });

      expect(model.category, 'Thing');
    });

    test('Formatted date has priority', () {
      final model = PostDetailModel.fromJson({
        'created_at_formatted': '21.12.2026',
        'created_at': '2026-12-21T12:00:00Z',
      });

      expect(model.createdAt, '21.12.2026');
    });

    test('Supports raw Rails timestamp', () {
      final model = PostDetailModel.fromJson({
        'created_at': '2026-12-21T12:00:00Z',
      });

      expect(model.createdAt, '2026-12-21T12:00:00Z');
    });
  });

  // ==========================================================================
  // POSTGIS COORDINATES
  // ==========================================================================

  group('PostDetailModel — geographic coordinates', () {
    test('Supports numeric coordinates', () {
      final model = PostDetailModel.fromJson({
        'lat': 51.7592,
        'lng': 19.456,
      });

      expect(model.lat, 51.7592);
      expect(model.lng, 19.456);
    });

    test('Supports string coordinates', () {
      final model = PostDetailModel.fromJson({
        'lat': '51.7592',
        'lng': '19.456',
      });

      expect(model.lat, 51.7592);
      expect(model.lng, 19.456);
    });

    test('Supports latitude and longitude aliases', () {
      final model = PostDetailModel.fromJson({
        'latitude': '51.7592',
        'longitude': '19.456',
      });

      expect(model.lat, 51.7592);
      expect(model.lng, 19.456);
    });

    test('Zero coordinates remain valid', () {
      final model = PostDetailModel.fromJson({
        'lat': 0,
        'lng': 0,
      });

      expect(model.lat, 0.0);
      expect(model.lng, 0.0);
    });

    test('Negative coordinates remain valid', () {
      final model = PostDetailModel.fromJson({
        'lat': -33.8688,
        'lng': -70.6693,
      });

      expect(model.lat, -33.8688);
      expect(model.lng, -70.6693);
    });

    test('Invalid coordinate strings return null', () {
      final model = PostDetailModel.fromJson({
        'lat': 'invalid',
        'lng': '',
      });

      expect(model.lat, isNull);
      expect(model.lng, isNull);
    });
  });

  // ==========================================================================
  // JSONB METADATA
  // ==========================================================================

  group('PostDetailModel — JSONB metadata', () {
    test('Animal metadata preserves identification fields', () {
      final model = PostDetailModel.fromJson({
        'animal_metadata': {
          'chip_number': '001234567890123',
          'passport_number': 'PL12345',
          'insurance_policy_id': 'INS-001',
        },
      });

      expect(
        model.animalMetadata['chip_number'],
        '001234567890123',
      );
      expect(model.animalMetadata['passport_number'], 'PL12345');
      expect(model.animalMetadata['insurance_policy_id'], 'INS-001');
    });

    test('Thing metadata preserves identification fields', () {
      final model = PostDetailModel.fromJson({
        'thing_metadata': {
          'brand_model': 'Test vehicle',
          'vin': 'TESTVIN1234567890',
          'license_plate': 'EL12345',
          'imei': '001234567890123',
          'serial_number': 'SN001',
        },
      });

      expect(model.thingMetadata['brand_model'], 'Test vehicle');
      expect(model.thingMetadata['vin'], 'TESTVIN1234567890');
      expect(model.thingMetadata['license_plate'], 'EL12345');
      expect(model.thingMetadata['imei'], '001234567890123');
      expect(model.thingMetadata['serial_number'], 'SN001');
    });

    test('Legacy things_metadata remains supported', () {
      final model = PostDetailModel.fromJson({
        'things_metadata': {'serial_number': 'LEGACY001'},
      });

      expect(model.thingMetadata['serial_number'], 'LEGACY001');
    });

    test('Canonical thing_metadata has priority', () {
      final model = PostDetailModel.fromJson({
        'thing_metadata': {'serial_number': 'CURRENT'},
        'things_metadata': {'serial_number': 'LEGACY'},
      });

      expect(model.thingMetadata['serial_number'], 'CURRENT');
    });

    test('Unknown metadata fields are preserved', () {
      final model = PostDetailModel.fromJson({
        'thing_metadata': {
          'custom_field': 'Custom value',
          'nested': {'enabled': true},
          'quantity': 0,
          'verified': false,
        },
      });

      expect(model.thingMetadata['custom_field'], 'Custom value');
      expect(model.thingMetadata['nested'], {'enabled': true});
      expect(model.thingMetadata['quantity'], 0);
      expect(model.thingMetadata['verified'], isFalse);
    });

    test('Malformed metadata uses empty maps', () {
      final model = PostDetailModel.fromJson({
        'animal_metadata': 'invalid',
        'thing_metadata': [],
      });

      expect(model.animalMetadata, isEmpty);
      expect(model.thingMetadata, isEmpty);
    });

    test('Metadata is independent of source map mutations', () {
      final metadata = <String, dynamic>{
        'serial_number': 'ORIGINAL',
      };

      final model = PostDetailModel.fromJson({
        'thing_metadata': metadata,
      });

      metadata['serial_number'] = 'MODIFIED';

      expect(model.thingMetadata['serial_number'], 'ORIGINAL');
    });
  });

  // ==========================================================================
  // AUTHOR MODEL
  // ==========================================================================

  group('AuthorModel — serialization', () {
    test('Parses author identity and avatar', () {
      final author = AuthorModel.fromJson({
        'id': 42,
        'username': 'FindWayUser',
        'avatar_url': 'https://example.com/avatar.jpg',
      });

      expect(author.id, 42);
      expect(author.username, 'FindWayUser');
      expect(author.avatarUrl, 'https://example.com/avatar.jpg');
    });

    test('Missing author fields use guest defaults', () {
      final author = AuthorModel.fromJson({});

      expect(author.id, 0);
      expect(author.username, 'Guest');
      expect(author.avatarUrl, isNull);
    });
  });

  // ==========================================================================
  // COMMENT MODEL
  // ==========================================================================

  group('CommentModel — Rails compatibility', () {
    test('Extracts username from nested user', () {
      final comment = CommentModel.fromJson({
        'id': 1,
        'body': 'Comment body',
        'user': {
          'username': 'UserOne',
          'avatar_url': 'https://example.com/user.jpg',
        },
      });

      expect(comment.username, 'UserOne');
      expect(comment.body, 'Comment body');
      expect(comment.avatarUrl, 'https://example.com/user.jpg');
    });

    test('Supports nested author fallback', () {
      final comment = CommentModel.fromJson({
        'author': {'username': 'AuthorOne'},
      });

      expect(comment.username, 'AuthorOne');
    });

    test('Nested user has priority over author', () {
      final comment = CommentModel.fromJson({
        'user': {'username': 'Current'},
        'author': {'username': 'Fallback'},
      });

      expect(comment.username, 'Current');
    });

    test('Missing username falls back to user ID', () {
      final comment = CommentModel.fromJson({
        'user_id': 75,
      });

      expect(comment.username, 'User #75');
    });

    test('Formatted comment date has priority', () {
      final comment = CommentModel.fromJson({
        'created_at_formatted': '21.12.2026',
        'created_at': '2026-12-21T12:00:00Z',
      });

      expect(comment.createdAt, '21.12.2026');
    });

    test('Nested permissions allow comment deletion', () {
      final comment = CommentModel.fromJson({
        'permissions': {'can_delete': true},
      });

      expect(comment.canDelete, isTrue);
    });

    test('Supports legacy comment permission', () {
      final comment = CommentModel.fromJson({
        'can_delete': true,
      });

      expect(comment.canDelete, isTrue);
    });

    test('Nested denial overrides legacy permission', () {
      final comment = CommentModel.fromJson({
        'permissions': {'can_delete': false},
        'can_delete': true,
      });

      expect(comment.canDelete, isFalse);
    });
  });

  // ==========================================================================
  // PERMISSIONS — FAIL CLOSED
  // ==========================================================================

  group('PermissionsModel — strict access flags', () {
    test('Explicit boolean grants permission', () {
      final permissions = PermissionsModel.fromJson({
        'can_edit': true,
        'can_delete': true,
      });

      expect(permissions.canEdit, isTrue);
      expect(permissions.canDelete, isTrue);
    });

    test('Missing permissions deny access', () {
      final permissions = PermissionsModel.fromJson({});

      expect(permissions.canEdit, isFalse);
      expect(permissions.canDelete, isFalse);
    });

    test('String true must not grant access', () {
      final permissions = PermissionsModel.fromJson({
        'can_edit': 'true',
        'can_delete': 'true',
      });

      expect(permissions.canEdit, isFalse);
      expect(permissions.canDelete, isFalse);
    });

    test('Numeric values must not grant access', () {
      final permissions = PermissionsModel.fromJson({
        'can_edit': 1,
        'can_delete': 1,
      });

      expect(permissions.canEdit, isFalse);
      expect(permissions.canDelete, isFalse);
    });
  });

  // ==========================================================================
  // EQUATABLE — STATE COMPARISON
  // ==========================================================================

  group('PostDetailModel — value equality', () {
    test('Identical JSON produces equal models', () {
      final first = PostDetailModel.fromJson({
        'id': 101,
        'title': 'Record',
        'thing_metadata': {'serial_number': 'SN001'},
        'images': ['https://example.com/image.jpg'],
      });

      final second = PostDetailModel.fromJson({
        'id': 101,
        'title': 'Record',
        'thing_metadata': {'serial_number': 'SN001'},
        'images': ['https://example.com/image.jpg'],
      });

      expect(first, equals(second));
      expect(first.hashCode, second.hashCode);
    });

    test('Different coordinates produce unequal models', () {
      final first = PostDetailModel.fromJson({
        'id': 101,
        'lat': 51.0,
      });

      final second = PostDetailModel.fromJson({
        'id': 101,
        'lat': 52.0,
      });

      expect(first, isNot(equals(second)));
    });

    test('Changed permissions produce unequal models', () {
      final first = PostDetailModel.fromJson({
        'id': 101,
        'permissions': {'can_edit': true},
      });

      final second = PostDetailModel.fromJson({
        'id': 101,
        'permissions': {'can_edit': false},
      });

      expect(first, isNot(equals(second)));
    });

    test('Changed JSONB metadata produces unequal models', () {
      final first = PostDetailModel.fromJson({
        'id': 101,
        'thing_metadata': {'serial_number': 'A'},
      });

      final second = PostDetailModel.fromJson({
        'id': 101,
        'thing_metadata': {'serial_number': 'B'},
      });

      expect(first, isNot(equals(second)));
    });
  });

  // ==========================================================================
  // RESILIENCE — PROPOSED MALFORMED OPTIONAL DATA CONTRACT
  // ==========================================================================

  group('PostDetailModel — malformed optional data', () {
    test('Invalid image entries do not crash post details', () {
      final model = PostDetailModel.fromJson({
        'images': [
          'https://example.com/valid.jpg',
          null,
          123,
        ],
      });

      expect(model.images, ['https://example.com/valid.jpg']);
    });

    test('Non-list images do not crash post details', () {
      final model = PostDetailModel.fromJson({
        'images': {'unexpected': 'value'},
      });

      expect(model.images, isEmpty);
    });

    test('Non-list comments do not crash post details', () {
      final model = PostDetailModel.fromJson({
        'comments': {'unexpected': 'value'},
      });

      expect(model.comments, isEmpty);
    });

    test('Invalid comment entries are ignored', () {
      final model = PostDetailModel.fromJson({
        'comments': [
          {'id': 101, 'body': 'Valid comment'},
          null,
          'invalid',
          123,
        ],
      });

      expect(model.comments, hasLength(1));
      expect(model.comments.single.id, 101);
    });
  });
}
