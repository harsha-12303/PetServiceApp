import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:petcare_services/data/repositories/admin_module_repository_impl.dart';
import 'package:petcare_services/domain/entities/models.dart';
import 'package:petcare_services/presentation/home/views/admin_module_screen.dart';

void main() {
  testWidgets('top-level blueprint actions show as floating buttons and run',
      (tester) async {
    final writes = <http.Request>[];
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        writes.add(request);
        return http.Response('', 201);
      }
      final payload = switch (request.url.path) {
        '/bulk-table' => {
            'dataApi': '/bulk-list',
            'actions': [
              {'action': 'create', 'blueprintApi': '/create-form'},
              {
                'action': 'bulkUpload',
                'displayName': 'Bulk Upload',
                'blueprintApi': '/bulk-form'
              },
              {
                'action': 'syncStock',
                'displayName': 'Sync Stock',
                'createApi': '/sync'
              },
              {'action': 'hidden', 'displayName': 'Hidden', 'display': false},
            ],
          },
        '/bulk-list' => {'records': []},
        '/bulk-form' => {
            'createApi': '/bulk-upload',
            'createForm': [
              {'field': 'batchName', 'displayName': 'Batch name'},
            ],
          },
        _ => throw StateError('Unexpected request: ${request.url}'),
      };
      return http.Response(jsonEncode(payload), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    const item = MenuItem(
      code: 'bulkUpload',
      name: 'Bulk Upload',
      dataTableBlueprintUrl: '/bulk-table',
    );
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
        item: item,
        load: () => repository.load('token', item),
        loadCreateForm: (config) => repository.loadCreateForm('token', config),
        loadActionForm: (config, action) =>
            repository.loadCreateForm('token', config, rowAction: action),
        createRecord: (form, values) =>
            repository.createRecord('token', form, values),
        runRowAction: (config, record, action) =>
            repository.runRowAction('token', config, record, action),
      ),
    ));
    await tester.pumpAndSettle();

    // Every action is a floating button (bottom right), none in the header.
    expect(find.byType(FloatingActionButton), findsNWidgets(3));
    expect(find.widgetWithText(FloatingActionButton, 'Create'), findsOneWidget);
    expect(find.widgetWithText(FloatingActionButton, 'Bulk Upload'), findsOneWidget);
    expect(find.widgetWithText(FloatingActionButton, 'Sync Stock'), findsOneWidget);
    expect(find.text('Hidden'), findsNothing);

    // A form action opens its blueprint form and saves to its createApi.
    await tester.tap(find.widgetWithText(FloatingActionButton, 'Bulk Upload'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'December');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(writes.single.url.path, '/bulk-upload');
    expect(jsonDecode(writes.single.body), {'batchName': 'December'});

    // An endpoint-only action is confirmed, then sent.
    await tester.tap(find.widgetWithText(FloatingActionButton, 'Sync Stock'));
    await tester.pumpAndSettle();
    expect(find.text('Run this action?'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(writes.last.url.path, '/sync');
  });
}
