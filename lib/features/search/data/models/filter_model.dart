class FilterOption {
  final int id;
  final String label;

  FilterOption({required this.id, required this.label});

  factory FilterOption.fromJson(Map<String, dynamic> json) {
    return FilterOption(
      // Приводим к int, даже если Rails пришлет строку (защита)
      id: int.parse(json['id'].toString()),
      label: json['label'] as String? ?? '',
    );
  }
}

class FilterModel {
  final String id;
  final String type;
  final String label;
  final List<FilterOption>? options;

  FilterModel({
    required this.id,
    required this.type,
    required this.label,
    this.options,
  });

  // ==========================================================================
  // SAFE RAILS OPTION DESERIALIZATION
  // ==========================================================================
  //
  // Preserve valid options without generating artificial identifiers.
  // Invalid optional entries must not invalidate the entire filter.
  //
  static List<FilterOption>? _parseOptions(dynamic rawOptions) {
    if (rawOptions is! List) {
      return null;
    }

    final parsed = <FilterOption>[];

    for (final entry in rawOptions) {
      // Ignore non-JSON-object entries.
      if (entry is! Map<String, dynamic>) {
        continue;
      }

      // Preserve the existing nullable string label contract.
      final label = entry['label'];

      if (label != null && label is! String) {
        continue;
      }

      // Keep strict ID validation in FilterOption.
      // Never generate replacement identifiers.
      try {
        parsed.add(FilterOption.fromJson(entry));
      } on FormatException {
        continue;
      }
    }

    return parsed;
  }

  factory FilterModel.fromJson(Map<String, dynamic> json) {
    return FilterModel(
      id: json['id'] as String? ?? '',
      type: json['type'] as String? ?? 'text',
      label: json['label'] as String? ?? '',
      options: _parseOptions(json['options']),
    );
  }
}
