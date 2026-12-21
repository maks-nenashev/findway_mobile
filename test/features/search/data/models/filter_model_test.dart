import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/search/data/models/filter_model.dart';

void main() {
  // ==========================================================================
  // FILTER OPTION — RAILS CONTRACT
  // ==========================================================================

  group('FilterOption — Rails compatibility', () {
    test('Parses integer ID', () {
      final option = FilterOption.fromJson({
        'id': 42,
        'label': 'Poland',
      });

      expect(option.id, 42);
      expect(option.label, 'Poland');
    });

    test('Parses string ID', () {
      final option = FilterOption.fromJson({
        'id': '42',
        'label': 'Poland',
      });

      expect(option.id, 42);
    });

    test('Missing label uses empty string', () {
      final option = FilterOption.fromJson({
        'id': 42,
      });

      expect(option.label, isEmpty);
    });

    test('Invalid identifiers must not become fabricated IDs', () {
      for (final id in [null, '', 'invalid', 12.5]) {
        expect(
          () => FilterOption.fromJson({
            'id': id,
            'label': 'Invalid option',
          }),
          throwsFormatException,
        );
      }
    });
  });

  // ==========================================================================
  // FILTER MODEL — DYNAMIC METADATA
  // ==========================================================================

  group('FilterModel — Rails JSON contract', () {
    test('Parses complete dynamic filter', () {
      final filter = FilterModel.fromJson({
        'id': 'q[country_id_eq]',
        'type': 'select',
        'label': 'Country',
        'options': [
          {'id': 1, 'label': 'Poland'},
          {'id': '2', 'label': 'Ukraine'},
        ],
      });

      expect(filter.id, 'q[country_id_eq]');
      expect(filter.type, 'select');
      expect(filter.label, 'Country');
      expect(filter.options, hasLength(2));
      expect(filter.options![0].id, 1);
      expect(filter.options![1].id, 2);
    });

    test('Missing fields use existing defaults', () {
      final filter = FilterModel.fromJson({});

      expect(filter.id, isEmpty);
      expect(filter.type, 'text');
      expect(filter.label, isEmpty);
      expect(filter.options, isNull);
    });

    test('Empty options remain an empty list', () {
      final filter = FilterModel.fromJson({
        'options': [],
      });

      expect(filter.options, isNotNull);
      expect(filter.options, isEmpty);
    });

    test('Null options remain absent', () {
      final filter = FilterModel.fromJson({
        'options': null,
      });

      expect(filter.options, isNull);
    });

    test('Unknown filter type is preserved', () {
      final filter = FilterModel.fromJson({
        'id': 'custom_field',
        'type': 'custom_future_type',
      });

      expect(filter.type, 'custom_future_type');
    });

    test('International labels are preserved', () {
      final filter = FilterModel.fromJson({
        'label': 'Województwo / Область / Česká republika',
        'options': [
          {'id': 1, 'label': 'Łódź'},
          {'id': 2, 'label': 'Київ'},
          {'id': 3, 'label': 'Praha'},
        ],
      });

      expect(
        filter.label,
        'Województwo / Область / Česká republika',
      );

      expect(
        filter.options!.map((option) => option.label).toList(),
        ['Łódź', 'Київ', 'Praha'],
      );
    });

    test('Option ordering and identifiers are preserved', () {
      final filter = FilterModel.fromJson({
        'options': [
          {'id': 30, 'label': 'Same label'},
          {'id': 10, 'label': 'Same label'},
          {'id': 20, 'label': 'Another label'},
        ],
      });

      expect(
        filter.options!.map((option) => option.id).toList(),
        [30, 10, 20],
      );
    });
  });

  // ==========================================================================
  // RESILIENCE — MALFORMED OPTIONAL DATA
  // ==========================================================================

  group('FilterModel — malformed options', () {
    test('Non-list options are treated as absent', () {
      final filter = FilterModel.fromJson({
        'id': 'country',
        'type': 'select',
        'options': {'unexpected': 'value'},
      });

      expect(filter.id, 'country');
      expect(filter.type, 'select');
      expect(filter.options, isNull);
    });

    test('Invalid option entries do not destroy valid options', () {
      final filter = FilterModel.fromJson({
        'options': [
          {'id': 1, 'label': 'Poland'},
          null,
          'invalid',
          123,
          {'id': 2, 'label': 'Ukraine'},
        ],
      });

      expect(
        filter.options!.map((option) => option.id).toList(),
        [1, 2],
      );
    });

    test('Options with invalid identifiers are skipped', () {
      final filter = FilterModel.fromJson({
        'options': [
          {'id': 1, 'label': 'Valid'},
          {'id': 'invalid', 'label': 'Invalid'},
          {'label': 'Missing ID'},
          {'id': null, 'label': 'Null ID'},
          {'id': 12.5, 'label': 'Fractional ID'},
          {'id': '2', 'label': 'Valid string ID'},
        ],
      });

      expect(
        filter.options!.map((option) => option.id).toList(),
        [1, 2],
      );
    });

    test('Malformed labels do not destroy valid options', () {
      final filter = FilterModel.fromJson({
        'options': [
          {'id': 1, 'label': 'Valid'},
          {
            'id': 2,
            'label': {'invalid': true}
          },
          {'id': 3, 'label': 'Another valid'},
        ],
      });

      expect(
        filter.options!.map((option) => option.id).toList(),
        [1, 3],
      );
    });
  });
}
