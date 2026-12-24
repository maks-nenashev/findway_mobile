import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

class VisualSearchSheet extends StatefulWidget {
  final String domain;
  final Map<String, dynamic> visualSearchTranslations;
  final void Function(String imagePath, String subtype) onSubmit;

  const VisualSearchSheet({
    required this.domain,
    required this.visualSearchTranslations,
    required this.onSubmit,
    super.key,
  });

  static List<String> subtypesForDomain(String domain) {
    if (domain == 'animals') return const ['dog', 'cat', 'horse'];
    return const ['bicycle', 'motorcycle', 'bag', 'jewelry'];
  }

  @override
  State<VisualSearchSheet> createState() => _VisualSearchSheetState();
}

class _VisualSearchSheetState extends State<VisualSearchSheet> {
  static const int _maxBytes = 10 * 1024 * 1024;
  static const Set<String> _allowedExtensions = {'.jpg', '.jpeg', '.png', '.webp'};

  final ImagePicker _picker = ImagePicker();
  late String _selectedSubtype;
  String? _imagePath;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _selectedSubtype = VisualSearchSheet.subtypesForDomain(widget.domain).first;
  }

  String _tr(String key, String fallback) {
    final val = widget.visualSearchTranslations[key]?.toString().trim();
    return (val != null && val.isNotEmpty) ? val : fallback;
  }

  String _subtypeLabel(String subtype) {
    final subtypesMap = widget.visualSearchTranslations['subtypes'];
    if (subtypesMap is Map && subtypesMap[subtype] != null) {
      return subtypesMap[subtype].toString();
    }
    return subtype[0].toUpperCase() + subtype.substring(1);
  }

  Future<void> _pickImage(ImageSource source) async {
    final XFile? file = await _picker.pickImage(source: source);
    if (file == null) return;

    final ext = p.extension(file.path).toLowerCase();
    if (!_allowedExtensions.contains(ext)) {
      setState(() {
        _imagePath = null;
        _errorText = _tr(
          'unsupported_format',
          'Unsupported format. Use JPEG, PNG, or WebP.',
        );
      });
      return;
    }

    final size = await File(file.path).length();
    if (size > _maxBytes) {
      setState(() {
        _imagePath = null;
        _errorText = _tr(
          'file_too_large',
          'File exceeds 10 MB limit.',
        );
      });
      return;
    }

    setState(() {
      _imagePath = file.path;
      _errorText = null;
    });
  }

  void _handleSubmit() {
    if (_imagePath == null) {
      setState(() {
        _errorText = _tr('formats_hint', 'JPEG / PNG / WebP · max 10 MB');
      });
      return;
    }
    final path = _imagePath!;
    final subtype = _selectedSubtype;
    Navigator.pop(context);
    widget.onSubmit(path, subtype);
  }

  @override
  Widget build(BuildContext context) {
    final subtypes = VisualSearchSheet.subtypesForDomain(widget.domain);
    const Color darkSlate = Color(0xFF0F172A);
    const Color cardSlate = Color(0xFF1E293B);
    const Color neonBlue = Color(0xFF00F2FF);
    const Color orangeStart = Color(0xFFFF8A00);
    const Color orangeEnd = Color(0xFFFF5E00);

    return Container(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            24,
      ),
      decoration: BoxDecoration(
        color: darkSlate,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(color: neonBlue.withValues(alpha: 0.45), width: 1.5),
        ),
        boxShadow: [
          BoxShadow(
            color: neonBlue.withValues(alpha: 0.12),
            blurRadius: 24,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: neonBlue.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: neonBlue.withValues(alpha: 0.4)),
                ),
                child: const Icon(Icons.image_search, color: neonBlue, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _tr('title', 'Visual Search'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Orbitron',
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, color: Colors.white70),
                tooltip: _tr('close', 'Close'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            _tr('category_label', 'Category'),
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: subtypes.map((subtype) {
              final selected = subtype == _selectedSubtype;
              return ChoiceChip(
                label: Text(_subtypeLabel(subtype)),
                selected: selected,
                selectedColor: neonBlue,
                backgroundColor: cardSlate,
                side: BorderSide(
                  color: selected ? neonBlue : Colors.white24,
                  width: selected ? 1.5 : 1,
                ),
                checkmarkColor: Colors.black,
                labelStyle: TextStyle(
                  color: selected ? Colors.black : Colors.white,
                  fontWeight: FontWeight.w700,
                ),
                onSelected: (_) => setState(() => _selectedSubtype = subtype),
              );
            }).toList(),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _buildSourceButton(
                  icon: Icons.photo_camera,
                  label: 'Camera',
                  accent: neonBlue,
                  bg: cardSlate,
                  onTap: () => _pickImage(ImageSource.camera),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildSourceButton(
                  icon: Icons.photo_library,
                  label: 'Gallery',
                  accent: neonBlue,
                  bg: cardSlate,
                  onTap: () => _pickImage(ImageSource.gallery),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _tr('formats_hint', 'JPEG / PNG / WebP · max 10 MB'),
            style: const TextStyle(color: Colors.white60, fontSize: 12),
          ),
          if (_imagePath != null) ...[
            const SizedBox(height: 12),
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.file(
                    File(_imagePath!),
                    height: 150,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: CircleAvatar(
                    radius: 16,
                    backgroundColor: Colors.black.withValues(alpha: 0.65),
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.close, color: Colors.white, size: 16),
                      onPressed: () => setState(() => _imagePath = null),
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (_errorText != null) ...[
            const SizedBox(height: 10),
            Text(
              _errorText!,
              style: const TextStyle(
                color: Color(0xFFFF6B6B),
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [orangeStart, orangeEnd],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: orangeStart.withValues(alpha: 0.45),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _handleSubmit,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.search, color: Colors.white, size: 22),
                      const SizedBox(width: 8),
                      Text(
                        _tr('submit', 'Find similar'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceButton({
    required IconData icon,
    required String label,
    required Color accent,
    required Color bg,
    required VoidCallback onTap,
  }) {
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.75), width: 1.2),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: accent, size: 20),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
