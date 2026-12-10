import 'package:flutter/foundation.dart' show immutable;

class AuthTokens {
  const AuthTokens({
    required this.bearerToken,
    required this.refreshToken,
    required this.expiresIn,
    this.expiresAt,
  });

  final String bearerToken;
  final String refreshToken;

  /// Seconds the token is valid for, as the server sent it.
  final String expiresIn;

  /// When the token stops being valid; null when unknown.
  final DateTime? expiresAt;

  bool get isExpired =>
      expiresAt != null && !DateTime.now().isBefore(expiresAt!);
}

class AppSession {
  const AppSession({
    required this.tokens,
    required this.menuItems,
    this.email,
    this.menuError,
  });

  final AuthTokens tokens;
  final List<MenuItem> menuItems;
  final String? email;
  final String? menuError;
}

class MenuItem {
  const MenuItem(
      {required this.code,
      required this.name,
      this.children = const [],
      this.path,
      this.dashboardHint,
      this.dataTableBlueprintUrl,
      this.searchBlueprintUrl,
      this.searchApi,
      this.createApi,
      this.dataApi,
      this.icon});

  final String code;
  final String name;

  /// Icon name from the backend menu (usually Font Awesome, e.g. `fa-box`).
  final String? icon;
  final String? path;
  final String? dashboardHint;
  final List<MenuItem> children;
  final String? dataTableBlueprintUrl;
  final String? searchBlueprintUrl;
  final String? searchApi;
  final String? createApi;
  final String? dataApi;

  bool get isDashboard =>
      RegExp(r'dashboard|home', caseSensitive: false).hasMatch('$code $name');

  /// Also normalizes menus saved before dashboard leaves were introduced.
  MenuItem asDashboardLeaf() {
    if (!isDashboard || children.isEmpty) return this;
    final child = children
            .where((child) =>
                child.dataTableBlueprintUrl?.trim().isNotEmpty == true)
            .firstOrNull ??
        children.first;
    return MenuItem(
      code: code,
      name: name,
      icon: icon,
      path: child.path,
      dashboardHint: '${child.code} ${child.name}',
      dataTableBlueprintUrl: child.dataTableBlueprintUrl,
      searchBlueprintUrl: child.searchBlueprintUrl,
      dataApi: child.dataApi,
      searchApi: child.searchApi,
      createApi: child.createApi,
    );
  }

  bool get isProductManagement => [code, name].any((value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z]'), '')
      .contains('productmanag'));
}

class Product {
  const Product({
    required this.name,
    this.upc,
    this.variantId,
    this.mainImage,
    this.imageUrls = const [],
    this.description,
    this.category,
    this.brand,
    this.flavour,
    this.breedSize,
    this.petType,
    this.lifeStage,
    this.unitSize,
    this.unitType,
    this.price,
    this.mrp,
    this.variants = const [],
  });

  final String name;

  /// 13-digit UPC: identifies the product when it has no [variantId].
  final String? upc;

  /// The pack size's variant id: preferred over [upc] for cart operations.
  final String? variantId;
  final String? mainImage;
  final List<String> imageUrls;
  final String? description;
  final String? category;
  final String? brand;
  final String? flavour;
  final String? breedSize;
  final String? petType;
  final String? lifeStage;
  final String? unitSize;
  final String? unitType;
  final Object? price;

  /// Maximum retail price, shown struck through when above [price].
  final Object? mrp;

  /// Pack sizes the product comes in (from the product details response).
  final List<ProductVariant> variants;

  /// How the cart identifies this product: its variant id, else its UPC.
  CartLineId? get cartLineId => CartLineId.of(variantId: variantId, upc: upc);

  /// Business-defined product name shown in cards.
  String get cardTitle => [brand, name, flavour, lifeStage, petType, category]
      .whereType<String>()
      .where((value) => value.trim().isNotEmpty)
      .join(' ');

  /// Card metadata contains only the two remaining display values.
  String get cardMeta => [
        unitLabel,
        if (price != null && price.toString().trim().isNotEmpty) '₹$price',
      ]
          .whereType<String>()
          .where((value) => value.trim().isNotEmpty)
          .join('   ');

  String get unitLabel {
    final size = unitSize?.trim() ?? '';
    final type = unitType?.trim() ?? '';
    if (size.isEmpty) return type;
    if (type.isEmpty || size.toLowerCase().contains(type.toLowerCase())) {
      return size;
    }
    return '$size $type';
  }
}

/// One pack size of a product: its own UPC, size, price, MRP and images.
class ProductVariant {
  const ProductVariant({
    this.upc,
    this.variantId,
    this.unitSize,
    this.unitType,
    this.price,
    this.mrp,
    this.images = const [],
    this.isDefault = false,
  });

  /// 13-digit UPC of this pack size.
  final String? upc;

  /// Variant id of this pack size, preferred over [upc] for cart operations.
  final String? variantId;
  final String? unitSize;
  final String? unitType;
  final Object? price;
  final Object? mrp;
  final List<String> images;
  final bool isDefault;

  String get unitLabel =>
      Product(name: '', unitSize: unitSize, unitType: unitType).unitLabel;
}

/// How the backend identifies a cart line: by `variantId`, or by `upc`
/// when the product has no variant id. Request bodies use [field] as the key.
@immutable
class CartLineId {
  const CartLineId.variant(this.value) : field = 'variantId';
  const CartLineId.upc(this.value) : field = 'upc';

  /// The variant id when there is one, else the UPC; null when neither.
  static CartLineId? of({String? variantId, String? upc}) {
    final variant = variantId?.trim() ?? '';
    if (variant.isNotEmpty) return CartLineId.variant(variant);
    final code = upc?.trim() ?? '';
    return code.isEmpty ? null : CartLineId.upc(code);
  }

  /// `variantId` or `upc`.
  final String field;
  final String value;

  bool get isVariant => field == 'variantId';

  @override
  bool operator ==(Object other) =>
      other is CartLineId && other.field == field && other.value == value;

  @override
  int get hashCode => Object.hash(field, value);

  @override
  String toString() => '$field:$value';
}

/// One line of the server cart.
class CartItem {
  const CartItem({
    required this.product,
    required this.quantity,
    this.variantName,
  });

  /// Line details (name, size, price, MRP, image, UPC and variant id).
  final Product product;
  final int quantity;
  final String? variantName;

  CartLineId? get lineId => product.cartLineId;

  /// Whether this line is [product]: same variant id, or same UPC.
  bool matches(Product other) => matchesIds(other.variantId, other.upc);

  bool matchesIds(String? variantId, String? upc) {
    bool same(String? a, String? b) =>
        a != null && a.trim().isNotEmpty && a.trim() == b?.trim();
    return same(product.variantId, variantId) || same(product.upc, upc);
  }
}

/// The price is the MRP: these keys, in order.
const mrpKeys = ['mrpPrice', 'mrp', 'maximumRetailPrice'];

Object? mrpIn(Map? map) {
  if (map == null) return null;
  for (final key in mrpKeys) {
    final value = map[key];
    if (value != null && '$value'.trim().isNotEmpty) return value;
  }
  return null;
}

/// A non-zero bill line returned with the cart (delivery, tax…).
class CartCharge {
  const CartCharge(this.label, this.amount);
  final String label;
  final double amount;
}

/// The cart as the server returned it.
class CartSnapshot {
  const CartSnapshot({
    this.items = const [],
    this.cartId,
    this.grandTotal,
    this.charges = const [],
  });

  static const empty = CartSnapshot();

  final List<CartItem> items;

  /// Needed by checkout.
  final String? cartId;

  /// The server's payable amount, when it sent one.
  final double? grandTotal;
  final List<CartCharge> charges;

  /// Badge count: the sum of all line quantities.
  int get itemCount => items.fold(0, (sum, item) => sum + item.quantity);

  /// Price × quantity over every line.
  double get subtotal => items.fold(
      0,
      (sum, item) =>
          sum + (parseLooseNumber(item.product.price) ?? 0) * item.quantity);

  /// The server's grand total, else subtotal plus charges.
  double get payable =>
      grandTotal ??
      charges.fold(subtotal, (sum, charge) => sum + charge.amount);
}

/// Numbers may arrive as strings like "₹1,299": keep only digits, `.` and
/// `-`; if that isn't a number (e.g. the dot in "Rs. 700"), take the first
/// number in the text.
double? parseLooseNumber(Object? value) {
  if (value is num) return value.isFinite ? value.toDouble() : null;
  if (value is! String) return null;
  final stripped = double.tryParse(value.replaceAll(RegExp(r'[^0-9.\-]'), ''));
  if (stripped != null) return stripped;
  final match =
      RegExp(r'-?\d+(?:\.\d+)?').firstMatch(value.replaceAll(',', ''));
  return match == null ? null : double.tryParse(match.group(0)!);
}

