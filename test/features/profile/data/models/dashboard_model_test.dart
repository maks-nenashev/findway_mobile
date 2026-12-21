import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/profile/data/models/dashboard_model.dart';

void main() {
  // ==========================================================================
  // DASHBOARD — RAILS CONTRACT
  // ==========================================================================

  group('DashboardModel — Rails JSON contract', () {
    test('Parses complete dashboard', () {
      final dashboard = DashboardModel.fromJson({
        'user': {
          'id': 42,
          'username': 'FindWayUser',
          'email': 'user@example.com',
          'avatar_url': 'https://example.com/avatar.jpg',
          'role': 'user',
          'created_at': '2026-01-01',
        },
        'stats': {
          'total_ads': 15,
          'unread_messages': 3,
        },
        'ads_sections': [
          {
            'category': 'people',
            'title': 'People',
            'items': [
              {
                'id': 101,
                'title': 'Missing person',
                'image_url': 'https://example.com/person.jpg',
              },
            ],
          },
        ],
      });

      expect(dashboard.user.id, 42);
      expect(dashboard.user.username, 'FindWayUser');
      expect(dashboard.user.email, 'user@example.com');

      expect(
        dashboard.user.avatarUrl,
        'https://example.com/avatar.jpg',
      );

      expect(dashboard.user.role, 'user');
      expect(dashboard.user.createdAt, '2026-01-01');

      expect(dashboard.stats.totalAds, 15);
      expect(dashboard.stats.unreadMessages, 3);

      expect(dashboard.sections, hasLength(1));

      final section = dashboard.sections.single;

      expect(section.category, 'people');
      expect(section.items.single.id, 101);
      expect(section.items.single.title, 'Missing person');
      expect(
        section.items.single.imageUrl,
        'https://example.com/person.jpg',
      );
    });

    test('Null dashboard uses existing empty model', () {
      final dashboard = DashboardModel.fromJson(null);

      expect(dashboard.user.id, 0);
      expect(dashboard.user.username, 'Guest');
      expect(dashboard.stats.totalAds, 0);
      expect(dashboard.stats.unreadMessages, 0);
      expect(dashboard.sections, isEmpty);
    });

    test('Missing optional sections use defaults', () {
      final dashboard = DashboardModel.fromJson({
        'user': {
          'id': 42,
          'username': 'User',
        },
      });

      expect(dashboard.user.id, 42);
      expect(dashboard.stats.totalAds, 0);
      expect(dashboard.sections, isEmpty);
    });

    test('All category sections preserve ordering', () {
      final dashboard = DashboardModel.fromJson({
        'ads_sections': [
          {'category': 'people'},
          {'category': 'animals'},
          {'category': 'things'},
        ],
      });

      expect(
        dashboard.sections.map((section) => section.category).toList(),
        ['people', 'animals', 'things'],
      );
    });

    test('International section and item titles are preserved', () {
      final dashboard = DashboardModel.fromJson({
        'ads_sections': [
          {
            'category': 'people',
            'title': 'Zaginione osoby',
            'items': [
              {
                'id': 101,
                'title': 'Зникла людина — Łódź',
              },
            ],
          },
        ],
      });

      expect(
        dashboard.sections.single.title,
        'Zaginione osoby',
      );

      expect(
        dashboard.sections.single.items.single.title,
        'Зникла людина — Łódź',
      );
    });
  });

  // ==========================================================================
  // USER INFO
  // ==========================================================================

  group('UserInfo — model contract', () {
    test('Missing user fields use existing defaults', () {
      final user = UserInfo.fromJson({});

      expect(user.id, 0);
      expect(user.username, 'Unknown');
      expect(user.email, isEmpty);
      expect(user.avatarUrl, isNull);
      expect(user.role, isNull);
      expect(user.createdAt, isNull);
    });

    test('copyWith updates avatar without changing identity', () {
      final original = UserInfo(
        id: 42,
        username: 'User',
        email: 'user@example.com',
        avatarUrl: 'old.jpg',
        role: 'user',
        createdAt: '2026-01-01',
      );

      final updated = original.copyWith(
        avatarUrl: 'new.jpg',
      );

      expect(updated.avatarUrl, 'new.jpg');
      expect(updated.id, 42);
      expect(updated.username, 'User');
      expect(updated.email, 'user@example.com');
      expect(updated.role, 'user');
      expect(updated.createdAt, '2026-01-01');

      expect(original.avatarUrl, 'old.jpg');
    });

    test('Missing avatar argument preserves current avatar', () {
      final user = UserInfo(
        id: 42,
        username: 'User',
        email: '',
        avatarUrl: 'old.jpg',
      );

      final updated = user.copyWith(
        username: 'UpdatedUser',
      );

      expect(updated.avatarUrl, 'old.jpg');
      expect(updated.username, 'UpdatedUser');
    });

    test('Explicit clear removes avatar', () {
      final original = UserInfo(
        id: 42,
        username: 'User',
        email: '',
        avatarUrl: 'old.jpg',
      );

      final updated = original.copyWith(
        clearAvatarUrl: true,
      );

      expect(updated.avatarUrl, isNull);
      expect(original.avatarUrl, 'old.jpg');
    });

    test('Clear avatar flag has priority over new URL', () {
      final user = UserInfo(
        id: 42,
        username: 'User',
        email: '',
        avatarUrl: 'old.jpg',
      );

      final updated = user.copyWith(
        avatarUrl: 'new.jpg',
        clearAvatarUrl: true,
      );

      expect(updated.avatarUrl, isNull);
    });
  });

  // ==========================================================================
  // DASHBOARD STATE PRESERVATION
  // ==========================================================================

  group('DashboardModel — copyWith contract', () {
    test('Avatar update preserves statistics and advertisements', () {
      final original = DashboardModel.fromJson({
        'user': {
          'id': 42,
          'username': 'User',
          'avatar_url': 'old.jpg',
        },
        'stats': {
          'total_ads': 10,
          'unread_messages': 3,
        },
        'ads_sections': [
          {
            'category': 'things',
            'items': [
              {'id': 101, 'title': 'Lost phone'},
            ],
          },
        ],
      });

      final updated = original.copyWith(
        user: original.user.copyWith(
          avatarUrl: 'new.jpg',
        ),
      );

      expect(updated.user.avatarUrl, 'new.jpg');

      expect(updated.stats, same(original.stats));
      expect(updated.sections, same(original.sections));

      expect(updated.stats.totalAds, 10);
      expect(updated.stats.unreadMessages, 3);
      expect(updated.sections.single.items.single.id, 101);

      expect(original.user.avatarUrl, 'old.jpg');
    });

    test('Statistics can be replaced independently', () {
      final original = DashboardModel.empty();

      final updated = original.copyWith(
        stats: UserStats(
          totalAds: 5,
          unreadMessages: 2,
        ),
      );

      expect(updated.user, same(original.user));
      expect(updated.sections, same(original.sections));
      expect(updated.stats.totalAds, 5);
      expect(updated.stats.unreadMessages, 2);
    });
  });

  // ==========================================================================
  // STATISTICS AND ADVERTISEMENT MODELS
  // ==========================================================================

  group('DashboardModel — nested models', () {
    test('Missing statistics use zero counts', () {
      final stats = UserStats.fromJson({});

      expect(stats.totalAds, 0);
      expect(stats.unreadMessages, 0);
    });

    test('Missing advertisement items use empty list', () {
      final section = AdsSection.fromJson({
        'category': 'animals',
      });

      expect(section.items, isEmpty);
    });

    test('Advertisement image URL is optional', () {
      final item = AdItem.fromJson({
        'id': 101,
        'title': 'Record',
      });

      expect(item.id, 101);
      expect(item.title, 'Record');
      expect(item.imageUrl, isNull);
    });
  });

  // ==========================================================================
  // RESILIENCE — MALFORMED OPTIONAL DASHBOARD DATA
  // ==========================================================================

  group('DashboardModel — malformed optional data', () {
    test('Malformed advertisement sections do not hide user profile', () {
      final dashboard = DashboardModel.fromJson({
        'user': {
          'id': 42,
          'username': 'User',
        },
        'ads_sections': {'unexpected': 'object'},
      });

      expect(dashboard.user.id, 42);
      expect(dashboard.sections, isEmpty);
    });

    test('Invalid section entries are ignored', () {
      final dashboard = DashboardModel.fromJson({
        'ads_sections': [
          {'category': 'people'},
          null,
          'invalid',
          123,
          {'category': 'things'},
        ],
      });

      expect(
        dashboard.sections.map((section) => section.category).toList(),
        ['people', 'things'],
      );
    });

    test('Malformed section items do not invalidate section', () {
      final section = AdsSection.fromJson({
        'category': 'animals',
        'items': {'unexpected': 'object'},
      });

      expect(section.category, 'animals');
      expect(section.items, isEmpty);
    });

    test('Invalid advertisement entries are ignored', () {
      final section = AdsSection.fromJson({
        'category': 'things',
        'items': [
          {'id': 101, 'title': 'Valid'},
          null,
          'invalid',
          123,
          {'id': 202, 'title': 'Another valid'},
        ],
      });

      expect(
        section.items.map((item) => item.id).toList(),
        [101, 202],
      );
    });

    test('Malformed optional statistics do not hide profile', () {
      final dashboard = DashboardModel.fromJson({
        'user': {
          'id': 42,
          'username': 'User',
        },
        'stats': 'invalid',
      });

      expect(dashboard.user.id, 42);
      expect(dashboard.stats.totalAds, 0);
      expect(dashboard.stats.unreadMessages, 0);
    });
  });
}
