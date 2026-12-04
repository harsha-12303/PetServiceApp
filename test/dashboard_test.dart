import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:petcare_services/core/errors/app_exception.dart';
import 'package:petcare_services/data/datasources/auth_remote_data_source.dart';
import 'package:petcare_services/data/datasources/catalog_remote_data_source.dart';
import 'package:petcare_services/data/repositories/admin_module_repository_impl.dart';
import 'package:petcare_services/data/repositories/auth_repository_impl.dart';
import 'package:petcare_services/data/repositories/catalog_repository_impl.dart';
import 'package:petcare_services/domain/entities/models.dart';
import 'package:petcare_services/domain/repositories/admin_module_repository.dart';
import 'package:petcare_services/domain/repositories/cart_quantity_store.dart';
import 'package:petcare_services/presentation/home/dashboard/dashboard_blueprint.dart';
import 'package:petcare_services/presentation/home/dashboard/dashboard_cards.dart';
import 'package:petcare_services/presentation/home/dashboard/dashboard_data.dart';
import 'package:petcare_services/presentation/home/dashboard/dashboard_screen.dart';
import 'package:petcare_services/presentation/home/views/petwork_home_screen.dart';

const _session = AppSession(
  tokens: AuthTokens(bearerToken: 'token', refreshToken: '', expiresIn: ''),
  menuItems: [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('dashboard paths drop unresolved parameters and encode filters', () {
    expect(
      buildApiPath(
          'inventory/{version}/transfers?to={session.locationCode}&size=5&from={todayStart}',
          {'version': 'v1', 'todayStart': '2026-12-03T00:00:00+05:30'},
          ['locationCode', 'status'],
          {'locationCode': 'A&B / 1', 'status': ''}),
      'inventory/v1/transfers?size=5&from=2026-12-03T00%3A00%3A00%2B05%3A30&locationCode=A%26B+%2F+1',
    );
    expect(dashboardRecordPath('/{version}/orders?size=1', 'A/B'),
        '/{version}/orders/A%2FB?size=1');
    expect(dashboardRecordPath('/{version}/orders/{id}/detail', '9'),
        '/{version}/orders/9/detail');
  });

  test('dashboard dates use Kolkata midnight, including date rollover', () {
    final values = resolveDashboardVariables({
      'todayStart': 'description',
      'last7DaysStart': 'description',
      'last30DaysStart': 'description',
      'lowStockThreshold': 10,
      'location': 'session.locationCode',
      'unrecognized': 'description',
    }, now: DateTime.utc(2026, 12, 2, 20), location: 'STR01');
    expect(values, {
      'todayStart': '2026-12-03T00:00:00+05:30',
      'last7DaysStart': '2026-11-27T00:00:00+05:30',
      'last30DaysStart': '2026-11-04T00:00:00+05:30',
      'lowStockThreshold': '10',
      'location': 'STR01',
      'session.locationCode': 'STR01',
    });
  });

  test('dashboard paths read fields within supported response envelopes', () {
    for (final key in ['data', 'summary', 'record', 'result']) {
      expect(
          dashboardValueAt({
            key: {
              'sales': {'total': 9}
            }
          }, 'sales.total'),
          9);
    }
    expect(
        dashboardValueAt({
          'records': [
            {'a': 1}
          ]
        }, 'a'),
        1);
    expect(
        dashboardValueAt({
          'records': [
            {'a': 1},
            {'a': 2}
          ]
        }, 'a'),
        isNull);
    expect(dashNumber('₹12,340'), 12340);
    expect(dashNumber(double.nan), isNull);
  });

  test('dashboard counts prefer headers, then body totals, then rows', () {
    expect(
        dashboardCount(
            const AdminApiResponse({'total': 9}, {'x-total-count': '60'})),
        60);
    expect(dashboardCount(const AdminApiResponse({'totalCount': 42}, {})), 42);
    expect(
        dashboardCount(const AdminApiResponse({
          'items': [1, 2]
        }, {})),
        2);
    expect(
        dashboardCount(
            const AdminApiResponse(null, {'x-custom': '7'}), 'X-Custom'),
        7);
  });

  test('alert thresholds include boundary values and omit absent values', () {
    final alert = DashboardAlert.fromJson(
        {'operator': '>=', 'value': 3, 'tone': 'warning'});
    expect(alert.matches(2), isFalse);
    expect(alert.matches(3), isTrue);
    expect(alert.matches(null), isFalse);
    expect(DashboardAlert.fromJson({'operator': '!=', 'value': 3}).matches(2),
        isTrue);
  });

  test('table visibility supports AND and OR and rejects malformed criteria',
      () {
    const row = {'status': 'DISPATCHED', 'locationCode': 'STR01'};
    expect(
        dashboardActionVisible(
            "field.status == 'DISPATCHED' && field.locationCode != 'STR02' || field.status == 'PARTIALLY_RECEIVED'",
            row),
        isTrue);
    expect(dashboardActionVisible("field.status == 'DRAFT'", row), isFalse);
    expect(
        dashboardActionVisible("field.status == 'DISPATCHED' || anything", row),
        isFalse);
    expect(dashboardActionVisible('', row), isTrue);
  });

  test('dashboard form actions resolve details and submit for the selected id',
      () async {
    final calls = <String>[];
    final repository = AdminModuleRepositoryImpl((_) async => const [],
        client: MockClient((request) async {
      final call = '${request.method} ${request.url.path}';
      calls.add(call);
      final data = switch (call) {
        'GET /receiveForm' => {
            'dataApi': '/transfers',
            'createApi': '/transfers/{transferKey}/receive',
            'editForm': [
              {'field': 'note'}
            ],
          },
        'GET /transfers/18' => {'note': 'Previous note'},
        'POST /transfers/18/receive' => {'status': 'RECEIVED'},
        _ => throw StateError('Unexpected request: $call'),
      };
      return http.Response(jsonEncode(data), 200);
    }));
    final form = await repository.loadCreateForm(
      'token',
      const AdminModuleConfiguration(
        item: MenuItem(code: 'storeDashboard', name: 'Store Dashboard'),
        blueprint: {},
        actions: [],
      ),
      record: {'id': 18},
      rowAction: const AdminRowAction(
          {'action': 'edit', 'blueprintApi': '/receiveForm'}),
      preferConfiguredSubmit: true,
      dashboardRecordId: '18',
    );
    expect(form.fields.single.initialValue, 'Previous note');
    await repository.createRecord('token', form, {'note': 'Received'});
    expect(calls, [
      'GET /receiveForm',
      'GET /transfers/18',
      'POST /transfers/18/receive'
    ]);
  });

  test('the menu uses the first ordered dashboard link with a blueprint',
      () async {
    final repo = AuthRepositoryImpl(
        AuthRemoteDataSource(client: MockClient((request) async {
      expect(request.url.path, '/users/api/menulinks');
      expect(request.headers['accept'], 'application/json');
      expect(request.headers['authorization'], 'Bearer token');
      return http.Response(
          jsonEncode({
            'records': [
              {
                'mainMenuCode': 'HOME',
                'mainMenuName': 'Dashboard',
                'subMenuList': [
                  {
                    'subMenuCode': 'ADMIN_DASH',
                    'order': 9,
                    'dataTableBluePrintUrl': '/adminDashboard'
                  },
                  {
                    'subMenuCode': 'STORE_DASH',
                    'subMenuName': 'Store Dashboard',
                    'order': 5,
                    'url': '/store',
                    'dataTableBluePrintUrl': '/storeDashboard',
                    'searchBluePrintUrl': '/filters'
                  },
                  {'subMenuCode': 'NO_BLUEPRINT', 'order': 1},
                ],
              }
            ]
          }),
          200);
    })));
    final item = (await repo.getMenuItems('token')).single;
    expect(item.isDashboard, isTrue);
    expect(item.children, isEmpty);
    expect(item.path, '/store');
    expect(item.dataTableBlueprintUrl, '/storeDashboard');
    expect(item.searchBlueprintUrl, '/filters');
  });

  test(
      'bundled layouts match the menu and a 401 is never replaced by a fallback',
      () async {
    const admin = MenuItem(code: 'dashboard', name: 'Admin Dashboard');
    final fallback = await loadDashboard(
        admin, _session, (_) async => throw StateError('Unexpected request'));
    expect(fallback.blueprint.code, 'adminDashboard');
    const warehouse = MenuItem(
        code: 'dashboard',
        name: 'Warehouse Dashboard',
        dataTableBlueprintUrl: '/admin/api/warehouse');
    await expectLater(
        loadDashboard(
            warehouse, _session, (_) async => const AdminApiResponse({}, {})),
        throwsA(isA<AppException>()));
    const store = MenuItem(
        code: 'dashboard',
        name: 'Store Dashboard',
        dataTableBlueprintUrl: '/storeDashboard');
    await expectLater(
        loadDashboard(store, _session,
            (_) async => throw const AppException('Expired', 401)),
        throwsA(isA<AppException>()
            .having((error) => error.statusCode, 'status', 401)));
  });

  testWidgets('dashboard widgets share requests and keep values during refresh',
      (tester) async {
    const menu = MenuItem(
        code: 'dashboard',
        name: 'Dashboard',
        dataTableBlueprintUrl: '/dashboard');
    final refresh = Completer<AdminApiResponse>();
    var summaryReads = 0;
    await tester.pumpWidget(MaterialApp(
      home: DashboardScreen(
        menu: menu,
        session: _session,
        read: (path) async {
          if (path == '/dashboard') {
            return const AdminApiResponse({
              'dashboard': {
                'code': 'storeDashboard',
                'title': 'Store Dashboard'
              },
              'sections': [
                {
                  'widgets': [
                    {
                      'widgetId': 'sales',
                      'widgetType': 'kpi',
                      'displayName': 'Sales',
                      'dataApi': '/summary',
                      'valuePath': 'sales',
                      'format': 'currency'
                    },
                    {
                      'widgetId': 'orders',
                      'widgetType': 'kpi',
                      'displayName': 'Orders',
                      'dataApi': '/summary',
                      'valueSource': 'header'
                    },
                  ]
                }
              ],
            }, {});
          }
          expect(path, '/summary');
          summaryReads++;
          if (summaryReads > 1) return refresh.future;
          return const AdminApiResponse(
              {'sales': 12340}, {'x-total-count': '25'});
        },
        loadFilter: (_) async => throw StateError('Unexpected filter'),
        openBlueprint: (_, __, ___) async {},
        openRow: (_, __, ___) async {},
        drawer: const Drawer(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(summaryReads, 1);
    expect(find.text('Store Dashboard'), findsOneWidget);
    expect(find.text('₹12,340'), findsOneWidget);
    expect(find.text('25'), findsOneWidget);
    await tester.tap(find.byTooltip('Refresh dashboard'));
    await tester.pumpAndSettle();
    expect(summaryReads, 2);
    expect(find.text('25'), findsOneWidget);
    refresh.complete(
        const AdminApiResponse({'sales': 5}, {'x-total-count': '26'}));
    await tester.pumpAndSettle();
    expect(find.text('26'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard fits existing actions beside the last table when wide',
      (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 800);
    const menu = MenuItem(
        code: 'dashboard', name: 'Dashboard', dataTableBlueprintUrl: '/table');
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: DashboardScreen(
        menu: menu,
        session: _session,
        read: (path) async => switch (path) {
          '/table' => const AdminApiResponse({
              'dashboard': {'title': 'Dashboard'},
              'sections': [
                {
                  'widgets': [
                    {
                      'widgetId': 'bills',
                      'widgetType': 'dataTable',
                      'displayName': 'Latest Bills',
                      'colSpan': 6,
                      'dataApi': '/bills',
                      'dataGrid': [
                        {'field': 'orderNo', 'displayName': 'Bill No'},
                        {'field': 'customerName', 'displayName': 'Customer'},
                        {
                          'field': 'grandTotal',
                          'displayName': 'Total',
                          'format': 'currency'
                        },
                        {'field': 'paymentStatus', 'displayName': 'Payment'},
                        {
                          'field': 'placedAt',
                          'displayName': 'Billed',
                          'format': 'relativeTime'
                        },
                      ],
                      'rowLevelActions': [
                        {
                          'action': 'view',
                          'displayName': 'View Bill',
                          'dataApi': '/orders/{recordId}'
                        },
                        {
                          'action': 'print',
                          'displayName': 'Print Bill',
                          'dataApi': '/orders/{recordId}/print'
                        },
                      ],
                    },
                    {
                      'widgetId': 'stock',
                      'widgetType': 'dataTable',
                      'displayName': 'Running Low',
                      'colSpan': 12,
                      'dataApi': '/stock',
                      'viewAll': {'blueprintApi': '/stockDataTable'},
                      'dataGrid': [
                        {
                          'field': 'variantName',
                          'displayName': 'Product / Size'
                        },
                        {'field': 'upc', 'displayName': 'UPC'},
                        {'field': 'onHand', 'displayName': 'On Hand'},
                        {'field': 'reserved', 'displayName': 'Reserved'},
                        {'field': 'available', 'displayName': 'Available'},
                      ],
                    },
                  ],
                },
                {
                  'sectionId': 'quickActions',
                  'title': 'Quick Actions',
                  'widgets': [
                    {
                      'widgetId': 'storeActions',
                      'widgetType': 'quickActions',
                      'displayName': 'Store Actions',
                      'actions': [
                        {'action': 'New Bill', 'blueprintApi': '/newBill'},
                        {'action': 'Checkout Cart', 'blueprintApi': '/cart'},
                        {
                          'action': 'Receive Stock',
                          'blueprintApi': '/receiveStock'
                        },
                        {
                          'action': 'Stock Movements',
                          'blueprintApi': '/movements'
                        },
                      ],
                    },
                  ],
                },
              ],
            }, {}),
          '/stock' => const AdminApiResponse({
              'records': [
                {
                  'variantName':
                      'Dog Food with a long product name and a pack size that needs room in a dashboard table',
                  'upc': '3000000000225',
                  'onHand': 1,
                  'available': 1
                },
                {
                  'variantName': 'Cat Food',
                  'upc': '3000000000226',
                  'onHand': 2,
                  'available': 2
                },
              ],
            }, {}),
          '/bills' => const AdminApiResponse({
              'records': [
                {
                  'id': 15,
                  'orderNo': 'POS-KPHB-STR01-000015',
                  'customerName': 'A customer with a longer name',
                  'grandTotal': 2445,
                  'paymentStatus': 'PAID',
                  'placedAt': '2026-12-04T02:30:00Z',
                },
              ],
            }, {}),
          _ => throw StateError('Unexpected dashboard request: $path'),
        },
        loadFilter: (_) async => throw StateError('Unexpected filter'),
        openBlueprint: (_, path, __) async {
          opened.add(path);
        },
        openRow: (_, __, ___) async {},
        drawer: const Drawer(),
        onLogout: () {},
      ),
    ));
    await tester.pumpAndSettle();
    double upcWidth() =>
        tester.getTopLeft(find.text('ON HAND')).dx -
        tester.getTopLeft(find.text('UPC')).dx;
    final originalWidth = upcWidth();
    expect(originalWidth, lessThan(210));

    for (final size in [const Size(1280, 800), const Size(800, 1280)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(upcWidth(), closeTo(originalWidth, 0.01));
      final upc = find.text('3000000000225');
      expect(
          tester.renderObject<RenderParagraph>(upc).didExceedMaxLines, isFalse);
      final available = find.text('AVAILABLE');
      final table = find.ancestor(of: available, matching: find.byType(Table));
      final panel =
          find.ancestor(of: available, matching: find.byType(DashboardPanel));
      final tableRight = tester.getRect(table).right;
      final stockPanel = tester.getRect(panel);
      final actionsPanel = tester.getRect(find.ancestor(
          of: find.text('Store Actions'),
          matching: find.byType(DashboardPanel)));
      final billsPanel = tester.getRect(find.ancestor(
          of: find.text('Latest Bills'),
          matching: find.byType(DashboardPanel)));
      final panelRight = stockPanel.right;
      expect(tableRight, lessThan(size.width));
      expect(panelRight - tableRight,
          closeTo(DashboardPanel.contentPadding.right, 0.01));
      expect(actionsPanel.right, closeTo(size.width - 16, 0.01));
      expect(billsPanel.right, closeTo(size.width - 16, 0.01));
      if (size.width == 1280) {
        expect(actionsPanel.top, closeTo(stockPanel.top, 0.01));
        expect(actionsPanel.left - panelRight, closeTo(16, 0.01));
        expect(find.text('Receive Stock'), findsOneWidget);
        await tester.tap(find.text('Receive Stock'));
        await tester.pumpAndSettle();
        expect(opened, ['/receiveStock']);
      } else {
        expect(actionsPanel.left, stockPanel.left);
        expect(actionsPanel.top, greaterThan(stockPanel.bottom));
      }
      final viewBill = find.byTooltip('View Bill').hitTestable();
      final printBill = find.byTooltip('Print Bill').hitTestable();
      expect(viewBill, findsOneWidget);
      expect(printBill, findsOneWidget);
      expect(tester.getCenter(viewBill).dy, tester.getCenter(printBill).dy);
    }

    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpAndSettle();
    expect(find.byType(Table), findsNothing);
    expect(find.text('3000000000225'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'role dashboard opens existing list and form routes and reloads on return',
      (tester) async {
    var summaryReads = 0;
    final writes = <String>[];
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer token');
      final path = request.url.path;
      if (request.method == 'POST') writes.add(path);
      final payload = switch (path) {
        '/storeDashboard' => {
            'dashboard': {'code': 'storeDashboard', 'title': 'Store Dashboard'},
            'filters': [
              {
                'field': 'locationCode',
                'fieldType': 'dropDown',
                'displayName': 'Location',
                'staticDropDownValues': ['Store A', 'Store B'],
                'rules': [
                  {'default': 'Store A'}
                ],
              }
            ],
            'sections': [
              {
                'widgets': [
                  {
                    'widgetId': 'sales',
                    'widgetType': 'kpi',
                    'displayName': 'Sales',
                    'dataApi': '/summary',
                    'applyFilters': ['locationCode'],
                    'valuePath': 'sales',
                    'viewAll': {'blueprintApi': '/salesDataTable'}
                  },
                  {
                    'widgetId': 'actions',
                    'widgetType': 'quickActions',
                    'displayName': 'Quick actions',
                    'actions': [
                      {
                        'action': 'create',
                        'displayName': 'New bill',
                        'blueprintApi': '/newBillForm'
                      },
                    ]
                  },
                ]
              }
            ],
          },
        '/summary' => {'sales': ++summaryReads},
        '/salesDataTable' => {
            'dataApi': '/sales',
            'dataGrid': [
              {'field': 'orderNo', 'displayName': 'Bill number'}
            ],
          },
        '/sales' => {
            'records': [
              {'orderNo': 'ORDER-52'}
            ]
          },
        '/newBillForm' => {
            'createApi': '/bills',
            'createForm': [
              {'field': 'note', 'displayName': 'Note'}
            ]
          },
        '/bills' => {'id': 1},
        _ => throw StateError('Unexpected request: $path'),
      };
      return http.Response(jsonEncode(payload), 200);
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => const [], client: client);
    await tester.pumpWidget(MaterialApp(
        home: PetWorkHomeScreen(
      session: AppSession(tokens: _session.tokens, menuItems: const [
        MenuItem(
            code: 'inventory',
            name: 'Inventory',
            dataTableBlueprintUrl: '/salesDataTable'),
        MenuItem(code: 'DASHBOARD', name: 'Dashboard', children: [
          MenuItem(
              code: 'STORE_DASH',
              name: 'Store Dashboard',
              dataTableBlueprintUrl: '/storeDashboard'),
        ]),
      ]),
      catalogRepository:
          CatalogRepositoryImpl(CatalogRemoteDataSource(client: client)),
      cartQuantityStore: _NoCart(),
      adminModuleRepository: repository,
    )));
    await tester.pumpAndSettle();
    expect(find.text('Store Dashboard'), findsOneWidget);
    expect(find.text('Store A'), findsOneWidget);
    expect(summaryReads, 1);
    // KPI stat tiles open their "view all" list when the tile is tapped.
    await tester.tap(find.text('SALES'));
    await tester.pumpAndSettle();
    expect(find.text('ORDER-52'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(summaryReads, 2);
    await tester.tap(find.text('New bill'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Test receipt');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(writes, ['/bills']);
    expect(summaryReads, 3);

    expect(find.byTooltip('Profile'), findsOneWidget);
    expect(find.byTooltip('Sign out'), findsNothing);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(find.text('Logout'), findsOneWidget);
    await tester.tap(find.text('Inventory'));
    await tester.pumpAndSettle();
    expect(find.text('ORDER-52'), findsOneWidget);
    expect(find.byTooltip('Sign out'), findsNothing);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(find.text('Logout'), findsNothing);
    await tester.tap(find.text('Dashboard'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Profile'), findsOneWidget);
    expect(find.byTooltip('Sign out'), findsNothing);
  });

  testWidgets('Profile reads the signed-in account and offers home logout',
      (tester) async {
    final firstResponse = Completer<http.Response>();
    var reads = 0;
    var logouts = 0;
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/users/api/me');
      expect(request.headers['authorization'], 'Bearer token');
      if (++reads == 1) return firstResponse.future;
      return http.Response(
          jsonEncode({
            'id': 5,
            'name': 'Test Store',
            'email': 'store@example.com',
            'phone': '+910000000001',
            'profileCode': 'STR-MNGR',
            'locationCode': 'TEST-STR01',
            'firebaseUserId': 'internal-test-id',
          }),
          200);
    });
    await tester.pumpWidget(MaterialApp(
      home: PetWorkHomeScreen(
        session: _session,
        catalogRepository:
            CatalogRepositoryImpl(CatalogRemoteDataSource(client: client)),
        cartQuantityStore: _NoCart(),
        adminModuleRepository:
            AdminModuleRepositoryImpl((_) async => [], client: client),
        loginScreenBuilder: () => const Scaffold(body: Text('Sign in')),
        onLogout: () async => logouts++,
      ),
    ));
    expect(reads, 0);
    expect(find.byTooltip('Sign out'), findsNothing);
    await tester.tap(find.byTooltip('Profile'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    firstResponse.complete(http.Response('{"detail":"Try later"}', 503));
    await tester.pumpAndSettle();
    expect(find.text('Try later'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    for (final text in [
      'Name',
      'Test Store',
      'Email',
      'store@example.com',
      'Phone',
      '+910000000001',
      'Role',
      'STR-MNGR',
      'Location',
      'TEST-STR01',
    ]) {
      expect(find.text(text), findsOneWidget);
    }
    expect(find.text('internal-test-id'), findsNothing);
    expect(reads, 2);
    await tester.tap(find.text('Logout'));
    await tester.pumpAndSettle();
    expect(logouts, 1);
    expect(find.text('Sign in'), findsOneWidget);
  });
}

class _NoCart implements CartQuantityStore {
  @override
  Future<Map<String, int>> loadQuantities() async => {};

  @override
  Future<void> saveQuantity(String upc, int quantity) async {}
}
