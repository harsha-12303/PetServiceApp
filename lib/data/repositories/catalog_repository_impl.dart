import '../../domain/entities/models.dart';
import '../../domain/repositories/admin_module_repository.dart';
import '../../domain/repositories/catalog_repository.dart';
import '../datasources/catalog_remote_data_source.dart';
import '../mappers/product_record_mapper.dart';

class CatalogRepositoryImpl
    implements CatalogRepository, ConfigurableOrderCatalog {
  CatalogRepositoryImpl(this._remote);
  final CatalogRemoteDataSource _remote;

  @override
  CatalogRepository forModule(AdminModuleConfiguration configuration) =>
      CatalogRepositoryImpl(_remote.forModule(configuration));

  @override
  Future<Product> getProductDetail({
    required String bearerToken,
    String? upc,
    String? variantId,
  }) async =>
      productFromRecord(await _remote.getProductDetail(bearerToken,
          upc: upc, variantId: variantId));
}
