// =============================================================================
// FILE: lib/features/search/presentation/widgets/title_layout/title_layout.dart
// LAYER: Presentation Layer (Widget)
// RESPONSIBILITY: Renders high-tech editorial title layout (white bg + steel dock + responsive stage).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';
import 'package:findway_mobile/features/search/presentation/widgets/locale_selector.dart';

class _CategoryItem {
  final String key;
  final String title;
  final String description;
  final String imagePath;
  final Color accentColor;

  const _CategoryItem({
    required this.key,
    required this.title,
    required this.description,
    required this.imagePath,
    required this.accentColor,
  });
}

class _ChamferClipper extends CustomClipper<Path> {
  static const double _cut = 15;

  const _ChamferClipper();

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    return Path()
      ..moveTo(0, 0)
      ..lineTo(w - _cut, 0)
      ..lineTo(w, _cut)
      ..lineTo(w, h)
      ..lineTo(_cut, h)
      ..lineTo(0, h - _cut)
      ..close();
  }

  @override
  bool shouldReclip(covariant _ChamferClipper oldClipper) => false;
}

class _DockGridPainter extends CustomPainter {
  static const double _step = 26;
  static const Color _lineColor = Color.fromRGBO(186, 230, 253, 0.08);

  const _DockGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _lineColor
      ..strokeWidth = 1;

    for (double x = 0; x <= size.width; x += _step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y <= size.height; y += _step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DockGridPainter oldDelegate) => false;
}

class TitleLayout extends StatefulWidget {
  final ScrollController scrollController;
  final Map<String, dynamic> translations;
  final String currentLocale;
  final Function(String categoryKey) onCategorySelected;

  const TitleLayout({
    required this.scrollController,
    required this.translations,
    required this.currentLocale,
    required this.onCategorySelected,
    super.key,
  });

  @override
  State<TitleLayout> createState() => _TitleLayoutState();
}

class _TitleLayoutState extends State<TitleLayout> {
  static const Color _pageBg = Color(0xFFF8FAFC);
  static const Color _bgDark = Color(0xFF0F172A);
  static const Color _stageMid = Color(0xFF1E293B);
  static const Color _stageEnd = Color(0xFF0C4A6E);
  static const Color _skyNeon = Color(0xFF00F2FF);
  static const Color _cyanNeon = Color(0xFF00E6F2);
  static const Color _skyLight = Color(0xFF66F7FF);
  static const Color _activeText = Color(0xFF061322);

  late final PageController _pageController;
  int _activeIndex = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(viewportFraction: 0.94);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  List<_CategoryItem> _getCategories(Map<String, dynamic> trans) {
    return [
      _CategoryItem(
        key: 'things',
        title: (trans['things'] ?? trans['title_three'] ?? 'Things').toString(),
        description:
            (trans['things_desc'] ?? trans['description_three'] ?? '').toString(),
        imagePath: 'assets/images/things.png',
        accentColor: _cyanNeon,
      ),
      _CategoryItem(
        key: 'animals',
        title: (trans['animals'] ?? trans['title_two'] ?? 'Animals').toString(),
        description:
            (trans['animals_desc'] ?? trans['description_two'] ?? '').toString(),
        imagePath: 'assets/images/cat.png',
        accentColor: const Color(0xFFFF9100),
      ),
      _CategoryItem(
        key: 'people',
        title: (trans['people'] ?? trans['title_one'] ?? 'People').toString(),
        description:
            (trans['people_desc'] ?? trans['description_one'] ?? '').toString(),
        imagePath: 'assets/images/peop.png',
        accentColor: _skyNeon,
      ),
    ];
  }

  void _enterCategory(String categoryKey) {
    HapticFeedback.lightImpact();
    widget.onCategorySelected(categoryKey);
    context.read<SearchBloc>().add(
          LoadFilters(category: categoryKey, locale: widget.currentLocale),
        );
  }

  void _selectTab(int index) {
    if (_activeIndex == index) return;
    HapticFeedback.selectionClick();
    setState(() => _activeIndex = index);
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final categories = _getCategories(widget.translations);
    final media = MediaQuery.of(context);
    final double safeBottom =
        media.viewPadding.bottom > 20.0 ? media.viewPadding.bottom : 20.0;
    // Нижний резерв под плавающий бар навигации + кнопку "+" + чистый зазор
    final double navReserve = 108.0 + safeBottom;
    // Верхний блок: AppBar (68) + пульт с отступами (~204) + точки (16) = 288
    final double stageHeight =
        (media.size.height - media.viewPadding.top - navReserve - 288.0)
            .clamp(275.0, 440.0);

    return Container(
      color: _pageBg,
      child: CustomScrollView(
        controller: widget.scrollController,
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverAppBar(
            backgroundColor: _pageBg,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            floating: true,
            toolbarHeight: 68,
            titleSpacing: 16,
            title: GestureDetector(
              onTap: () {
                HapticFeedback.lightImpact();
                widget.onCategorySelected('');
                final bloc = context.read<SearchBloc>();
                bloc.add(
                  LoadFilters(category: '', locale: bloc.currentLocale),
                );
              },
              child: Image.asset(
                'assets/images/logo1.png',
                height: 64,
                fit: BoxFit.contain,
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 16.0),
                child: LocaleSelector(currentLocale: widget.currentLocale),
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: _buildEditorialDock(categories),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: stageHeight,
              child: PageView.builder(
                controller: _pageController,
                itemCount: categories.length,
                onPageChanged: (index) {
                  HapticFeedback.selectionClick();
                  setState(() => _activeIndex = index);
                },
                itemBuilder: (context, index) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: _buildEditorialStage(categories[index]),
                  );
                },
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: 10, bottom: navReserve),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(categories.length, (i) {
                  final active = i == _activeIndex;
                  final color = categories[i].accentColor;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: active ? 24 : 8,
                    height: 6,
                    decoration: BoxDecoration(
                      color: active ? color : const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  );
                }),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditorialDock(List<_CategoryItem> categories) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: _skyNeon.withValues(alpha: 0.28),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.22),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(21),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                _bgDark.withValues(alpha: 0.90),
                const Color(0xFF334155).withValues(alpha: 0.78),
                _stageEnd.withValues(alpha: 0.48),
              ],
            ),
          ),
          child: CustomPaint(
            painter: const _DockGridPainter(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Column(
                children: List.generate(categories.length, (index) {
                  final item = categories[index];
                  final isActive = index == _activeIndex;
                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: index == categories.length - 1 ? 0 : 10,
                    ),
                    child: GestureDetector(
                      onTap: () => _selectTab(index),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        transform: Matrix4.translationValues(
                          isActive ? 5 : 0,
                          0,
                          0,
                        ),
                        decoration: BoxDecoration(
                          boxShadow: isActive
                              ? [
                                  BoxShadow(
                                    color: _skyNeon.withValues(alpha: 0.42),
                                    blurRadius: 18,
                                    spreadRadius: 0,
                                  ),
                                ]
                              : null,
                        ),
                        child: ClipPath(
                          clipper: const _ChamferClipper(),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 13,
                            ),
                            decoration: BoxDecoration(
                              gradient: isActive
                                  ? const LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [_skyNeon, _cyanNeon],
                                    )
                                  : null,
                              color: isActive
                                  ? null
                                  : _bgDark.withValues(alpha: 0.88),
                              border: Border.all(
                                color: isActive
                                    ? _skyLight
                                    : _skyNeon.withValues(alpha: 0.25),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.title.toUpperCase(),
                                    style: TextStyle(
                                      color: isActive
                                          ? _activeText
                                          : const Color(0xFFE2E8F0),
                                      fontFamily: 'Orbitron',
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.7,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.arrow_forward_ios,
                                  size: 14,
                                  color: isActive
                                      ? _activeText
                                      : _skyNeon.withValues(alpha: 0.75),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEditorialStage(_CategoryItem item) {
    final openLabel =
        (widget.translations['open'] ?? widget.translations['search'] ?? 'Open')
            .toString();

    return GestureDetector(
      onTap: () => _enterCategory(item.key),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: [0.0, 0.58, 1.0],
            colors: [_bgDark, _stageMid, _stageEnd],
          ),
          border: Border.all(
            color: _skyNeon.withValues(alpha: 0.22),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.24),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(23),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                opacity: 0.56,
                child: Image.asset(
                  item.imagePath,
                  fit: BoxFit.cover,
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.6, -0.64),
                    radius: 1.1,
                    colors: [
                      item.accentColor.withValues(alpha: 0.28),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      _bgDark.withValues(alpha: 0.14),
                      _bgDark.withValues(alpha: 0.90),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: item.accentColor,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: item.accentColor,
                                blurRadius: 10,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.title.toUpperCase(),
                            style: TextStyle(
                              color: item.accentColor,
                              fontFamily: 'Orbitron',
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      item.description,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: const Color(0xFFF1F5F9).withValues(alpha: 0.92),
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () => _enterCategory(item.key),
                        icon: const Icon(Icons.arrow_forward, size: 17),
                        label: Text(
                          openLabel.toUpperCase(),
                          style: const TextStyle(
                            fontFamily: 'Orbitron',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: item.accentColor,
                          foregroundColor: _activeText,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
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
}
