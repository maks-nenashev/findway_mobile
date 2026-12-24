import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_state.dart';
import 'package:findway_mobile/features/search/presentation/widgets/filter_builder.dart';
import 'package:findway_mobile/features/search/presentation/widgets/filter_panel/animal_id_panel.dart';
import 'package:findway_mobile/features/search/presentation/widgets/filter_panel/thing_id_panel.dart';

class FilterPanel extends StatefulWidget {
  final SearchState state;
  final Map<String, dynamic> translations;
  final String currentLocale;
  final dynamic filters;
  final Map<String, dynamic> selectedFilterValues;
  final String activeCategory;
  final Function(String cat) onCategoryChanged;

  final TextEditingController chipController;
  final TextEditingController passportController;
  final TextEditingController insuranceController;
  final Map<String, TextEditingController> thingControllers;

  final VoidCallback onResetGeoAndControllers;

  const FilterPanel({
    required this.state,
    required this.translations,
    required this.currentLocale,
    required this.filters,
    required this.selectedFilterValues,
    required this.activeCategory,
    required this.onCategoryChanged,
    required this.chipController,
    required this.passportController,
    required this.insuranceController,
    required this.thingControllers,
    required this.onResetGeoAndControllers,
    super.key,
  });

  @override
  State<FilterPanel> createState() => _FilterPanelState();
}

class _FilterPanelState extends State<FilterPanel> {
  static const Color _neonCyan = Color(0xFF00E5FF);
  static const Color _neonOrange = Color(0xFFFF9100);
  static const Color _neonGreen = Color(0xFF198754);
  static const Color _navyStart = Color(0xFF0F172A);
  static const Color _navyMid = Color(0xFF1E293B);
  static const Color _navyEnd = Color(0xFF0C4A6E);
  static const Color _borderSoft = Color.fromRGBO(56, 189, 248, 0.2);
  static const Color _surfaceInner = Color.fromRGBO(15, 23, 42, 0.55);

  bool _isAdvancedIdOpen = false;

  String? _getSelectedSubCategoryLabel(
    dynamic filters,
    Map<String, dynamic> selectedValues,
  ) {
    if (filters == null) return null;

    dynamic selectedId;
    selectedValues.forEach((k, v) {
      if ((k.contains('phone_id') ||
              k.contains('cat_id') ||
              k.contains('sub_category')) &&
          v != null) {
        selectedId = v;
      }
    });

    if (selectedId == null) return null;

    if (filters is List) {
      for (final f in filters) {
        if (f.options != null) {
          for (final opt in f.options) {
            if (opt.id.toString() == selectedId.toString()) {
              return opt.label;
            }
          }
        }
      }
    }
    return null;
  }

  int _getFieldsCountForCategory(String? label) {
    return ThingIdPanel.getFieldsForCategoryLabel(label).length;
  }

  @override
  Widget build(BuildContext context) {
    final bool isAnimalCategory = widget.activeCategory == 'animals';
    final bool isThingCategory = widget.activeCategory == 'things';
    final bool hasIdPanel = isAnimalCategory || isThingCategory;

    final String? selectedSubCategoryLabel = _getSelectedSubCategoryLabel(
      widget.filters,
      widget.selectedFilterValues,
    );
    final int fieldsCount = _getFieldsCountForCategory(selectedSubCategoryLabel);
    final baseTheme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: [0.0, 0.65, 1.0],
            colors: [_navyStart, _navyMid, _navyEnd],
          ),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: _borderSoft, width: 1),
          boxShadow: [
            BoxShadow(
              color: _navyStart.withValues(alpha: 0.45),
              blurRadius: 32,
              spreadRadius: -12,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildCategoryButtons(
              context,
              widget.activeCategory,
              widget.translations,
              widget.currentLocale,
            ),
            const SizedBox(height: 18),
            if (widget.filters != null) ...[
              Theme(
                data: baseTheme.copyWith(
                  brightness: Brightness.dark,
                  canvasColor: _navyStart,
                  iconTheme: const IconThemeData(color: Color(0xFF94A3B8)),
                  textTheme: baseTheme.textTheme.apply(
                    bodyColor: const Color(0xFFF8FAFC),
                    displayColor: const Color(0xFFF8FAFC),
                  ),
                  hintColor: const Color(0xFFF8FAFC),
                  inputDecorationTheme: InputDecorationTheme(
                    filled: true,
                    fillColor: _surfaceInner,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    labelStyle: const TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontSize: 13,
                    ),
                    floatingLabelStyle: const TextStyle(
                      color: _neonCyan,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                    hintStyle: const TextStyle(color: Color(0xFFF8FAFC)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: _neonCyan,
                        width: 1.5,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: _neonCyan,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
                child: FilterBuilder(
                  filters: widget.filters,
                  selectedValues: widget.selectedFilterValues,
                  currentCategory: widget.activeCategory,
                  onFilterChanged: (id, val) => context
                      .read<SearchBloc>()
                      .add(UpdateFilterValue(filterId: id, value: val)),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (hasIdPanel) ...[
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: _surfaceInner,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: _neonCyan.withValues(alpha: 0.14),
                      blurRadius: 8,
                    ),
                  ],
                ),
                child: OutlinedButton.icon(
                  onPressed: () =>
                      setState(() => _isAdvancedIdOpen = !_isAdvancedIdOpen),
                  icon: const Icon(Icons.security, size: 16),
                  label: Text(
                    fieldsCount > 0 ? 'ID ($fieldsCount)' : 'ID',
                    style: const TextStyle(
                      fontFamily: 'Orbitron',
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _neonCyan,
                    backgroundColor: Colors.transparent,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    side: BorderSide(
                      color: _neonCyan.withValues(
                        alpha: _isAdvancedIdOpen ? 0.9 : 0.45,
                      ),
                      width: 1,
                    ),
                  ),
                ),
              ),
              if (isAnimalCategory && _isAdvancedIdOpen)
                AnimalIdPanel(
                  chipController: widget.chipController,
                  passportController: widget.passportController,
                  insuranceController: widget.insuranceController,
                  trans: widget.translations,
                ),
              if (isThingCategory && _isAdvancedIdOpen)
                ThingIdPanel(
                  controllers: widget.thingControllers,
                  trans: widget.translations,
                  subCategoryLabel: selectedSubCategoryLabel,
                ),
              const SizedBox(height: 14),
            ],
            if (widget.filters != null)
              _buildApplyFiltersButton(context, widget.translations),
            if (widget.state is SearchSuccess)
              _buildResetFiltersButton(
                context,
                widget.currentLocale,
                widget.activeCategory,
                widget.translations,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryButtons(
    BuildContext context,
    String activeCategory,
    Map<String, dynamic> translations,
    String currentLocale,
  ) {
    return Row(
      children: [
        _categoryTab(
          context,
          'people',
          translations['button_article'] ?? 'Люди',
          _neonCyan,
          activeCategory == 'people',
          currentLocale,
          activeBgAlpha: 0.14,
          inactiveBorderAlpha: 0.35,
          inactiveGlowAlpha: 0.14,
        ),
        const SizedBox(width: 8),
        _categoryTab(
          context,
          'animals',
          translations['button_sense'] ?? 'Тварини',
          _neonOrange,
          activeCategory == 'animals',
          currentLocale,
          activeBgAlpha: 0.14,
          inactiveBorderAlpha: 0.35,
          inactiveGlowAlpha: 0.12,
        ),
        const SizedBox(width: 8),
        _categoryTab(
          context,
          'things',
          translations['button_thing'] ?? 'Речі',
          _neonGreen,
          activeCategory == 'things',
          currentLocale,
          activeBgAlpha: 0.22,
          inactiveBorderAlpha: 0.45,
          inactiveGlowAlpha: 0.15,
        ),
      ],
    );
  }

  Widget _categoryTab(
    BuildContext context,
    String cat,
    String label,
    Color color,
    bool isActive,
    String locale, {
    required double activeBgAlpha,
    required double inactiveBorderAlpha,
    required double inactiveGlowAlpha,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _isAdvancedIdOpen = false;
          });
          widget.onCategoryChanged(cat);
          context
              .read<SearchBloc>()
              .add(LoadFilters(category: cat, locale: locale));
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(
            color: isActive
                ? color.withValues(alpha: activeBgAlpha)
                : _surfaceInner,
            borderRadius: BorderRadius.circular(50),
            border: Border.all(
              color: isActive
                  ? color
                  : color.withValues(alpha: inactiveBorderAlpha),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: color.withValues(
                  alpha: isActive ? 0.45 : inactiveGlowAlpha,
                ),
                blurRadius: isActive ? 12 : 6,
                spreadRadius: 0,
              ),
            ],
          ),
          child: Center(
            child: Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isActive
                    ? Colors.white
                    : const Color(0xFFE2E8F0).withValues(alpha: 0.85),
                fontWeight: FontWeight.w600,
                fontSize: 10,
                letterSpacing: 0.4,
                fontFamily: 'Orbitron',
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildApplyFiltersButton(
    BuildContext context,
    Map<String, dynamic> translations,
  ) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: _neonOrange,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: _neonOrange.withValues(alpha: 0.4),
            blurRadius: 12,
            spreadRadius: 0,
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => context.read<SearchBloc>().add(const PerformSearch()),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.filter_list, color: _navyStart, size: 19),
                const SizedBox(width: 8),
                Text(
                  translations['filter_button'] ??
                      translations['filters_filter'] ??
                      'Filter',
                  style: const TextStyle(
                    color: _navyStart,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResetFiltersButton(
    BuildContext context,
    String currentLocale,
    String activeCategory,
    Map<String, dynamic> translations,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: TextButton.icon(
        onPressed: () {
          setState(() {
            _isAdvancedIdOpen = false;
          });
          widget.onResetGeoAndControllers();
          context
              .read<SearchBloc>()
              .add(LoadFilters(category: activeCategory, locale: currentLocale));
        },
        icon: const Icon(Icons.refresh, size: 16),
        label: Text(
          translations['last'] ??
              translations['reset_filters'] ??
              'Скинути фільтри',
        ),
        style: TextButton.styleFrom(foregroundColor: _neonCyan),
      ),
    );
  }
}
