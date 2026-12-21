class CommentModel {
  final int id;
  final String body;
  final String username;
  final String? avatarUrl;
  final String createdAt;
  final bool canEdit;
  final bool canDelete;

  const CommentModel({
    required this.id,
    required this.body,
    required this.username,
    this.avatarUrl,
    required this.createdAt,
    required this.canEdit,
    required this.canDelete,
  });

  factory CommentModel.fromJson(Map<String, dynamic> json) {
    final userData = _asMap(json['user']) ?? _asMap(json['author']);
    final permissions = _asMap(json['permissions']);

    final rawUsername = userData?['username'];
    final rawAvatar = userData?['avatar_url'] ?? userData?['avatarUrl'];

    final username = rawUsername?.toString().trim();
    final avatar = rawAvatar?.toString().trim();

    return CommentModel(
      id: int.tryParse(json['id']?.toString() ?? '') ?? 0,
      body: json['body']?.toString() ?? '',
      username: username != null && username.isNotEmpty
          ? username
          : 'User #${json['user_id'] ?? '?'}',
      avatarUrl: avatar != null && avatar.isNotEmpty ? avatar : null,
      createdAt: (json['created_at_formatted'] ??
              json['created_at'] ??
              json['createdAt'] ??
              '')
          .toString(),
      canEdit: _readPermission(
        permissions,
        'can_edit',
        'canEdit',
      ),
      canDelete: _readPermission(
        permissions,
        'can_delete',
        'canDelete',
      ),
    );
  }

  // Canonical Rails permissions take priority over legacy aliases.
  // Missing or malformed values must not grant access.
  static bool _readPermission(
    Map<String, dynamic>? permissions,
    String canonicalKey,
    String legacyKey,
  ) {
    if (permissions == null) return false;

    if (permissions.containsKey(canonicalKey)) {
      return permissions[canonicalKey] == true;
    }

    return permissions[legacyKey] == true;
  }

  static Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }
}
