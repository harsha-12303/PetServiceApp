import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:petcare_services/core/utils/currency_format.dart';
import 'package:petcare_services/data/datasources/cart_remote_data_source.dart';
import 'package:petcare_services/data/repositories/cart_repository_impl.dart';
import 'package:petcare_services/domain/entities/store_checkout.dart';
import 'package:petcare_services/presentation/orders/viewmodels/cart_view_model.dart';
import 'package:petcare_services/presentation/orders/views/checkout_screen.dart';
import 'package:petcare_services/presentation/orders/views/upi_payment_screen.dart';

const _orderNumber = 'POS-FLN-STR01-000009';

/// Fake backend for the store checkout: cart, ONLINE checkout with a UPI QR,
/// order status lookups and cancel-payment.
class _Backend {
  _Backend(
      {this.statuses = const {}, this.cancelStatus = 200, this.withQr = true});

  /// Status code (or payment status string) to return per lookup key, in
  /// order of calls; the last entry repeats.
  final Map<String, List<Object>> statuses;
  final int cancelStatus;
  final bool withQr;

  bool checkedOut = false;
  final checkoutBodies = <Object?>[];
  final lookups = <String>[];
  final cancels = <String>[];
  int cartReads = 0;

  late final client = MockClient((request) async {
    final path = request.url.path;
    if (request.method == 'POST' && path == '/orders/api/storecart/checkout') {
      checkoutBodies.add(jsonDecode(request.body));
      checkedOut = true;
      return http.Response(
          jsonEncode({
            'orderNumber': _orderNumber,
            'orderId': 'ord_1',
            if (withQr)
              'upiQr': {
                'imageUrl': 'https://rzp.io/i/qr_NxY7abc123.png',
                'amount': 1485.0,
                'expiresAt': '2026-12-02T10:03:00Z',
                'expiresInSeconds': 180,
              },
            'itemCount': 3,
            'paymentMode': null,
          }),
          201);
    }
    if (request.method == 'POST' && path.endsWith('/cancel-payment')) {
      cancels.add(path);
      return cancelStatus == 200
          ? http.Response('', 200)
          : http.Response(
              jsonEncode({'detail': 'Payment already captured'}), cancelStatus);
    }
    if (request.method == 'GET' && path.startsWith('/orders/api/orders/')) {
      // GET /orders/api/orders/{key}
      final segments = request.url.pathSegments;
      expect(segments, hasLength(4));
      final key = segments.last;
      lookups.add(key);
      final script = statuses[key] ?? const [404];
      final calls = lookups.where((k) => k == key).length;
      final step = script[(calls - 1).clamp(0, script.length - 1)];
      if (step is int) return http.Response('{}', step);
      return http.Response(
          jsonEncode({'orderNumber': key, 'paymentStatus': step}), 200);
    }
    expect(request.method, 'GET');
    expect(path, '/orders/platform/v1/api/cart');
    expect(request.headers['authorization'], 'Bearer token');
    cartReads++;
    return http.Response(
        jsonEncode({
          'data': {
            'cartId': 'A8K2QZ7M4XPL',
            'items': [
              if (!checkedOut)
                {
                  'productName': 'Kibble',
                  'upc': '123',
                  'finalPrice': 1485,
                  'quantity': 1,
                },
            ],
          },
        }),
        200);
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _placeOnlineOrder(WidgetTester tester, _Backend backend) async {
  await tester.binding.setSurfaceSize(const Size(400, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final cart = CartViewModel(
      CartRepositoryImpl(CartRemoteDataSource(client: backend.client)));
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => CheckoutScreen(bearerToken: 'token', cart: cart),
          )),
          child: const Text('open checkout'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open checkout'));
  await tester.pumpAndSettle();

  expect(find.text('CASH'), findsOneWidget);
  expect(find.text('ONLINE'), findsOneWidget);
  await tester.ensureVisible(find.text('ONLINE'));
  await tester.tap(find.text('ONLINE'));
  await tester.pump();
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.first, 'Kiran S');
  await tester.enterText(fields.last, '9845012345');
  await tester.tap(find.text('Place order'));
  await _settle(tester);
}

void main() {
  test('formatInr uses Indian digit grouping', () {
    expect(formatInr(270), '₹270');
    expect(formatInr(1485), '₹1,485');
    expect(formatInr(123456), '₹1,23,456');
    expect(formatInr(12345678.5), '₹1,23,45,678.50');
  });

  testWidgets('ONLINE checkout shows the QR and closes itself once paid',
      (tester) async {
    final backend = _Backend(statuses: {
      'ord_1': [500, 'PENDING', 'PAID'],
    });
    await _placeOnlineOrder(tester, backend);
    expect(find.text('Mark as paid'), findsNothing);

    expect(backend.checkoutBodies.single, {
      'cartId': 'A8K2QZ7M4XPL',
      'name': 'Kiran S',
      'mobileNumber': '9845012345',
      'paymentMode': 'ONLINE',
    });
    expect(find.text('Scan to pay'), findsOneWidget);
    expect(find.textContaining('Order $_orderNumber'), findsOneWidget);
    expect(find.text('₹1,485'), findsOneWidget);
    expect(find.textContaining('Expires in'), findsOneWidget);
    expect(find.textContaining('Waiting for payment'), findsOneWidget);

    // No lookups before the first 2.5 s tick; then one per tick, trying
    // the order keys in the reply's order (orderId first).
    expect(backend.lookups, isEmpty);
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pump();
    expect(backend.lookups, ['ord_1']); // 500 → keep the key, retry.
    expect(find.textContaining("Couldn't check the payment status"),
        findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pump();
    expect(backend.lookups, hasLength(2)); // PENDING.
    expect(find.textContaining('Waiting for payment'), findsOneWidget);
    await tester.tap(find.byTooltip('Cancel payment'));
    await tester.pump();
    expect(find.text('Cancel this payment?'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pump();
    expect(backend.lookups, ['ord_1', 'ord_1', 'ord_1']);

    expect(find.text('Payment received'), findsOneWidget);
    expect(find.text('Paid ₹1,485'), findsOneWidget);
    expect(find.byTooltip('Cancel payment'), findsNothing);
    expect(find.text('Cancel this payment?'), findsNothing);
    expect(backend.cancels, isEmpty);

    // "Payment received" stays up for about 1.6 s.
    await tester.pump(const Duration(milliseconds: 1000));
    expect(find.text('Payment received'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.text('Order placed'), findsOneWidget);
    // The server emptied the cart; it was read again after checkout.
    expect(backend.cartReads, greaterThanOrEqualTo(2));
    expect(find.text('Order no. $_orderNumber', findRichText: true),
        findsOneWidget);
    expect(find.text('₹1,485 for Kiran S, paid online (UPI).'), findsOneWidget);

    // No more polling once paid.
    final count = backend.lookups.length;
    await tester.pump(const Duration(seconds: 20));
    expect(backend.lookups, hasLength(count));
    await tester.tap(find.text('Print receipt'));
    await tester.pumpAndSettle();
    expect(find.text('Kibble'), findsOneWidget);
    expect(
        find.text('Mode of payment: UPI', findRichText: true), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('open checkout'), findsOneWidget);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('ONLINE checkout without a QR goes to Order placed',
      (tester) async {
    final backend = _Backend(withQr: false);
    await _placeOnlineOrder(tester, backend);
    await tester.pumpAndSettle();
    expect(find.text('Scan to pay'), findsNothing);
    expect(find.text('Order placed'), findsOneWidget);
    expect(backend.lookups, isEmpty);
  });

  testWidgets('Stops polling when every lookup key is rejected',
      (tester) async {
    final backend = _Backend(statuses: {
      'ord_1': [422],
      _orderNumber: [404],
    });
    await _placeOnlineOrder(tester, backend);
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pump();
    expect(backend.lookups, ['ord_1', _orderNumber]);
    expect(find.textContaining("Payment can't be checked automatically"),
        findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
    expect(backend.lookups, hasLength(2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Cancel payment confirms, posts and leaves checkout',
      (tester) async {
    final backend = _Backend(statuses: {
      'ord_1': ['PENDING'],
    });
    await _placeOnlineOrder(tester, backend);

    final cancel = find.byTooltip('Cancel payment');
    final expiry = find.textContaining('Expires in');
    expect(find.text('Cancel payment'), findsNothing);
    expect(tester.getRect(cancel).bottom,
        lessThanOrEqualTo(tester.getRect(expiry).top));
    await tester.tap(cancel);
    await tester.pump();
    final prompt = find.text('Cancel this payment?');
    expect(
        tester
            .getRect(find.byType(UpiQrImage))
            .contains(tester.getCenter(prompt)),
        isTrue);
    expect(backend.cancels, isEmpty);
    await tester.tap(find.text('No'));
    await tester.pump();
    expect(prompt, findsNothing);
    expect(backend.cancels, isEmpty);
    await tester.tap(cancel);
    await tester.pump();
    await tester.tap(find.text('Yes, cancel'));
    await _settle(tester);
    expect(
        backend.cancels, ['/orders/api/orders/$_orderNumber/cancel-payment']);
    expect(find.text('Payment cancelled'), findsWidgets);
    expect(find.text('The UPI payment for order $_orderNumber was cancelled.'),
        findsOneWidget);

    final lookups = backend.lookups.length;
    await tester.pump(const Duration(seconds: 20));
    expect(backend.lookups, hasLength(lookups));

    final readsBeforeClose = backend.cartReads;
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(CheckoutScreen), findsNothing);
    expect(find.text('open checkout'), findsOneWidget);
    expect(backend.cartReads, greaterThan(readsBeforeClose));
  });

  testWidgets('A failed cancel shows the server error and keeps the QR',
      (tester) async {
    final backend = _Backend(cancelStatus: 409);
    await _placeOnlineOrder(tester, backend);
    await tester.tap(find.byTooltip('Cancel payment'));
    await tester.pump();
    await tester.tap(find.text('Yes, cancel'));
    await _settle(tester);
    expect(find.text('Payment already captured'), findsOneWidget);
    expect(find.text('Cancel this payment?'), findsOneWidget);
    expect(find.text('Scan to pay'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test(
      'payment status is read from paymentStatus, payment_status or '
      'payment.status of GET /orders/api/orders/{key}', () async {
    const paid = <String>[
      '{"paymentStatus":"PAID"}',
      '{"data":{"paymentStatus":"Success"}}',
      '{"status":200,"data":{"payment_status":"paid"}}',
      '{"order":{"paymentStatus":"captured"}}',
      '{"payment":{"status":"COMPLETED"}}',
    ];
    const notPaid = <String>[
      '{"paymentStatus":"PENDING"}',
      // An order's own status is not its payment status.
      '{"status":"COMPLETED"}',
      '"PAID"',
    ];
    for (final (body, expected) in [
      for (final body in paid) (body, true),
      for (final body in notPaid) (body, false),
    ]) {
      final source = CartRemoteDataSource(client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/orders/api/orders/$_orderNumber');
        expect(request.headers['authorization'], 'Bearer token');
        expect(request.headers['accept'], 'application/json');
        return http.Response(body, 200);
      }));
      final status = await source.fetchPaymentStatus('token', _orderNumber);
      expect(isPaidPaymentStatus(status), expected, reason: body);
    }
  });
}
