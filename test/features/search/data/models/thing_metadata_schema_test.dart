import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/search/data/models/thing_metadata_schema.dart';

void main() {
  // ==========================================================================
  // IDENTIFICATION METADATA CONTRACT
  // ==========================================================================

  const expectedSchemas = <String, List<String>>{
    'documents': [
      'document_type',
      'document_number',
      'full_name',
    ],
    'phones': [
      'brand_model',
      'imei',
      'serial_number',
      'color',
    ],
    'cars': [
      'brand_model',
      'vin',
      'license_plate',
      'color',
    ],
    'motorcycles': [
      'brand_model',
      'vin',
      'license_plate',
      'color',
    ],
    'bicycles': [
      'brand_model',
      'frame_number',
      'color',
    ],
    'jewelry': [
      'brand_model',
      'serial_number',
      'hallmark',
      'engraving',
    ],
    'keys': [
      'key_type',
      'keychain_description',
    ],
    'bags_wallets': [
      'brand_model',
      'color',
      'contents_description',
    ],
    'other': [
      'brand_model',
      'serial_number',
      'additional_info',
    ],
  };

  group('ThingMetadataSchema — category contracts', () {
    for (final entry in expectedSchemas.entries) {
      test('Identification fields for ${entry.key}', () {
        final fields = ThingMetadataSchema.getFieldsForCategory(
          entry.key,
        );

        expect(fields, orderedEquals(entry.value));
      });
    }
  });

  // ==========================================================================
  // CATEGORY NORMALIZATION
  // ==========================================================================

  group('ThingMetadataSchema — normalization', () {
    test('Uppercase category and whitespace are normalized', () {
      expect(
        ThingMetadataSchema.getFieldsForCategory('  CARS  '),
        expectedSchemas['cars'],
      );

      expect(
        ThingMetadataSchema.getFieldsForCategory('  PhOnEs  '),
        expectedSchemas['phones'],
      );
    });

    test('Null category produces no metadata fields', () {
      expect(
        ThingMetadataSchema.getFieldsForCategory(null),
        isEmpty,
      );
    });

    test('Unknown and empty categories use existing fallback', () {
      for (final category in ['unknown_category', '', '   ']) {
        expect(
          ThingMetadataSchema.getFieldsForCategory(category),
          expectedSchemas['other'],
        );
      }
    });
  });

  // ==========================================================================
  // INTERNAL SCHEMA CONSISTENCY
  // ==========================================================================

  group('ThingMetadataSchema — integrity', () {
    test('Every metadata field has a non-empty label', () {
      for (final entry in ThingMetadataSchema.schema.entries) {
        for (final field in entry.value) {
          expect(
            ThingMetadataSchema.fieldLabels.containsKey(field),
            isTrue,
            reason: '${entry.key}: missing label for $field',
          );

          expect(
            ThingMetadataSchema.fieldLabels[field]!.trim(),
            isNotEmpty,
          );
        }
      }
    });

    test('No category contains duplicate fields', () {
      for (final entry in ThingMetadataSchema.schema.entries) {
        expect(
          entry.value.toSet().length,
          entry.value.length,
          reason: 'Duplicate fields in ${entry.key}',
        );
      }
    });
  });
}
