import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:petcare_services/data/repositories/form_payload.dart';
import 'package:petcare_services/data/repositories/form_prefill.dart';
import 'package:petcare_services/domain/forms/form_rules.dart';
import 'package:petcare_services/domain/repositories/admin_module_repository.dart';

ModuleFormField _field(
  String name, {
  String label = '',
  String type = '',
  bool required = false,
  int? min,
  int? max,
  String? allow,
  String? maxValueField,
  Map<String, String>? options,
  bool multiple = false,
  int? maxBytes,
  List<String> initialFiles = const [],
}) =>
    ModuleFormField(
      input: SearchFilterField(
          field: name, label: label.isEmpty ? name : label, options: options),
      fieldType: type,
      isRadio: type == 'radiobutton',
      isRequired: required,
      minLength: min,
      maxLength: max,
      allowedValues: allow,
      maxValueField: maxValueField,
      multipleFiles: multiple,
      maxFileBytes: maxBytes,
      initialFiles: initialFiles,
    );

ModuleFormFile _file(String name, [int size = 3]) =>
    ModuleFormFile(name, Uint8List(size), 'image/png');

void main() {
  group('validateFormText', () {
    test('mandatory: "<displayName> is required"', () {
      final field = _field('brand', label: 'Brand name', required: true);
      expect(validateFormText(field, '  '), 'Brand name is required');
      expect(validateFormText(field, 'Acme'), isNull);
      expect(validateFormText(_field('x'), ''), isNull);
    });

    test('minSize / maxSize', () {
      final field = _field('code', min: 3, max: 5);
      expect(validateFormText(field, 'ab'), 'Use at least 3 characters.');
      expect(validateFormText(field, 'abcdef'), 'Use at most 5 characters.');
      expect(validateFormText(field, 'abcd'), isNull);
    });

    test('allowValues for text', () {
      final alphaNumeric = _field('a', allow: 'alphaNumeric');
      expect(validateFormText(alphaNumeric, 'Dog Food 2'), isNull);
      expect(validateFormText(alphaNumeric, 'Dog-Food'), isNotNull);
      final alphaDigital = _field('b', allow: 'alphaDigital');
      expect(validateFormText(alphaDigital, 'SKU_1.2-a'), isNull);
      expect(validateFormText(alphaDigital, 'SKU 1'), isNotNull);
      final onlyDigital = _field('c', allow: 'onlyDigital');
      expect(validateFormText(onlyDigital, '0042'), isNull);
      expect(validateFormText(onlyDigital, '4.2'), 'Use digits only.');
    });

    test('maxValueField: not above the sibling field', () {
      final price = _field('sellingPrice', maxValueField: 'mrpPrice');
      String? sibling(String name) => name == 'mrpPrice' ? '120' : null;
      expect(validateFormText(price, '100', sibling: sibling), isNull);
      expect(
          validateFormText(price, '130',
              sibling: sibling, labelOf: (_) => 'MRP'),
          'Must be at most MRP.');
      expect(
          validateFormText(price, 'abc', sibling: sibling), 'Enter a number.');
    });
  });

  test('validateFiles: allowed extensions and size', () {
    final field = _field('image',
        type: 'fileupload', allow: 'jpg, PNG', maxBytes: 2 * 1024 * 1024);
    expect(validateFiles(field, [_file('a.png')]), isNull);
    expect(validateFiles(field, [_file('a.gif')]), contains('use jpg, png'));
    expect(validateFiles(field, [_file('a.jpg', 3 * 1024 * 1024)]),
        'a.jpg is larger than 2MB.');
  });

  test('isChecked accepts true, "true", 1 and "1"', () {
    for (final value in [true, 'true', 'TRUE', 1, '1']) {
      expect(isChecked(value), isTrue, reason: '$value');
    }
    for (final value in [false, 'false', 0, '0', null, '']) {
      expect(isChecked(value), isFalse, reason: '$value');
    }
  });

  group('buildJsonPayload', () {
    final form = ModuleRecordForm(
      fields: [
        _field('name'),
        _field('type', options: {'a': 'A'}),
        _field('active', type: 'checkbox'),
      ],
      groups: [
        ModuleFormGroup(
          input: const SearchFilterField(field: 'sizes', label: 'Sizes'),
          fields: [_field('size')],
          initialRows: const [],
          addLabel: 'Add',
        ),
        ModuleFormGroup(
          input: const SearchFilterField(field: 'address', label: 'Address'),
          fields: [_field('city')],
          initialRows: const [],
          addLabel: 'Add',
          isSingle: true,
        ),
      ],
    );

    test('every field is sent, empty ones included', () {
      expect(buildJsonPayload(form, {'name': '  Kibble  '}), {
        'name': 'Kibble',
        'type': null,
        'active': false,
        'sizes': [],
        'address': <String, Object?>{},
      });
    });

    test('groups are lists of rows, a nonrepeatableGroup one object', () {
      final body = buildJsonPayload(form, {
        'name': '',
        'type': 'a',
        'active': 'true',
        '_internal': 'x',
        'sizes': [
          {'size': 'S', '_rowKey': 1},
          {'size': 'M'},
        ],
        'address': [
          {'city': 'Pune'},
        ],
      });
      expect(body, {
        'name': '',
        'type': 'a',
        'active': true,
        'sizes': [
          {'size': 'S'},
          {'size': 'M'},
        ],
        'address': {'city': 'Pune'},
      });
    });
  });

  group('buildMultipartPayload', () {
    final form = ModuleRecordForm(
      fields: [
        _field('name'),
        _field('active', type: 'checkbox'),
        _field('type', options: {'a': 'A'}),
        _field('logo',
            type: 'fileupload',
            multiple: true,
            initialFiles: ['https://cdn/old-logo.png', 'https://cdn/keep.png']),
      ],
      groups: [
        ModuleFormGroup(
          input: const SearchFilterField(field: 'variants', label: 'Variants'),
          fields: [
            _field('size'),
            _field('image', type: 'fileupload'),
          ],
          initialRows: const [
            {'id': 'v1', 'size': 'S', 'image': 'https://cdn/s.png'},
            {'id': 'v2', 'size': 'M', 'image': 'https://cdn/m.png'},
          ],
          addLabel: 'Add',
        ),
        ModuleFormGroup(
          input: const SearchFilterField(field: 'banner', label: 'Banner'),
          fields: [_field('photo', type: 'fileupload')],
          initialRows: const [],
          addLabel: 'Add',
          isSingle: true,
        ),
      ],
    );

    test('files, groups, checkboxes and removeImages', () {
      final payload = buildMultipartPayload(form, {
        'name': ' Kibble ',
        'active': true,
        'type': '',
        'logo': ['https://cdn/keep.png', _file('new-logo.png')],
        'variants': [
          // Loaded row keeps its image.
          {'id': 'v1', 'size': 'S', 'image': 'https://cdn/s.png'},
          // Loaded row with a newly picked image (its old one is removed).
          {
            'id': 'v2',
            'size': 'M',
            'image': [_file('m2.png')],
          },
          // New row.
          {
            'size': 'L',
            'image': [_file('l.png')],
          },
        ],
        'banner': [
          {
            'photo': [_file('b.png')],
          },
        ],
      });

      final parts = {
        for (final (name, value) in payload.fields)
          if (name != 'removeImages') name: value,
      };
      expect(parts['name'], 'Kibble');
      expect(parts['active'], 'true');
      expect(parts.containsKey('type'), isFalse, reason: 'unset choice');
      expect(jsonDecode(parts['variants']!), [
        {'id': 'v1', 'size': 'S', 'image': 'https://cdn/s.png'},
        {'id': 'v2', 'size': 'M'},
        {'size': 'L'},
      ]);
      expect(jsonDecode(parts['banner']!), <String, Object?>{});
      expect([
        for (final (name, file) in payload.files) '$name=${file.name}'
      ], [
        'logo=new-logo.png',
        'variants[1][image]=m2.png',
        'variants[2][image]=l.png',
        'banner[photo]=b.png',
      ]);
      expect(
        [
          for (final (name, value) in payload.fields)
            if (name == 'removeImages') value,
        ],
        unorderedEquals(['https://cdn/old-logo.png', 'https://cdn/m.png']),
      );
    });

    test('a form with files is multipart even when none is picked', () {
      expect(form.hasFiles, isTrue);
      final payload = buildMultipartPayload(form, {'name': 'x'});
      expect(payload.files, isEmpty);
      expect(payload.fields.map((part) => part.$1), contains('name'));
    });
  });

  group('pickPrefill', () {
    test('top level: the object with the most form field names', () {
      final prefill = pickPrefill(
        {
          'status': 200,
          'data': {'fromLocation': 'A', 'toLocation': 'B', 'note': 'x'},
        },
        fields: {'fromLocation', 'toLocation'},
      );
      expect(prefill['fromLocation'], 'A');
      expect(prefill['toLocation'], 'B');
    });

    test('a single records[0] counts as the record', () {
      final prefill = pickPrefill({
        'records': [
          {'name': 'Kibble'}
        ]
      }, fields: {
        'name'
      });
      expect(prefill['name'], 'Kibble');
    });

    test('a group takes the list under its own name', () {
      final prefill = pickPrefill(
        {
          'items': [
            {'upc': '1'}
          ],
          'other': [
            {'qty': 2}
          ],
        },
        fields: {'items'},
        groups: {
          'items': {'upc', 'qty'},
        },
      );
      expect(prefill['items'], [
        {'upc': '1'}
      ]);
    });

    test('else the list whose rows share the most child fields, lifted', () {
      final prefill = pickPrefill(
        {
          'cart': {
            'lines': [
              {
                'quantity': 2,
                'variant': {'upc': '890', 'variantName': '1 kg'},
              },
            ],
            'notes': [
              {'text': 'hi'}
            ],
          },
        },
        fields: {'fromLocation'},
        groups: {
          'items': {'upc', 'quantity'},
        },
      );
      expect(prefill['items'], [
        {
          'upc': '890',
          'variantName': '1 kg',
          'quantity': 2,
          'variant': {'upc': '890', 'variantName': '1 kg'},
        },
      ]);
    });

    test('else the only list in the reply', () {
      final prefill = pickPrefill(
        [
          {'a': 1},
          {'a': 2},
        ],
        fields: {'x'},
        groups: {
          'rows': {'b'},
        },
      );
      expect(prefill['rows'], [
        {'a': 1},
        {'a': 2},
      ]);
    });
  });
}
