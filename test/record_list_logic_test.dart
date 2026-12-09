import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:petcare_services/core/theme/app_tokens.dart';
import 'package:petcare_services/domain/repositories/admin_module_repository.dart';
import 'package:petcare_services/presentation/records/record_list_logic.dart';

const col = AdminModuleColumn.new;

void main() {
  group('formatValue', () {
    test('numbers, booleans, lists, objects and empties', () {
      expect(formatValue(1234567.891), '12,34,567.89');
      expect(formatValue(12), '12');
      expect(formatValue(true), 'Yes');
      expect(formatValue(false), 'No');
      expect(formatValue(['a', 1, null, '']), 'a, 1');
      expect(formatValue({'id': 3, 'name': 'Dogs'}), 'Dogs');
      expect(formatValue({'label': 'Cats'}), 'Cats');
      expect(formatValue({'a': 1}), '{"a":1}');
      expect(formatValue(null), '—');
      expect(formatValue('  '), '—');
      expect(formatValue('2026-12-04'), '4 Dec 2026');
    });
  });

  test('formatCurrencyINR uses Indian grouping and ≤ 2 decimals', () {
    expect(formatCurrencyINR(129999.5), '₹1,29,999.5');
    expect(formatCurrencyINR(1299), '₹1,299');
    expect(formatCurrencyINR(10.456), '₹10.46');
  });

  test('parseAmount strips currency text', () {
    expect(parseAmount('₹1,299'), 1299);
    expect(parseAmount('-5.5'), -5.5);
    expect(parseAmount(42), 42);
    expect(parseAmount(null), isNull);
  });

  group('cardTitleOf', () {
    test('joins title parts, nested names, without duplicates', () {
      final record = {
        'brandName': 'Pedigree',
        'productName': 'Pedigree',
        'flavour': {'name': 'Chicken'},
        'lifeStage': 'Adult',
        'petType': ['Dog'],
        'category': {'displayName': 'Food'},
      };
      expect(cardTitleOf(record, const []), 'Pedigree Chicken Adult Dog Food');
    });

    test('falls back to the first non-image column', () {
      final columns = [
        col('photo', 'Photo', isImage: true),
        col('title', 'Title'),
      ];
      final record = {'photo': 'https://x/a.png', 'title': 'Groom'};
      expect(cardTitleOf(record, columns), 'Groom');
      expect(titleColumnOf(record, columns)?.field, 'title');
    });
  });

  group('cardOfferOf', () {
    test('reads the default variant and computes the discount', () {
      final offer = cardOfferOf({
        'variants': [
          {
            'unitSize': '1',
            'unitType': 'kg',
            'mrpPrice': 500,
            'finalPrice': 400
          },
          {
            'isDefault': true,
            'unitSize': '3 kg',
            'unitType': 'kg',
            'mrpPrice': '₹1,000',
            'finalPrice': 750,
          },
        ],
      });
      expect(offer.size, '3 kg');
      expect(offer.mrp, 1000);
      expect(offer.price, 750);
      expect(offer.main, 1000);
      expect(offer.secondary, 750);
      expect(offer.discount, 25);
    });

    test('first priced variant, MRP from the product, sent discount wins', () {
      final offer = cardOfferOf({
        'mrp': 200,
        'discountPercent': 12,
        'variants': [
          {'size': '500'},
          {'size': '500', 'unit': 'g', 'price': 180},
        ],
      });
      expect(offer.size, '500 g');
      expect(offer.mrp, 200);
      expect(offer.discount, 12);
    });

    test('without an MRP the selling price is the main amount', () {
      final offer = cardOfferOf({'sellingPrice': 99});
      expect(offer.main, 99);
      expect(offer.secondary, isNull);
      expect(offer.discount, isNull);
    });
  });

  group('pictureOf', () {
    test('column URL, then default variant, then record image keys', () {
      final columns = [col('name', 'Name'), col('thumb', 'Thumbnail')];
      expect(pictureOf({'thumb': 'https://cdn/x?id=1'}, columns),
          'https://cdn/x?id=1');
      expect(
        pictureOf({
          'variants': [
            {
              'images': ['https://cdn/a.jpg']
            },
            {'isDefault': true, 'imageUrl': 'https://cdn/b.webp'},
          ],
        }, columns),
        'https://cdn/b.webp',
      );
      expect(
        pictureOf({
          'images': [
            {'src': 'https://cdn/c.png'}
          ],
          'mainImage': {'url': 'https://cdn/main.png'},
        }, columns),
        'https://cdn/main.png',
      );
      expect(pictureOf({'name': 'x'}, columns), isNull);
    });

    test('pictureColumnOf finds the column holding image URLs', () {
      final columns = [col('name', 'Name'), col('logo', 'Logo')];
      expect(
        pictureColumnOf(columns, [
          {'name': 'A', 'logo': 'https://x/l.svg'},
        ])?.field,
        'logo',
      );
      expect(
          pictureColumnOf(columns, [
            {'name': 'A'}
          ]),
          isNull);
    });
  });

  test('columnKindOf reads the field and display name', () {
    expect(columnKindOf(col('sku', 'SKU')), ColumnKind.code);
    expect(columnKindOf(col('product_id', 'Product')), ColumnKind.code);
    expect(columnKindOf(col('x', 'Order ID')), ColumnKind.code);
    expect(columnKindOf(col('productId', 'Product')), ColumnKind.text);
    expect(columnKindOf(col('petType', 'Pet')), ColumnKind.tag);
    expect(columnKindOf(col('state', 'Status')), ColumnKind.tag);
    expect(columnKindOf(col('img', 'Img', isImage: true)), ColumnKind.image);
    expect(columnKindOf(col('name', 'Name')), ColumnKind.text);
    expect(
      primaryColumnOf(
              [col('sku', 'SKU'), col('petType', 'Pet'), col('name', 'Name')],
              null)
          ?.field,
      'name',
    );
  });

  test('tagColorOf is stable and case-insensitive', () {
    expect(tagColorOf('Dog'), tagColorOf('dog'));
    expect(tagColorOf('Dog'), tagColorOf('DOG'));
    expect(tagPalette, contains(tagColorOf('Cat')));
    // hash("dog") = ((100*31+111)*31+103) = 99644 → 99644 % 8 = 4 (cyan)
    expect(tagColorOf('dog'), tagPalette[99644 % 8]);
  });

  group('actions', () {
    test('icons from Font Awesome names; unknown → none', () {
      expect(actionIcon({'iconName': 'fa fa-pencil-alt'}), Icons.edit_outlined);
      expect(actionIcon({'iconToolTip': 'fa-trash'}),
          Icons.delete_outline_rounded);
      expect(actionIcon({'displayName': 'fa-cart-plus'}),
          Icons.add_shopping_cart_rounded);
      expect(actionIcon({'iconName': 'fa-rocket'}), isNull);
      expect(actionIcon({'action': 'edit'}), isNull);
    });

    test('label skips fa- names', () {
      expect(actionLabel({'displayName': 'fa-edit', 'iconToolTip': 'Edit'}),
          'Edit');
      expect(actionLabel({'displayName': 'fa-edit', 'action': 'edit'}), 'Edit');
    });

    test('colours by name and label', () {
      expect(actionColor({'action': 'delete'}), Tone.red);
      expect(actionColor({'action': 'x', 'displayName': 'Reject'}), Tone.red);
      expect(actionColor({'action': 'receive'}), Tone.green);
      expect(actionColor({'action': 'dispatch'}), Brand.c600);
      expect(actionColor({'action': 'edit'}), isNull);
    });

    test('status-based enabling', () {
      const dispatch = {'action': 'dispatch'};
      const cancel = {'action': 'cancel'};
      const receive = {'action': 'receive'};
      const edit = {'action': 'edit'};
      for (final status in ['DRAFT', 'READY_TO_DISPATCH']) {
        final record = {'transferStatus': status};
        expect(isActionEnabled(dispatch, record), isTrue);
        expect(isActionEnabled(cancel, record), isTrue);
        expect(isActionEnabled(receive, record), isFalse);
      }
      final dispatched = {'status': 'DISPATCHED'};
      expect(isActionEnabled(dispatch, dispatched), isFalse);
      expect(isActionEnabled(cancel, dispatched), isFalse);
      expect(isActionEnabled(receive, dispatched), isTrue);
      expect(isActionEnabled(edit, dispatched), isTrue);
      expect(isActionEnabled(dispatch, const {}), isTrue);
    });
  });

  test('hasNextPage: hasNext, last, totalPages, totals, then a full page', () {
    expect(
        hasNextPage(body: {'hasNext': false}, page: 0, received: 24), isFalse);
    expect(hasNextPage(body: {'last': false}, page: 0, received: 3), isTrue);
    expect(
        hasNextPage(body: {'totalPages': 2}, page: 1, received: 24), isFalse);
    expect(hasNextPage(body: {'totalElements': 30}, page: 0, received: 24),
        isTrue);
    expect(
        hasNextPage(
            body: const [],
            headers: {'X-Total-Count': '24'},
            page: 0,
            received: 24),
        isFalse);
    expect(hasNextPage(body: const [], page: 0, received: 24), isTrue);
    expect(hasNextPage(body: const [], page: 0, received: 23), isFalse);
  });
}
