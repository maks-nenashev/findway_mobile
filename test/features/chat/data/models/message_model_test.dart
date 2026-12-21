import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/chat/data/models/message_model.dart';

void main() {
  Map<String, dynamic> fixture() {
    return {
      'id': 101,
      'body': 'Test message',
      'sender_id': 42,
      'created_at': '2026-12-21T10:00:00Z',
      'read': true,
    };
  }

  // ==========================================================================
  // RAILS MESSAGE CONTRACT
  // ==========================================================================

  group('MessageModel — Rails JSON contract', () {
    test('Parses complete Rails message', () {
      final model = MessageModel.fromJson(fixture());

      expect(model.id, 101);
      expect(model.body, 'Test message');
      expect(model.senderId, 42);
      expect(model.isRead, isTrue);

      expect(
        model.createdAt.toUtc(),
        DateTime.utc(2026, 12, 21, 10),
      );
    });

    test('Missing or null body uses empty string', () {
      final missing = fixture()..remove('body');

      final explicitNull = fixture()..['body'] = null;

      expect(
        MessageModel.fromJson(missing).body,
        isEmpty,
      );

      expect(
        MessageModel.fromJson(explicitNull).body,
        isEmpty,
      );
    });

    test('International and multiline text is preserved', () {
      const body = 'Dzień dobry\nДобрий день\nGuten Tag\nBonjour';

      final model = MessageModel.fromJson(
        fixture()..['body'] = body,
      );

      expect(model.body, body);
    });

    test('Missing read flag defaults to false', () {
      final model = MessageModel.fromJson(
        fixture()..remove('read'),
      );

      expect(model.isRead, isFalse);
    });

    test('Boolean true marks message as read', () {
      final model = MessageModel.fromJson(
        fixture()..['read'] = true,
      );

      expect(model.isRead, isTrue);
    });

    test('Non-boolean values do not mark message as read', () {
      for (final value in [false, null, 1, 'true', [], {}]) {
        final model = MessageModel.fromJson(
          fixture()..['read'] = value,
        );

        expect(model.isRead, isFalse);
      }
    });
  });

  // ==========================================================================
  // REQUIRED IDENTITY AND TEMPORAL CONTRACT
  // ==========================================================================

  group('MessageModel — required fields', () {
    test('Missing message ID is rejected', () {
      final data = fixture()..remove('id');

      expect(
        () => MessageModel.fromJson(data),
        throwsA(isA<TypeError>()),
      );
    });

    test('Missing sender ID is rejected', () {
      final data = fixture()..remove('sender_id');

      expect(
        () => MessageModel.fromJson(data),
        throwsA(isA<TypeError>()),
      );
    });

    test('Invalid identifiers are not silently fabricated', () {
      for (final field in ['id', 'sender_id']) {
        for (final value in ['invalid', null, 12.5]) {
          final data = fixture()..[field] = value;

          expect(
            () => MessageModel.fromJson(data),
            throwsA(isA<TypeError>()),
          );
        }
      }
    });

    test('Invalid or missing timestamp is rejected', () {
      for (final value in ['invalid', '', null]) {
        final data = fixture()..['created_at'] = value;

        expect(
          () => MessageModel.fromJson(data),
          throwsA(isA<FormatException>()),
        );
      }
    });
  });

  // ==========================================================================
  // TIMESTAMP AND TIMEZONE CONSISTENCY
  // ==========================================================================

  group('MessageModel — timezone handling', () {
    test('Different timezone offsets preserve the same instant', () {
      final first = MessageModel.fromJson(
        fixture()..['created_at'] = '2026-12-21T10:00:00Z',
      );

      final second = MessageModel.fromJson(
        fixture()..['created_at'] = '2026-12-21T11:00:00+01:00',
      );

      expect(
        first.createdAt.isAtSameMomentAs(second.createdAt),
        isTrue,
      );
    });

    test('Message timestamp is available in local timezone', () {
      final model = MessageModel.fromJson(fixture());

      expect(model.createdAt.isUtc, isFalse);

      expect(
        model.createdAt.toUtc(),
        DateTime.utc(2026, 12, 21, 10),
      );
    });
  });

  // ==========================================================================
  // SERIALIZATION AND FUTURE CACHE CONTRACT
  // ==========================================================================

  group('MessageModel — serialization', () {
    test('Serialization preserves Rails field names and values', () {
      final model = MessageModel.fromJson(fixture());

      final json = model.toJson();

      expect(json['id'], 101);
      expect(json['body'], 'Test message');
      expect(json['sender_id'], 42);
      expect(json['read'], isTrue);
      expect(json['created_at'], isA<String>());
    });

    test('JSON round trip preserves message contents', () {
      final original = MessageModel.fromJson(fixture());

      final restored = MessageModel.fromJson(
        original.toJson(),
      );

      expect(restored.id, original.id);
      expect(restored.body, original.body);
      expect(restored.senderId, original.senderId);
      expect(restored.isRead, original.isRead);

      expect(
        restored.createdAt.isAtSameMomentAs(
          original.createdAt,
        ),
        isTrue,
      );
    });

    test('Serialized timestamp preserves canonical UTC instant', () {
      final model = MessageModel.fromJson(
        fixture()..['created_at'] = '2026-12-21T11:00:00+01:00',
      );

      expect(
        model.toJson()['created_at'],
        DateTime.utc(2026, 12, 21, 10).toIso8601String(),
      );
    });
  });
}
