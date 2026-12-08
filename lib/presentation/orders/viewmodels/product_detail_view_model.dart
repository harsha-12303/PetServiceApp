import 'package:flutter/foundation.dart';

import '../../../core/errors/app_exception.dart';
import '../../../domain/entities/models.dart';
import '../../../domain/usecases/get_product_detail_use_case.dart';

class ProductDetailViewModel extends ChangeNotifier {
  ProductDetailViewModel(this._getProductDetail);
  final GetProductDetailUseCase _getProductDetail;

  bool isLoading = false;
  String? errorMessage;
  Product? product;

  /// Loads [product]'s details by its variant id, else its UPC.
  Future<void> load(String bearerToken, Product product) async {
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    try {
      this.product = await _getProductDetail(bearerToken,
          upc: product.upc, variantId: product.variantId);
    } on AppException catch (error) {
      errorMessage = error.message;
    } on Exception {
      errorMessage = 'Could not load product details.';
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }
}
