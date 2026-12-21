// =============================================================================
// SAFE OPTIONAL DASHBOARD COLLECTIONS
// =============================================================================
//
// Invalid optional collection entries must not prevent the user
// from accessing the rest of the profile.
//
List<T> _parseOptionalList<T>(
  dynamic value,
  T Function(Map<String, dynamic>) parser,
) {
  if (value is! List) {
    return <T>[];
  }

  return value.whereType<Map<String, dynamic>>().map(parser).toList();
}

// 1. ГЛАВНЫЙ КЛАСС
class DashboardModel {
  final UserInfo user;
  final UserStats stats;
  final List<AdsSection> sections;

  DashboardModel({
    required this.user,
    required this.stats,
    required this.sections,
  });

  DashboardModel copyWith({
    UserInfo? user,
    UserStats? stats,
    List<AdsSection>? sections,
  }) {
    return DashboardModel(
      user: user ?? this.user,
      stats: stats ?? this.stats,
      sections: sections ?? this.sections,
    );
  }

  factory DashboardModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return DashboardModel.empty();
    return DashboardModel(
      user: UserInfo.fromJson(json['user']),
      stats: UserStats.fromJson(
        json['stats'] is Map<String, dynamic>
            ? json['stats'] as Map<String, dynamic>
            : null,
      ),
      sections: _parseOptionalList(
        json['ads_sections'],
        AdsSection.fromJson,
      ),
    );
  }

  factory DashboardModel.empty() => DashboardModel(
        user: UserInfo.empty(),
        stats: UserStats.empty(),
        sections: [],
      );
}

// 2. ИНФОРМАЦИЯ О ПОЛЬЗОВАТЕЛЕ
class UserInfo {
  final int id;
  final String username;
  final String email;
  final String? avatarUrl;
  final String? role;
  final String? createdAt;

  UserInfo({
    required this.id,
    required this.username,
    required this.email,
    this.avatarUrl,
    this.role,
    this.createdAt,
  });

  UserInfo copyWith({
    int? id,
    String? username,
    String? email,
    String? avatarUrl,
    bool clearAvatarUrl = false,
    String? role,
    String? createdAt,
  }) {
    return UserInfo(
      id: id ?? this.id,
      username: username ?? this.username,
      email: email ?? this.email,
      avatarUrl: clearAvatarUrl ? null : (avatarUrl ?? this.avatarUrl),
      role: role ?? this.role,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  factory UserInfo.empty() => UserInfo(id: 0, username: 'Guest', email: '');

  factory UserInfo.fromJson(Map<String, dynamic>? json) {
    if (json == null) return UserInfo.empty();
    return UserInfo(
      id: json['id'] ?? 0,
      username: json['username'] ?? 'Unknown',
      email: json['email'] ?? '',
      avatarUrl: json['avatar_url'],
      role: json['role'],
      createdAt: json['created_at'],
    );
  }
}

// 3. СТАТИСТИКА
class UserStats {
  final int totalAds;
  final int unreadMessages;

  UserStats({required this.totalAds, required this.unreadMessages});

  factory UserStats.empty() => UserStats(totalAds: 0, unreadMessages: 0);

  factory UserStats.fromJson(Map<String, dynamic>? json) {
    if (json == null) return UserStats.empty();
    return UserStats(
      totalAds: json['total_ads'] ?? 0,
      unreadMessages: json['unread_messages'] ?? 0,
    );
  }
}

// 4. СЕКЦИИ ОБЪЯВЛЕНИЙ
class AdsSection {
  final String category;
  final String title;
  final List<AdItem> items;

  AdsSection(
      {required this.category, required this.title, required this.items});

  factory AdsSection.fromJson(Map<String, dynamic>? json) {
    if (json == null) return AdsSection(category: '', title: '', items: []);
    return AdsSection(
      category: json['category'] ?? '',
      title: json['title'] ?? '',
      items: _parseOptionalList(
        json['items'],
        AdItem.fromJson,
      ),
    );
  }
}

// 5. КОНКРЕТНОЕ ОБЪЯВЛЕНИЕ
class AdItem {
  final int id;
  final String title;
  final String? imageUrl;

  AdItem({required this.id, required this.title, this.imageUrl});

  factory AdItem.fromJson(Map<String, dynamic>? json) {
    if (json == null) return AdItem(id: 0, title: '');
    return AdItem(
      id: json['id'] ?? 0,
      title: json['title'] ?? '',
      imageUrl: json['image_url'],
    );
  }
}
