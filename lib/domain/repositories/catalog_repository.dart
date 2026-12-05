import '../entities/models.dart';
import 'admin_module_repository.dart';

abstract interface class ConfigurableOrderCatalog {
  CatalogRepository forModule(AdminModuleConfiguration configuration);
}

/// Product details for the product page, through the module blueprint's
/// view action. Product lists come from the blueprint's dataApi.
abstract class CatalogRepository {
  /// A product's details by its pack size: the variant id first, else the
  /// UPC (each is tried when the other is not found).
  Future<Product> getProductDetail({
    required String bearerToken,
    String? upc,
    String? variantId,
  });
}
