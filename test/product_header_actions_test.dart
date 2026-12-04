import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:petcare_services/data/datasources/catalog_remote_data_source.dart';
import 'package:petcare_services/data/repositories/admin_module_repository_impl.dart';
import 'package:petcare_services/data/repositories/catalog_repository_impl.dart';
import 'package:petcare_services/domain/entities/models.dart';
import 'package:petcare_services/domain/repositories/admin_module_repository.dart';
import 'package:petcare_services/domain/repositories/cart_quantity_store.dart';
import 'package:petcare_services/presentation/home/views/admin_module_screen.dart';

class _NoCartQuantities implements CartQuantityStore {
  @override
  Future<Map<String, int>> loadQuantities() async => const {};

  @override
  Future<void> saveQuantity(String upc, int quantity) async {}
}

Future<void> _pumpProducts(WidgetTester tester,
    {required List<SearchFilterField> searchFields}) async {
  const item = MenuItem(
      code: 'products',
      name: 'Products',
      dataTableBlueprintUrl: '/strproductdatatable');
  final client = MockClient((request) async {
    final Object payload = switch (request.url.path) {
      '/strproductdatatable' => {
          'dataGrid': [
            {'field': 'productName', 'displayName': 'Product Name'},
            {'field': 'upc', 'displayName': 'UPC', 'display': false},
          ],
          'dataApi': '/inventory/api/variants/mylocation',
          'actions': [
            {
              'action': 'Cart',
              'displayName': 'Cart',
              'dataApi': '/orders/platform/{version}/api/cart'
            },
          ],
          'rowLevelactions': [
            {
              'action': 'addToCart',
              'displayName': 'Add +',
              'createApi': '/orders/platform/{version}/api/cart'
            },
          ],
          'mappings': {'recordId': 'upc'},
        },
      '/inventory/api/variants/mylocation' => {
          'records': [
            {'productName': 'Kibble', 'upc': '2000000000243'},
          ],
        },
      '/orders/platform/v1/api/cart' => {'records': const []},
      _ => throw StateError('Unexpected request: ${request.url}'),
    };
    return http.Response(jsonEncode(payload), 200);
  });
  final repository = AdminModuleRepositoryImpl((_) async => [], client: client);
  addTearDown(tester.view.reset);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 900);
  await tester.pumpWidget(MaterialApp(
    home: AdminModuleScreen(
      item: item,
      load: () => repository.load('token', item),
      loadFiltered: (_) => repository.load('token', item),
      loadSearchFields: () async => searchFields,
      bearerToken: 'token',
      cartCatalogFor:
          CatalogRepositoryImpl(CatalogRemoteDataSource(client: client))
              .forModule,
      cartQuantityStore: _NoCartQuantities(),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('product header shows search, barcode scanner, then cart icon',
      (tester) async {
    await _pumpProducts(tester, searchFields: const [
      SearchFilterField(field: 'q', label: 'Search'),
      SearchFilterField(
          field: 'upc', label: 'UPC', placeholder: 'Search by UPC'),
    ]);

    final search = find.byTooltip('Search');
    final scanner = find.byKey(const ValueKey('header-barcode-scanner'));
    final cart = find.byKey(const ValueKey('header-cart'));
    expect(search, findsOneWidget);
    expect(scanner, findsOneWidget);
    expect(cart, findsOneWidget);
    expect(tester.getCenter(search).dx, lessThan(tester.getCenter(scanner).dx));
    expect(tester.getCenter(scanner).dx, lessThan(tester.getCenter(cart).dx));

    // Cart is icon-only: no "Cart" text label in the header.
    expect(find.text('Cart'), findsNothing);
    expect(find.byTooltip('Cart'), findsOneWidget);
  });

  testWidgets('no barcode scanner when the search has no UPC filter',
      (tester) async {
    await _pumpProducts(tester, searchFields: const [
      SearchFilterField(field: 'q', label: 'Search'),
    ]);
    expect(find.byKey(const ValueKey('header-barcode-scanner')), findsNothing);
    expect(find.byKey(const ValueKey('header-cart')), findsOneWidget);
  });
}
