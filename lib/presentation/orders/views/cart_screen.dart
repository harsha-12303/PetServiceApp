import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_config.dart';
import '../../../domain/entities/models.dart';
import '../../shared/widgets/product_cart_action.dart';
import '../viewmodels/cart_view_model.dart';
import 'checkout_screen.dart';

class CartScreen extends StatefulWidget {
  const CartScreen({
    super.key,
    required this.bearerToken,
    required this.cart,
  });

  final String bearerToken;

  /// The session's shared cart.
  final CartViewModel cart;

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  CartViewModel get _cart => widget.cart;

  @override
  void initState() {
    super.initState();
    _cart.addListener(_refresh);
    // Always read the cart fresh when the screen opens.
    _cart.load(widget.bearerToken);
  }

  @override
  void dispose() {
    _cart.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<String?> request) async {
    final error = await request;
    if (!mounted || error == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }

  /// Swipe to delete: true (let the row go) only once the server removed it.
  Future<bool> _swipeRemove(CartItem item) async {
    if (_cart.isBusy(item.product)) return false;
    final error = await _cart.removeLine(widget.bearerToken, item.product);
    if (!mounted) return false;
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
    return error == null && _cart.lineFor(item.product) == null;
  }

  Future<void> _openCheckout() async {
    final completed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => CheckoutScreen(
        bearerToken: widget.bearerToken,
        cart: _cart,
      ),
    ));
    if (mounted && completed == true) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final items = _cart.items;
    final firstLoad = _cart.isLoading && !_cart.hasLoaded;
    final canCheckout = items.isNotEmpty && !_cart.isUpdating;
    return Scaffold(
      appBar: AppBar(
        title:
            const Text('Cart', style: TextStyle(fontWeight: FontWeight.w800)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: _cart.isLoading && !firstLoad
              ? const LinearProgressIndicator(minHeight: 2)
              : Container(height: 1, color: AppColors.border),
        ),
      ),
      body: firstLoad
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary))
          : RefreshIndicator(
              onRefresh: () => _cart.load(widget.bearerToken),
              child: items.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(24),
                      children: [
                        const SizedBox(height: 120),
                        Text(
                          _cart.errorMessage ?? 'Your cart is empty.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    )
                  : ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(12, 18, 12, 18),
                      children: [
                        if (_cart.errorMessage case final error?)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text(error,
                                style: const TextStyle(color: _errorRed)),
                          ),
                        _ItemsCard(
                          items: items,
                          isUpdating: (item) => _cart.isBusy(item.product),
                          onIncrease: (item) => _run(
                              _cart.increase(widget.bearerToken, item.product)),
                          onDecrease: (item) => _run(
                              _cart.decrease(widget.bearerToken, item.product)),
                          onSwipeRemove: _swipeRemove,
                        ),
                        const SizedBox(height: 18),
                        _BillDetails(cart: _cart),
                      ],
                    ),
            ),
      bottomNavigationBar: items.isEmpty || firstLoad
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: _CheckoutBar(
                total: _cart.payable,
                onCheckout: canCheckout ? _openCheckout : null,
              ),
            ),
    );
  }
}

const _errorRed = Color(0xFFB3261E);

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({
    required this.items,
    required this.isUpdating,
    required this.onIncrease,
    required this.onDecrease,
    required this.onSwipeRemove,
  });
  final List<CartItem> items;
  final bool Function(CartItem item) isUpdating;
  final ValueChanged<CartItem> onIncrease;
  final ValueChanged<CartItem> onDecrease;
  final Future<bool> Function(CartItem item) onSwipeRemove;

  @override
  Widget build(BuildContext context) {
    final units = items.fold(0, (sum, item) => sum + item.quantity);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _panelDecoration(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            height: 50,
            width: 50,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.primaryTint,
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.shopping_bag_outlined,
                color: AppColors.primary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Items in cart',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text('${items.length} products · $units units',
                  style: const TextStyle(color: AppColors.textMuted)),
            ]),
          ),
        ]),
        const SizedBox(height: 16),
        for (var index = 0; index < items.length; index++) ...[
          Dismissible(
            key: ValueKey(items[index].lineId),
            direction: isUpdating(items[index])
                ? DismissDirection.none
                : DismissDirection.endToStart,
            confirmDismiss: (_) => onSwipeRemove(items[index]),
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              decoration: BoxDecoration(
                color: _errorRed,
                borderRadius: BorderRadius.circular(8),
              ),
              child:
                  const Icon(Icons.delete_outline_rounded, color: Colors.white),
            ),
            child: _CartItemRow(
              item: items[index],
              isUpdating: isUpdating(items[index]),
              onIncrease: () => onIncrease(items[index]),
              onDecrease: () => onDecrease(items[index]),
            ),
          ),
          if (index < items.length - 1)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Divider(height: 1, color: AppColors.border),
            ),
        ],
      ]),
    );
  }
}

class _CartItemRow extends StatelessWidget {
  const _CartItemRow({
    required this.item,
    required this.isUpdating,
    required this.onIncrease,
    required this.onDecrease,
  });
  final CartItem item;
  final bool isUpdating;
  final VoidCallback onIncrease;
  final VoidCallback onDecrease;

  @override
  Widget build(BuildContext context) {
    final product = item.product;
    return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      _CartImage(
        url: ApiConfig.resolveImageUrl(product.mainImage),
      ),
      const SizedBox(width: 18),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(product.cardTitle,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontWeight: FontWeight.w600, height: 1.35)),
          if (_lineDetail(item).isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(_lineDetail(item),
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontWeight: FontWeight.w600,
                )),
          ],
          if (product.price != null) ...[
            const SizedBox(height: 4),
            Text(_money(parseLooseNumber(product.price) ?? 0),
                style: const TextStyle(
                  color: AppColors.text,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                )),
          ],
        ]),
      ),
      const SizedBox(width: 10),
      CartQuantityStepper(
        quantity: item.quantity,
        isUpdating: isUpdating,
        onIncrease: onIncrease,
        onDecrease: onDecrease,
        height: 44,
        buttonWidth: 36,
        countWidth: 38,
        iconSize: 20,
        fontSize: 18,
      ),
    ]);
  }
}

class _BillDetails extends StatelessWidget {
  const _BillDetails({required this.cart});
  final CartViewModel cart;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, double amount, {bool discount = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Expanded(child: Text(label)),
            Text(discount ? '− ${_money(amount)}' : _money(amount)),
          ]),
        );
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _panelDecoration(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Bill details',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 18),
        row('Items total', cart.subtotal),
        for (final charge in cart.charges)
          row(charge.label, charge.amount, discount: charge.isDiscount),
        const Padding(
          padding: EdgeInsets.only(top: 4, bottom: 14),
          child: Divider(height: 1, color: AppColors.border),
        ),
        Row(children: [
          const Expanded(
            child: Text('Grand total',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          ),
          Text(_money(cart.payable),
              style:
                  const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        ]),
      ]),
    );
  }
}

class _CheckoutBar extends StatelessWidget {
  const _CheckoutBar({required this.total, required this.onCheckout});
  final num total;
  final VoidCallback? onCheckout;

  @override
  Widget build(BuildContext context) => Container(
        height: 70,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_money(total),
                    style: const TextStyle(
                        color: AppColors.onPrimary,
                        fontSize: 21,
                        fontWeight: FontWeight.w800)),
                const Text('TOTAL',
                    style: TextStyle(color: AppColors.onPrimary, fontSize: 12)),
              ],
            ),
          ),
          FilledButton(
            onPressed: onCheckout,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.background,
              foregroundColor: AppColors.primary,
              minimumSize: const Size(142, 48),
            ),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Text('Checkout'),
              SizedBox(width: 8),
              Icon(Icons.arrow_forward_rounded),
            ]),
          ),
        ]),
      );
}

class _CartImage extends StatelessWidget {
  const _CartImage({this.url});
  final String? url;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: 72,
      height: 72,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.imageBg,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Icon(Icons.image_not_supported_outlined,
          color: AppColors.textMuted),
    );
    if (url == null || url!.isEmpty) return placeholder;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(
        url!,
        height: 72,
        width: 72,
        // Decode near display size: full-size photos make scrolling janky.
        cacheWidth: 216,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => placeholder,
      ),
    );
  }
}

BoxDecoration _panelDecoration() => BoxDecoration(
      color: AppColors.card,
      border: Border.all(color: AppColors.border),
      borderRadius: BorderRadius.circular(18),
    );

/// Variant name and pack size, e.g. "Chicken · 500 g".
String _lineDetail(CartItem item) => [
      item.variantName,
      item.product.unitLabel,
    ]
        .whereType<String>()
        .map((text) => text.trim())
        .where((text) => text.isNotEmpty)
        .toSet()
        .join(' · ');

String _money(num value) {
  final source = value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2);
  final parts = source.split('.');
  var whole = parts.first;
  if (whole.length > 3) {
    final tail = whole.substring(whole.length - 3);
    final head = whole.substring(0, whole.length - 3);
    final groups = <String>[];
    for (var index = head.length; index > 0; index -= 2) {
      groups.insert(0, head.substring(index >= 2 ? index - 2 : 0, index));
    }
    whole = '${groups.join(',')},$tail';
  }
  return '\u20B9$whole${parts.length == 2 ? '.${parts.last}' : ''}';
}
