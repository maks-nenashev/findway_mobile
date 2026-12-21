// =============================================================================
// FILE: lib/features/search/presentation/pages/post_create_page.dart
// LAYER: Presentation Layer (Page / Form)
// RESPONSIBILITY: Post creation form with model switcher and expandable ID panel.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_state.dart';
import 'package:findway_mobile/features/search/data/models/filter_model.dart';
import 'package:findway_mobile/features/search/presentation/widgets/map/location_picker_widget.dart';

// =============================================================================
// 1. MAIN POST CREATE PAGE WIDGET & STATE
// =============================================================================

class PostCreatePage extends StatefulWidget {
  final String initialCategory;
  final Map<String, dynamic> initialTranslations;

  const PostCreatePage({
    super.key,
    required this.initialCategory,
    this.initialTranslations = const {},
  });

  @override
  State<PostCreatePage> createState() => _PostCreatePageState();
}

class _PostCreatePageState extends State<PostCreatePage> {
  final _formKey = GlobalKey<FormState>();
  final ImagePicker _picker = ImagePicker();

  // Palette
  final Color _bgDark = const Color(0xFF0F172A);
  final Color _cardDark = const Color(0xFF1E293B);
  final Color _accentOrange = const Color(0xFFFF8A00);
  final Color _accentCyan = const Color(0xFF00F2FF);
  final Color _accentGreen = const Color(0xFF2ECC71);
  final Color _textMuted = Colors.white54;

  late String _category;
  bool _isLoadingFilters = true;
  bool _isSubmitting = false;

  String _title = '';
  String _text = '';

  int? _localId;
  int? _choiceId;
  int? _actionId;

  // Geolocation
  double? _latitude;
  double? _longitude;
  String _address = '';

  // Animal Metadata
  bool _isAnimalMetadataOpen = false;
  String _chipNumber = '';
  String _passportNumber = '';
  String _insurancePolicyId = '';

  // Thing Metadata
  bool _isThingMetadataOpen = false;
  final Map<String, String> _thingMetadataValues = {};

  // Maximum four images per post.
  List<File> _images = [];

  Map<String, dynamic> _translations = {};
  List<FilterModel> _filters = [];

  final Map<String, String> _fallback = const {
    'title': 'New post!',
    'tytul_2': 'Title',
    'text_2': 'Text',
    'submit_article': 'Submit',
    'animal_identifiers': 'ANIMAL IDENTIFIERS',
    'thing_identifiers': 'THING IDENTIFIERS & SPECS',
    'title_metadata': 'ID SPECIFIC PARAMETERS',
    'button_article': 'Люди',
    'button_sense': 'Тварини',
    'button_thing': 'Речі',
  };

  // ===========================================================================
  // 2. LIFECYCLE & HELPERS
  // ===========================================================================

  @override
  void initState() {
    super.initState();
    _category = _normalizeCategory(widget.initialCategory);

    final bloc = context.read<SearchBloc>();
    if (widget.initialTranslations.isNotEmpty) {
      _translations = Map<String, dynamic>.from(widget.initialTranslations);
    } else {
      final currentState = bloc.state;
      if (currentState is FiltersLoaded &&
          currentState.uiTranslations.isNotEmpty) {
        _translations = Map<String, dynamic>.from(currentState.uiTranslations);
      } else if (currentState is PostDetailsLoaded &&
          currentState.uiTranslations.isNotEmpty) {
        _translations = Map<String, dynamic>.from(currentState.uiTranslations);
      }
    }

    bloc.add(
      LoadFilters(
        category: _category,
        locale: bloc.currentLocale,
      ),
    );
  }

  String _normalizeCategory(String raw) {
    final cat = raw.toLowerCase().trim();
    if (cat == 'animals' ||
        cat == 'animal' ||
        cat == 'sense' ||
        cat == 'senses') {
      return 'animals';
    }
    if (cat == 'things' || cat == 'thing') {
      return 'things';
    }
    return 'people';
  }

  void _onCategorySelected(String cat) {
    if (_isSubmitting || _category == cat) return;

    final bloc = context.read<SearchBloc>();

    setState(() {
      _category = cat;
      _isLoadingFilters = true;
      _filters = [];
      _actionId = null;
      _choiceId = null;
      _localId = null;
      _isAnimalMetadataOpen = false;
      _isThingMetadataOpen = false;
    });

    bloc.add(
      LoadFilters(
        category: cat,
        locale: bloc.currentLocale,
      ),
    );
  }

  String tr(String key) {
    final value = _translations[key];
    if (value != null) {
      return value.toString();
    }
    if (_isLoadingFilters) {
      return '';
    }
    return (_fallback[key] ?? key).toString();
  }

  bool get _isAnimalCategory => _category == 'animals';

  bool get _isThingCategory => _category == 'things';

  String get _newPostTitleKey {
    if (_isAnimalCategory) return 'senses.new.title';
    if (_isThingCategory) return 'things.new.title';
    return 'articles.new.title';
  }

  String _resolveNewPostTitle() {
    final exact = _translations[_newPostTitleKey];
    if (exact != null && exact.toString().isNotEmpty) {
      return exact.toString();
    }
    if (_isLoadingFilters) {
      return '';
    }
    return _fallback['title'] ?? 'New post!';
  }

  String? get _selectedSubCategoryLabel {
    if (_choiceId == null || _filters.length < 2) return null;

    final subFilter = _filters[1];
    final options = subFilter.options ?? [];

    for (final opt in options) {
      if (opt.id == _choiceId) {
        return opt.label;
      }
    }

    return null;
  }

  // ===========================================================================
  // 3. IMAGE PICKER
  // ===========================================================================

  Future<void> _pickImagesMobile() async {
    final remaining = 4 - _images.length;
    if (remaining <= 0) return;

    final selected = await _picker.pickMultiImage(
      imageQuality: 70,
      maxWidth: 1440,
    );

    if (!mounted || selected.isEmpty) return;

    setState(() {
      final available = 4 - _images.length;
      _images = [
        ..._images,
        ...selected.take(available).map((e) => File(e.path)),
      ];
    });
  }

  Future<void> _pickImagesDesktop() async {
    final remaining = 4 - _images.length;
    if (remaining <= 0) return;

    final typeGroup = XTypeGroup(
      label: 'images',
      extensions: ['jpg', 'jpeg', 'png'],
    );

    final files = await openFiles(
      acceptedTypeGroups: [typeGroup],
    );

    if (!mounted || files.isEmpty) return;

    setState(() {
      final available = 4 - _images.length;
      _images = [
        ..._images,
        ...files.take(available).map((f) => File(f.path)),
      ];
    });
  }

  // ===========================================================================
  // 4. MAIN BUILD METHOD
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<SearchBloc, SearchState>(
      listener: (context, state) {
        if (state is FiltersLoaded) {
          setState(() {
            _translations = state.uiTranslations;
            _filters = state.filters;
            _isLoadingFilters = false;
          });
        }

        if (state is PostCreateSuccess) {
          if (_isSubmitting) {
            setState(() {
              _isSubmitting = false;
            });
          }
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(tr('post_create_success')),
              backgroundColor: Colors.green,
            ),
          );
          final int createdId = state.postId;
          if (createdId > 0) {
            Navigator.pop(
              context,
              (postId: createdId, category: _category),
            );
          } else {
            Navigator.pop(context, true);
          }
        }

        if (state is PostCreateError) {
          setState(() {
            _isSubmitting = false;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.error),
              backgroundColor: Colors.red,
            ),
          );
        }
      },
      builder: (context, state) {
        return Scaffold(
          backgroundColor: _bgDark,
          appBar: AppBar(
            backgroundColor: _bgDark,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(
                Icons.close,
                color: Colors.white,
              ),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(
              _resolveNewPostTitle(),
              style: GoogleFonts.inter(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildCategoryButtons(),
                  const SizedBox(height: 20),
                  _buildPhotos(),
                  const SizedBox(height: 24),
                  if (_isLoadingFilters)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: _accentCyan,
                        ),
                      ),
                    )
                  else if (_filters.isNotEmpty) ...[
                    _buildFilters(),
                    if (_isThingCategory) ...[
                      const SizedBox(height: 16),
                      _buildThingMetadataSection(),
                    ],
                    if (_isAnimalCategory) ...[
                      const SizedBox(height: 16),
                      _buildAnimalMetadataSection(),
                    ],
                  ],
                  const SizedBox(height: 20),
                  _input(
                    tr('tytul_2'),
                    (v) => _title = v,
                  ),
                  const SizedBox(height: 20),
                  _input(
                    tr('text_2'),
                    (v) => _text = v,
                    max: 6,
                  ),
                  const SizedBox(height: 24),
                  LocationPickerWidget(
                    translations: _translations,
                    onLocationSelected: (lat, lng) {
                      _latitude = lat;
                      _longitude = lng;
                    },
                    onAddressChanged: (addr) {
                      _address = addr;
                    },
                  ),
                  const SizedBox(height: 24),
                  _submitButton(),
                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ===========================================================================
  // 5. MODEL SWITCHER (PORTED 1:1 FROM FilterPanel)
  // ===========================================================================

  Widget _buildCategoryButtons() {
    return Row(
      children: [
        _categoryTab('people', tr('button_article'), _accentCyan),
        const SizedBox(width: 8),
        _categoryTab('animals', tr('button_sense'), _accentOrange),
        const SizedBox(width: 8),
        _categoryTab('things', tr('button_thing'), _accentGreen),
      ],
    );
  }

  Widget _categoryTab(
    String cat,
    String label,
    Color color,
  ) {
    final bool isActive = _category == cat;

    return Expanded(
      child: GestureDetector(
        onTap: () => _onCategorySelected(cat),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          decoration: BoxDecoration(
            color: isActive ? color : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _cardDark, width: 2),
          ),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isActive ? Colors.white : _cardDark,
                fontWeight: FontWeight.bold,
                fontSize: 13,
                fontFamily: 'Orbitron',
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // 6. PHOTO PREVIEWS WITH DELETE BUTTON
  // ===========================================================================

  Widget _buildPhotos() {
    return SizedBox(
      height: 100,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _images.length < 4 ? _images.length + 1 : 4,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, i) {
          // Add-photo tile. It disappears when four photos are selected.
          if (i == _images.length && _images.length < 4) {
            return GestureDetector(
              onTap: () async {
                try {
                  await _pickImagesDesktop();
                } catch (_) {
                  await _pickImagesMobile();
                }
              },
              child: Container(
                width: 90,
                decoration: BoxDecoration(
                  color: _cardDark,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _accentCyan.withValues(alpha: 0.3),
                  ),
                ),
                child: Icon(
                  Icons.add_a_photo,
                  color: _accentOrange,
                ),
              ),
            );
          }

          // Selected photo with a removable cross in the top-right corner.
          return SizedBox(
            width: 90,
            height: 90,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.file(
                      _images[i],
                      width: 90,
                      height: 90,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) {
                        return Container(
                          color: _cardDark,
                          child: const Icon(
                            Icons.broken_image_outlined,
                            color: Colors.white54,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.75),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () {
                        setState(() {
                          _images.removeAt(i);
                        });
                      },
                      child: const SizedBox(
                        width: 26,
                        height: 26,
                        child: Icon(
                          Icons.close,
                          color: Colors.white,
                          size: 17,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ===========================================================================
  // 7. FORM COMPONENTS
  // ===========================================================================

  Widget _buildFilters() {
    final action = _filters.first;
    final sub = _filters.length > 1 ? _filters[1] : null;
    final region = _filters.last;

    return Column(
      key: ValueKey('filters_$_category'),
      children: [
        _dropdown(
          action,
          _actionId,
          (v) => _actionId = v,
        ),
        const SizedBox(height: 16),
        if (sub != null) ...[
          _dropdown(
            sub,
            _choiceId,
            (v) => _choiceId = v,
          ),
          const SizedBox(height: 16),
        ],
        _dropdown(
          region,
          _localId,
          (v) => _localId = v,
        ),
      ],
    );
  }

  Widget _dropdown(
    FilterModel f,
    int? val,
    Function(int?) onChanged,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: _cardDark,
        borderRadius: BorderRadius.circular(16),
      ),
      child: DropdownButtonFormField<int>(
        initialValue: val,
        items: f.options
                ?.map(
                  (e) => DropdownMenuItem(
                    value: e.id,
                    child: Text(
                      e.label,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                )
                .toList() ??
            [],
        onChanged: (v) {
          setState(() {
            onChanged(v);
          });
        },
        validator: (v) => v == null ? 'Required' : null,
        dropdownColor: _cardDark,
        decoration: InputDecoration(
          labelText: f.label,
          labelStyle: TextStyle(color: _textMuted),
          border: InputBorder.none,
        ),
      ),
    );
  }

  Widget _input(
    String hint,
    Function(String) onChanged, {
    int max = 1,
  }) {
    return TextFormField(
      maxLines: max,
      onChanged: onChanged,
      validator: (v) =>
          v == null || v.trim().isEmpty ? 'Required' : null,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: _textMuted),
        filled: true,
        fillColor: _cardDark,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  // ===========================================================================
  // 8. COLLAPSIBLE THING METADATA PANEL
  // ===========================================================================

  Widget _buildThingMetadataSection() {
    final String label = _selectedSubCategoryLabel ?? '';
    final List<String> fields = _getFieldsForCategoryLabel(label);
    final int fieldsCount = fields.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              setState(() {
                _isThingMetadataOpen = !_isThingMetadataOpen;
              });
            },
            icon: Icon(
              _isThingMetadataOpen
                  ? Icons.keyboard_arrow_up
                  : Icons.security,
              size: 18,
            ),
            label: Text(
              '${tr('title_metadata')}${fieldsCount > 0 ? ' ($fieldsCount)' : ''}',
              style: const TextStyle(
                fontFamily: 'Orbitron',
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: _accentCyan,
              side: BorderSide(
                color: _accentCyan.withValues(alpha: 0.6),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
        if (_isThingMetadataOpen) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _cardDark,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _accentCyan.withValues(alpha: 0.3),
                width: 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (fields.isEmpty)
                  Text(
                    tr('thing_metadata.select_category_prompt'),
                    style: TextStyle(
                      color: _textMuted,
                      fontSize: 12,
                    ),
                  )
                else ...[
                  Text(
                    'IDENTIFIERS: ${label.toUpperCase()}',
                    style: TextStyle(
                      color: _accentCyan,
                      fontFamily: 'Orbitron',
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Divider(
                    color: Colors.white12,
                    height: 20,
                  ),
                  ...fields.map((field) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _metaInputField(
                        label: _getAttrLabel(field),
                        hint: _getAttrPlaceholder(field),
                        icon: _getIconForField(field),
                        iconColor: _accentCyan,
                        initialVal: _thingMetadataValues[field] ?? '',
                        onChanged: (v) {
                          _thingMetadataValues[field] = v.trim();
                        },
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  // ===========================================================================
  // 9. COLLAPSIBLE ANIMAL METADATA PANEL
  // ===========================================================================

  Widget _buildAnimalMetadataSection() {
    const int fieldsCount = 3;
    final String sectionTitle = tr('animal_identifiers');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              setState(() {
                _isAnimalMetadataOpen = !_isAnimalMetadataOpen;
              });
            },
            icon: Icon(
              _isAnimalMetadataOpen
                  ? Icons.keyboard_arrow_up
                  : Icons.security,
              size: 18,
            ),
            label: Text(
              '${tr('animal_identifiers')} ($fieldsCount)',
              style: const TextStyle(
                fontFamily: 'Orbitron',
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: _accentCyan,
              side: BorderSide(
                color: _accentCyan.withValues(alpha: 0.6),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
        if (_isAnimalMetadataOpen) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _cardDark,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _accentCyan.withValues(alpha: 0.3),
                width: 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sectionTitle.toUpperCase(),
                  style: TextStyle(
                    color: _accentCyan,
                    fontFamily: 'Orbitron',
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Divider(
                  color: Colors.white12,
                  height: 20,
                ),
                _metaInputField(
                  label: 'Microchip ID',
                  hint: 'e.g. 98512...',
                  icon: Icons.memory,
                  iconColor: _accentCyan,
                  initialVal: _chipNumber,
                  onChanged: (v) => _chipNumber = v,
                ),
                const SizedBox(height: 12),
                _metaInputField(
                  label: 'Passport / Reg №',
                  hint: 'Reg number',
                  icon: Icons.badge_outlined,
                  iconColor: Colors.amber,
                  initialVal: _passportNumber,
                  onChanged: (v) => _passportNumber = v,
                ),
                const SizedBox(height: 12),
                _metaInputField(
                  label: 'Insurance Policy',
                  hint: 'Policy ID',
                  icon: Icons.verified_outlined,
                  iconColor: Colors.greenAccent,
                  initialVal: _insurancePolicyId,
                  onChanged: (v) => _insurancePolicyId = v,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  // ===========================================================================
  // 10. METADATA INPUT HELPERS
  // ===========================================================================

  List<String> _getFieldsForCategoryLabel(String? label) {
    if (label == null || label.trim().isEmpty) return [];

    final lower = label.toLowerCase();

    if (lower.contains('doc') ||
        lower.contains('документ') ||
        lower.contains('dokumen')) {
      return ['document_type', 'document_number', 'full_name'];
    } else if (lower.contains('phone') ||
        lower.contains('телефон') ||
        lower.contains('telefon') ||
        lower.contains('gadget')) {
      return ['imei', 'serial_number', 'brand_model', 'color'];
    } else if (lower.contains('car') ||
        lower.contains('авто') ||
        lower.contains('машин') ||
        lower.contains('samochód')) {
      return ['vin', 'license_plate', 'brand_model', 'color'];
    } else if (lower.contains('moto') || lower.contains('мото')) {
      return ['vin', 'license_plate', 'brand_model', 'color'];
    } else if (lower.contains('bike') ||
        lower.contains('вело') ||
        lower.contains('rower')) {
      return ['frame_number', 'brand_model', 'color'];
    } else if (lower.contains('jewel') ||
        lower.contains('ювелир') ||
        lower.contains('прикрас') ||
        lower.contains('biżuteria')) {
      return ['brand_model', 'serial_number', 'hallmark', 'engraving'];
    } else if (lower.contains('key') ||
        lower.contains('ключ') ||
        lower.contains('klucz')) {
      return ['key_type', 'keychain_description'];
    } else if (lower.contains('bag') ||
        lower.contains('сумк') ||
        lower.contains('кошел') ||
        lower.contains('portfel') ||
        lower.contains('wallet')) {
      return ['brand_model', 'color', 'contents_description'];
    }

    return ['brand_model', 'serial_number', 'additional_info'];
  }

  IconData _getIconForField(String key) {
    switch (key) {
      case 'vin':
      case 'license_plate':
        return Icons.directions_car_outlined;
      case 'imei':
        return Icons.phone_android_outlined;
      case 'serial_number':
      case 'frame_number':
        return Icons.pin_outlined;
      case 'document_type':
      case 'document_number':
        return Icons.badge_outlined;
      case 'full_name':
        return Icons.person_outline;
      case 'brand_model':
        return Icons.sell_outlined;
      case 'color':
        return Icons.palette_outlined;
      case 'hallmark':
      case 'engraving':
        return Icons.diamond_outlined;
      case 'key_type':
      case 'keychain_description':
        return Icons.key_outlined;
      case 'contents_description':
        return Icons.inventory_2_outlined;
      default:
        return Icons.tag;
    }
  }

  String _getAttrLabel(String field) {
    final trKey = 'thing_metadata.attributes.$field';

    if (_translations.containsKey(trKey) && _translations[trKey] != null) {
      return _translations[trKey].toString();
    }

    return field
        .split('_')
        .map(
          (w) => w.isNotEmpty
              ? '${w[0].toUpperCase()}${w.substring(1)}'
              : '',
        )
        .join(' ');
  }

  String _getAttrPlaceholder(String field) {
    final trKey = 'thing_metadata.placeholders.$field';

    if (_translations.containsKey(trKey) && _translations[trKey] != null) {
      return _translations[trKey].toString();
    }

    return '';
  }

  Widget _metaInputField({
    required String label,
    required IconData icon,
    required Color iconColor,
    required Function(String) onChanged,
    String? hint,
    String initialVal = '',
  }) {
    return TextFormField(
      initialValue: initialVal,
      onChanged: onChanged,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 13,
        fontFamily: 'Monospace',
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        hintStyle: TextStyle(
          color: Colors.white.withValues(alpha: 0.3),
          fontSize: 11,
        ),
        labelStyle: TextStyle(
          color: _textMuted,
          fontSize: 12,
        ),
        prefixIcon: Icon(
          icon,
          color: iconColor,
          size: 18,
        ),
        filled: true,
        fillColor: _bgDark,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  // ===========================================================================
  // 11. SUBMIT BUTTON
  // ===========================================================================

  void _handleSubmit() {
    if (_isSubmitting || _isLoadingFilters || _filters.isEmpty) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_localId == null || _actionId == null) return;

    Map<String, dynamic>? animalMetadata;
    if (_isAnimalCategory) {
      animalMetadata = {
        'chip_number': _chipNumber.trim(),
        'passport_number': _passportNumber.trim(),
        'insurance_policy_id': _insurancePolicyId.trim(),
      };
    }

    Map<String, dynamic>? thingMetadata;
    if (_isThingCategory) {
      final cleaned = Map<String, dynamic>.from(
        _thingMetadataValues,
      )..removeWhere(
          (k, v) => v == null || v.toString().trim().isEmpty,
        );

      if (cleaned.isNotEmpty) {
        thingMetadata = cleaned;
      }
    }

    final bloc = context.read<SearchBloc>();

    setState(() {
      _isSubmitting = true;
    });

    bloc.add(
      CreatePost(
        category: _category,
        title: _title.trim(),
        text: _text.trim(),
        localId: _localId!,
        choiceId: _actionId!,
        catId: _choiceId,
        latitude: _latitude,
        longitude: _longitude,
        address: _address.trim(),
        animalMetadata: animalMetadata,
        thingMetadata: thingMetadata,
        locale: bloc.currentLocale,
        imagePaths: _images.map((e) => e.path).toList(),
      ),
    );
  }

  Widget _submitButton() {
    final bool canSubmit =
        !_isSubmitting && !_isLoadingFilters && _filters.isNotEmpty;

    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: _accentOrange,
        disabledBackgroundColor: _accentOrange.withValues(alpha: 0.7),
        minimumSize: const Size(double.infinity, 60),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      onPressed: canSubmit ? _handleSubmit : null,
      child: _isSubmitting
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Colors.black,
              ),
            )
          : Text(
              tr('submit_article'),
              style: const TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
    );
  }
}
