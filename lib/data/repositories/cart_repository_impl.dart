import '../../domain/entities/models.dart';
import '../../domain/repositories/admin_module_repository.dart';
import '../../domain/repositories/cart_repository.dart';
import '../datasources/cart_remote_data_source.dart';

class CartRepositoryImpl implements CartRepository {
  CartRepositoryImpl(this._remote);
  final CartRemoteDataSource _remote;

  @override
  CartRepository forModule(AdminModuleConfiguration configuration) =>
      CartRepositoryImpl(_remote.forModule(configuration));

  @override
  Future<CartSnapshot> fetchCart({required String bearerToken}) =>
      _remote.fetchCart(bearerToken);

  @override
  Future<void> setQuantity({
    required String bearerToken,
    required CartLineId line,
    required int quantity,
  }) =>
      _remote.setQuantity(bearerToken, line, quantity);

  @override
  Future<void> removeLine({
    required String bearerToken,
    required CartLineId line,
  }) =>
      _remote.removeLine(bearerToken, line);

  @override
  Future<StoreCheckoutResult> checkout({
    required String bearerToken,
    required String cartId,
    required String name,
    required String mobileNumber,
    required StorePaymentMode paymentMode,
  }) =>
      _remote.checkout(
        bearerToken: bearerToken,
        cartId: cartId,
        name: name,
        mobileNumber: mobileNumber,
        paymentMode: paymentMode,
      );

  @override
  Future<String?> fetchPaymentStatus({
    required String bearerToken,
    required String key,
  }) =>
      _remote.fetchPaymentStatus(bearerToken, key);

  @override
  Future<void> cancelPayment({
    required String bearerToken,
    required String orderNumber,
  }) =>
      _remote.cancelPayment(bearerToken, orderNumber);
}
