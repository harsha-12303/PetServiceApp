import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:petcare_services/data/repositories/admin_module_repository_impl.dart';
import 'package:petcare_services/domain/entities/models.dart';
import 'package:petcare_services/domain/forms/form_rules.dart';
import 'package:petcare_services/domain/repositories/admin_module_repository.dart';
import 'package:petcare_services/presentation/home/views/admin_module_screen.dart';

AdminModuleRepositoryImpl _repository(Map<String, Object> routes) =>
    AdminModuleRepositoryImpl((_) async => [],
        client: MockClient((request) async {
          final payload = routes[request.url.path] ??
              (throw StateError('Unexpected request: ${request.url}'));
          return http.Response(jsonEncode(payload), 200);
        }));

void main() {
  test('rules pattern and patternMessage validate a field', () {
    const field = ModuleFormField(
      input: SearchFilterField(field: 'pin', label: 'PIN code'),
      pattern: r'^\d{6}$',
      patternMessage: 'Enter a 6 digit PIN code.',
    );
    expect(validateFormText(field, '12345'), 'Enter a 6 digit PIN code.');
    expect(validateFormText(field, '560001'), isNull);
    const noMessage = ModuleFormField(
      input: SearchFilterField(field: 'pin', label: 'PIN code'),
      pattern: r'^\d{6}$',
    );
    expect(validateFormText(noMessage, 'abc'), 'Enter a valid PIN code.');
  });

  test('form blueprint sets field rules, details, title and multipart',
      () async {
    final repository = _repository({
      '/table': {'dataApi': '/list'},
      '/form': {
        'createApi': '/save',
        'multipart': true,
        'detailsTitle': 'Batch details',
        'detailFields': [
          {'field': 'batchNo', 'displayName': 'Batch number'},
        ],
        'createForm': [
          {
            'field': 'pin',
            'displayName': 'PIN',
            'rules': [
              {'pattern': r'^\d{6}$', 'patternMessage': 'Six digits.'}
            ],
          },
          {
            'field': 'share',
            'displayName': 'Share',
            'rules': [
              {'percentage': true}
            ],
          },
        ],
      },
    });
    const item = MenuItem(code: 'x', name: 'X', dataTableBlueprintUrl: '/table');
    final config = await repository.loadConfiguration('token', item);
    final form = await repository.loadCreateForm('token', config,
        rowAction:
            const AdminRowAction({'action': 'make', 'blueprintApi': '/form'}));
    final pin = form.fields.firstWhere((f) => f.input.field == 'pin');
    expect(pin.pattern, r'^\d{6}$');
    expect(pin.patternMessage, 'Six digits.');
    expect(form.fields.firstWhere((f) => f.input.field == 'share').isPercentage,
        isTrue);
    expect(form.multipart, isTrue);
    expect(form.detailsTitle, 'Batch details');
  });

  testWidgets(
      'visibilityCriteria decide row actions; emptyMessage and openAs are read',
      (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    final repository = _repository({
      '/transfers': {
        'dataApi': '/transfer-list',
        'dataGrid': [
          {'field': 'transferNo', 'displayName': 'Transfer'},
        ],
        'rowLevelActions': [
          // The built-in rule would disable Dispatch on a DISPATCHED row.
          {
            'action': 'dispatch',
            'displayName': 'Dispatch',
            'createApi': '/dispatch',
            'visibilityCriteria': "field.status == 'DISPATCHED'",
          },
          {
            'action': 'receive',
            'displayName': 'Receive',
            'createApi': '/receive',
            'visibilityCriteria': "field.status == 'DRAFT'",
          },
        ],
      },
      '/transfer-list': {
        'records': [
          {'transferNo': 'T1', 'status': 'DISPATCHED'},
        ],
      },
    });
    const item = MenuItem(
        code: 'transfers', name: 'Transfers', dataTableBlueprintUrl: '/transfers');
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
        item: item,
        load: () => repository.load('token', item),
        runRowAction: (_, __, ___) async {},
      ),
    ));
    await tester.pumpAndSettle();
    bool enabled(String label) =>
        tester.widget<TextButton>(find.widgetWithText(TextButton, label))
            .onPressed !=
        null;
    expect(enabled('Dispatch'), isTrue);
    expect(enabled('Receive'), isFalse);

    expect(const AdminRowAction({'action': 'view', 'openAs': 'Bill'}).openAs,
        'bill');
  });

  testWidgets('emptyMessage replaces the default empty text', (tester) async {
    final repository = _repository({
      '/t': {'dataApi': '/l', 'emptyMessage': 'No uploads yet.'},
      '/l': {'records': []},
    });
    const item = MenuItem(code: 'u', name: 'U', dataTableBlueprintUrl: '/t');
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
          item: item, load: () => repository.load('token', item)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No uploads yet.'), findsOneWidget);
    expect(find.text('No records found.'), findsNothing);
  });
}
