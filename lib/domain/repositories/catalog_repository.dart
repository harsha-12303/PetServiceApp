import '../entities/models.dart';
import 'admin_module_repository.dart';

abstract interface class ConfigurableOrderCatalog {
  CatalogRepository forModule(AdminModuleConfiguration configuration);
}

abstract interface class StoreCheckout {
  Future<void> placeOrder({
    required String bearerToken,
    required String name,
    required String mobileNumber,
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
