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
import 'package:petcare_services/presentation/records/record_list_screen.dart';
import 'package:petcare_services/presentation/orders/viewmodels/cart_view_model.dart';

import 'support/fake_cart_repository.dart';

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
    home: RecordListScreen(
      item: item,
      load: () => repository.load('token', item),
      loadFiltered: (_) => repository.load('token', item),
      loadSearchFields: () async => searchFields,
      bearerToken: 'token',
      cartCatalogFor:
          CatalogRepositoryImpl(CatalogRemoteDataSource(client: client))
              .forModule,
      cart: CartViewModel(FakeCartRepository()),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('products: inline search, barcode scanner and cart button',
      (tester) async {
    await _pumpProducts(tester, searchFields: const [
      SearchFilterField(field: 'q', label: 'Search'),
      SearchFilterField(
          field: 'upc', label: 'UPC', placeholder: 'Search by UPC'),
    ]);

    // Search sits in the list panel, not the app bar.
    final search = find.byKey(const ValueKey('search-q'));
    final scanner = find.byKey(const ValueKey('header-barcode-scanner'));
    final cart = find.byKey(const ValueKey('header-cart'));
    expect(search, findsOneWidget);
    expect(find.descendant(of: find.byType(AppBar), matching: search),
        findsNothing);
    expect(scanner, findsOneWidget);
    expect(cart, findsOneWidget);

    // Wide: the cart is a header button with its label and unit badge.
    expect(find.descendant(of: cart, matching: find.text('Cart')),
        findsOneWidget);
    expect(find.descendant(of: cart, matching: find.byType(Badge)),
        findsOneWidget);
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
