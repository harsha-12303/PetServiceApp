import '../entities/models.dart';
import '../entities/store_checkout.dart';
import 'admin_module_repository.dart';

export '../entities/store_checkout.dart';

/// Every cart, checkout and payment call goes through this one interface.
///
/// The server is the source of truth: nothing here caches a response.
abstract interface class CartRepository {
  /// The same repository using the cart endpoint a module's blueprint names.
  CartRepository forModule(AdminModuleConfiguration configuration);

  /// `GET {CART_API}`.
  Future<CartSnapshot> fetchCart({required String bearerToken});

  /// `POST {CART_API}` with `{variantId|upc, quantity}`, where [quantity] is
  /// the line's NEW TOTAL (at least 1; removing a line uses [removeLine]).
  Future<void> setQuantity({
    required String bearerToken,
    required CartLineId line,
    required int quantity,
  });

  /// `DELETE {CART_API}/{variantId or upc}`. A line that is already gone
  /// (404 / "not found") counts as removed.
  Future<void> removeLine({
    required String bearerToken,
    required CartLineId line,
  });

  /// `POST /orders/api/storecart/checkout`.
  Future<StoreCheckoutResult> checkout({
    required String bearerToken,
    required String cartId,
    required String name,
    required String mobileNumber,
    required StorePaymentMode paymentMode,
  });

  /// `GET /orders/api/orders/{key}`: the order's payment status. Throws
  /// [OrderLookupRejected] when the server will never accept [key].
  Future<String?> fetchPaymentStatus({
    required String bearerToken,
    required String key,
  });

  /// `POST /orders/api/orders/{orderNumber}/cancel-payment` (no body).
  Future<void> cancelPayment({
    required String bearerToken,
    required String orderNumber,
  });
}
