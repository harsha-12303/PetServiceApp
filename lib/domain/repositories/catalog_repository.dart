import '../entities/models.dart';
import '../entities/store_checkout.dart';

export '../entities/store_checkout.dart';
import 'admin_module_repository.dart';

abstract interface class ConfigurableOrderCatalog {
  CatalogRepository forModule(AdminModuleConfiguration configuration);
}

abstract interface class StoreCheckout {
  Future<StoreCheckoutResult> placeOrder({
    required String bearerToken,
    required String name,
    required String mobileNumber,
    StorePaymentMode paymentMode = StorePaymentMode.cash,
  });

  /// Payment status of the order identified by [key] (id or order number).
  /// Throws [OrderLookupRejected] when the server will never accept [key].
  Future<String?> getOrderPaymentStatus({
    required String bearerToken,
    required String key,
  });

  Future<void> cancelPayment({
    required String bearerToken,
    required String orderNumber,
  });
}

abstract class CatalogRepository {
  Future<List<Product>> getProducts({
    required String bearerToken,
    ProductFilters filters = const ProductFilters(),
  });

  Future<List<String>> getBrandNames({required String bearerToken});

  Future<Product> getProductDetail({
    required String bearerToken,
    required String upc,
  });

  Future<void> addToCart({
    required String bearerToken,
    required String upc,
    required int quantity,
  });

  Future<void> removeFromCart({
    required String bearerToken,
    required String upc,
  });

  Future<List<CartItem>> getCartItems({required String bearerToken});
}
