import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:petcare_services/data/repositories/admin_module_repository_impl.dart';
import 'package:petcare_services/domain/entities/models.dart';
import 'package:petcare_services/presentation/records/record_list_screen.dart';

import 'support/finders.dart';

void main() {
  testWidgets('top-level blueprint actions sit in the page header and run',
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
    Widget screen() => MaterialApp(
          home: RecordListScreen(
            item: item,
            load: () => repository.load('token', item),
            loadCreateForm: (config) =>
                repository.loadCreateForm('token', config),
            loadActionForm: (config, action) =>
                repository.loadCreateForm('token', config, rowAction: action),
            createRecord: (form, values) =>
                repository.createRecord('token', form, values),
            runRowAction: (config, record, action) =>
                repository.runRowAction('token', config, record, action),
          ),
        );
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    // Wide: brand buttons on the right of the page header, Create last.
    expect(find.byType(FloatingActionButton), findsNothing);
    for (final label in ['Bulk Upload', 'Sync Stock', 'Create']) {
      expect(buttonLabelled(label), findsOneWidget);
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text(label)),
        findsNothing,
      );
    }
    expect(find.text('Hidden'), findsNothing);
    expect(
      tester.getTopLeft(buttonLabelled('Create')).dx,
      greaterThan(tester.getTopLeft(buttonLabelled('Sync Stock')).dx),
    );

    // A form action opens its blueprint form and saves to its createApi.
    await tester.tap(buttonLabelled('Bulk Upload'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'December');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(writes.single.url.path, '/bulk-upload');
    expect(jsonDecode(writes.single.body), {'batchName': 'December'});

    // An endpoint-only action is confirmed, then sent.
    await tester.tap(buttonLabelled('Sync Stock'));
    await tester.pumpAndSettle();
    expect(find.text('Run this action?'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(writes.last.url.path, '/sync');

    // Phone: Create is an app bar icon, the rest in the overflow menu.
    tester.view.physicalSize = const Size(390, 800);
    await tester.pumpAndSettle();
    final appBar = find.byType(AppBar);
    expect(
      find.descendant(of: appBar, matching: find.byTooltip('Create')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    expect(find.text('Bulk Upload'), findsWidgets);
    await tester.tap(find.text('Sync Stock').last);
    await tester.pumpAndSettle();
    expect(find.text('Run this action?'), findsOneWidget);
  });

  testWidgets(
      'javascript header actions run on the checked rows (staging approve '
      '/ reject)', (tester) async {
    final writes = <http.Request>[];
    var loads = 0;
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        writes.add(request);
        final reply = request.url.path.endsWith('/commit')
            ? {
                'committed': 1,
                'failed': 0,
                'rows': [{}]
              }
            : {'rejected': 1};
        return http.Response(jsonEncode(reply), 200);
      }
      final payload = switch (request.url.path) {
        '/staging-table' => {
            'dataApi': 'inventory/api/staging-products',
            'enableMultiSelect': true,
            'mappings': {'recordId': 'stagingId'},
            'columns': [
              {'field': 'productName', 'displayName': 'Product'},
              {'field': 'status', 'displayName': 'Status'},
            ],
            // The blueprint's actions, verbatim.
            'actions': [
              {
                'action': 'Upload File',
                'displayName': 'Upload File',
                'iconName': 'fa-upload',
                'blueprintApi': 'inventory/api/blueprint/staggingUploadForm'
              },
              {
                'action': 'Approve',
                'actionType': 'javascript',
                'displayName': 'Approve',
                'iconName': 'fa-check',
                'method': 'approveStagingRows',
                'args': ['inventory/api/staging-products/commit']
              },
              {
                'action': 'Reject',
                'actionType': 'javascript',
                'displayName': 'Reject',
                'iconName': 'fa-times',
                'method': 'rejectStagingRows',
                'args': ['inventory/api/staging-products/reject']
              },
            ],
          },
        '/inventory/api/staging-products' => () {
            loads++;
            return {
              'records': [
                {'stagingId': '11', 'productName': 'Kibble', 'status': 'READY'},
                {'stagingId': '12', 'productName': 'Treats', 'status': 'READY'},
                {'stagingId': '13', 'productName': 'Toy', 'status': 'FAILED'},
              ],
            };
          }(),
        _ => throw StateError('Unexpected request: ${request.url}'),
      };
      return http.Response(jsonEncode(payload), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    const item = MenuItem(
      code: 'stagingProducts',
      name: 'Bulk Upload',
      dataTableBlueprintUrl: '/staging-table',
    );
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    await tester.pumpWidget(MaterialApp(
      home: RecordListScreen(
        item: item,
        load: () => repository.load('token', item),
        loadActionForm: (config, action) =>
            repository.loadCreateForm('token', config, rowAction: action),
        createRecord: (form, values) =>
            repository.createRecord('token', form, values),
        runSelectionAction: (config, action, records) =>
            repository.runSelectionAction('token', config, action, records),
      ),
    ));
    await tester.pumpAndSettle();
    expect(loads, 1);

    // Nothing checked: Approve and Reject wait for a selection.
    expect(buttonEnabled(tester, 'Approve'), isFalse);
    expect(buttonEnabled(tester, 'Reject'), isFalse);
    expect(buttonEnabled(tester, 'Upload File'), isTrue);

    // Check two rows (the first checkbox is the header's).
    final boxes = find.byType(Checkbox);
    await tester.tap(boxes.at(1));
    await tester.pump();
    await tester.tap(boxes.at(2));
    await tester.pumpAndSettle();
    expect(buttonEnabled(tester, 'Approve'), isTrue);
    expect(buttonEnabled(tester, 'Reject'), isTrue);
    expect(find.text('2'), findsNWidgets(2)); // the count on each button

    // Approve: confirmed, then the checked rows' ids go to args[0].
    await tester.tap(buttonLabelled('Approve'));
    await tester.pumpAndSettle();
    expect(find.text('Approve 2 selected rows?'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Approve')));
    await tester.pumpAndSettle();
    expect(writes.single.url.path, '/inventory/api/staging-products/commit');
    expect(jsonDecode(writes.single.body), {
      'stagingIds': [11, 12]
    });
    expect(find.text('1 row committed, 1 row skipped (not READY).'),
        findsOneWidget);
    // Rows unchecked and the list reloaded.
    expect(loads, 2);
    expect(buttonEnabled(tester, 'Approve'), isFalse);

    // Reject the third row; Cancel sends nothing.
    await tester.tap(find.byType(Checkbox).at(3));
    await tester.pumpAndSettle();
    await tester.tap(buttonLabelled('Reject'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(writes, hasLength(1));
    await tester.tap(buttonLabelled('Reject'));
    await tester.pumpAndSettle();
    expect(find.text('Reject 1 selected row?'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Reject')));
    await tester.pumpAndSettle();
    expect(writes.last.url.path, '/inventory/api/staging-products/reject');
    expect(jsonDecode(writes.last.body), {
      'stagingIds': [13]
    });
    expect(find.text('1 row rejected.'), findsOneWidget);
  });
}
