import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/errors/app_exception.dart';
import '../../../domain/entities/models.dart';
import '../../../domain/repositories/admin_module_repository.dart';
import '../../../domain/repositories/cart_repository.dart';

/// The one cart of the signed-in session, shared by the product list,
/// product details, cart badge, cart screen and checkout.
///
/// Rules (from the backend cart contract):
/// - The server is the source of truth: a quantity changes on screen only
///   after its request succeeded, then the cart is reloaded.
/// - One request in flight per line: while a line is [isBusy], further taps
///   on it are ignored, so totals can never go out in the wrong order.
/// - Any failed request reloads the cart so the screen matches the server.
class CartViewModel extends ChangeNotifier {
  CartViewModel(CartRepository repository, {this.onUnauthorized})
      : _base = repository,
        _repository = repository;

  final CartRepository _base;
  CartRepository _repository;

  /// Called when the server says the session expired (HTTP 401).
  void Function()? onUnauthorized;

  CartSnapshot _cart = CartSnapshot.empty;
  final Set<CartLineId> _busy = {};
  Future<void>? _loading;
  bool _reloadAfterLoad = false;
  bool _hasLoaded = false;
  bool _disposed = false;

  /// The repository in use (with the endpoints of the last module).
  CartRepository get repository => _repository;

  /// Whether a cart request (GET) is in flight.
  bool get isLoading => _loading != null;

  /// Whether the cart has been read from the server at least once.
  bool get hasLoaded => _hasLoaded;

  /// The last load error; null once a load succeeds.
  String? errorMessage;

  List<CartItem> get items => _cart.items;
  String? get cartId => _cart.cartId;
  List<CartCharge> get charges => _cart.charges;
  double get subtotal => _cart.subtotal;
  double get payable => _cart.payable;

  /// Cart badge: the sum of the quantities of every line.
  int get itemCount => _cart.itemCount;

  /// Whether any line has a request in flight.
  bool get isUpdating => _busy.isNotEmpty;

  /// Uses the cart endpoint named by a module's blueprint.
  void useModule(AdminModuleConfiguration configuration) {
    _repository = _base.forModule(configuration);
  }

  /// The cart line for [product]: same variant id, or same UPC.
  CartItem? lineFor(Product product) =>
      items.where((item) => item.matches(product)).firstOrNull;

  int quantityOf(Product product) => lineFor(product)?.quantity ?? 0;

  /// The id requests use: the line's own when it is in the cart (the
  /// server's variant id beats a UPC-only product), else the product's.
  CartLineId? _idFor(Product product) =>
      lineFor(product)?.lineId ?? product.cartLineId;

  /// Whether [product]'s line has a request in flight.
  bool isBusy(Product product) {
    final id = _idFor(product);
    return id != null && _busy.contains(id);
  }

  // ---- Loading ---------------------------------------------------------

  /// Reads the cart from the server. A load requested while one is in
  /// flight runs again afterwards, so the result is never older than the
  /// latest change.
  Future<void> load(String bearerToken) {
    if (_loading case final current?) {
      _reloadAfterLoad = true;
      return current;
    }
    // No notification here: screens call this from initState, during a
    // build. A screen that asked for the load sees [isLoading] when it
    // builds; everyone is notified when the load finishes.
    final future = _runLoads(bearerToken);
    _loading = future;
    return future;
  }

  Future<void> _runLoads(String bearerToken) async {
    try {
      do {
        _reloadAfterLoad = false;
        try {
          final cart = await _repository.fetchCart(bearerToken: bearerToken);
          // A newer load is queued: only its result counts.
          if (_reloadAfterLoad) continue;
          _cart = cart;
          _hasLoaded = true;
          errorMessage = null;
        } on Exception catch (error) {
          if (_reloadAfterLoad) continue;
          errorMessage =
              _message(error, 'Could not load the cart. Please try again.');
        }
      } while (_reloadAfterLoad && !_disposed);
    } finally {
      _loading = null;
      _notify();
    }
  }

  // ---- Changing quantities ---------------------------------------------

  /// "Add to cart" (quantity 1) or "+" (quantity + 1).
  Future<String?> increase(String bearerToken, Product product) =>
      setQuantity(bearerToken, product, quantityOf(product) + 1);

  /// "−": quantity − 1 while that stays at least 1; on a quantity of 1 the
  /// line is removed with DELETE (the POST rejects 0).
  Future<String?> decrease(String bearerToken, Product product) {
    final quantity = quantityOf(product);
    return quantity <= 1
        ? removeLine(bearerToken, product)
        : setQuantity(bearerToken, product, quantity - 1);
  }

  /// Sets [product]'s line to [quantity], the NEW TOTAL (not a change);
  /// 0 or less removes the line. Returns an error message, or null.
  Future<String?> setQuantity(
      String bearerToken, Product product, int quantity) async {
    if (quantity <= 0) return removeLine(bearerToken, product);
    final id = _idFor(product);
    if (id == null) return _noIdMessage;
    if (_busy.contains(id)) return null;
    return _mutate(bearerToken, id, () async {
      await _repository.setQuantity(
          bearerToken: bearerToken, line: id, quantity: quantity);
      _replaceLine(product, quantity);
    });
  }

  /// Trash icon, swipe to delete, or "−" on a quantity of 1.
  Future<String?> removeLine(String bearerToken, Product product) async {
    final id = _idFor(product);
    if (id == null) return _noIdMessage;
    if (_busy.contains(id)) return null;
    return _mutate(bearerToken, id, () async {
      await _repository.removeLine(bearerToken: bearerToken, line: id);
      _replaceLine(product, 0);
    });
  }

  static const _noIdMessage =
      'This product cannot be added to the cart: it has no variant or UPC.';

  Future<String?> _mutate(
      String bearerToken, CartLineId id, Future<void> Function() send) async {
    _busy.add(id);
    _notify();
    try {
      await send();
      return null;
    } on Exception catch (error) {
      return _message(error, 'Could not update the cart. Please try again.');
    } finally {
      _busy.remove(id);
      _notify();
      // Success: refresh prices and totals. Failure: match the server again.
      unawaited(load(bearerToken));
    }
  }

  /// Applies a quantity the server has just confirmed.
  void _replaceLine(Product product, int quantity) {
    final updated = List<CartItem>.of(items);
    final index = updated.indexWhere((item) => item.matches(product));
    if (quantity <= 0) {
      if (index >= 0) updated.removeAt(index);
    } else if (index >= 0) {
      final line = updated[index];
      updated[index] = CartItem(
          product: line.product,
          quantity: quantity,
          variantName: line.variantName);
    } else {
      updated.add(CartItem(product: product, quantity: quantity));
    }
    _cart = CartSnapshot(
      items: updated,
      cartId: _cart.cartId,
      // The server's totals are stale now; the reload brings fresh ones.
      charges: _cart.charges,
    );
  }

  // ---- Checkout ----------------------------------------------------------

  /// Places the order for the current cart. Reload the cart first (the
  /// checkout screen does) so the cart id, prices and quantities are fresh.
  /// After success the server empties the cart, so it is reloaded.
  Future<StoreCheckoutResult> checkout({
    required String bearerToken,
    required String name,
    required String mobileNumber,
    required StorePaymentMode paymentMode,
  }) async {
    final cartId = this.cartId;
    if (cartId == null || cartId.isEmpty) {
      throw const AppException(
          'The cart has no cart ID, so it cannot be checked out. '
          'Reload the cart and try again.');
    }
    try {
      final result = await _repository.checkout(
        bearerToken: bearerToken,
        cartId: cartId,
        name: name.trim(),
        mobileNumber: mobileNumber.trim(),
        paymentMode: paymentMode,
      );
      await load(bearerToken);
      return result;
    } on AppException catch (error) {
      if (error.statusCode == 401) onUnauthorized?.call();
      rethrow;
    }
  }

  // ---- Helpers -----------------------------------------------------------

  String _message(Exception error, String fallback) {
    if (error is AppException) {
      if (error.statusCode == 401) onUnauthorized?.call();
      return error.message;
    }
    if (error is TimeoutException) {
      return 'The server took too long to reply. Please try again.';
    }
    return fallback;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
