import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:petcare_services/data/datasources/cart_remote_data_source.dart';
import 'package:petcare_services/data/repositories/cart_repository_impl.dart';
import 'package:petcare_services/presentation/orders/viewmodels/cart_view_model.dart';
import 'package:petcare_services/presentation/orders/views/cart_screen.dart';

void main() {
  testWidgets('cart with two items: each shows its MRP and the totals add up',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cart = CartViewModel(CartRepositoryImpl(CartRemoteDataSource(
      client: MockClient((request) async => http.Response(
          jsonEncode({
            'data': {
              'cartId': 'CART-1',
              'deliveryCharge': 40,
              // Not shown or subtracted: there is no lower selling price.
              'discount': 100,
              'items': [
                {
                  'productName': 'Kibble',
                  'upc': 'A',
                  'quantity': 2,
                  'mrpPrice': 1299,
                  'sellingPrice': 999,
                },
                {
                  'upc': 'B',
                  'quantity': 1,
                  'unitPrice': 0,
                  'variant': {'mrp': 450},
                  'product': {
                    'productName': 'Chew toy',
                    'maximumRetailPrice': 500
                  },
                },
              ],
            },
          }),
          200)),
    )));
    await tester.pumpWidget(MaterialApp(
      home: CartScreen(bearerToken: 'token', cart: cart),
    ));
    await tester.pumpAndSettle();

    // Each line shows its MRP: the line's own, else its variant's.
    expect(find.text('₹1,299'), findsOneWidget);
    expect(find.text('₹450'), findsOneWidget);
    expect(find.text('₹999'), findsNothing);
    expect(find.text('₹0'), findsNothing);
    // Items total = 2 × 1299 + 1 × 450.
    expect(find.text('₹3,048'), findsOneWidget);
    expect(find.text('₹40'), findsOneWidget);
    expect(find.text('Discount'), findsNothing);
    // Grand total (bill details and the checkout bar) = 3048 + 40.
    expect(find.text('₹3,088'), findsNWidgets(2));
  });
}
