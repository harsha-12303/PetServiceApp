import 'package:flutter_test/flutter_test.dart';
import 'package:petcare_services/data/datasources/cart_remote_data_source.dart';
import 'package:petcare_services/data/mappers/cart_parser.dart';
import 'package:petcare_services/domain/entities/models.dart';

void main() {
  group('parseCart', () {
    test('nested lines with variant and product, string numbers', () {
      final cart = parseCart({
        'status': 'ok',
        'data': {
          'cart': {
            'cartId': 'CART-77',
            'grandTotal': '₹1,349.50',
            'deliveryCharge': '40',
            'gst': 9.5,
            'discount': '-50',
            'tax': 0,
            'items': [
              {
                'quantity': '2',
                'variant': {
                  'id': 'VAR-1',
                  'variantName': 'Chicken',
                  'sellingPrice': 'Rs. 650.00',
                  'mrp': '₹700',
                  'unitSize': '1.5',
                  'unitType': 'kg',
                  'images': [
                    {'url': 'https://cdn.test/kibble.png'},
                  ],
                  'product': {'productName': 'Adult Kibble', 'upc': '890001'},
                },
              },
            ],
          },
        },
      });

      final line = cart.items.single;
      expect(line.quantity, 2);
      expect(line.product.variantId, 'VAR-1');
      expect(line.product.upc, '890001');
      expect(line.lineId, const CartLineId.variant('VAR-1'));
      expect(line.product.name, 'Adult Kibble');
      expect(line.variantName, 'Chicken');
      expect(line.product.price, 700.0);
      expect(line.product.mrp, 700.0);
      expect(line.product.unitLabel, '1.5 kg');
      expect(line.product.mainImage, 'https://cdn.test/kibble.png');

      expect(cart.cartId, 'CART-77');
      expect(cart.grandTotal, 1349.5);
      expect(cart.payable, 1349.5);
      expect(
        [for (final c in cart.charges) (c.label, c.amount)],
        [('Delivery charge', 40.0), ('GST', 9.5)],
      );
    });

    test('UPC-only lines, under any UPC key, at any depth', () {
      final cart = parseCart({
        'records': [
          {
            'groups': [
              {
                'lines': [
                  {'upcCode': 'A-1', 'qty': 1, 'name': 'Treats'},
                  {
                    'count': 3,
                    'product': {'upc_code': 'B-2', 'title': 'Shampoo'},
                  },
                  {'upcNumber': 'C-3', 'cartQuantity': '4'},
                ],
              },
            ],
          },
        ],
      });
      expect([for (final item in cart.items) item.lineId], const [
        CartLineId.upc('A-1'),
        CartLineId.upc('B-2'),
        CartLineId.upc('C-3'),
      ]);
      expect([for (final item in cart.items) item.quantity], [1, 3, 4]);
      expect(cart.items[1].product.name, 'Shampoo');
      expect(cart.itemCount, 8);
    });

    test('variant id keys on the line itself beat the UPC', () {
      final cart = parseCart([
        {'varientId': 'V-9', 'upc': '123', 'quantity': 1},
        {'variant_id': 'V-8', 'quantity': 2},
      ]);
      expect([for (final item in cart.items) item.lineId], const [
        CartLineId.variant('V-9'),
        CartLineId.variant('V-8'),
      ]);
    });

    test('lines with quantity 0 (or none) are ignored', () {
      final cart = parseCart({
        'cartId': 'C1',
        'items': [
          {'upc': 'KEEP', 'quantity': 1},
          {'upc': 'ZERO', 'quantity': 0},
          {'upc': 'ZERO-TEXT', 'quantity': '0'},
          {'upc': 'NEGATIVE', 'quantity': -2},
          {'upc': 'MISSING'},
        ],
      });
      expect(cart.items.map((item) => item.product.upc), ['KEEP']);
      expect(cart.itemCount, 1);
    });

    test('duplicate lines count once', () {
      final cart = parseCart({
        'items': [
          {'upc': 'A', 'quantity': 2},
        ],
        'summary': {
          'items': [
            {'upc': 'A', 'quantity': 2},
          ],
        },
      });
      expect(cart.items, hasLength(1));
    });

    test('cartId comes from the top level, data, cart or records[0]', () {
      expect(parseCart({'cartCode': 'TOP', 'items': []}).cartId, 'TOP');
      expect(
          parseCart({
            'data': {'cartNumber': 'DATA'}
          }).cartId,
          'DATA');
      expect(
          parseCart({
            'records': [
              {'id': 'REC', 'items': []}
            ]
          }).cartId,
          'REC');
      // A specific key anywhere wins over a generic `id`.
      expect(
          parseCart({
            'id': 'response-id',
            'data': {'cartId': 'REAL'}
          }).cartId,
          'REAL');
    });

    test("a line's id and total are never taken for the cart's", () {
      final cart = parseCart({
        'records': [
          {'id': 'LINE-ID', 'upc': 'A', 'quantity': 2, 'total': 900},
        ],
      });
      expect(cart.items.single.product.upc, 'A');
      expect(cart.cartId, isNull);
      expect(cart.grandTotal, isNull);
    });

    test('two items priced at MRP: line totals, items and grand total', () {
      final cart = parseCart({
        'handlingFee': '10',
        'discount': 25,
        'items': [
          // MRP on the line wins over its variant's and selling prices.
          {
            'upc': 'A',
            'quantity': 2,
            'mrpPrice': '₹100',
            'unitPrice': 0,
            'variant': {'mrpPrice': 90},
          },
          // No MRP on the line: the variant's `mrp`, then the product's.
          {
            'upc': 'B',
            'quantity': 3,
            'sellingPrice': 0,
            'salePrice': 0,
            'variant': {'mrp': 50},
            'product': {'maximumRetailPrice': 60},
          },
        ],
      });
      final [a, b] = cart.items;
      expect(a.product.price, 100);
      expect(b.product.price, 50);
      expect(cart.subtotal, 2 * 100 + 3 * 50);
      // The API's discount is not shown or subtracted.
      expect(cart.charges.map((c) => c.label), ['Handling charge']);
      expect(cart.payable, 350 + 10);
    });

    test('the product MRP is the last fallback', () {
      final cart = parseCart({
        'items': [
          {
            'upc': 'C',
            'quantity': 1,
            'product': {'maximumRetailPrice': '₹60'},
          },
        ],
      });
      expect(cart.items.single.product.price, 60);
    });

    test('an empty or unexpected reply is an empty cart', () {
      for (final body in [null, '', 42, <String, Object?>{}, <Object?>[]]) {
        final cart = parseCart(body);
        expect(cart.items, isEmpty, reason: '$body');
        expect(cart.itemCount, 0);
      }
    });
  });

  test('parseLooseNumber strips currency and grouping', () {
    expect(parseLooseNumber('₹1,299'), 1299);
    expect(parseLooseNumber('Rs. 700.50'), 700.5);
    expect(parseLooseNumber('-50'), -50);
    expect(parseLooseNumber(12), 12);
    expect(parseLooseNumber('abc'), isNull);
    expect(parseLooseNumber(null), isNull);
  });

  group('parseCheckoutResult', () {
    test('order number, lookup keys in contract order, and the UPI QR', () {
      final result = parseCheckoutResult({
        'orderNo': 'POS-9',
        'data': {
          'id': 'row-1',
          'orderId': 'ord_1',
          'upiQr': {
            'imageUrl': 'https://rzp.test/qr.png',
            'amount': '1,485',
            'expiresInSeconds': 120,
            'expiresAt': '2000-01-01T00:00:00Z',
          },
          'order': {'_id': 'mongo-1', 'orderNumber': 'POS-9'},
        },
      });
      expect(result.orderNumber, 'POS-9');
      expect(result.lookupKeys, ['ord_1', 'row-1', 'mongo-1', 'POS-9']);
      final qr = result.upiQr!;
      expect(qr.imageUrl, 'https://rzp.test/qr.png');
      expect(qr.amount, 1485);
      // expiresInSeconds wins over expiresAt (the device clock may be off).
      expect(qr.totalSeconds, 120);
      expect(qr.deadline!.isAfter(DateTime.now()), isTrue);
    });

    test('no upiQr for a CASH order', () {
      final result = parseCheckoutResult({
        'order': {'orderNumber': 'POS-1', 'paymentMode': 'CASH'},
      });
      expect(result.orderNumber, 'POS-1');
      expect(result.upiQr, isNull);
    });
  });
}
