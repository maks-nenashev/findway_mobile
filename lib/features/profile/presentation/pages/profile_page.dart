import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../injection_container.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart' as auth;
import '../bloc/profile_bloc.dart';
import '../bloc/profile_event.dart';
import '../bloc/profile_state.dart';

class ProfilePage extends StatefulWidget {
  final String currentLocale;

  const ProfilePage({super.key, required this.currentLocale});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  static const Color _navy = Color(0xFF0F172A);
  static const Color _navyMid = Color(0xFF1E293B);
  static const Color _navyEnd = Color(0xFF0C4A6E);
  static const Color _cyan = Color(0xFF00E5F2);
  static const Color _orange = Color(0xFFFF8A00);
  static const Color _green = Color(0xFF25C878);
  static const Color _danger = Color(0xFFFF5A69);
  static const Color _pageBackground = Color(0xFFFFFFFF);

  final ImagePicker _imagePicker = ImagePicker();
  Map<String, dynamic> _translations = const <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    _loadTranslationsAndRefresh();
  }

  @override
  void didUpdateWidget(covariant ProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentLocale != widget.currentLocale) {
      _loadTranslationsAndRefresh();
    }
  }

  void _loadTranslationsAndRefresh() {
    final cleanLocale =
        widget.currentLocale.trim().toLowerCase().split(RegExp('[-_]')).first;

    _loadTranslations(cleanLocale);
    context.read<ProfileBloc>().add(FetchProfileEvent(locale: cleanLocale));
  }

  Future<void> _loadTranslations(String locale) async {
    try {
      final response = await sl<Dio>().get(
        '/api/v1/search/new_meta',
        queryParameters: {'locale': locale},
      );

      final dynamic body = response.data;
      if (body is! Map) return;

      final dynamic rawTranslations = body['translations'] ?? body;
      if (rawTranslations is! Map) return;

      final translations = <String, dynamic>{};
      _flattenTranslations(rawTranslations, translations);

      if (!mounted) return;
      setState(() {
        _translations = translations;
      });
    } catch (error) {
      debugPrint('ProfilePage i18n: failed to load Rails translations: $error');
    }
  }

  void _flattenTranslations(
    Map<dynamic, dynamic> source,
    Map<String, dynamic> target, [
    String prefix = '',
  ]) {
    source.forEach((dynamic rawKey, dynamic value) {
      final key = rawKey.toString();
      final fullKey = prefix.isEmpty ? key : '$prefix.$key';
      if (value is Map) {
        _flattenTranslations(value, target, fullKey);
      } else if (value != null && value.toString().trim().isNotEmpty) {
        final strVal = value.toString();
        target[fullKey] = strVal;
        target[fullKey.toLowerCase()] = strVal;
        target[key] = strVal;
        target[key.toLowerCase()] = strVal;
      }
    });
  }

  String _tr(String key, String fallback) {
    if (_translations.isEmpty) return fallback;

    var value = _translations[key];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }

    value = _translations[key.toLowerCase()];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }

    final lastSegment = key.split('.').last;
    value = _translations[lastSegment];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }

    value = _translations[lastSegment.toLowerCase()];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }

    return fallback;
  }

  String _trExact(String key, String fallback) {
    if (_translations.isEmpty) return fallback;

    var value = _translations[key];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }

    value = _translations[key.toLowerCase()];
    if (value != null && value.toString().trim().isNotEmpty) {
      return value.toString();
    }

    return fallback;
  }

  String _normalize(String value) =>
      value.trim().toLowerCase().replaceAll('_', ' ').replaceAll('-', ' ');

  String _localizedSectionTitle(dynamic section) {
    final rawTitle = (section.title ?? '').toString();
    final category = _normalize((section.category ?? '').toString());

    if (category == 'people' || category.contains('article')) {
      return _tr('dashboard.index.people', 'People');
    }
    if (category == 'animals' || category.contains('sense')) {
      return _tr('dashboard.index.animals', 'Animals');
    }
    if (category == 'things' || category.contains('thing')) {
      return _tr('dashboard.index.things', 'Things');
    }

    return _tr(
      'dashboard.index.$category',
      rawTitle.isNotEmpty ? rawTitle : category,
    );
  }

  String _categoryKey(dynamic section) {
    final raw = _normalize((section.category ?? section.title ?? '').toString());
    if (raw.contains('animal') ||
        raw.contains('sense') ||
        raw.contains('pet')) {
      return 'animals';
    }
    if (raw.contains('thing') ||
        raw.contains('item') ||
        raw.contains('artifact')) {
      return 'things';
    }
    return 'people';
  }

  Color _sectionAccent(dynamic section) {
    switch (_categoryKey(section)) {
      case 'animals':
        return _orange;
      case 'things':
        return _green;
      default:
        return _cyan;
    }
  }

  Future<void> _pickAndUploadAvatar(
    BuildContext context,
    ImageSource source,
  ) async {
    final profileBloc = context.read<ProfileBloc>();
    final messenger = ScaffoldMessenger.of(context);

    try {
      final XFile? picked = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );

      if (picked == null || !mounted) return;
      profileBloc.add(UpdateAvatarRequested(filePath: picked.path));
    } catch (e) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Failed to pick image: $e'),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  void _showAvatarOptions(BuildContext context) {
    final profileBloc = context.read<ProfileBloc>();

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _navy,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: Color(0x4D00E5F2)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Text(
                  _trExact('dashboard.avatar.title', 'PROFILE PHOTO')
                      .toUpperCase(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontFamily: 'Orbitron',
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: const Icon(Icons.photo_camera_rounded, color: _cyan),
                  title: Text(
                    _trExact('dashboard.avatar.camera', 'Camera'),
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _pickAndUploadAvatar(context, ImageSource.camera);
                  },
                ),
                ListTile(
                  leading:
                      const Icon(Icons.photo_library_rounded, color: _green),
                  title: Text(
                    _trExact('dashboard.avatar.gallery', 'Gallery'),
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _pickAndUploadAvatar(context, ImageSource.gallery);
                  },
                ),
                const Divider(color: Colors.white12, height: 16),
                ListTile(
                  leading: const Icon(Icons.restore_rounded, color: _orange),
                  title: Text(
                    _trExact('dashboard.avatar.reset', 'Reset to default'),
                    style: const TextStyle(color: _orange, fontSize: 14),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    profileBloc.add(const ResetAvatarRequested());
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDeleteAccount(BuildContext context) async {
    final profileBloc = context.read<ProfileBloc>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: _navy,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: _danger.withValues(alpha: 0.6)),
          ),
          title: Text(
            _trExact('dashboard.account_delete.title', 'Delete account?'),
            style: const TextStyle(
              color: Colors.white,
              fontFamily: 'Orbitron',
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            _trExact(
              'dashboard.account_delete.message',
              'Are you sure? All your posts, messages, and profile data will be permanently deleted.',
            ),
            style: const TextStyle(
              color: Color(0xFFB9C4D5),
              fontSize: 13,
              height: 1.4,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                _trExact('dashboard.account_delete.cancel', 'Cancel'),
                style: const TextStyle(color: _cyan),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: _danger,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                _trExact('dashboard.account_delete.confirm', 'Delete'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed == true && mounted) {
      profileBloc.add(const DeleteAccountRequested());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _pageBackground,
      body: BlocConsumer<ProfileBloc, ProfileState>(
        listener: (context, state) {
          if (state is ProfileAccountDeleted) {
            context.read<auth.AuthBloc>().add(auth.LogoutRequested());
          } else if (state is ProfileDeleteError) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(state.message),
                  backgroundColor: Colors.redAccent,
                  behavior: SnackBarBehavior.floating,
                ),
              );
          } else if (state is ProfileAvatarError) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(state.message),
                  backgroundColor: Colors.redAccent,
                  behavior: SnackBarBehavior.floating,
                ),
              );
          }
        },
        builder: (context, state) {
          if (state is ProfileLoading) {
            return const Center(
              child: CircularProgressIndicator(color: _cyan),
            );
          }

          if (state is ProfileLoaded ||
              state is ProfileAvatarUpdating ||
              state is ProfileAvatarError ||
              state is ProfileDeleting ||
              state is ProfileDeleteError) {
            final isDeleting = state is ProfileDeleting;
            final isAvatarUpdating = state is ProfileAvatarUpdating;
            final isBusy = isDeleting || isAvatarUpdating;

            final dashboard = state is ProfileLoaded
                ? state.dashboard
                : state is ProfileAvatarUpdating
                    ? state.dashboard
                    : state is ProfileAvatarError
                        ? state.dashboard
                        : state is ProfileDeleting
                            ? state.dashboard
                            : (state as ProfileDeleteError).dashboard;

            return CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverAppBar(
                  floating: true,
                  pinned: true,
                  backgroundColor: Colors.transparent,
                  elevation: 0,
                  flexibleSpace: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [_navy, _navyMid, _navyEnd],
                        stops: [0.0, 0.58, 1.0],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ),
                    ),
                  ),
                  leading: IconButton(
                    tooltip: _tr('messages.back', 'Back'),
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: _cyan,
                    ),
                    onPressed:
                        isBusy ? null : () => Navigator.of(context).pop(),
                  ),
                  title: Text(
                    _tr('dashboard.index.profil', 'Profile').toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontFamily: 'Orbitron',
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.7,
                    ),
                  ),
                  actions: [
                    IconButton(
                      tooltip: _tr('menu.exit', 'Logout'),
                      icon: const Icon(
                        Icons.logout_rounded,
                        color: _danger,
                      ),
                      onPressed: isBusy
                          ? null
                          : () => context
                              .read<auth.AuthBloc>()
                              .add(auth.LogoutRequested()),
                    ),
                    const SizedBox(width: 6),
                  ],
                  bottom: PreferredSize(
                    preferredSize: const Size.fromHeight(2),
                    child: Container(
                      height: 2,
                      decoration: BoxDecoration(
                        color: _cyan,
                        boxShadow: [
                          BoxShadow(
                            color: _cyan.withValues(alpha: 0.35),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: _buildHeader(
                    context,
                    dashboard.user,
                    isUpdating: isAvatarUpdating,
                  ),
                ),
                SliverToBoxAdapter(
                  child: _buildStats(
                    context,
                    dashboard.stats,
                    _tr('dashboard.index.ads', 'My posts'),
                    _tr('dashboard.index.messages', 'Messages'),
                  ),
                ),
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final section = dashboard.sections[index];
                      if (section.items.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return _buildSection(context, section);
                    },
                    childCount: dashboard.sections.length,
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 32, 20, 40),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OutlinedButton.icon(
                          onPressed: isBusy
                              ? null
                              : () => context
                                  .read<auth.AuthBloc>()
                                  .add(auth.LogoutRequested()),
                          icon: const Icon(
                            Icons.logout_rounded,
                            color: _danger,
                          ),
                          label: Text(
                            _tr('menu.exit', 'LOGOUT').toUpperCase(),
                            style: const TextStyle(
                              color: _danger,
                              fontFamily: 'Orbitron',
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.6,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(
                              color: _danger.withValues(alpha: 0.65),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextButton.icon(
                          onPressed: isBusy
                              ? null
                              : () => _confirmDeleteAccount(context),
                          icon: isDeleting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: _danger,
                                  ),
                                )
                              : Icon(
                                  Icons.delete_forever_rounded,
                                  color: _danger.withValues(alpha: 0.85),
                                ),
                          label: Text(
                            _trExact(
                              'dashboard.account_delete.button',
                              'Delete account',
                            ).toUpperCase(),
                            style: TextStyle(
                              color: _danger.withValues(alpha: 0.85),
                              fontFamily: 'Orbitron',
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.6,
                            ),
                          ),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            );
          }

          if (state is ProfileError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Error: ${state.message}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.redAccent),
                ),
              ),
            );
          }

          return const SizedBox.shrink();
        },
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    dynamic user, {
    required bool isUpdating,
  }) {
    final hasAvatar =
        user.avatarUrl != null && user.avatarUrl.toString().isNotEmpty;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 18, 16, 22),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_navy, _navyMid, _navyEnd],
          stops: [0.0, 0.58, 1.0],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _cyan.withValues(alpha: 0.75), width: 1),
        boxShadow: [
          BoxShadow(
            color: _navy.withValues(alpha: 0.14),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: isUpdating ? null : () => _showAvatarOptions(context),
            child: Stack(
              children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: SweepGradient(
                      colors: [_cyan, Color(0xFF3C82FF), _green, _cyan],
                    ),
                  ),
                  child: CircleAvatar(
                    radius: 37,
                    backgroundColor: _navy,
                    backgroundImage: hasAvatar
                        ? CachedNetworkImageProvider(user.avatarUrl.toString())
                        : null,
                    child: !hasAvatar
                        ? const Icon(
                            Icons.person_rounded,
                            size: 36,
                            color: Colors.white70,
                          )
                        : null,
                  ),
                ),
                if (isUpdating)
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        color: _navy.withValues(alpha: 0.72),
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: _cyan,
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: _navy,
                        shape: BoxShape.circle,
                        border: Border.all(color: _cyan, width: 1.5),
                      ),
                      child: const Icon(
                        Icons.camera_alt_rounded,
                        size: 13,
                        color: _cyan,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.username.toString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Orbitron',
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  user.email.toString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFB9C4D5),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: _cyan.withValues(alpha: 0.09),
                    border: Border.all(
                      color: _cyan.withValues(alpha: 0.35),
                    ),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: _green,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _tr('menu.personal_account', 'Personal account')
                            .toUpperCase(),
                        style: const TextStyle(
                          color: _cyan,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.7,
                          fontFamily: 'Orbitron',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStats(
    BuildContext context,
    dynamic stats,
    String labelAds,
    String labelMessages,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _statItem(
            label: labelAds,
            value: stats.totalAds.toString(),
            icon: Icons.grid_view_rounded,
            accent: _cyan,
          ),
          const SizedBox(width: 12),
          _statItem(
            label: labelMessages,
            value: stats.unreadMessages.toString(),
            icon: Icons.markunread_rounded,
            accent: _orange,
            onTap: () => Navigator.pushNamed(context, '/chat'),
          ),
        ],
      ),
    );
  }

  Widget _statItem({
    required String label,
    required String value,
    required IconData icon,
    required Color accent,
    VoidCallback? onTap,
  }) {
    return Expanded(
      child: Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [_navy, _navyMid, _navyEnd],
            stops: [0.0, 0.58, 1.0],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: accent.withValues(alpha: 0.65)),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 17, 12, 16),
            child: Column(
              children: [
                Icon(icon, color: accent, size: 25),
                const SizedBox(height: 10),
                Text(
                  value,
                  style: TextStyle(
                    color: accent,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Orbitron',
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFE4EAF3),
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'Orbitron',
                    letterSpacing: 0.35,
                  ),
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }

  Widget _buildSection(BuildContext context, dynamic section) {
    final accent = _sectionAccent(section);
    final title = _localizedSectionTitle(section);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 30, 20, 14),
          child: Row(
            children: [
              Container(
                width: 4,
                height: 22,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.25),
                      blurRadius: 7,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                    fontFamily: 'Orbitron',
                    color: _navy,
                    letterSpacing: 0.75,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: accent.withValues(alpha: 0.4)),
                ),
                child: Text(
                  '${section.items.length}',
                  style: TextStyle(
                    color: accent == _green ? const Color(0xFF148951) : accent,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 190,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: section.items.length,
            itemBuilder: (context, index) {
              final item = section.items[index];
              return _buildAdCard(context, item, section.category, accent);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAdCard(
    BuildContext context,
    dynamic item,
    String category,
    Color accent,
  ) {
    return Container(
      width: 164,
      margin: const EdgeInsets.only(right: 13, bottom: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(17),
        boxShadow: [
          BoxShadow(
            color: _navy.withValues(alpha: 0.14),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Material(
        color: _navy,
        borderRadius: BorderRadius.circular(17),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            Navigator.pushNamed(
              context,
              '/post_details',
              arguments: {
                'id': item.id,
                'category': category,
              },
            );
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (item.imageUrl != null && item.imageUrl.toString().isNotEmpty)
                CachedNetworkImage(
                  imageUrl: item.imageUrl.toString(),
                  fit: BoxFit.cover,
                  placeholder: (context, url) => _buildPlaceholder(accent),
                  errorWidget: (context, url, error) =>
                      _buildPlaceholder(accent),
                )
              else
                _buildPlaceholder(accent),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.02),
                      Colors.black.withValues(alpha: 0.15),
                      _navy.withValues(alpha: 0.97),
                    ],
                    stops: const [0.0, 0.42, 1.0],
                  ),
                ),
              ),
              Positioned(
                top: 10,
                left: 10,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.65),
                        blurRadius: 7,
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 11,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title.toString(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          _tr('dashboard.index.open', 'Open'),
                          style: TextStyle(
                            fontSize: 9,
                            color: accent,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Orbitron',
                            letterSpacing: 0.45,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 12,
                          color: accent,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaceholder(Color accent) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [_navyMid, _navy],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.photo_outlined,
              color: accent.withValues(alpha: 0.8),
              size: 32,
            ),
            const SizedBox(height: 7),
            Text(
              _tr('shared.no_photo', 'NO PHOTO'),
              style: TextStyle(
                fontSize: 9,
                color: Colors.white.withValues(alpha: 0.58),
                fontWeight: FontWeight.bold,
                fontFamily: 'Orbitron',
                letterSpacing: 0.8,
              ),
            ),
          ],
        ),
      ),
    );
  }
}