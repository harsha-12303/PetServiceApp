import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:petcare_services/core/errors/app_exception.dart';
import 'package:petcare_services/core/network/api_config.dart';
import 'package:petcare_services/data/datasources/auth_remote_data_source.dart';
import 'package:petcare_services/data/datasources/cart_remote_data_source.dart';
import 'package:petcare_services/data/datasources/catalog_remote_data_source.dart';
import 'package:petcare_services/data/repositories/admin_module_repository_impl.dart';
import 'package:petcare_services/data/repositories/auth_repository_impl.dart';
import 'package:petcare_services/data/repositories/cart_repository_impl.dart';
import 'package:petcare_services/data/repositories/catalog_repository_impl.dart';
import 'package:petcare_services/domain/repositories/admin_module_repository.dart';
import 'package:petcare_services/domain/entities/models.dart';
import 'package:petcare_services/domain/repositories/auth_repository.dart';
import 'package:petcare_services/domain/repositories/cart_repository.dart';
import 'package:petcare_services/domain/repositories/catalog_repository.dart';
import 'package:petcare_services/domain/usecases/get_brand_names_use_case.dart';
import 'package:petcare_services/domain/usecases/get_products_use_case.dart';
import 'package:petcare_services/presentation/app.dart';
import 'package:petcare_services/presentation/home/views/admin_module_screen.dart';
import 'package:petcare_services/presentation/home/views/module_record_group.dart';
import 'package:petcare_services/presentation/home/views/module_record_screen.dart';
import 'package:petcare_services/presentation/home/views/record_form_layout.dart';
import 'package:petcare_services/presentation/shared/widgets/blueprint_search_bar.dart';
import 'package:petcare_services/presentation/shared/widgets/blueprint_product_card.dart';
import 'package:petcare_services/presentation/shared/widgets/product_card.dart';
import 'package:petcare_services/presentation/shared/widgets/search_filter_dropdown.dart';
import 'package:petcare_services/presentation/orders/viewmodels/cart_view_model.dart';
import 'package:petcare_services/presentation/orders/viewmodels/create_order_view_model.dart';
import 'package:petcare_services/presentation/orders/views/product_detail_screen.dart';
import 'package:petcare_services/presentation/orders/views/create_order_screen.dart';
import 'package:petcare_services/presentation/orders/views/checkout_screen.dart';
import 'package:petcare_services/presentation/orders/views/cart_screen.dart';

import 'support/fake_cart_repository.dart';

void main() {
  testWidgets('phone quick dropdowns share a row beside Filters',
      (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    final header = HeaderSearchController();
    addTearDown(header.dispose);
    Map<String, String>? applied;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BlueprintSearchBar(
          load: () async => const [
            SearchFilterField(field: 'q', label: 'Search products'),
            SearchFilterField(
                field: 'productType',
                label: 'Product Type',
                options: {'FOOD': 'Food'}),
            SearchFilterField(
                field: 'petType', label: 'Pet Type', options: {'DOG': 'Dog'}),
            SearchFilterField(
                field: 'upc', label: 'UPC', placeholder: 'Search by UPC'),
            SearchFilterField(
                field: 'brand', label: 'Brand', quickSearch: false),
          ],
          values: const {},
          onChanged: (values) => applied = values,
          headerSearch: header,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final product = find.byKey(const ValueKey('productType'));
    final pet = find.byKey(const ValueKey('petType'));
    final upc = find.byKey(const ValueKey('upc'));

    for (final width in [360.0, 320.0, 280.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpAndSettle();
      final left = tester.getRect(product);
      final right = tester.getRect(pet);
      final search = tester.getRect(upc);
      expect(left.top, right.top);
      expect(left.width, closeTo(right.width, .01));
      expect(left.right, lessThan(right.left));
      expect(search.top, greaterThan(right.bottom));
      expect(search.right, closeTo(right.right, .01));
      expect(find.byTooltip('Filters'), findsOneWidget);
    }

    await tester.tap(pet);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dog').last);
    await tester.pumpAndSettle();
    expect(applied, {'petType': 'DOG'});
    expect(tester.takeException(), isNull);
  });

  for (final remote in [false, true]) {
    testWidgets('Long filter menu stays anchored after a selection ($remote)',
        (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      final options = {for (var i = 1; i <= 20; i++) '$i': 'Brand $i'};
      Map<String, String>? applied;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: BlueprintSearchBar(
            load: () async => [
              SearchFilterField(
                field: 'brand',
                label: 'Brand',
                quickSearch: false,
                options: remote ? null : options,
                loadOptions: remote ? (_) async => options : null,
              ),
            ],
            values: const {'brand': '1'},
            onChanged: (values) => applied = values,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();

      final field = find.byType(SearchFilterDropdown);
      final all = find.widgetWithText(MenuItemButton, 'All');
      final menu =
          find.ancestor(of: all, matching: find.byType(Scrollable)).first;
      await tester.tap(field);
      await tester.pumpAndSettle();
      final position = tester.getRect(menu);
      expect(position.top, greaterThanOrEqualTo(tester.getRect(field).bottom));
      expect(position.height, lessThanOrEqualTo(240));

      final next = find.widgetWithText(MenuItemButton, 'Brand 9');
      await tester.scrollUntilVisible(next, 160, scrollable: menu);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.descendant(of: field, matching: find.text('Brand 9')),
          findsOneWidget);

      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(tester.getRect(menu), position);
      expect(all.hitTestable(), findsOneWidget);
      await tester.tap(all);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      expect(applied, isEmpty);
    });
  }

  for (final table in [false, true]) {
    testWidgets(
        'page searches stay side by side at every width (table: $table)',
        (tester) async {
      addTearDown(tester.view.reset);
      final header = HeaderSearchController();
      final recordSearchFocus = FocusNode();
      addTearDown(header.dispose);
      addTearDown(recordSearchFocus.dispose);
      tester.view.devicePixelRatio = 1;
      Map<String, String>? applied;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: BlueprintSearchBar(
            load: () async => [
              if (!table) const SearchFilterField(field: 'q', label: 'Search'),
              const SearchFilterField(
                  field: 'productName', label: 'Search by product name'),
              const SearchFilterField(
                  field: 'status', label: 'Status', options: {'OPEN': 'Open'}),
              const SearchFilterField(
                  field: 'upc', label: 'Search by UPC code'),
              const SearchFilterField(
                  field: 'location',
                  label: 'Location',
                  options: {'A': 'Store'}),
              const SearchFilterField(
                  field: 'brand', label: 'Brand', quickSearch: false),
            ],
            values: const {},
            onChanged: (values) => applied = values,
            headerSearch: table ? null : header,
            recordSearchFocus: table ? recordSearchFocus : null,
          ),
        ),
      ));

      for (final width in [320.0, 390.0, 600.0, 800.0, 1280.0]) {
        tester.view.physicalSize = Size(width, width < 600 ? 800 : 600);
        await tester.pumpAndSettle();
        final name = tester.getRect(find.byKey(const ValueKey('productName')));
        final upc = tester.getRect(find.byKey(const ValueKey('upc')));
        final status = tester.getRect(find.byKey(const ValueKey('status')));
        final location = tester.getRect(find.byKey(const ValueKey('location')));
        expect(name.top, upc.top, reason: 'screen width $width');
        expect(name.right, lessThan(upc.left));
        expect(name.width, closeTo(upc.width, .1));
        expect(status.top, location.top, reason: 'screen width $width');
        expect(status.right, lessThan(location.left));
        expect(status.width, closeTo(location.width, .1));
        expect(find.byTooltip('Filters'), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('search-q')), findsNothing);
      await tester.enterText(
          find.byKey(const ValueKey('search-productName')), 'Kibble');
      await tester.enterText(find.byKey(const ValueKey('search-upc')), '123');
      await tester.pumpAndSettle(const Duration(milliseconds: 250));
      expect(applied, {'productName': 'Kibble', 'upc': '123'});
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('repeatable groups render configured dropdown choices',
      (tester) async {
    final formKey = GlobalKey<FormState>();
    List<Map<String, Object?>>? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Form(
          key: formKey,
          child: ModuleRecordGroup(
            enabled: true,
            onSaved: (rows) => saved = rows,
            group: ModuleFormGroup(
              input: const SearchFilterField(
                  field: 'items', label: 'Rejected items'),
              addLabel: 'Add item',
              initialRows: <Map<String, Object?>>[{}],
              fields: const [
                ModuleFormField(
                  isRequired: true,
                  input: SearchFilterField(
                    field: 'rejectionReason',
                    label: 'Rejection Reason',
                    options: {'DAMAGED': 'Damaged'},
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Damaged').last);
    await tester.pumpAndSettle();
    formKey.currentState!.save();
    expect(saved, [
      {'rejectionReason': 'DAMAGED'}
    ]);
  });

  testWidgets(
      'Table blueprints use responsive cards and scroll through all records',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(380, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const item = MenuItem(code: 'receipts', name: 'Receipts');
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
        item: item,
        load: () async => AdminModuleData(
          columns: const [
            AdminModuleColumn('invoiceNumber', 'Bill no.'),
            AdminModuleColumn('createdAt', 'Billed on'),
            AdminModuleColumn('customerName', 'Buyer'),
            AdminModuleColumn('totalAmount', 'Total'),
            AdminModuleColumn('paymentMode', 'Paid by'),
            AdminModuleColumn('auditCode', 'Audit code', showOnMobile: false),
          ],
          records: [
            for (var i = 1; i <= 8; i++)
              {
                'invoiceNumber': 'Receipt $i',
                'createdAt': '2026-12-02T04:28:15.727699Z',
                'customerName': 'Customer $i',
                'totalAmount': 6141,
                'paymentMode': 'CASH',
                'auditCode': 'AUD-$i',
              },
          ],
          configuration: const AdminModuleConfiguration(
            item: item,
            blueprint: {
              'defaultDisplayMode': 'table',
              'rowLevelActions': [
                {
                  'action': 'view',
                  'displayName': 'Open receipt',
                  'dataApi': '/receipt'
                },
              ],
            },
            actions: [],
          ),
        ),
        loadRecordDetails: (_, __, ___) async =>
            const AdminModuleData(columns: [], records: []),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Receipt 1')).dy,
        lessThan(tester.getTopLeft(find.text('Receipt 2')).dy));
    expect(find.text('AUD-1'), findsNothing);
    expect(find.text('Buyer'), findsWidgets);
    expect(find.text('₹6,141.00'), findsWidgets);
    expect(find.widgetWithText(TextButton, 'Open receipt'), findsWidgets);
    expect(find.text('Next'), findsNothing);

    await tester.binding.setSurfaceSize(const Size(1100, 440));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Receipt 1')).dy,
        tester.getTopLeft(find.text('Receipt 2')).dy);
    expect(find.text('AUD-1'), findsOneWidget);
    expect(find.text('Previous'), findsNothing);
    expect(find.text('Next'), findsNothing);
    expect(find.textContaining('Showing'), findsNothing);
    await tester.scrollUntilVisible(find.text('Receipt 8'), 250,
        scrollable: find.byType(Scrollable));
    await tester.pumpAndSettle();
    expect(find.text('Receipt 8').hitTestable(), findsOneWidget);
  });

  testWidgets('Walk-in Orders presents compact bills on a phone',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    const item = MenuItem(code: 'walkInOrders', name: 'Walk-in Orders');
    const billedOn = '2026-12-02T04:28:15.727699Z';
    var viewed = false;
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
        item: item,
        load: () async => const AdminModuleData(
          columns: [
            AdminModuleColumn('invoiceNumber', 'Bill No'),
            AdminModuleColumn('createdAt', 'Billed On'),
            AdminModuleColumn('customerName', 'Customer'),
            AdminModuleColumn('totalAmount', 'Total'),
            AdminModuleColumn('paymentMode', 'Paid By'),
          ],
          records: [
            {
              'id': 'bill-4',
              'invoiceNumber': 'POS-FLN-STR01-000004',
              'createdAt': billedOn,
              'customerName': 'Raju',
              'totalAmount': 6141.0,
              'paymentMode': 'CASH',
            }
          ],
          configuration: AdminModuleConfiguration(
            item: item,
            blueprint: {
              'rowLevelActions': [
                {
                  'action': 'view',
                  'displayName': 'View bill',
                  'dataApi': '/bills/{recordId}',
                },
                {
                  'action': 'resendReceipt',
                  'displayName': 'Resend receipt',
                  'createApi': '/bills/{recordId}/receipt',
                },
              ],
            },
            actions: [],
          ),
        ),
        loadRecordDetails: (configuration, record, action) async {
          expect(record['id'], 'bill-4');
          viewed = true;
          return const AdminModuleData(columns: [], records: [
            {
              'orderNo': 'POS-FLN-STR01-000004',
              'fulfilmentType': 'WALK_IN',
              'locationCode': 'FLN-STR01',
              'customerName': 'Raju',
              'customerPhone': '9876543210',
              'orderStatus': 'COMPLETED',
              'paymentStatus': 'PAID',
              'subtotal': 6141.0,
              'discountTotal': 0.0,
              'deliveryFee': 0.0,
              'grandTotal': 6141.0,
              'itemCount': 1,
              'placedAt': billedOn,
              'items': [
                {
                  'upc': '2000000000245',
                  'variantName': 'Pedigree Adult Dog Food',
                  'quantity': 1,
                  'unitPrice': 6141.0,
                  'lineTotal': 6141.0,
                }
              ],
              'payments': [
                {
                  'paymentMode': 'ONLINE',
                  'paymentMethod': 'UPI',
                  'amount': 6141.0,
                  'status': 'SUCCESS',
                  'gateway': 'RAZORPAY',
                  'gatewayPaymentId': 'pay_example',
                }
              ],
            }
          ]);
        },
        runRowAction: (configuration, record, action) async {},
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('POS-FLN-STR01-000004'), findsOneWidget);
    expect(find.text(billedOn), findsNothing);
    expect(find.textContaining(' · '), findsOneWidget);
    expect(find.text('₹6,141'), findsOneWidget);
    expect(find.text('Raju'), findsOneWidget);
    expect(find.text('CASH'), findsOneWidget);
    expect(
      find.widgetWithText(TextButton, 'Resend receipt').hitTestable(),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('View bill'));
    await tester.pumpAndSettle();
    expect(viewed, isTrue);
    expect(find.text('View Bill'), findsOneWidget);
    expect(find.text('Pedigree Adult Dog Food'), findsOneWidget);
    expect(find.text('ONLINE · UPI'), findsOneWidget);
    expect(find.text('pay_example'), findsOneWidget);
  });

  testWidgets('transfer actions follow status and badges stay on one line',
      (tester) async {
    const item = MenuItem(code: 'receiveStock', name: 'Receive Stock');
    const actions = [
      {
        'action': 'dispatch',
        'displayName': 'Dispatch',
        'createApi': '/transfers/{recordId}/dispatch',
      },
      {
        'action': 'receive',
        'displayName': 'Receive',
        'createApi': '/transfers/{recordId}/receive',
      },
      {
        'action': 'cancel',
        'displayName': 'Cancel',
        'createApi': '/transfers/{recordId}/cancel',
      },
    ];

    Future<void> showTransfer(String status, {bool table = false}) async {
      await tester.pumpWidget(MaterialApp(
        home: AdminModuleScreen(
          key: ValueKey((status, table)),
          item: item,
          load: () async => AdminModuleData(
            columns: const [
              AdminModuleColumn('transferNo', 'Transfer'),
              AdminModuleColumn('transferStatus', 'Status'),
            ],
            records: [
              {
                'id': 18,
                'transferNo': 'TRF-00000018',
                'transferStatus': status,
              },
            ],
            configuration: AdminModuleConfiguration(
              item: item,
              blueprint: {
                'rowLevelActions': actions,
                if (table) 'defaultDisplayMode': 'table',
              },
              actions: const [],
            ),
          ),
          runRowAction: (_, __, ___) async {},
        ),
      ));
      await tester.pumpAndSettle();
    }

    bool enabled(String label) =>
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, label))
            .onPressed !=
        null;

    await showTransfer('READY_TO_DISPATCH');
    expect(enabled('Dispatch'), isTrue);
    expect(enabled('Cancel'), isTrue);
    expect(enabled('Receive'), isFalse);

    await showTransfer('DISPATCHED');
    expect(enabled('Dispatch'), isFalse);
    expect(enabled('Cancel'), isFalse);
    expect(enabled('Receive'), isTrue);

    await showTransfer('RECEIVED');
    expect(enabled('Dispatch'), isFalse);
    expect(enabled('Cancel'), isFalse);
    expect(enabled('Receive'), isFalse);

    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    await showTransfer('RECEIVED', table: true);
    final status = find.text('RECEIVED');
    expect(tester.widget<Text>(status).maxLines, 1);
    expect(tester.renderObject<RenderParagraph>(status).didExceedMaxLines,
        isFalse);
    expect(enabled('Receive'), isFalse);
  });

  testWidgets('Receive shows transfer and receipt details from the API',
      (tester) async {
    const item = MenuItem(
      code: 'receiveStock',
      name: 'Receive Stock',
      dataTableBlueprintUrl: '/receive-table',
    );
    const transfer = {
      'id': 59,
      'transferNo': 'TRF-00000027',
      'status': 'DISPATCHED',
    };
    const receipt = {
      'upc': '1000000000320',
      'variantName': 'Purepet Tuna and Salmon Adult Cat Dry Food 1.2 kg',
      'qtyPending': 50,
      'qtyReceived': 50,
      'qtyRejected': 0,
      'rejectionReason': null,
      'notes': null,
    };
    Object? submitted;
    final client = MockClient((request) async {
      final route = '${request.method} ${request.url.path}';
      if (route == 'POST /transfers/59/receive') {
        submitted = jsonDecode(request.body);
        return http.Response('', 204);
      }
      final Object payload = switch (route) {
        'GET /receive-table' => {
            'dataApi': '/incoming-transfers',
            'dataGrid': [
              {'field': 'transferNo', 'displayName': 'Transfer'},
            ],
            'rowLevelActions': [
              {
                'action': 'receive',
                'displayName': 'Receive',
                'blueprintApi': '/receive-form'
              },
            ],
          },
        'GET /incoming-transfers' => [transfer],
        'GET /receive-form' => {
            'dataApi': '/transfers/{id}',
            'createApi': '/transfers/{id}/receive',
            'editForm': [
              {'field': 'transferNo', 'editable': false},
              {
                'field': 'receipts',
                'fieldType': 'repeatableGroup',
                'displayName': 'Items Received',
                'childFields': [
                  {'field': 'upc', 'display': false},
                  {'field': 'variantName', 'editable': false},
                  {'field': 'qtyPending', 'editable': false},
                  {
                    'field': 'qtyReceived',
                    'displayName': 'Received',
                    'rules': [
                      {'allowValues': 'onlyDigital', 'mandatory': true}
                    ],
                  },
                  {
                    'field': 'qtyRejected',
                    'displayName': 'Rejected',
                    'rules': [
                      {'allowValues': 'onlyDigital'}
                    ],
                  },
                  {'field': 'notes', 'displayName': 'Notes'},
                ],
              },
            ],
          },
        'GET /transfers/59' => {
            ...transfer,
            'fromLocation': 'UPL-WH01',
            'toLocation': 'KPHB-STR01',
            'receipts': [receipt],
          },
        _ => throw StateError('Unexpected request: $route'),
      };
      return http.Response(jsonEncode(payload), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
        item: item,
        load: () => repository.load('token', item),
        loadRowForm: (config, row, action) => repository.loadCreateForm(
          'token',
          config,
          record: row,
          rowAction: action,
        ),
        createRecord: (form, values) =>
            repository.createRecord('token', form, values),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Receive'));
    await tester.pumpAndSettle();

    for (final label in [
      'Transfer details',
      'TRF-00000027',
      'UPL-WH01',
      'KPHB-STR01',
      'DISPATCHED',
      '59',
      receipt['variantName'] as String,
      '1000000000320',
      'Pending quantity',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(submitted, {
      'receipts': [receipt]
    });
  });

  testWidgets(
      'Edit forms display configured read-only details and keep the save body',
      (tester) async {
    const configuration = AdminModuleConfiguration(
      item: MenuItem(code: 'stockAdjustment', name: 'Stock Adjustments'),
      blueprint: {},
      actions: [],
    );
    const row = {'id': 7, 'reference': 'Old reference'};
    const line = {
      'upc': '1000000000320',
      'quantity': 4,
      'internalCode': 'line-key'
    };
    const action =
        AdminRowAction({'action': 'edit', 'blueprintApi': '/adjustment-form'});
    Object? submitted;
    final repository = AdminModuleRepositoryImpl((_) async => [],
        client: MockClient((request) async {
      final route = '${request.method} ${request.url.path}';
      if (route == 'PATCH /adjustments/7') {
        submitted = jsonDecode(request.body);
        return http.Response('', 204);
      }
      final payload = switch (route) {
        'GET /adjustment-form' => {
            'dataApi': '/adjustments/{id}',
            'editForm': [
              {
                'field': 'reference',
                'displayName': 'Reference',
                'editable': false
              },
              {'field': 'internalCode', 'display': false, 'editable': false},
              {'field': 'notes', 'displayName': 'Notes'},
              {
                'field': 'items',
                'fieldType': 'repeatableGroup',
                'displayName': 'Adjustment items',
                'childFields': [
                  {'field': 'upc', 'displayName': 'UPC', 'editable': false},
                  {'field': 'quantity', 'displayName': 'Quantity'},
                  {
                    'field': 'internalCode',
                    'display': false,
                    'editable': false
                  },
                ],
              },
              {
                'field': 'history',
                'fieldType': 'repeatableGroup',
                'displayName': 'History',
                'editable': false,
                'rules': {'minItems': 2},
                'childFields': [
                  {
                    'field': 'state',
                    'displayName': 'State',
                    'fieldType': 'dropdown',
                    'staticDropDownValues': [
                      {'state': 'CREATED', 'stateName': 'Created'},
                    ],
                  },
                ],
              },
            ],
          },
        'GET /adjustments/7' => {
            'data': {
              'reference': 'Adjustment 7',
              'internalCode': 'root-key',
              'items': [line],
              'history': [
                {'state': 'CREATED'},
              ],
            },
          },
        _ => throw StateError('Unexpected request: $route'),
      };
      return http.Response(jsonEncode(payload), 200);
    }));
    await tester.pumpWidget(MaterialApp(
      home: ModuleRecordScreen(
        title: 'Edit adjustment',
        sectionName: 'Stock Adjustments',
        load: () => repository.loadCreateForm(
          'token',
          configuration,
          record: row,
          rowAction: action,
        ),
        submit: (form, values) =>
            repository.createRecord('token', form, values),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Adjustment 7'), findsOneWidget);
    expect(find.text('1000000000320'), findsOneWidget);
    expect(find.text('Created'), findsOneWidget);
    expect(find.text('Old reference'), findsNothing);
    expect(find.text('root-key'), findsNothing);
    expect(find.text('line-key'), findsNothing);
    expect(find.text('Add row'), findsOneWidget);
    await tester.enterText(_formField('Notes'), 'Recount');
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(submitted, {
      'notes': 'Recount',
      'items': [line],
    });
  });

  testWidgets('Place order posts the server cart ID and customer details once',
      (tester) async {
    final writes = <http.Request>[];
    final orderResponse = Completer<http.Response>();
    var cartReads = 0;
    final cart = CartViewModel(CartRepositoryImpl(CartRemoteDataSource(
      client: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer token');
        expect(request.headers['accept'], 'application/json');
        if (request.method == 'POST') {
          writes.add(request);
          return orderResponse.future;
        }
        expect(request.method, 'GET');
        cartReads++;
        return http.Response(
            jsonEncode({
              'data': {
                'cartId': 'A8K2QZ7M4XPL',
                'items': [
                  if (writes.isEmpty)
                    {
                      'productName': 'Kibble',
                      'upc': '123',
                      'finalPrice': 50,
                      'quantity': 1,
                    },
                ],
              },
            }),
            200);
      }),
    )));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('Products')),
          body: TextButton(
            onPressed: () => Navigator.of(context).push<bool>(MaterialPageRoute(
              builder: (_) => CartScreen(bearerToken: 'token', cart: cart),
            )),
            child: const Text('Open cart'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open cart'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Checkout'));
    await tester.pumpAndSettle();
    final placeOrder = find.text('Place order');
    await tester.tap(placeOrder);
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    expect(find.text('Enter a customer name (at least 2 characters)'),
        findsOneWidget);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, ' Kiran S ');
    await tester.enterText(fields.last, '9845012345');
    await tester.tap(placeOrder);
    await tester.pump();
    await tester.pump();
    final request = writes.single;
    expect(request.url.path, '/orders/api/storecart/checkout');
    expect(jsonDecode(request.body), {
      'cartId': 'A8K2QZ7M4XPL',
      'name': 'Kiran S',
      'mobileNumber': '9845012345',
      'paymentMode': 'CASH',
    });
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Placing order…'),
          )
          .onPressed,
      isNull,
    );
    orderResponse.complete(http.Response(
        jsonEncode({
          'data': {
            'order': {
              'orderNo': 'POS-42',
              'customerName': 'Kiran S',
              'grandTotal': 55,
              'items': [
                {'variantName': 'Kibble 1 kg', 'quantity': 1, 'unitPrice': 55},
              ],
            }
          },
        }),
        201));
    await tester.pumpAndSettle();
    expect(find.text('Order placed'), findsOneWidget);
    expect(find.text('Order no. POS-42', findRichText: true), findsOneWidget);
    expect(find.text('₹55 for Kiran S, paid in cash.'), findsOneWidget);
    await tester.tap(find.text('Print receipt'));
    await tester.pumpAndSettle();
    expect(find.text('POS-42'), findsOneWidget);
    expect(find.text('Kibble 1 kg'), findsOneWidget);
    expect(
        find.text('Mode of payment: CASH', findRichText: true), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Products'), findsOneWidget);
    expect(find.byType(CartScreen), findsNothing);
    expect(find.byType(CheckoutScreen), findsNothing);
    expect(writes, hasLength(1));
    expect(cartReads, 3);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('Checkout validates customer name and a ten-digit mobile number',
      (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(360, 800));
    final catalog = _FakeCatalogRepository()
      ..cartItems = const [
        CartItem(
          product: Product(name: 'Kibble', price: 50, upc: '123'),
          quantity: 1,
        ),
      ];
    await tester.pumpWidget(MaterialApp(
      home: CheckoutScreen(bearerToken: 'token', cart: CartViewModel(catalog)),
    ));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(2));
    expect(find.text('Customer name *'), findsOneWidget);
    expect(find.text('Mobile number *'), findsOneWidget);
    expect(find.text('Save customer details'), findsNothing);
    await tester.enterText(fields.first, 'Ravi1 Kumar!');
    await tester.enterText(fields.last, '987abc');
    await tester.pumpAndSettle();
    expect(find.text('Ravi Kumar'), findsOneWidget);
    expect(find.text('987'), findsOneWidget);
    expect(find.text('Enter a 10-digit mobile number'), findsOneWidget);
    await tester.enterText(fields.last, '9876-54321099');
    await tester.enterText(fields.first, ' ');
    await tester.pumpAndSettle();
    expect(find.text('9876543210'), findsOneWidget);
    expect(find.text('Enter a 10-digit mobile number'), findsNothing);
    expect(find.text('Enter a customer name (at least 2 characters)'),
        findsOneWidget);

    await tester.binding.setSurfaceSize(const Size(1200, 800));
    await tester.pumpAndSettle();
    expect(fields, findsNWidgets(2));
    expect(find.text('CASH'), findsOneWidget);
    expect(find.text('Cash on delivery'), findsNothing);
  });

  testWidgets('Product Create Save posts after form errors are corrected',
      (tester) async {
    final writes = <http.Request>[];
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        writes.add(request);
        if (writes.length == 1) {
          return http.Response(
              jsonEncode({
                'detail': [
                  {
                    'loc': ['body', 'sku'],
                    'msg': 'SKU already exists'
                  },
                ],
              }),
              422);
        }
        return http.Response('', 201);
      }
      final body = switch (request.url.path) {
        '/products/api/blueprint/productsDataTable' => {
            'dataApi': '/products-list',
            'rowLevelActions': [
              {'action': 'edit', 'blueprintApi': '/product-form'},
            ],
          },
        '/products-list' => {'records': []},
        '/product-form' => {
            'createApi': 'products/platform/{version}/api/products',
            'editForm': [
              {'field': 'sku', 'displayName': 'Product SKU', 'required': true},
              {
                'field': 'hsnCode',
                'displayName': 'HSN Code',
                'rules': [
                  {'mandatory': true, 'minSize': '8', 'maxSize': '8'},
                ],
              },
            ],
          },
        _ => throw StateError('Unexpected request: ${request.url}'),
      };
      return http.Response(jsonEncode(body), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    const item =
        MenuItem(code: 'productManagement', name: 'Product Management');
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
        item: item,
        load: () => repository.load('token', item),
        loadCreateForm: (config) => repository.loadCreateForm('token', config),
        createRecord: (form, values) =>
            repository.createRecord('token', form, values),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    expect(find.text('Enter Product SKU'), findsOneWidget);

    final sku = find.byType(TextFormField).first;
    await tester.enterText(sku, 'FISH-1');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(writes.single.url.path, '/products/platform/v1/api/products');
    expect(writes.single.body, contains('name="sku"\r\n\r\nFISH-1'));
    expect(writes.single.body, isNot(contains('name="hsnCode"')));
    expect(find.text('sku: SKU already exists'), findsOneWidget);

    await tester.enterText(sku, 'FISH-2');
    await tester.enterText(find.byType(TextFormField).last, '2309');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(writes, hasLength(2));
    expect(writes.last.body, contains('name="hsnCode"\r\n\r\n2309'));
    expect(find.text('Record saved'), findsOneWidget);
  });

  test('Product Create posts multipart variant metadata and images', () async {
    final writes = <http.Request>[];
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        writes.add(request);
        return http.Response('', 201);
      }
      final body = switch (request.url.path) {
        '/products/api/blueprint/productsDataTable' => {
            'rowLevelActions': [
              {'action': 'edit', 'blueprintApi': '/product-form'},
            ],
          },
        '/product-form' => {
            'createApi': 'products/platform/{version}/api/products',
            'dataApi': 'products/platform/{version}/api/products/{recordId}',
            'editForm': [
              {'field': 'productName'},
              {
                'field': 'variants',
                'fieldType': 'repeatableGroup',
                'childFields': [
                  {'field': 'sku'},
                  {'field': 'mainImage', 'fieldType': 'fileUpload'},
                  {
                    'field': 'subImages',
                    'fieldType': 'fileUpload',
                    'rules': [
                      {'multiple': true, 'maxSize': '5MB'}
                    ],
                  },
                ],
              },
            ],
          },
        _ => throw StateError('Unexpected request: ${request.url}'),
      };
      return http.Response(jsonEncode(body), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    final configuration = await repository.loadConfiguration(
      'token',
      const MenuItem(code: 'productManagement', name: 'Product Management'),
    );
    final form = await repository.loadCreateForm('token', configuration);
    expect(form.multipart, isTrue);
    expect(form.groups.single.fields.last.multipleFiles, isTrue);
    expect(form.groups.single.fields.last.maxFileBytes, 5 * 1024 * 1024);
    ModuleFormFile image(String name) =>
        ModuleFormFile(name, Uint8List.fromList([1, 2, 3]), 'image/png');
    await repository.createRecord('token', form, {
      'productName': 'Ocean Fish',
      'variants': <Map<String, Object?>>[
        {
          'sku': 'FISH-100',
          'mainImage': [image('front.png')],
          'subImages': [image('side.png'), image('back.png')],
        },
        {
          'sku': 'FISH-200',
          'mainImage': [image('large.png')]
        },
      ],
    });
    final request = writes.single;
    expect(request.url.path, '/products/platform/v1/api/products');
    expect(request.headers['authorization'], 'Bearer token');
    expect(request.headers['content-type'], startsWith('multipart/form-data;'));
    expect(request.body, contains('name="productName"\r\n\r\nOcean Fish'));
    expect(request.body, contains('[{"sku":"FISH-100"},{"sku":"FISH-200"}]'));
    expect(request.body,
        contains('name="variants[0][mainImage]"; filename="front.png"'));
    expect(request.body,
        contains('name="variants[0][subImages]"; filename="side.png"'));
    expect(request.body,
        contains('name="variants[0][subImages]"; filename="back.png"'));
    expect(request.body,
        contains('name="variants[1][mainImage]"; filename="large.png"'));
    expect(request.body, contains('content-type: image/png'));
  });

  testWidgets('Order Management posts to the mapped Create endpoint',
      (tester) async {
    final writes = <http.Request>[];
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        writes.add(request);
        return http.Response('', 201);
      }
      final payload = switch (request.url.path) {
        '/order-table' => {
            'dataApi': '/order-list',
            'actions': [
              {'action': 'createOrder', 'blueprintApi': '/order-create-form'},
            ],
            'rowLevelActions': [
              {'action': 'Add Item', 'blueprintApi': '/row-only-form'},
            ],
          },
        '/order-list' => {'records': []},
        '/order-create-form' => {
            'createApi': '/orders/platform/{version}/api/orders/{recordId}',
            'mappings': {'recordId': 'orderNumber'},
            'createForm': [
              {'field': 'orderNumber', 'displayName': 'Order number'},
            ],
          },
        _ => throw StateError('Unexpected request: ${request.url}'),
      };
      return http.Response(jsonEncode(payload), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    const item = MenuItem(
      code: 'orderManagement',
      name: 'Order Management',
      dataTableBlueprintUrl: '/order-table',
    );
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
        item: item,
        load: () => repository.load('token', item),
        loadCreateForm: (config) => repository.loadCreateForm('token', config),
        createRecord: (form, values) =>
            repository.createRecord('token', form, values),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    expect(
        find.text(
            'Enter the record identifier required by the Create endpoint.'),
        findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'ORD 42');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final request = writes.single;
    expect(request.url.path, '/orders/platform/v1/api/orders/ORD%2042');
    expect(request.headers['authorization'], 'Bearer token');
    expect(jsonDecode(request.body), {'orderNumber': 'ORD 42'});
    expect(find.text('Record saved'), findsOneWidget);
  });

  testWidgets('Product Management renders and runs its configured row actions',
      (tester) async {
    final requests = <String>[];
    const image = 'https://storage.googleapis.com/example/variant.webp';
    var productName = 'Ocean Fish';
    var deleted = false;
    final client = MockClient((request) async {
      final route = '${request.method} ${request.url.path}';
      requests.add(route);
      expect(request.headers['authorization'], 'Bearer token');
      final Object response;
      switch (route) {
        case 'GET /products/api/blueprint/productsDataTable':
          response = {
            'dataApi': '/management-products',
            'dataGrid': [
              {'field': 'productName', 'displayName': 'Product'},
            ],
            'rowLevelActions': [
              {
                'action': 'view',
                'displayName': 'View Product',
                'dataApi': '/management-detail/{upc}'
              },
              {
                'action': 'edit',
                'displayName': 'Edit Product',
                'blueprintApi': '/management-form'
              },
              {
                'action': 'delete',
                'displayName': 'Remove Product',
                'dataApi': '/management-products/{recordId}',
                'mappings': {'recordId': 'sku'},
              },
            ],
          };
        case 'GET /management-products':
          response = [
            if (!deleted)
              {
                'productName': productName,
                'sku': 'SKU-42',
                'variants': [
                  {'upc': 'VAR-41'},
                  {'upc': 'VAR-42'},
                ],
              },
          ];
        case 'GET /management-detail/VAR-42':
          response = {'productName': 'Detail from API'};
        case 'GET /management-form':
          response = {
            'dataApi': 'products/platform/{version}/api/products/{recordId}',
            'mappings': {'recordId': 'sku'},
            'updateApi': '/legacy-product-updates/{recordId}',
            'updateMethod': 'PUT',
            'editForm': [
              {
                'field': 'productName',
                'displayName': 'Product name',
                'fieldType': 'textBox'
              },
              {
                'field': 'petType',
                'fieldType': 'radioButton',
                'values': [
                  {'radioValue': 'Cat'},
                  {'radioValue': 'Dog'}
                ],
              },
              for (final (pet, stage) in [('Cat', 'Kitten'), ('Dog', 'Puppy')])
                {
                  'field': 'lifeStage',
                  'fieldType': 'radioButton',
                  'valuesDependOnField': 'petType',
                  'visibilityCriteria': "field.petType == '$pet'",
                  'values': [
                    {'radioValue': stage}
                  ],
                },
              {
                'field': 'variants',
                'displayName': 'Sizes / Variants',
                'fieldType': 'repeatableGroup',
                'addButtonLabel': 'Add Size',
                'rules': [
                  {'minItems': '1', 'singleTrueField': 'isDefault'}
                ],
                'childFields': [
                  {'field': 'unitSize', 'displayName': 'Unit Size'},
                  {'field': 'mrpPrice'},
                  {
                    'field': 'finalPrice',
                    'displayName': 'Price',
                    'rules': [
                      {'maxValueField': 'mrpPrice'}
                    ],
                  },
                  {'field': 'isDefault', 'fieldType': 'checkBox'},
                  {'field': 'mainImage', 'fieldType': 'fileUpload'},
                ],
              },
            ],
          };
        case 'GET /products/platform/v1/api/products/SKU-42':
          response = {
            'productName': productName == 'Ocean Fish'
                ? 'Ocean Fish from API'
                : productName,
            'petType': 'Cat',
            'lifeStage': 'Kitten',
            'variants': [
              {
                'upc': 'VAR-41',
                'unitSize': '100',
                'mrpPrice': 120,
                'finalPrice': 100,
                'isDefault': true,
                'mainImage': image,
              }
            ],
          };
        case 'PATCH /products/platform/v1/api/products/SKU-42':
          // Product edits are multipart PATCH (the form has image fields).
          expect(request.headers['content-type'],
              startsWith('multipart/form-data'));
          final parts = _multipartFields(request);
          productName = parts['productName']!.single;
          expect(parts['lifeStage'], ['Puppy']);
          expect(parts.containsKey('removeImages'), isFalse,
              reason: 'the kept image must not be removed');
          expect(jsonDecode(parts['variants']!.single), [
            {
              'upc': 'VAR-41',
              'unitSize': '100',
              'mrpPrice': 120,
              'finalPrice': 90.5,
              'isDefault': true,
              'mainImage': image,
            }
          ]);
          return http.Response('', 204);
        case 'DELETE /management-products/SKU-42':
          deleted = true;
          return http.Response('', 204);
        default:
          throw StateError('Unexpected request: $route');
      }
      return http.Response(jsonEncode(response), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    const item =
        MenuItem(code: 'productmanagements', name: 'Product Management');
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
        item: item,
        load: () => repository.load('token', item),
        loadRecordDetails: (config, record, action) => repository
            .loadRecordDetails('token', config, record, rowAction: action),
        loadRowForm: (config, record, action) => repository
            .loadCreateForm('token', config, record: record, rowAction: action),
        createRecord: (form, values) =>
            repository.createRecord('token', form, values),
        runRowAction: (config, record, action) =>
            repository.runRowAction('token', config, record, action),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('View Product'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('VAR-42'));
    await tester.pumpAndSettle();
    expect(find.text('Detail from API'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final productCard = find.byType(BlueprintProductCard);
    await tester.tapAt(tester.getTopLeft(productCard) + const Offset(6, 6));
    await tester.pumpAndSettle();
    expect(find.text('Edit Product'), findsOneWidget);
    expect(find.text('Ocean Fish from API'), findsOneWidget);
    expect(find.text('100'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Edit Product'));
    await tester.pumpAndSettle();
    expect(find.text('Ocean Fish from API'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Updated Fish');
    expect(find.text('Kitten'), findsOneWidget);
    expect(find.text('Puppy'), findsNothing);
    await tester.tap(find.text('Dog'));
    await tester.pumpAndSettle();
    expect(find.text('Kitten'), findsNothing);
    await tester.ensureVisible(find.text('Puppy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Puppy'));
    final priceField = _formField('Price');
    await tester.ensureVisible(priceField);
    await tester.enterText(priceField, '90.5');
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Updated Fish'), findsOneWidget);
    expect(
        requests.where((request) =>
            request == 'GET /products/platform/v1/api/products/SKU-42'),
        hasLength(2));

    await tester.tap(find.byTooltip('Remove Product'));
    await tester.pumpAndSettle();
    expect(deleted, isFalse);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('No records found.'), findsOneWidget);
    expect(
        requests,
        containsAllInOrder([
          'GET /management-detail/VAR-42',
          'GET /products/platform/v1/api/products/SKU-42',
          'PATCH /products/platform/v1/api/products/SKU-42',
          'DELETE /management-products/SKU-42',
        ]));
  });

  testWidgets('Vouchers runs non-CRUD blueprint actions on the selected row',
      (tester) async {
    var archived = false;
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer token');
      final Object payload;
      switch ('${request.method} ${request.url.path}') {
        case 'GET /vouchers-table':
          payload = {
            'dataApi': '/vouchers-list',
            'dataGrid': [
              {'field': 'status', 'displayName': 'Status'},
            ],
            'actions': [
              {
                'action': 'archive',
                'displayName': 'Wrong scope',
                'deleteApi': '/wrong'
              },
            ],
            'rowActions': [
              {
                'action': 'archive',
                'displayName': 'Archive voucher',
                'dataApi': '/vouchers/{recordId}/archive',
                'httpMethod': 'PATCH',
                'mappings': {'recordId': 'voucherCode'},
                'payload': {'status': 'Archived'},
                'payloadMapping': {'code': 'voucherCode'},
              },
              {
                'action': 'view',
                'displayName': 'Inspect voucher',
                'blueprintApi': '/voucher-view'
              },
              {
                'action': 'delete',
                'displayName': 'Hidden action',
                'dataApi': '/hidden',
                'display': false
              },
            ],
          };
        case 'GET /vouchers-list':
          payload = [
            {
              'id': 1,
              'voucherCode': 'SAVE42',
              'status': archived ? 'Archived' : 'Active'
            },
          ];
        case 'GET /voucher-view':
          payload = {
            'viewForm': [
              {
                'field': 'voucherCode',
                'displayName': 'Voucher',
                'editable': false
              },
            ],
          };
        case 'PATCH /vouchers/SAVE42/archive':
          expect(jsonDecode(request.body),
              {'status': 'Archived', 'code': 'SAVE42'});
          archived = true;
          return http.Response('', 204);
        default:
          throw StateError(
              'Unexpected request: ${request.method} ${request.url}');
      }
      return http.Response(jsonEncode(payload), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    const voucherMenu = MenuItem(
      code: 'vouchers',
      name: 'Vouchers',
      dataTableBlueprintUrl: '/vouchers-table',
    );
    await tester.pumpWidget(PetCareApp(
      authRepository: _FakeAuthRepository(),
      catalogRepository: _FakeCatalogRepository(),
      cartRepository: FakeCartRepository(),
      adminModuleRepository: repository,
      initialSession: const AppSession(
        tokens:
            AuthTokens(bearerToken: 'token', refreshToken: '', expiresIn: ''),
        menuItems: [
          MenuItem(
              code: 'discounts', name: 'Discounts', children: [voucherMenu]),
        ],
      ),
    ));
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discounts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vouchers'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Wrong scope'), findsNothing);
    expect(find.byTooltip('Hidden action'), findsNothing);
    await tester.tap(find.byTooltip('Inspect voucher'));
    await tester.pumpAndSettle();
    expect(find.text('SAVE42'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, 'Archive voucher'), findsOneWidget);
    await tester.tap(find.byTooltip('Archive voucher'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(archived, isFalse);
    await tester.tap(find.byTooltip('Archive voucher'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Archived'), findsOneWidget);
  });

  testWidgets('Offers loads dependent choices and saves a numeric discount',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final optionRequests = <String>[];
    final listQueries = <Map<String, String>>[];
    Map? saved;
    List<Map<String, Object?>> fields({required bool editing}) => [
          for (final (field, label, choices) in [
            ('productType', 'Product Type', ['Food']),
            ('petType', 'Pet Type', ['Cat', 'Dog']),
          ])
            {
              'field': field,
              'displayName': label,
              'fieldType': editing ? 'radioButton' : 'dropDown',
              'quickSearchFilter': true,
              'values': [
                for (final choice in choices) {'radioValue': choice}
              ],
              'staticDropDownValues': [
                for (final choice in choices) {field: choice},
              ],
              'rules': [
                {'mandatory': true}
              ],
            },
          for (final pet in ['Cat', 'Dog'])
            for (final (field, label, endpoint) in [
              ('brandCode', 'Brand', 'brands'),
              ('categoryCode', 'Category', 'categories'),
            ])
              {
                'field': field,
                'displayName': label,
                'fieldType': 'cascadeDropDown',
                'quickSearchFilter': false,
                'visibilityCriteria':
                    ' field.petType ==\'$pet\' && field.productType == \'Food\'',
                'valuesDependOnField': 'petType,productType',
                'api': '/options/$endpoint?petType=$pet&productType=Food',
                'rules': [
                  {'mandatory': editing}
                ],
              },
          if (editing)
            {
              'field': 'discountPercent',
              'displayName': 'Discount %',
              'fieldType': 'textBox',
              'rules': [
                {'mandatory': true, 'maxSize': '6'}
              ],
            },
        ];
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST') {
        expect(path, '/offer-writes');
        saved = jsonDecode(request.body) as Map;
        return http.Response('', 201);
      }
      final pet = request.url.queryParameters['petType'];
      if (path.startsWith('/options/')) {
        optionRequests.add('$path:$pet');
      }
      if (path == '/offer-list') listQueries.add(request.url.queryParameters);
      final Object response = switch (path) {
        '/offer-table' => {
            'dataApi': '/offer-list',
            'defaultDisplayMode': 'table',
            'dataGrid': [
              {'field': 'discountPercent', 'displayName': 'Discount %'},
            ],
            'actions': [
              {
                'action': 'Add Offer',
                'displayName': 'Create Offer',
                'blueprintApi': '/offer-form'
              },
            ],
          },
        '/offer-search' => {'searchForm': fields(editing: false)},
        '/offer-form' => {
            'editForm': fields(editing: true),
            'createApi': '/offer-writes',
          },
        '/options/brands' => [
            {'brandCode': '$pet-brand'},
          ],
        '/options/categories' => [
            {'categoryCode': '$pet-category'},
          ],
        '/offer-list' => {
            'records': [if (saved != null) saved],
          },
        _ => throw StateError('Unexpected request: ${request.url}'),
      };
      return http.Response(jsonEncode(response), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    const item = MenuItem(
      code: 'offers',
      name: 'Offers',
      dataTableBlueprintUrl: '/offer-table',
      searchBlueprintUrl: '/offer-search',
    );
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
        item: item,
        load: () => repository.load('token', item),
        loadFiltered: (filters) =>
            repository.load('token', item, filters: filters),
        loadSearchFields: () => repository.loadSearchFilters('token', item),
        loadCreateForm: (config) => repository.loadCreateForm('token', config),
        createRecord: (form, values) =>
            repository.createRecord('token', form, values),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(SearchFilterDropdown), findsNWidgets(2));
    expect(optionRequests, isEmpty);
    expect(find.text('Nothing here yet.'), findsOneWidget);

    Future<void> select(Finder dropdown, String option) async {
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }

    await select(find.byKey(const ValueKey('productType')), 'Food');
    await select(find.byKey(const ValueKey('petType')), 'Cat');
    expect(optionRequests, isEmpty);
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('filter-box-productType')), findsNothing);
    expect(find.byKey(const ValueKey('filter-box-petType')), findsNothing);
    expect(optionRequests, ['/options/brands:Cat', '/options/categories:Cat']);
    await select(
      find.descendant(
        of: find.byKey(const ValueKey('filter-box-brandCode')),
        matching: find.byType(SearchFilterDropdown),
      ),
      'Cat-brand',
    );
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(listQueries.last['brandCode'], 'Cat-brand');
    await select(find.byKey(const ValueKey('petType')), 'Dog');
    expect(listQueries.last.containsKey('brandCode'), isFalse);

    await tester.tap(find.text('Create Offer'));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    await tester.tap(find.text('Food'));
    await tester.tap(find.text('Dog'));
    await tester.pumpAndSettle();
    expect(optionRequests.sublist(optionRequests.length - 2),
        ['/options/brands:Dog', '/options/categories:Dog']);
    await select(
        find.byType(DropdownButtonFormField<String>).first, 'Dog-brand');
    await select(
        find.byType(DropdownButtonFormField<String>).last, 'Dog-category');
    await tester.enterText(find.byType(TextFormField), '101');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    await tester.enterText(find.byType(TextFormField), '12.5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved, {
      'productType': 'Food',
      'petType': 'Dog',
      'brandCode': 'Dog-brand',
      'categoryCode': 'Dog-category',
      'discountPercent': 12.5,
    });
    expect(find.text('12.5'), findsOneWidget);
  });

  testWidgets('Categories uses configured list, search, create and row routes',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final requests = <http.Request>[];
    var added = false;
    var removed = false;
    var categoryCode = 'DRY-DETAIL';
    final client = MockClient((request) async {
      requests.add(request);
      final Object payload;
      switch (request.url.path) {
        case '/category-table':
          payload = {
            'dataApi': '/category-rows',
            'defaultDisplayMode': 'table',
            'mappings': {'recordId': 'id'},
            'dataGrid': [
              {'field': 'id', 'display': false},
              {'field': 'petType', 'displayName': 'Pet Type'},
              {'field': 'categoryName', 'displayName': 'Category'},
              {'field': 'categoryCode', 'displayName': 'Category Code'},
            ],
            'actions': [
              {
                'action': 'Add Category',
                'displayName': 'Create',
                'blueprintApi': '/category-form'
              },
            ],
            'rowLevelactions': [
              {
                'action': 'edit',
                'displayName': 'Update',
                'blueprintApi': '/category-form'
              },
              {'action': 'delete', 'dataApi': '/category-record/{recordId}'},
            ],
          };
        case '/category-search':
          payload = {
            'searchForm': [
              {
                'field': 'petType',
                'displayName': 'Pet Type',
                'fieldType': 'dropDown',
                'quickSearchFilter': true,
                'staticDropDownValues': [
                  {'petType': 'Reptile'},
                ],
              },
              {
                'field': 'categoryName',
                'displayName': 'Category Name',
                'quickSearchFilter': true,
              },
            ],
          };
        case '/category-form':
          payload = {
            'dataApi': '/category-record/{recordId}',
            'createApi': '/category-create',
            'editForm': [
              {
                'field': 'categoryCode',
                'displayName': 'Category Code',
                'required': true
              },
            ],
          };
        case '/category-create':
          expect(request.method, 'POST');
          expect(jsonDecode(request.body), {'categoryCode': 'RE-01'});
          added = true;
          return http.Response('', 201);
        case '/category-record/42':
          if (request.method == 'DELETE') {
            removed = true;
            return http.Response('', 204);
          }
          if (request.method == 'PATCH') {
            expect(jsonDecode(request.body), {'categoryCode': 'DRY-UPDATED'});
            categoryCode = 'DRY-UPDATED';
            return http.Response('', 204);
          }
          expect(request.method, 'GET');
          payload = {'categoryCode': categoryCode};
        case '/category-rows':
          payload = {
            'records': [
              if (!removed)
                {
                  'id': 42,
                  'petType': 'Dog',
                  'categoryName': 'Dry Food',
                  'categoryCode': categoryCode
                },
              if (added)
                {
                  'id': 43,
                  'petType': 'Reptile',
                  'categoryName': 'Reptile Food',
                  'categoryCode': 'RE-01'
                },
            ],
          };
        default:
          throw StateError('Unexpected request: ${request.url}');
      }
      return http.Response(jsonEncode(payload), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    const categories = MenuItem(
      code: 'categories',
      name: 'Categories',
      dataTableBlueprintUrl: '/category-table',
      searchBlueprintUrl: '/category-search',
    );
    await tester.pumpWidget(PetCareApp(
      authRepository: _FakeAuthRepository(),
      catalogRepository: _FakeCatalogRepository(),
      cartRepository: FakeCartRepository(),
      adminModuleRepository: repository,
      initialSession: const AppSession(
        tokens:
            AuthTokens(bearerToken: 'token', refreshToken: '', expiresIn: ''),
        menuItems: [
          MenuItem(
              code: 'inventory', name: 'Inventory', children: [categories]),
        ],
      ),
    ));
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inventory'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Categories'));
    await tester.pumpAndSettle();
    expect(find.text('Category Code'), findsOneWidget);
    expect(find.text('42'), findsNothing);
    expect(find.byKey(const ValueKey('petType')), findsOneWidget);
    expect(find.byTooltip('Filters'), findsNothing);

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('search-categoryName')), 'food');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(requests.last.url.queryParameters['categoryName'], 'food');

    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'RE-01');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Reptile Food'), findsOneWidget);

    await tester.tap(find.byTooltip('Update').first);
    await tester.pumpAndSettle();
    expect(find.text('DRY-DETAIL'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'DRY-UPDATED');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('DRY-UPDATED'), findsOneWidget);
    expect(
        requests.where((request) => request.method == 'PATCH').single.url.path,
        '/category-record/42');

    await tester.tap(find.byTooltip('Delete').first);
    await tester.pumpAndSettle();
    expect(removed, isFalse);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(removed, isTrue);
    expect(find.text('Dry Food'), findsNothing);
  });

  testWidgets(
      'Brands Create loads the action blueprint and refreshes after saving',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final calls = <String>[];
    var created = false;
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer token');
      calls.add('${request.method} ${request.url.path}');
      final Object payload;
      switch (request.url.path) {
        case '/products/api/blueprint/brandsDataTable':
          payload = {
            'dataApi': 'catalog/platform/{version}/api/brands',
            'actions': [
              {
                'action': 'Add Brand',
                'displayName': 'Create',
                'blueprintApi': 'products/blueprint/{version}/brandsEditForm',
              },
            ],
          };
        case '/products/blueprint/v1/brandsEditForm':
          return http.Response('', 404);
        case '/products/api/blueprint/brandsEditForm':
          payload = {
            'createApi': 'products/platform/{version}/api/brands',
            'dataApi': 'products/platform/{version}/api/brands/{recordId}',
            'resetButton': true,
            'editForm': [
              {
                'field': 'brandCode',
                'displayName': 'Brand Code',
                'fieldType': 'textBox',
                'rules': [
                  {'mandatory': true, 'minSize': '1', 'maxSize': '255'},
                ],
              },
              {
                'field': 'brandName',
                'displayName': 'Brand Name',
                'fieldType': 'textBox',
                'rules': [
                  {'mandatory': false, 'maxSize': '100'},
                ],
              },
              {
                'field': 'productType',
                'displayName': 'Product Type',
                'fieldType': 'radioButton',
                'values': [
                  {'radioValue': 'Food'},
                  {'radioValue': 'Medicine'},
                  {'radioValue': 'Treats'},
                  {'radioValue': 'Accessories'},
                ],
                'rules': [
                  {'mandatory': true},
                ],
              },
              {
                'field': 'petType',
                'displayName': 'Pet Type',
                'fieldType': 'radioButton',
                'values': [
                  {'radioValue': 'Cat'},
                  {'radioValue': 'Dog'},
                ],
                'rules': [
                  {'mandatory': true},
                ],
              },
            ],
          };
        case '/products/platform/v1/api/brands':
          expect(request.method, 'POST');
          expect(jsonDecode(request.body), {
            'brandCode': 'EX-001',
            'brandName': 'Example Brand',
            'productType': 'Treats',
            'petType': 'Dog',
          });
          created = true;
          return http.Response('', 201);
        case '/catalog/platform/v1/api/brands':
          payload = {
            'records': [
              if (created) {'brandName': 'Example Brand'},
            ],
          };
        default:
          throw StateError('Unexpected request: ${request.url}');
      }
      return http.Response(jsonEncode(payload), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    const item = MenuItem(
      code: 'brands',
      name: 'Brands',
      dataTableBlueprintUrl: '/products/api/blueprint/brandsDataTable',
    );
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
        item: item,
        load: () => repository.load('token', item),
        loadCreateForm: (config) => repository.loadCreateForm('token', config),
        createRecord: (form, values) =>
            repository.createRecord('token', form, values),
      ),
    ));
    await tester.pumpAndSettle();
    expect(calls, hasLength(2));
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(calls.sublist(2), [
      'GET /products/blueprint/v1/brandsEditForm',
      'GET /products/api/blueprint/brandsEditForm',
    ]);
    final general = tester.getTopLeft(find.text('General Information'));
    final organize = tester.getTopLeft(find.text('Organize'));
    expect(organize.dx, greaterThan(general.dx));
    expect(organize.dy, general.dy);
    final createAppBar = tester.widget<AppBar>(find.byType(AppBar));
    expect(createAppBar.backgroundColor, const Color(0xFF2D518F));
    expect(createAppBar.foregroundColor, Colors.white);
    await tester.binding.setSurfaceSize(const Size(390, 850));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Organize')).dy,
        greaterThan(tester.getTopLeft(find.text('General Information')).dy));
    await tester.binding.setSurfaceSize(const Size(1100, 850));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter Brand Code'), findsOneWidget);
    expect(find.text('Select Product Type'), findsOneWidget);
    expect(find.text('Select Pet Type'), findsOneWidget);
    expect(created, isFalse);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, 'EX-001');
    await tester.enterText(fields.last, 'Example Brand');
    await tester.tap(find.text('Food'));
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<ChoiceChip>(find.byType(ChoiceChip))
          .where((choice) => choice.selected),
      isEmpty,
    );
    expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .controller
            .text,
        isEmpty);
    await tester.enterText(fields.first, 'EX-001');
    await tester.enterText(fields.last, 'Example Brand');
    await tester.tap(find.text('Treats'));
    await tester.tap(find.text('Dog'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(created, isTrue);
    expect(find.text('Example Brand'), findsOneWidget);
    expect(calls.last, 'GET /catalog/platform/v1/api/brands');
  });

  testWidgets('Brands shows inline dropdowns and searches with their values',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 650));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const data = AdminModuleData(
      columns: [AdminModuleColumn('brandName', 'Brand')],
      records: [
        {'brandName': 'Royal Canin'}
      ],
    );
    final queries = <Map<String, String>>[];
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
        item: const MenuItem(code: 'brands', name: 'Brands'),
        load: () async => data,
        loadFiltered: (filters) async {
          queries.add(filters);
          return data;
        },
        loadSearchFields: () async => const [
          SearchFilterField(field: 'q', label: 'Brand name'),
          SearchFilterField(
            field: 'productType',
            label: 'Product Type',
            options: {'FOOD': 'Food'},
          ),
          SearchFilterField(
            field: 'petType',
            label: 'Pet Type',
            options: {'DOG': 'Dog'},
          ),
        ],
      ),
    ));
    await tester.pumpAndSettle();
    final productType = find.byKey(const ValueKey('productType'));
    final petType = find.byKey(const ValueKey('petType'));
    // Name search lives in the header (🔍), not on the page.
    expect(find.byKey(const ValueKey('q')), findsNothing);
    expect(tester.getTopLeft(productType).dy, tester.getTopLeft(petType).dy);
    expect(tester.getTopLeft(petType).dx,
        greaterThan(tester.getTopLeft(productType).dx));
    await tester.tap(productType);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food').last);
    await tester.pumpAndSettle();
    await tester.tap(petType);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dog').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('header-search')), 'royal');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(
        queries.last, {'productType': 'FOOD', 'petType': 'DOG', 'q': 'royal'});

    // Closing the header search clears the name filter.
    await tester.tap(find.byTooltip('Close search'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(queries.last, {'productType': 'FOOD', 'petType': 'DOG'});
  });

  test('Create Order uses endpoints discovered in its module blueprints',
      () async {
    final requests = <String>[];
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer token');
      requests.add('${request.method} ${request.url.path}');
      final Object payload = switch (request.url.path) {
        '/order-table' => {
            'dataApi': '/catalog/{version}/configured-products',
            'rowLevelactions': [
              {'action': 'view', 'dataApi': '/catalog/{version}/view/{upc}'},
              {
                'action': 'addToCart',
                'createApi': '/orders/{version}/configured-add'
              },
            ],
            'pageLevelActions': [
              {
                'action': 'Cart',
                'dataApi': '/orders/{version}/configured-cart'
              },
            ],
          },
        '/order-search' => {
            'searchApi': '/catalog/{version}/configured-search'
          },
        '/catalog/v1/view/DOG-001' => {'productName': 'Kibble'},
        _ => [],
      };
      if (request.url.path == '/catalog/v1/configured-search') {
        expect(request.url.queryParameters['q'], 'k');
      }
      if (request.url.path == '/orders/v1/configured-add') {
        expect(jsonDecode(request.body), {'upc': 'DOG-001', 'quantity': 1});
      }
      return http.Response(jsonEncode(payload), 200);
    });
    final modules = AdminModuleRepositoryImpl((_) async => [], client: client);
    final configuration = await modules.loadConfiguration(
      'token',
      const MenuItem(
        code: 'orderCreate',
        name: 'Create Order',
        dataTableBlueprintUrl: '/order-table',
        searchBlueprintUrl: '/order-search',
      ),
      includeSearchEndpoint: true,
    );
    expect(configuration.createApi, '/orders/{version}/configured-add');
    final catalog =
        CatalogRepositoryImpl(CatalogRemoteDataSource(client: client))
            .forModule(configuration);
    await catalog.getProducts(bearerToken: 'token');
    await catalog.getProducts(
        bearerToken: 'token', filters: const ProductFilters(query: 'k'));
    await catalog.getProductDetail(bearerToken: 'token', upc: 'DOG-001');
    final cart = CartRepositoryImpl(CartRemoteDataSource(client: client))
        .forModule(configuration);
    await cart.setQuantity(
        bearerToken: 'token',
        line: const CartLineId.upc('DOG-001'),
        quantity: 1);
    await cart.fetchCart(bearerToken: 'token');
    expect(requests, [
      'GET /order-table',
      'GET /order-search',
      'GET /catalog/v1/configured-products',
      'GET /catalog/v1/configured-search',
      'GET /catalog/v1/view/DOG-001',
      'POST /orders/v1/configured-add',
      'GET /orders/v1/configured-cart',
    ]);
  });

  for (final hasImageColumn in [true, false]) {
    testWidgets(
        'Data-table card uses default variant image '
        '(configured image column: $hasImageColumn)', (tester) async {
      const item = MenuItem(
        code: 'storeProducts',
        name: 'Store Products',
        dataTableBlueprintUrl: '/store-products-table',
      );
      const defaultImage =
          'https://storage.googleapis.com/petcare/default.webp';
      const existingImage =
          'https://storage.googleapis.com/petcare/existing.webp';
      final client = MockClient((request) async {
        final Object payload = switch (request.url.path) {
          '/store-products-table' => {
              'dataApi': '/store-product-records',
              'defaultDisplayMode': 'table',
              'dataGrid': [
                {'field': 'productName', 'displayName': 'Product'},
                if (hasImageColumn)
                  {'field': 'mainImage', 'displayName': 'Image'},
              ],
            },
          '/store-product-records' => [
              {
                'productName': '100 Vegetarian Veg',
                if (hasImageColumn) 'mainImage': existingImage,
                'variants': [
                  {
                    'isDefault': false,
                    'mainImage':
                        'https://storage.googleapis.com/petcare/other.webp',
                  },
                  {
                    'isDefault': true,
                    'mainImage': defaultImage,
                    'subImages': [
                      'https://storage.googleapis.com/petcare/side.webp'
                    ],
                  },
                ],
              },
              {'productName': 'Kibble', 'mainImage': existingImage},
            ],
          _ => throw StateError('Unexpected backend request: ${request.url}'),
        };
        return http.Response(jsonEncode(payload), 200);
      });
      final repository =
          AdminModuleRepositoryImpl((_) async => [], client: client);
      await tester.pumpWidget(MaterialApp(
        home: AdminModuleScreen(
          item: item,
          load: () => repository.load('token', item),
        ),
      ));
      await tester.pumpAndSettle();

      final images = tester.widgetList<Image>(find.byType(Image)).map((image) {
        final provider = image.image as ResizeImage;
        return (provider.imageProvider as NetworkImage).url;
      });
      expect(images, [defaultImage, existingImage]);
    });
  }

  testWidgets('Products without price or cart columns use tappable grid cards',
      (tester) async {
    const item = MenuItem(
      code: 'adminProducts',
      name: 'Products',
      dataTableBlueprintUrl: '/admin-products-table',
    );
    final requests = <String>[];
    final client = MockClient((request) async {
      final route = '${request.method} ${request.url.path}';
      requests.add(route);
      final Object body = switch (route) {
        'GET /admin-products-table' => {
            'dataApi': '/admin-products',
            'dataGrid': [
              {'field': 'mainImage', 'displayName': 'Image'},
              {'field': 'productName', 'displayName': 'Product Name'},
              {'field': 'brandName', 'displayName': 'Brand'},
            ],
            'rowLevelActions': [
              {
                'action': 'view',
                'dataApi': '/admin-products/{sku}',
                'display': false,
              },
              {'action': 'delete', 'dataApi': '/admin-products/{sku}'},
            ],
          },
        'GET /admin-products' => [
            {'productName': 'First Product', 'sku': '1'},
            {
              'productName': 'Second Product',
              'sku': '2',
              'brandName': 'Pet Brand',
              'variants': [
                {
                  'isDefault': true,
                  'mainImage':
                      'https://storage.googleapis.com/petcare/second.webp',
                },
              ],
            },
          ],
        'GET /admin-products/2' => {'productName': 'Selected Product Details'},
        _ => throw StateError('Unexpected request: $route'),
      };
      return http.Response(jsonEncode(body), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
        item: item,
        load: () => repository.load('token', item),
        loadRecordDetails: (config, record, action) => repository
            .loadRecordDetails('token', config, record, rowAction: action),
        runRowAction: (config, record, action) async {},
      ),
    ));
    await tester.pumpAndSettle();

    final grid = tester.widget<GridView>(find.byType(GridView));
    expect(
        (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        5);
    expect(find.text('Add +'), findsNothing);
    final secondCard = find.ancestor(
      of: find.text('Second Product'),
      matching: find.byType(BlueprintProductCard),
    );
    final delete =
        find.descendant(of: secondCard, matching: find.byTooltip('Delete'));
    void expectCompactSpacing() {
      final title = tester.getRect(find.text('Second Product'));
      final details = tester.getRect(find.text('Pet Brand'));
      final action = tester.getRect(delete);
      expect(details.top - title.bottom, inInclusiveRange(0, 8));
      expect(action.top - details.bottom, inInclusiveRange(0, 10));
    }

    expectCompactSpacing();
    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpAndSettle();
    expectCompactSpacing();
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(requests, isNot(contains('GET /admin-products/2')));
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    await tester.tapAt(tester.getTopLeft(secondCard) + const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(requests.last, 'GET /admin-products/2');
    expect(find.text('Selected Product Details'), findsOneWidget);
  });

  testWidgets(
      'Product Management uses shared product cards and default variant data',
      (tester) async {
    const item = MenuItem(
      code: 'productManagement',
      name: 'Product Management',
      dataTableBlueprintUrl: '/products/api/blueprint/productsDataTable',
    );
    const cloudUrl =
        'https://storage.googleapis.com/petcare/treats.png?signature=test%2Bvalue';
    const png =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aGZkAAAAASUVORK5CYII=';
    final requests = <String>[];
    final client = MockClient((request) async {
      expect(request.url.host, Uri.parse(ApiConfig.baseUrl).host);
      expect(request.headers['authorization'], 'Bearer token');
      requests.add(request.url.path);
      final Object payload = switch (request.url.path) {
        '/products/api/blueprint/productsDataTable' => {
            'dataApi': '/product-records',
            'defaultDisplayMode': 'table',
            'dataGrid': [
              {
                'field': 'mainImage',
                'displayName': 'Image',
                'imageApi': '/products/api/images/{upc}',
                'mobileDisplay': true,
              },
              {'field': 'productName', 'displayName': 'Product'},
              {'field': 'brandName', 'displayName': 'Brand'},
              {'field': 'unitSize', 'displayName': 'Size'},
              {'field': 'unitType', 'displayName': 'Unit'},
              {'field': 'finalPrice', 'displayName': 'Price'},
            ],
          },
        '/product-records' => {
            'records': [
              {
                'productName': 'Kibble',
                'mainImage': {'base64': png}
              },
              {
                'productName': 'Treats',
                'mainImage': 'https://storage.googleapis.com/petcare/root.webp',
                'brandName': 'Pet Brand',
                'flavour': 'Chicken',
                'lifeStage': 'Adult',
                'petType': 'Cat',
                'categoryName': 'Jerky',
                'sku': 'TREAT-01',
                'variants': [
                  {
                    'upc': 'other-variant',
                    'isActive': true,
                    'isDefault': false,
                    'unitSize': '500g',
                    'finalPrice': 225,
                    'mainImage':
                        'https://storage.googleapis.com/petcare/other.webp',
                  },
                  {
                    'upc': 'default-variant',
                    'isActive': true,
                    'isDefault': true,
                    'unitSize': '100g',
                    'unitType': 'g',
                    'finalPrice': 99,
                    'mainImage': cloudUrl,
                    'subImages': [
                      'https://storage.googleapis.com/petcare/side.webp'
                    ],
                  },
                ],
              },
              {
                'productName': 'No direct photo',
                'mainImage': '/products/api/images/internal.png',
                'imageUrl':
                    '${ApiConfig.baseUrl}/products/api/images/internal.png',
              },
            ],
          },
        _ => throw StateError('Unexpected backend request: ${request.url}'),
      };
      return http.Response(jsonEncode(payload), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
          item: item, load: () => repository.load('token', item)),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(GridView), findsOneWidget);
    expect(find.text('Treats'), findsOneWidget);
    expect(find.text('Pet Brand'), findsOneWidget);
    expect(find.text('100g'), findsOneWidget);
    expect(find.text('\u20B999'), findsOneWidget);
    expect(find.text('500g'), findsNothing);
    final images = tester
        .widgetList<Image>(find.byType(Image))
        // Cards decode at display size, so providers are wrapped in ResizeImage.
        .map((image) => switch (image.image) {
              ResizeImage(:final imageProvider) => imageProvider,
              final provider => provider,
            });
    expect(images.whereType<MemoryImage>(), hasLength(1));
    final directImage = images.whereType<NetworkImage>().single;
    expect(directImage.url, cloudUrl);
    expect(directImage.headers, isNull);
    expect(requests,
        ['/products/api/blueprint/productsDataTable', '/product-records']);
    expect(find.byIcon(Icons.pets_outlined), findsWidgets);

    // Tablets and larger use the catalogue cards in flowing columns.
    SliverGridDelegate delegate() =>
        tester.widget<GridView>(find.byType(GridView)).gridDelegate;
    // 800 wide: a narrow tablet gets 4 per row.
    expect(
        (delegate() as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        4);
    expect(find.byType(CatalogProductCard), findsWidgets);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // Phones share the same card style in two columns.
    await tester.binding.setSurfaceSize(const Size(360, 800));
    await tester.pumpAndSettle();
    expect(
        (delegate() as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        2);
    expect(find.byType(CatalogProductCard), findsWidgets);
    await tester.binding.setSurfaceSize(const Size(1100, 800));
    await tester.pumpAndSettle();
    expect(
        (delegate() as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        5);
  });

  testWidgets('Stock search: name in header, quick filters inline, rest in box',
      (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 844);
    final queries = <Map<String, String>>[];
    final client = MockClient((request) async {
      final Object payload = switch (request.url.path) {
        '/stockLevelsTable' => {
            'dataApi': '/inventory/api/stock',
            'dataGrid': [
              {'field': 'productName', 'displayName': 'Product'},
              {'field': 'onHand', 'displayName': 'On Hand'},
            ],
          },
        '/stockSearchfilter' => {
            'searchForm': [
              {
                'field': 'q',
                'displayName': 'Search',
                'fieldType': 'textBox',
                'quickSearchFilter': true,
              },
              {
                'field': 'locationCode',
                'displayName': 'Location',
                'fieldType': 'dropDown',
                'quickSearchFilter': true,
                'staticDropDownValues': ['Main Store', 'Warehouse'],
              },
              {
                'field': 'fromDate',
                'displayName': 'From Date',
                'fieldType': 'date',
              },
              {
                'field': 'minQty',
                'displayName': 'Min Quantity',
                'fieldType': 'number',
              },
            ],
          },
        '/inventory/api/stock' => {
            'records': [
              {'productName': 'Kibble', 'onHand': 4},
            ],
          },
        _ => throw StateError('Unexpected request: ${request.url}'),
      };
      if (request.url.path == '/inventory/api/stock') {
        queries.add(request.url.queryParameters);
      }
      return http.Response(jsonEncode(payload), 200);
    });
    const item = MenuItem(
      code: 'stockLevels',
      name: 'Stock Levels',
      dataTableBlueprintUrl: '/stockLevelsTable',
      searchBlueprintUrl: '/stockSearchfilter',
    );
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
        item: item,
        load: () => repository.load('token', item),
        loadFiltered: (filters) =>
            repository.load('token', item, filters: filters),
        loadSearchFields: () => repository.loadSearchFilters('token', item,
            includeQuickSearch: true),
      ),
    ));
    await tester.pumpAndSettle();

    // Stock rows stay a record list (not product cards).
    expect(find.byType(BlueprintProductCard), findsNothing);
    expect(find.text('Kibble'), findsOneWidget);
    // Name search is the 🔍 in the header; the quick dropdown is inline;
    // the date and number fields wait in the Filters box.
    expect(find.byKey(const ValueKey('search-q')), findsNothing);
    expect(find.byTooltip('Search'), findsOneWidget);
    expect(find.byKey(const ValueKey('locationCode')), findsOneWidget);
    expect(find.text('From Date'), findsNothing);

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('header-search')), 'kib');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(queries.last['q'], 'kib');

    // Phones get the box as a bottom sheet.
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('From Date'), findsOneWidget);
    final date =
        tester.getRect(find.byKey(const ValueKey('filter-box-fromDate')));
    final minQty =
        tester.getRect(find.byKey(const ValueKey('filter-box-minQty')));
    expect(date.top, minQty.top);
    expect(date.right, lessThan(minQty.left));
    expect(date.width, closeTo(minQty.width, .1));
    await tester.enterText(
        find.byKey(const ValueKey('filter-text-minQty')), '5x');
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(queries.last['minQty'], '5', reason: 'numbers only');
    expect(queries.last['q'], 'kib');

    // Applied box filters show as chips that remove themselves.
    expect(find.text('Min Quantity: 5'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove Min Quantity'));
    await tester.pumpAndSettle();
    expect(queries.last.containsKey('minQty'), isFalse);
    expect(find.text('Min Quantity: 5'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Catalogue Products cards follow the dataGrid on every screen',
      (tester) async {
    const item = MenuItem(
      code: 'products',
      name: 'Products',
      dataTableBlueprintUrl: '/strproductdatatable',
    );
    final requests = <String>[];
    final cartBodies = <Object?>[];
    var cartRecords = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      requests.add('${request.method} ${request.url.path}');
      if (request.method == 'DELETE') {
        cartRecords = [];
        return http.Response('', 204);
      }
      if (request.method == 'POST') {
        cartBodies.add(jsonDecode(request.body));
        cartRecords = [
          {
            'productName': '100 Vegetarian Veg',
            ...jsonDecode(request.body) as Map<String, dynamic>,
          }
        ];
      }
      final Object payload = switch (request.url.path) {
        '/strproductdatatable' => {
            'dataGrid': [
              {'field': 'mainImage', 'displayName': 'Image'},
              {'field': 'productName', 'displayName': 'Product Name'},
              {'field': 'categoryName', 'displayName': 'Category'},
              {'field': 'brandName', 'displayName': 'Brand'},
              {'field': 'breedSize', 'displayName': 'Breed Size'},
              {'field': 'petType', 'displayName': 'Pet Type'},
              {'field': 'lifeStage', 'displayName': 'Life Stage'},
              {'field': 'upc', 'displayName': 'UPC', 'display': false},
              {
                'field': 'unitType',
                'displayName': 'Unit Type',
                'mobileDisplay': false
              },
              {'field': 'unitSize', 'displayName': 'Unit Size'},
              {
                'field': 'mrpPrice',
                'displayName': 'MRP Price',
                'mobileDisplay': false
              },
              {'field': 'finalPrice', 'displayName': 'Price'},
              {'field': 'onHand', 'displayName': 'In Store:'},
            ],
            'dataApi': '/inventory/api/variants/mylocation',
            'actions': [
              {
                'action': 'Cart',
                'displayName': 'Cart',
                'iconName': 'fa-shopping-cart',
                'dataApi': '/orders/platform/{version}/api/cart'
              },
            ],
            'rowLevelactions': [
              {
                'action': 'addToCart',
                'displayName': 'Add +',
                'createApi': '/orders/platform/{version}/api/cart'
              },
              {
                'action': 'view',
                'displayName': 'View Product',
                'dataApi': '/inventory/api/variants/{recordId}',
                'display': false
              },
            ],
            'mappings': {'recordId': 'upc'},
          },
        '/inventory/api/variants/mylocation' => {
            'records': [
              {
                'productName': '100 Vegetarian Veg',
                'categoryName': 'Veg Dog Food',
                'brandName': 'Pedigree',
                'breedSize': 'All Breed Sizes',
                'petType': 'Dog',
                'lifeStage': 'Adult',
                'upc': '2000000000243',
                'unitType': 'kg',
                'unitSize': '20',
                'mrpPrice': 5600.0,
                'finalPrice': 4528.0,
                'onHand': 3,
              },
            ],
          },
        '/inventory/api/variants/2000000000243' => {
            'productName': '100 Vegetarian Veg'
          },
        '/orders/platform/v1/api/cart' => request.method == 'POST'
            ? const <String, Object?>{}
            : {'records': cartRecords},
        _ => throw StateError('Unexpected request: ${request.url}'),
      };
      return http.Response(jsonEncode(payload), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    // Size the whole view (not just the surface) so pages that read the
    // screen width see a real phone or tablet.
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 1000);
    await tester.pumpWidget(MaterialApp(
      home: AdminModuleScreen(
        item: item,
        load: () => repository.load('token', item),
        loadRecordDetails: (configuration, record, action) =>
            repository.loadRecordDetails('token', configuration, record,
                rowAction: action),
        runRowAction: (configuration, record, action) async {},
        bearerToken: 'token',
        cartCatalogFor:
            CatalogRepositoryImpl(CatalogRemoteDataSource(client: client))
                .forModule,
        cart: CartViewModel(
            CartRepositoryImpl(CartRemoteDataSource(client: client))),
      ),
    ));
    await tester.pumpAndSettle();
    int columns() =>
        (tester.widget<GridView>(find.byType(GridView)).gridDelegate
                as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount;

    // Tablet: every displayed column, 5 per row.
    expect(columns(), 5);
    expect(find.byType(BlueprintProductCard), findsOneWidget);
    expect(find.text('100 Vegetarian Veg'), findsOneWidget);
    expect(find.text('Veg Dog Food · Pedigree · All Breed Sizes · Dog · Adult'),
        findsOneWidget);
    expect(find.text('20 kg'), findsOneWidget);
    expect(find.text('19%\nOFF'), findsOneWidget);
    expect(find.text('₹5,600'), findsOneWidget);
    expect(find.text('₹4,528'), findsOneWidget);
    expect(find.text('In Store: 3'), findsOneWidget);
    expect(find.text('Add +'), findsOneWidget);
    expect(find.text('2000000000243'), findsNothing);
    // Header Cart action (top right) reads the cart's dataApi.
    expect(requests, contains('GET /orders/platform/v1/api/cart'));
    expect(find.byTooltip('Cart'), findsOneWidget);
    expect(_cartBadge(''), findsNothing);

    // Add + posts the UPC and the new quantity to the createApi.
    await tester.tap(find.text('Add +'));
    await tester.pumpAndSettle();
    expect(cartBodies, [
      {'upc': '2000000000243', 'quantity': 1},
    ]);
    expect(_cartBadge('1'), findsOneWidget);
    await tester.tap(find.byTooltip('Increase quantity'));
    await tester.pumpAndSettle();
    expect(cartBodies.last, {'upc': '2000000000243', 'quantity': 2});
    expect(_cartBadge('2'), findsOneWidget);
    // "−" sends the new total; at 1 it turns into a trash icon that
    // removes the line with DELETE {CART_API}/{upc} (never POST 0).
    await tester.tap(find.byTooltip('Decrease quantity'));
    await tester.pumpAndSettle();
    expect(cartBodies.last, {'upc': '2000000000243', 'quantity': 1});
    expect(find.byTooltip('Decrease quantity'), findsNothing);
    await tester.tap(find.byTooltip('Remove from cart'));
    await tester.pumpAndSettle();
    expect(requests,
        contains('DELETE /orders/platform/v1/api/cart/2000000000243'));
    expect(cartBodies.where((body) => (body as Map)['quantity'] == 0), isEmpty);
    expect(find.text('Add +'), findsOneWidget);
    expect(find.byTooltip('Cart'), findsOneWidget);
    expect(_cartBadge(''), findsNothing);

    // Phone: same cards, 2 per row, mobileDisplay: false columns hidden.
    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpAndSettle();
    expect(columns(), 2);
    expect(find.byType(BlueprintProductCard), findsOneWidget);
    expect(find.text('20'), findsOneWidget);
    expect(find.text('19%\nOFF'), findsNothing);
    expect(find.text('₹5,600'), findsNothing);
    expect(find.text('₹4,528'), findsOneWidget);
    expect(find.text('In Store: 3'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tapping a card loads the product through the hidden view action...
    await tester.tap(find.text('100 Vegetarian Veg'));
    await tester.pumpAndSettle();
    expect(requests, contains('GET /inventory/api/variants/2000000000243'));
    // ...on the shop-style product page, which keeps the cart button.
    expect(find.text('Product Details'), findsOneWidget);
    expect(find.textContaining('100 Vegetarian Veg'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Create Order refreshes backend filters and submits option codes',
      (tester) async {
    var optionsRequests = 0;
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer token');
      if (request.url.path == '/search-blueprint') {
        return http.Response(
            jsonEncode({
              'searchForm': [
                {'field': 'q', 'fieldType': 'textBox'},
                {
                  'field': 'categoryCode',
                  'fieldType': 'cascadeDropDown',
                  'displayName': 'Catalog category',
                  'api': '/catalog/platform/{version}/api/categories',
                  'dropdownCode': 'code',
                  'dropdownValue': 'name',
                },
              ],
            }),
            200);
      }
      expect(request.url.path, '/catalog/platform/v1/api/categories');
      optionsRequests++;
      return http.Response(
          jsonEncode({
            'records': [
              {
                'code': 'category-$optionsRequests',
                // Options are fetched with the page and again on every
                // Filters-box open, so each fetch returns a new name.
                'name': 'Food v$optionsRequests',
              },
            ],
          }),
          200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    final catalog = _FakeCatalogRepository();
    await tester.pumpWidget(MaterialApp(
      home: CreateOrderScreen(
        bearerToken: 'token',
        catalogRepository: catalog,
        cart: CartViewModel(catalog),
        loadSearchFilters: () => repository.loadSearchFilters(
          'token',
          const MenuItem(
            code: 'createOrder',
            name: 'Create Order',
            searchBlueprintUrl: '/search-blueprint',
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final filters = find.byTooltip('Filters');
    final dropdown = find.byType(SearchFilterDropdown);
    await tester.tap(filters);
    await tester.pumpAndSettle();
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    final picked = optionsRequests;
    await tester.tap(find.text('Food v$picked').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(catalog.lastProductQuery['categoryCode'], 'category-$picked');

    await tester.tap(filters);
    await tester.pumpAndSettle();
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    expect(optionsRequests, picked + 1, reason: 'reopening refetches options');
    expect(find.text('Food v${picked + 1}'), findsWidgets);
    expect(find.text('Food v$picked'), findsNothing);
  });

  testWidgets('admin submenu restores a cached data link and shows records',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer token');
      paths.add(request.url.path);
      final Object payload = switch (request.url.path) {
        '/users/api/menulinks' => {
            'records': [
              {
                'mainMenuCode': 'orders',
                'mainMenuName': 'Orders',
                'subMenuList': [
                  {
                    'subMenuCode': 'orderManagement',
                    'subMenuName': 'Order Management',
                    'dataTableBluePrintUrl': '/products/api/blueprint/orders',
                    'searchBluePrintUrl':
                        '/products/api/blueprint/ordersSearch',
                  },
                ],
              },
            ],
          },
        '/products/api/blueprint/orders' => {
            'dataApi': '/orders/platform/{version}/api/orders',
            'dataGrid': [
              {'field': 'orderNumber', 'displayName': 'Order number'},
              {'field': 'internalId', 'display': false},
            ],
          },
        '/products/api/blueprint/ordersSearch' => {
            'searchApi': '/orders/platform/{version}/api/search',
            'searchForm': [
              {
                'field': 'q',
                'displayName': 'Order search',
                'fieldType': 'textBox'
              },
            ],
          },
        '/orders/platform/v1/api/search' => {
            'records': [
              {'orderNumber': 'FILTERED-456'},
            ],
          },
        '/orders/platform/v1/api/orders' => {
            'data': {
              'records': [
                {'orderNumber': 'ORDER-123', 'internalId': 'hidden-value'},
              ],
            },
          },
        _ => throw StateError('Unexpected request: ${request.url}'),
      };
      return http.Response(jsonEncode(payload), 200);
    });
    final auth = AuthRepositoryImpl(AuthRemoteDataSource(client: client));
    await tester.pumpWidget(PetCareApp(
      authRepository: auth,
      catalogRepository: _FakeCatalogRepository(),
      cartRepository: FakeCartRepository(),
      adminModuleRepository:
          AdminModuleRepositoryImpl(auth.getMenuItems, client: client),
      initialSession: const AppSession(
        tokens: AuthTokens(
          bearerToken: 'token',
          refreshToken: 'refresh',
          expiresIn: '3600',
        ),
        menuItems: [
          MenuItem(code: 'orders', name: 'Orders', children: [
            MenuItem(code: 'orderManagement', name: 'Order Management'),
          ]),
        ],
      ),
    ));
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Order Management'));
    await tester.pumpAndSettle();

    expect(find.text('ORDER NUMBER'), findsOneWidget);
    expect(find.text('ORDER-123'), findsOneWidget);
    expect(find.text('hidden-value'), findsNothing);
    expect(paths.first, '/users/api/menulinks');
    expect(
        paths,
        containsAll([
          '/products/api/blueprint/orders',
          '/products/api/blueprint/ordersSearch',
          '/orders/platform/v1/api/orders',
        ]));
    // The name search (`q`) is shown on the page even without
    // quickSearchFilter, so every list page has search-by-name.
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('header-search')), '456');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('FILTERED-456'), findsOneWidget);
    expect(paths.last, '/orders/platform/v1/api/search');
  });

  testWidgets('back from product search restores the original product details',
      (tester) async {
    final catalog = _FakeCatalogRepository()
      ..products = const [
        Product(name: 'Kibble', upc: 'DOG-001'),
        Product(name: 'Treats', upc: 'DOG-002'),
      ];
    await tester.pumpWidget(MaterialApp(
      home: CreateOrderScreen(
        bearerToken: 'token',
        catalogRepository: catalog,
        cart: CartViewModel(catalog),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kibble'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search products'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 't');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Treats'), findsOneWidget);
    expect(find.text('Kibble'), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Product Details'), findsOneWidget);
    expect(find.text('Kibble'), findsWidgets);
    expect(find.text('Treats'), findsNothing);
  });

  testWidgets('typing one letter filters products without submitting',
      (tester) async {
    final catalog = _FakeCatalogRepository()
      ..products = const [
        Product(name: 'Kibble'),
        Product(name: 'Treats'),
      ];
    await tester.pumpWidget(MaterialApp(
      home: CreateOrderScreen(
        bearerToken: 'token',
        catalogRepository: catalog,
        cart: CartViewModel(catalog),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();
    final search = find.byType(TextField);
    await tester.enterText(search, 'k');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Kibble'), findsOneWidget);
    expect(find.text('Treats'), findsNothing);

    await tester.enterText(search, 'tr');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Treats'), findsOneWidget);
    expect(find.text('Kibble'), findsNothing);

    await tester.enterText(search, '');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Kibble'), findsOneWidget);
    expect(find.text('Treats'), findsOneWidget);
  });

  testWidgets(
      'a pending details add shows a loader and counts only once confirmed',
      (tester) async {
    final pendingAdd = Completer<void>();
    final catalog = _FakeCatalogRepository()
      ..products = const [Product(name: 'Test kibble', upc: '2000000000243')]
      ..pendingAdd = pendingAdd.future;
    await tester.pumpWidget(MaterialApp(
      home: CreateOrderScreen(
        bearerToken: 'token',
        catalogRepository: catalog,
        cart: CartViewModel(catalog),
      ),
    ));
    await tester.pumpAndSettle();
    expect(
      tester.getBottomRight(find.widgetWithText(FilledButton, 'Add +')).dy,
      lessThan(tester.getTopLeft(find.text('Test kibble')).dy),
    );
    await tester.tap(find.text('Test kibble'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add +'));
    await tester.pump();
    // Not counted until the server confirms; the button shows a loader.
    expect(find.text('Cart'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(catalog.cartUpdates, [
      {'upc': '2000000000243', 'quantity': 1},
    ]);

    // The product card shares the same state: busy there too, and a second
    // tap sends nothing.
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ProductDetailScreen), findsNothing);
    expect(find.text('Cart'), findsOneWidget);
    final add = find.byType(FilledButton).first;
    expect(tester.widget<FilledButton>(add).onPressed, isNull);
    await tester.tap(add, warnIfMissed: false);
    expect(catalog.cartUpdates, hasLength(1));

    final readsBefore = catalog.cartReads;
    pendingAdd.completeError(Exception('Cart update rejected'));
    await tester.pumpAndSettle();
    expect(find.text('Cart'), findsOneWidget);
    expect(find.text('Add +'), findsOneWidget);
    // A failed request reloads the cart from the server.
    expect(catalog.cartReads, greaterThan(readsBefore));
  });

  testWidgets('wide product details scroll independently of the gallery',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1024, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: ProductDetailScreen(
        product: Product(
          name: 'Test product',
          unitSize: '3 kg',
          price: 3494,
          imageUrls: const [
            'https://example.test/main.png',
            'https://example.test/side.png',
          ],
          description: List.filled(24, 'Product description line.').join('\n'),
        ),
        bearerToken: 'token',
        catalogRepository: _FakeCatalogRepository(),
        cart: CartViewModel(FakeCartRepository()),
      ),
    ));
    await tester.pumpAndSettle();

    final gallery = find.byType(PageView);
    final thumbnails = find.byWidgetPredicate(
      (widget) =>
          widget is ListView && widget.scrollDirection == Axis.horizontal,
    );
    expect(tester.getTopLeft(thumbnails).dy,
        greaterThan(tester.getBottomLeft(gallery).dy));
    await tester.tapAt(tester.getTopLeft(thumbnails) + const Offset(80, 25));
    await tester.pumpAndSettle();
    expect(tester.widget<PageView>(gallery).controller!.page, 1);
    final title = find.text('Test product').first;
    final galleryPosition = tester.getTopLeft(gallery);
    final titlePosition = tester.getTopLeft(title);
    expect(titlePosition.dx, greaterThan(galleryPosition.dx));
    final details = find.byKey(
      const PageStorageKey('product-details-information'),
    );
    expect(find.descendant(of: details, matching: find.text('Add +')),
        findsOneWidget);
    final priceCenter = tester.getCenter(find.text('\u20B9\u00A03494'));
    final addCenter = tester.getCenter(
      find.widgetWithText(FilledButton, 'Add +'),
    );
    expect(addCenter.dx, greaterThan(priceCenter.dx));
    expect(addCenter.dy, closeTo(priceCenter.dy, 1));
    final addButton = find.widgetWithText(FilledButton, 'Add +');
    expect(tester.getTopRight(addButton).dx,
        closeTo(tester.getTopRight(details).dx - 24, 1));
    await tester.drag(details, const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(gallery), galleryPosition);
    // The details panel scrolled while the gallery stayed put.
    expect(
        tester
            .state<ScrollableState>(
                find.descendant(of: details, matching: find.byType(Scrollable)))
            .position
            .pixels,
        greaterThan(0));
    final description = find.textContaining('Product description line.');
    expect(tester.widget<Text>(description).maxLines, 5);
    expect(find.text('More'), findsOneWidget);

    final specificationLabel = find.text('Product name');
    await tester.scrollUntilVisible(
      specificationLabel,
      150,
      scrollable:
          find.descendant(of: details, matching: find.byType(Scrollable)),
    );
    expect(specificationLabel, findsOneWidget);
  });

  testWidgets('signs in and opens PetCited navigation', (tester) async {
    await tester.pumpWidget(PetCareApp(
      authRepository: _FakeAuthRepository(),
      catalogRepository: _FakeCatalogRepository(),
      cartRepository: FakeCartRepository(),
    ));
    await tester.enterText(
        find.byType(TextFormField).first, 'admin@example.com');
    await tester.enterText(find.byType(TextFormField).last, 'password123');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('PetCited'), findsOneWidget);
  });

  testWidgets('logs out from the drawer to the sign-in screen', (tester) async {
    await tester.pumpWidget(PetCareApp(
      authRepository: _FakeAuthRepository(),
      catalogRepository: _FakeCatalogRepository(),
      cartRepository: FakeCartRepository(),
    ));
    await tester.enterText(
        find.byType(TextFormField).first, 'admin@example.com');
    await tester.enterText(find.byType(TextFormField).last, 'password123');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Logout'));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
  });

  test('auth data source sends the login request and bearer token', () async {
    final requests = <http.Request>[];
    final source = AuthRemoteDataSource(client: MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/login')) {
        return http.Response(
            jsonEncode({
              'bearerToken': 'token',
              'refreshToken': 'refresh',
              'expiresIn': '3600'
            }),
            200);
      }
      return http.Response(jsonEncode({'records': []}), 200);
    }));
    await source.login('admin@example.com', 'password123');
    await source.getMenuLinks('token');
    expect(requests.first.url.path, '/users/api/login');
    expect(requests.last.headers['authorization'], 'Bearer token');
  });

  test('catalog data source calls the configured data API', () async {
    http.Request? request;
    final source = CatalogRemoteDataSource(client: MockClient((value) async {
      request = value;
      return http.Response(
          jsonEncode([
            {'productName': 'Healthy Dog Food'}
          ]),
          200);
    }));
    await source.getProducts(
      'token',
      const {'q': 'food', 'brandName': 'PetWork', 'petType': 'Dog'},
    );
    expect(request!.url.path, '/catalog/platform/v1/api/product');
    expect(request!.headers['authorization'], 'Bearer token');
    expect(request!.url.queryParameters['q'], 'food');
    expect(request!.url.queryParameters['brandName'], 'PetWork');
    expect(request!.url.queryParameters['petType'], 'Dog');
  });

  test('maps backend image fields for base-url image loading', () async {
    final repository = CatalogRepositoryImpl(
      CatalogRemoteDataSource(
          client: MockClient((_) async => http.Response(
                jsonEncode([
                  {
                    'productName': 'Healthy Dog Food',
                    'imageUrl': '/product-images/dog-food.png',
                  },
                ]),
                200,
              ))),
    );
    final products = await repository.getProducts(bearerToken: 'token');
    expect(products.single.mainImage, '/product-images/dog-food.png');
    expect(
      ApiConfig.resolveImageUrl(products.single.mainImage),
      '${ApiConfig.baseUrl}/product-images/dog-food.png',
    );
  });

  test('maps JSON-encoded backend image metadata for base-url loading',
      () async {
    final repository = CatalogRepositoryImpl(
      CatalogRemoteDataSource(
          client: MockClient((_) async => http.Response(
                jsonEncode([
                  {
                    'productName': 'Healthy Dog Food',
                    'mainImage': '/product-images/dog-food.png',
                    'subImages': [
                      {'mediaUrl': '/product-images/dog-food-side.png'},
                      {'mediaUrl': '/product-images/dog-food-back.png'},
                    ],
                  },
                ]),
                200,
              ))),
    );
    final products = await repository.getProducts(bearerToken: 'token');
    expect(
      ApiConfig.resolveImageUrl(products.single.mainImage),
      '${ApiConfig.baseUrl}/product-images/dog-food.png',
    );
    expect(products.single.imageUrls, [
      '/product-images/dog-food.png',
      '/product-images/dog-food-side.png',
      '/product-images/dog-food-back.png',
    ]);
  });

  test('preserves full cloud image URLs without routing through the backend',
      () {
    const cloudUrl = 'https://storage.googleapis.com/pet-images/dog-food.png';
    expect(ApiConfig.resolveImageUrl(cloudUrl), cloudUrl);
  });

  test('view product request uses upc and bearer token', () async {
    http.Request? request;
    final source = CatalogRemoteDataSource(client: MockClient((value) async {
      request = value;
      return http.Response(
          jsonEncode({
            'data': {
              'productName': 'Healthy Dog Food',
              'productDetails': 'Complete nutrition for dogs',
            },
          }),
          200);
    }));
    final detail = await source.getProductDetail('token', 'DOG-001');
    expect(request!.url.path, '/catalog/platform/v1/api/product/DOG-001');
    expect(request!.headers['authorization'], 'Bearer token');
    expect(detail['productDetails'], 'Complete nutrition for dogs');
  });

  test('setQuantity POSTs the new total to CART_API with token and headers',
      () async {
    http.Request? request;
    final source = CartRemoteDataSource(client: MockClient((value) async {
      request = value;
      return http.Response(jsonEncode({'message': 'Added'}), 201);
    }));
    await source.setQuantity('token', const CartLineId.upc('DOG-001'), 3);
    expect(request!.method, 'POST');
    expect(request!.url.path, '/orders/platform/v1/api/cart');
    expect(request!.headers['authorization'], 'Bearer token');
    expect(request!.headers['accept'], 'application/json');
    expect(request!.headers['content-type'], startsWith('application/json'));
    expect(jsonDecode(request!.body), {'upc': 'DOG-001', 'quantity': 3});

    await source.setQuantity('token', const CartLineId.variant('V-9'), 1);
    expect(jsonDecode(request!.body), {'variantId': 'V-9', 'quantity': 1});

    // The POST rejects 0: removing a line must use DELETE.
    expect(() => source.setQuantity('token', const CartLineId.upc('X'), 0),
        throwsArgumentError);
  });

  test('fetchCart GETs CART_API without a body', () async {
    http.Request? request;
    final source = CartRemoteDataSource(client: MockClient((value) async {
      request = value;
      return http.Response(jsonEncode({'records': []}), 200);
    }));
    final cart = await source.fetchCart('token');
    expect(cart.items, isEmpty);
    expect(request!.method, 'GET');
    expect(request!.url.path, '/orders/platform/v1/api/cart');
    expect(request!.headers['authorization'], 'Bearer token');
    expect(request!.headers['accept'], 'application/json');
    expect(request!.headers.containsKey('content-type'), isFalse);
  });

  test('removeLine DELETEs CART_API/{encoded id}; not found counts as removed',
      () async {
    final requests = <http.Request>[];
    var status = 204;
    var body = '';
    final source = CartRemoteDataSource(client: MockClient((value) async {
      requests.add(value);
      return http.Response(body, status);
    }));
    await source.removeLine('token', const CartLineId.variant('V 1/2'));
    expect(requests.last.method, 'DELETE');
    expect(requests.last.url.path, '/orders/platform/v1/api/cart/V%201%2F2');
    expect(requests.last.headers['authorization'], 'Bearer token');

    status = 404;
    await source.removeLine('token', const CartLineId.upc('DOG-001'));
    status = 400;
    body = jsonEncode({'detail': 'Cart item not found'});
    await source.removeLine('token', const CartLineId.upc('DOG-001'));

    body = jsonEncode({'detail': 'Cart is locked'});
    await expectLater(
      source.removeLine('token', const CartLineId.upc('DOG-001')),
      throwsA(isA<AppException>()
          .having((error) => error.message, 'message', 'Cart is locked')),
    );
  });

  test('a 401 surfaces as an AppException with status 401', () async {
    final source = CartRemoteDataSource(client: MockClient((_) async {
      return http.Response(jsonEncode({'detail': 'Token expired'}), 401);
    }));
    await expectLater(
      source.fetchCart('token'),
      throwsA(isA<AppException>()
          .having((error) => error.statusCode, 'statusCode', 401)
          .having((error) => error.message, 'message', 'Token expired')),
    );
  });

  test('uses backend image URLs and concise product card metadata', () {
    const product = Product(
      name: 'Adult Kibble',
      brand: 'PetWork',
      flavour: 'Chicken',
      lifeStage: 'Adult',
      petType: 'Dog',
      category: 'Food',
      unitSize: '0.5 kg',
      unitType: 'kg',
      price: 197.0,
    );
    expect(product.cardTitle, 'PetWork Adult Kibble Chicken Adult Dog Food');
    expect(product.cardMeta, '0.5 kg   ₹197.0');
    expect(
      ApiConfig.resolveImageUrl('/images/dog-food.png'),
      '${ApiConfig.baseUrl}/images/dog-food.png',
    );
  });

  test('CreateOrderViewModel loads products and the shared cart', () async {
    final catalog = _FakeCatalogRepository()
      ..products = const [Product(name: 'Kibble', upc: 'DOG-001')]
      ..cartItems = const [
        CartItem(product: Product(name: 'Kibble', upc: 'DOG-001'), quantity: 2),
      ];
    final cart = CartViewModel(catalog);
    final viewModel = CreateOrderViewModel(
      GetProductsUseCase(catalog),
      GetBrandNamesUseCase(catalog),
      cart: cart,
    );

    await viewModel.load('token');
    expect(viewModel.products.single.name, 'Kibble');
    expect(cart.quantityOf(viewModel.products.single), 2);
    expect(viewModel.cartItemCount, 2);
  });

  test('add, +, − send the new total; − on 1 sends DELETE, never POST 0',
      () async {
    const kibble = Product(name: 'Kibble', upc: 'DOG-001');
    final server = FakeCartRepository();
    final cart = CartViewModel(server);
    await cart.load('token');

    expect(await cart.increase('token', kibble), isNull); // Add to cart.
    expect(await cart.increase('token', kibble), isNull); // +
    expect(cart.quantityOf(kibble), 2);
    expect(await cart.decrease('token', kibble), isNull); // − (2 → 1)
    expect(cart.quantityOf(kibble), 1);
    expect(await cart.decrease('token', kibble), isNull); // − on 1
    await cart.load('token');

    expect(server.requests.where((r) => r != 'GET'), [
      'POST upc:DOG-001 1',
      'POST upc:DOG-001 2',
      'POST upc:DOG-001 1',
      'DELETE upc:DOG-001',
    ]);
    expect(cart.items, isEmpty);
    expect(cart.itemCount, 0);
  });

  test('a line with a variant id is sent by variantId, not by UPC', () async {
    final server = FakeCartRepository(items: const [
      CartItem(
        product: Product(name: 'Kibble', upc: 'DOG-001', variantId: 'V-1'),
        quantity: 1,
      ),
    ]);
    final cart = CartViewModel(server);
    await cart.load('token');

    // A product card that only knows the UPC still updates the same line.
    const card = Product(name: 'Kibble', upc: 'DOG-001');
    expect(cart.quantityOf(card), 1);
    await cart.increase('token', card);
    expect(server.requests, contains('POST variantId:V-1 2'));
  });

  test('one request per line: taps while it is in flight are ignored',
      () async {
    const kibble = Product(name: 'Kibble', upc: 'DOG-001');
    final catalog = _FakeCatalogRepository();
    final pending = Completer<void>();
    catalog.pendingAdd = pending.future;
    final cart = CartViewModel(catalog);

    final first = cart.increase('token', kibble);
    expect(cart.isBusy(kibble), isTrue);
    // The shown quantity changes only after the server confirms.
    expect(cart.quantityOf(kibble), 0);
    expect(await cart.increase('token', kibble), isNull);
    expect(await cart.decrease('token', kibble), isNull);
    expect(catalog.cartUpdates, hasLength(1));

    pending.complete();
    expect(await first, isNull);
    expect(cart.isBusy(kibble), isFalse);
    expect(cart.quantityOf(kibble), 1);
  });

  test('a failed change shows the server message and reloads the cart',
      () async {
    const kibble = Product(name: 'Kibble', upc: 'DOG-001');
    final server = FakeCartRepository(
        items: const [CartItem(product: kibble, quantity: 2)]);
    final cart = CartViewModel(server);
    await cart.load('token');
    server.requests.clear();

    server.failNext = const AppException('Out of stock', 400);
    expect(await cart.increase('token', kibble), 'Out of stock');
    await cart.load('token');
    expect(cart.quantityOf(kibble), 2);
    expect(server.requests.first, 'POST upc:DOG-001 3');
    expect(server.requests.where((r) => r == 'GET'), isNotEmpty);
  });

  test('a 401 from the cart sends the user back to sign-in', () async {
    const kibble = Product(name: 'Kibble', upc: 'DOG-001');
    final server = FakeCartRepository();
    var expired = 0;
    final cart = CartViewModel(server, onUnauthorized: () => expired++);
    server.failNext = const AppException('Session expired', 401);
    expect(await cart.increase('token', kibble), 'Session expired');
    expect(expired, 1);
  });

  test('checkout needs a cart id and reloads the emptied cart', () async {
    const kibble = Product(name: 'Kibble', upc: 'DOG-001', price: 50);
    final server = FakeCartRepository(
        items: const [CartItem(product: kibble, quantity: 2)], cartId: null);
    final cart = CartViewModel(server);
    await cart.load('token');

    await expectLater(
      cart.checkout(
          bearerToken: 'token',
          name: 'Kiran',
          mobileNumber: '9845012345',
          paymentMode: StorePaymentMode.cash),
      throwsA(isA<AppException>()),
    );
    expect(server.checkouts, isEmpty);

    server.cartId = 'CART-9';
    await cart.load('token');
    await cart.checkout(
        bearerToken: 'token',
        name: ' Kiran ',
        mobileNumber: '9845012345',
        paymentMode: StorePaymentMode.online);
    expect(server.checkouts.single, {
      'cartId': 'CART-9',
      'name': 'Kiran',
      'mobileNumber': '9845012345',
      'paymentMode': 'ONLINE',
    });
    expect(cart.items, isEmpty);
    expect(cart.itemCount, 0);
  });
}

class _FakeAuthRepository implements AuthRepository {
  @override
  Future<AppSession> signIn(
          {required String email, required String password}) async =>
      const AppSession(
        tokens: AuthTokens(
            bearerToken: 'token', refreshToken: 'refresh', expiresIn: '3600'),
        menuItems: [],
      );
}

class _FakeCatalogRepository implements CatalogRepository, CartRepository {
  Map<String, String> lastProductQuery = {};
  final cartUpdates = <Map<String, Object>>[];
  final removedUpcs = <String>[];
  List<CartItem> cartItems = [];
  List<Product> products = const [];
  Future<void>? pendingAdd;
  @override
  Future<List<Product>> getProducts({
    required String bearerToken,
    ProductFilters filters = const ProductFilters(),
  }) async {
    lastProductQuery = filters.queryParameters;
    final query = lastProductQuery['q']?.toLowerCase() ?? '';
    return products
        .where((product) => product.name.toLowerCase().contains(query))
        .toList();
  }

  @override
  Future<List<String>> getBrandNames({required String bearerToken}) async =>
      const [];

  @override
  Future<Product> getProductDetail({
    required String bearerToken,
    required String upc,
  }) async =>
      products.where((product) => product.upc == upc).firstOrNull ??
      const Product(name: 'Test product');

  int cartReads = 0;

  @override
  CartRepository forModule(AdminModuleConfiguration configuration) => this;

  @override
  Future<CartSnapshot> fetchCart({required String bearerToken}) async {
    cartReads++;
    return CartSnapshot(items: List.of(cartItems), cartId: 'CART-1');
  }

  @override
  Future<void> setQuantity({
    required String bearerToken,
    required CartLineId line,
    required int quantity,
  }) async {
    cartUpdates.add({line.field: line.value, 'quantity': quantity});
    await pendingAdd;
    final index = cartItems.indexWhere((item) => item.lineId == line);
    final product = index >= 0
        ? cartItems[index].product
        : Product(name: 'Test product', upc: line.value);
    final item = CartItem(product: product, quantity: quantity);
    cartItems = [
      for (final (i, existing) in cartItems.indexed)
        if (i == index) item else existing,
      if (index < 0) item,
    ];
  }

  @override
  Future<void> removeLine({
    required String bearerToken,
    required CartLineId line,
  }) async {
    removedUpcs.add(line.value);
    cartItems =
        cartItems.where((item) => item.lineId != line).toList(growable: false);
  }

  @override
  Future<StoreCheckoutResult> checkout({
    required String bearerToken,
    required String cartId,
    required String name,
    required String mobileNumber,
    required StorePaymentMode paymentMode,
  }) async =>
      const StoreCheckoutResult(orderNumber: 'ORD-1');

  @override
  Future<String?> fetchPaymentStatus({
    required String bearerToken,
    required String key,
  }) async =>
      null;

  @override
  Future<void> cancelPayment({
    required String bearerToken,
    required String orderNumber,
  }) async {}
}

/// Text parts of a multipart request body, by part name.
Map<String, List<String>> _multipartFields(http.Request request) {
  final boundary = RegExp(r'boundary=(.+)$')
      .firstMatch(request.headers['content-type'] ?? '')!
      .group(1)!;
  final out = <String, List<String>>{};
  for (final part in utf8.decode(request.bodyBytes).split('--$boundary')) {
    final split = part.indexOf('\r\n\r\n');
    if (split < 0) continue;
    final headers = part.substring(0, split);
    if (headers.contains('filename=')) continue;
    final name = RegExp(r'name="([^"]+)"').firstMatch(headers)?.group(1);
    if (name == null) continue;
    var value = part.substring(split + 4);
    if (value.endsWith('\r\n')) value = value.substring(0, value.length - 2);
    out.putIfAbsent(name, () => []).add(value);
  }
  return out;
}

/// The count badge on the catalogue header's icon-only cart button
/// ('' matches any badge text).
Finder _cartBadge(String count) => find.descendant(
      of: find.byKey(const ValueKey('header-cart')),
      matching: count.isEmpty ? find.byType(Text) : find.text(count),
    );

/// The text input under a record-form field label.
Finder _formField(String label) => find.descendant(
      of: find.byWidgetPredicate(
          (widget) => widget is FormFieldShell && widget.label == label),
      matching: find.byType(TextFormField),
    );
