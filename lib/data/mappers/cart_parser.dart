import '../../domain/entities/models.dart';
import 'product_record_mapper.dart' show upcKeys, variantIdKeys;

// The cart response has no fixed shape: walk the whole tree and treat every
// object with a variant id or UPC and a quantity above 0 as a cart line.

const _maxDepth = 6;
const _qtyKeys = ['quantity', 'qty', 'cartQuantity', 'count'];
const _upcKeys = [...upcKeys, 'upcNumber'];
const _nameKeys = ['productName', 'name', 'title', 'displayName'];
const _variantNameKeys = ['variantName', 'variantTitle', 'skuName', 'itemName'];
const _sizeKeys = ['unitSize', 'size', 'packSize', 'weight'];
const _unitKeys = ['unitType', 'unit'];
const _priceKeys = [
  'finalPrice',
  'unitPrice',
  'sellingPrice',
  'salePrice',
  'price',
];
const _mrpKeys = ['mrp', 'mrpPrice', 'maximumRetailPrice'];
const _cartIdKeys = ['cartId', 'cartCode', 'cartNumber', 'id'];
const _totalKeys = ['grandTotal', 'totalAmount', 'total', 'payableAmount'];
const _chargeKeys = [
  ('Delivery charge', ['deliveryCharge', 'deliveryFee']),
  ('Handling charge', ['handlingCharge', 'handlingFee']),
  ('Tax', ['tax']),
  ('GST', ['gst']),
];
final _imageKey = RegExp('image|img|photo|picture|thumb', caseSensitive: false);

/// Parses a `GET {CART_API}` reply of any shape.
CartSnapshot parseCart(Object? body) {
  final items = <CartItem>[];
  final seen = <CartLineId>{};
  void walk(Object? node, int depth) {
    if (depth > _maxDepth) return;
    if (node is List) {
      for (final item in node) {
        walk(item, depth + 1);
      }
    } else if (node is Map) {
      final line = _lineFrom(node);
      if (line != null) {
        if (seen.add(line.lineId!)) items.add(line);
        return;
      }
      for (final value in node.values) {
        walk(value, depth + 1);
      }
    }
  }

  walk(body, 0);

  final scopes = _summaryScopes(body);
  final charges = <CartCharge>[
    for (final (label, keys) in _chargeKeys)
      if (parseLooseNumber(_firstIn(scopes, keys)) case final amount?
          when amount != 0)
        CartCharge(label, amount),
    if (parseLooseNumber(_firstIn(scopes, const ['discount']))
        case final discount? when discount != 0)
      CartCharge('Discount', discount.abs(), isDiscount: true),
  ];
  return CartSnapshot(
    items: items,
    cartId: _text(_firstIn(scopes, _cartIdKeys)),
    grandTotal: parseLooseNumber(_firstIn(scopes, _totalKeys)),
    charges: charges,
  );
}

/// Where cart-level fields live: the top level, then `data`, `cart` and
/// `records[0]` (each also looked into for a nested `cart`). A cart line is
/// never a summary, so a line's own `id` or `total` is not mistaken for the
/// cart's.
List<Map> _summaryScopes(Object? body) {
  if (body is! Map || _lineFrom(body) != null) return const [];
  final scopes = <Map>[body];
  for (final candidate in [
    body['data'],
    body['cart'],
    _firstOf(body['records'])
  ]) {
    if (candidate is! Map || _lineFrom(candidate) != null) continue;
    scopes.add(candidate);
    if (candidate['cart'] case final Map cart when _lineFrom(cart) == null) {
      scopes.add(cart);
    }
  }
  return scopes;
}

Object? _firstOf(Object? value) =>
    value is List && value.isNotEmpty ? value.first : null;

/// The first key, in order, that any scope has: a specific key such as
/// `cartId` anywhere wins over a generic one such as `id`.
Object? _firstIn(List<Map> scopes, List<String> keys) {
  for (final key in keys) {
    for (final scope in scopes) {
      final value = _first(scope, [key]);
      if (value != null && value is! Map && value is! List) return value;
    }
  }
  return null;
}

CartItem? _lineFrom(Map obj) {
  final variant = obj['variant'] is Map ? obj['variant'] as Map : null;
  final product = obj['product'] is Map
      ? obj['product'] as Map
      : (variant?['product'] is Map ? variant!['product'] as Map : null);
  final variantId = _id(obj, variantIdKeys) ??
      (variant == null ? null : _id(variant, const ['id', ...variantIdKeys]));
  final upc = _id(obj, _upcKeys) ??
      (variant == null ? null : _id(variant, _upcKeys)) ??
      (product == null ? null : _id(product, _upcKeys));
  if (variantId == null && upc == null) return null;
  final quantity = parseLooseNumber(_first(obj, _qtyKeys))?.toInt() ?? 0;
  if (quantity <= 0) return null;

  final sources = <Map>[
    obj,
    if (variant != null) variant,
    if (product != null) product
  ];
  Object? lookup(List<String> keys) {
    for (final source in sources) {
      final value = _first(source, keys);
      if (value != null) return value;
    }
    return null;
  }

  final image = _imageIn(sources);
  return CartItem(
    product: Product(
      name: _text(lookup(_nameKeys)) ??
          _text(lookup(_variantNameKeys)) ??
          upc ??
          '',
      upc: upc,
      variantId: variantId,
      unitSize: _text(lookup(_sizeKeys)),
      unitType: _text(lookup(_unitKeys)),
      price: parseLooseNumber(lookup(_priceKeys)),
      mrp: parseLooseNumber(lookup(_mrpKeys)),
      mainImage: image,
      imageUrls: [if (image != null) image],
    ),
    quantity: quantity,
    variantName: _text(lookup(_variantNameKeys)),
  );
}

String? _id(Map map, List<String> keys) {
  for (final key in keys) {
    final value = map[key];
    if (value is Map || value is List) continue;
    final text = _text(value);
    if (text != null) return text;
  }
  return null;
}

/// First URL under an image-like key, preferring keys containing "main".
String? _imageIn(List<Map> sources) {
  for (final preferMain in [true, false]) {
    for (final source in sources) {
      for (final entry in source.entries) {
        final key = '${entry.key}';
        if (!_imageKey.hasMatch(key)) continue;
        if (preferMain && !key.toLowerCase().contains('main')) continue;
        final url = _urlIn(entry.value);
        if (url != null) return url;
      }
    }
  }
  return null;
}

String? _urlIn(Object? value) {
  if (value is String) return value.trim().isEmpty ? null : value.trim();
  if (value is List) {
    for (final item in value) {
      final url = _urlIn(item);
      if (url != null) return url;
    }
  }
  if (value is Map) {
    return _urlIn(value['url'] ?? value['src'] ?? value['imageUrl']);
  }
  return null;
}

Object? _first(Map map, List<String> keys) {
  for (final key in keys) {
    final value = map[key];
    if (value != null && (value is! String || value.trim().isNotEmpty)) {
      return value;
    }
  }
  return null;
}

String? _text(Object? value) {
  if (value == null || value is Map || value is List) return null;
  final text = '$value'.trim();
  return text.isEmpty ? null : text;
}
