import '../repositories/catalog_repository.dart';

class AddToCartUseCase {
  const AddToCartUseCase(this._repository);
  final CatalogRepository _repository;

  Future<void> call({
    required String bearerToken,
    required String upc,
    required int quantity,
  }) =>
      _repository.addToCart(
        bearerToken: bearerToken,
        upc: upc,
        quantity: quantity,
      );
}

class RemoveFromCartUseCase {
  const RemoveFromCartUseCase(this._repository);
  final CatalogRepository _repository;

  Future<void> call({
    required String bearerToken,
    required String upc,
  }) =>
      _repository.removeFromCart(
        bearerToken: bearerToken,
        upc: upc,
      );
}
