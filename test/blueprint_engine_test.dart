import 'package:flutter_test/flutter_test.dart';
import 'package:petcare_services/domain/entities/models.dart';
import 'package:petcare_services/domain/repositories/admin_module_repository.dart';

void main() {
  group('evaluateVisibility', () {
    const values = {'type': 'Food', 'pet': 'Dog', 'empty': ''};

    test('empty criteria shows the field', () {
      expect(evaluateVisibility(null, values), isTrue);
      expect(evaluateVisibility('  ', values), isTrue);
    });

    test('== and !=, single or double quotes', () {
      expect(evaluateVisibility("field.type == 'Food'", values), isTrue);
      expect(evaluateVisibility('field.type == "Toys"', values), isFalse);
      expect(evaluateVisibility("field.type != 'Toys'", values), isTrue);
      expect(evaluateVisibility("field.type != 'Food'", values), isFalse);
    });

    test('&& joins clauses, || splits alternatives', () {
      expect(
          evaluateVisibility(
              "field.type == 'Food' && field.pet == 'Dog'", values),
          isTrue);
      expect(
          evaluateVisibility(
              "field.type == 'Food' && field.pet == 'Cat'", values),
          isFalse);
      expect(
          evaluateVisibility(
              "field.pet == 'Cat' || field.type == 'Food'", values),
          isTrue);
      expect(
          evaluateVisibility(
              "field.pet == 'Cat' || field.type == 'Toys' && field.pet == 'Dog'",
              values),
          isFalse);
    });

    test('a missing value counts as empty', () {
      expect(evaluateVisibility("field.unknown == ''", values), isTrue);
      expect(evaluateVisibility("field.unknown != 'x'", values), isTrue);
    });

    test('an unreadable expression hides the field', () {
      for (final bad in [
        'type == Food',
        "field.type === 'Food'",
        "field.type == 'Food' && garbage",
        'true',
      ]) {
        expect(evaluateVisibility(bad, values), isFalse, reason: bad);
      }
    });
  });

  group('blueprintPathCandidates', () {
    test('{service}/blueprint/{version}/{name}: /api first, then fallback', () {
      expect(
          blueprintPathCandidates('products/blueprint/{version}/brandsForm'), [
        '/api/products/blueprint/v1/brandsForm',
        '/products/api/blueprint/brandsForm'
      ]);
      expect(blueprintPathCandidates('/orders/blueprint/v1/cartTable'), [
        '/api/orders/blueprint/v1/cartTable',
        '/orders/api/blueprint/cartTable'
      ]);
    });

    test('any other path is used as it is', () {
      for (final path in [
        '/products/api/blueprint/productsDataTable',
        '/storeDashboard',
        'inventory/api/variants/mylocation',
      ]) {
        expect(blueprintPathCandidates(path), [path]);
      }
    });
  });

  test('blueprintLinkOf accepts every casing the backend uses', () {
    for (final key in blueprintLinkKeys) {
      expect(blueprintLinkOf({key: ' /form '}), '/form', reason: key);
    }
    expect(blueprintLinkOf({'blueprintApi': 'string'}), isNull);
    expect(blueprintLinkOf({'dataApi': '/x'}), isNull);
    expect(blueprintLinkOf(null), isNull);
    expect(
        AdminRowAction({'action': 'edit', 'bluePrintUrl': '/f'}).blueprintApi,
        '/f');
  });

  group('action label', () {
    test('first of displayName / iconToolTip that is not an icon name', () {
      expect(
          AdminRowAction({
            'action': 'edit',
            'displayName': 'fa-pencil',
            'iconToolTip': 'Edit brand',
          }).label,
          'Edit brand');
      expect(
          AdminRowAction({'action': 'delete', 'displayName': 'fas fa-trash'})
              .label,
          'Delete');
      expect(
          AdminRowAction({'action': 'view', 'displayName': 'View bill'}).label,
          'View bill');
    });

    test('icon names are recognised', () {
      for (final icon in ['fa-pencil', 'fas fa-trash', 'far-eye', 'mdi-cart']) {
        expect(isIconName(icon), isTrue, reason: icon);
      }
      for (final text in ['Edit', 'Fast delivery', 'Facebook']) {
        expect(isIconName(text), isFalse, reason: text);
      }
    });
  });

  group('record id path filling', () {
    const config = AdminModuleConfiguration(
      item: MenuItem(code: 'orders', name: 'Orders'),
      blueprint: {
        'mappings': {'recordId': 'orderNo'},
      },
      actions: [],
    );
    const record = {'id': 'row-1', 'orderNo': 'POS 42'};

    test('placeholders other than {version} take the encoded id', () {
      expect(config.recordEndpoint('/orders/{version}/{recordId}', record),
          '/orders/{version}/POS%2042');
      expect(config.recordEndpoint('/orders/{id}', record), '/orders/row-1');
    });

    test('without a placeholder, /<id> is appended when asked', () {
      expect(
          config.recordEndpoint('/orders/api/orders', record, appendId: true),
          '/orders/api/orders/POS%2042');
      expect(
          config.recordEndpoint('/orders/api/orders/?x=1', record,
              appendId: true),
          '/orders/api/orders/POS%2042?x=1');
      // Unchanged when not asked (e.g. a POST that names the record in its
      // body).
      expect(config.recordEndpoint('/orders/api/orders', record),
          '/orders/api/orders');
    });

    test('dashboardRecordPath', () {
      expect(dashboardRecordPath('/x/{Id}', 'a/b'), '/x/a%2Fb');
      expect(dashboardRecordPath('/x/{version}/y', '7'), '/x/{version}/y/7');
    });
  });

  test('recordTitle: the first text field whose key ends in "name"', () {
    expect(
        recordTitle({'id': 1, 'productName': 'Kibble', 'name': 'x'}), 'Kibble');
    expect(recordTitle({'customerName': ' ', 'brandName': 'Acme'}), 'Acme');
    expect(recordTitle({'id': 1}), isNull);
  });

  test('a token past its expiry counts as expired', () {
    final past = AuthTokens(
      bearerToken: 't',
      refreshToken: 'r',
      expiresIn: '3600',
      expiresAt: DateTime.now().subtract(const Duration(seconds: 1)),
    );
    final future = AuthTokens(
      bearerToken: 't',
      refreshToken: 'r',
      expiresIn: '3600',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
    );
    const unknown =
        AuthTokens(bearerToken: 't', refreshToken: 'r', expiresIn: '');
    expect(past.isExpired, isTrue);
    expect(future.isExpired, isFalse);
    expect(unknown.isExpired, isFalse);
  });
}
