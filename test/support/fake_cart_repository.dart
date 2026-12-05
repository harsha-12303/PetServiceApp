import 'package:petcare_services/domain/entities/models.dart';
import 'package:petcare_services/domain/repositories/admin_module_repository.dart';
import 'package:petcare_services/domain/repositories/cart_repository.dart';

/// An in-memory server cart that records every request.
class FakeCartRepository implements CartRepository {
  FakeCartRepository({List<CartItem> items = const [], this.cartId = 'CART-1'})
      : items = List.of(items);

  List<CartItem> items;
  String? cartId;

  /// Every request, e.g. `POST upc:DOG-001 3` or `DELETE variantId:V1`.
  final requests = <String>[];
  final checkouts = <Map<String, Object?>>[];
  final configurations = <AdminModuleConfiguration>[];

  /// The next failure to throw from setQuantity / removeLine.
  Exception? failNext;

  StoreCheckoutResult checkoutResult =
      const StoreCheckoutResult(orderNumber: 'ORD-1');

  /// Payment statuses returned in turn by [fetchPaymentStatus].
  final statuses = <String?>[];

  @override
  CartRepository forModule(AdminModuleConfiguration configuration) {
    configurations.add(configuration);
    return this;
  }

  @override
  Future<CartSnapshot> fetchCart({required String bearerToken}) async {
    requests.add('GET');
    return CartSnapshot(items: List.of(items), cartId: cartId);
  }

  @override
  Future<void> setQuantity({
    required String bearerToken,
    required CartLineId line,
    required int quantity,
  }) async {
    requests.add('POST $line $quantity');
    if (failNext case final error?) {
      failNext = null;
      throw error;
    }
    final index = items.indexWhere((item) => item.lineId == line);
    final product = index >= 0
        ? items[index].product
        : Product(
            name: line.value,
            upc: line.isVariant ? null : line.value,
            variantId: line.isVariant ? line.value : null,
          );
    final item = CartItem(product: product, quantity: quantity);
    if (index >= 0) {
      items[index] = item;
    } else {
      items.add(item);
    }
  }

  @override
  Future<void> removeLine({
    required String bearerToken,
    required CartLineId line,
  }) async {
    requests.add('DELETE $line');
    if (failNext case final error?) {
      failNext = null;
      throw error;
    }
    items.removeWhere((item) => item.lineId == line);
  }

  @override
  Future<StoreCheckoutResult> checkout({
    required String bearerToken,
    required String cartId,
    required String name,
    required String mobileNumber,
    required StorePaymentMode paymentMode,
  }) async {
    checkouts.add({
      'cartId': cartId,
      'name': name,
      'mobileNumber': mobileNumber,
      'paymentMode': paymentMode.apiValue,
    });
    items = [];
    return checkoutResult;
  }

  @override
  Future<String?> fetchPaymentStatus({
    required String bearerToken,
    required String key,
  }) async {
    requests.add('STATUS $key');
    return statuses.isEmpty ? null : statuses.removeAt(0);
  }

  @override
  Future<void> cancelPayment({
    required String bearerToken,
    required String orderNumber,
  }) async {
    requests.add('CANCEL $orderNumber');
  }
}
