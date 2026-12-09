import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';

/// Where a [CartStepper] is drawn.
enum CartStepperStyle {
  /// Product cards and table rows: outlined brand stepper on a light fill.
  card,

  /// The cart screen: a solid brand stepper; "−" becomes a trash at 1.
  cart,

  /// The product page: solid and large, "in cart" under the quantity, and a
  /// trash in place of "−" at quantity 1.
  details,
}

/// "Add to Cart" while the product is not in the cart, then − qty +.
///
/// While [isUpdating] the buttons are disabled and a small spinner replaces
/// the quantity; the caller changes [quantity] only once the server accepts
/// the change. [error] is shown as small red text underneath.
class CartStepper extends StatelessWidget {
  const CartStepper({
    super.key,
    required this.quantity,
    required this.isUpdating,
    required this.onIncrease,
    required this.onDecrease,
    this.onAdd,
    this.label = 'Add to Cart',
    this.error,
    this.style = CartStepperStyle.card,
    this.height = 34,
    this.fullWidth = false,
  });

  final int quantity;
  final bool isUpdating;
  final VoidCallback onIncrease;
  final VoidCallback onDecrease;

  /// Adds the first unit; defaults to [onIncrease].
  final VoidCallback? onAdd;

  /// The add button's text (the blueprint action's label).
  final String label;
  final String? error;
  final CartStepperStyle style;
  final double height;
  final bool fullWidth;

  bool get _solid => style != CartStepperStyle.card;
  bool get _trashAtOne => style != CartStepperStyle.card && quantity <= 1;

  @override
  Widget build(BuildContext context) {
    final control = quantity < 1 ? _addButton() : _stepper();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          fullWidth ? CrossAxisAlignment.stretch : CrossAxisAlignment.end,
      children: [
        control,
        if (error != null && error!.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              error!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Tone.red),
            ),
          ),
      ],
    );
  }

  Widget _spinner(Color color) => SizedBox.square(
        dimension: (height * 0.42).clamp(12, 20),
        child: CircularProgressIndicator(strokeWidth: 2, color: color),
      );

  Widget _addButton() => SizedBox(
        height: height,
        width: fullWidth ? double.infinity : null,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Brand.c600,
            foregroundColor: Colors.white,
            disabledBackgroundColor: Brand.c600.withValues(alpha: 0.6),
            minimumSize: Size.zero,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Radii.md)),
            textStyle: TextStyle(
              fontSize: (height * 0.38).clamp(12, 16),
              fontWeight: FontWeight.w700,
            ),
          ),
          onPressed: isUpdating ? null : onAdd ?? onIncrease,
          icon: isUpdating
              ? _spinner(Colors.white)
              : Icon(Icons.add_shopping_cart_rounded,
                  size: (height * 0.5).clamp(16, 24)),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      );

  Widget _stepper() {
    final fg = _solid ? Colors.white : Brand.c700;
    final iconSize = (height * 0.48).clamp(14, 24).toDouble();
    final count = Center(
      child: isUpdating
          ? _spinner(fg)
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$quantity',
                    semanticsLabel: 'Quantity $quantity',
                    style: TextStyle(
                      color: fg,
                      fontSize: (height * 0.4).clamp(11, 18),
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
                  ),
                  if (style == CartStepperStyle.details)
                    Text('in cart',
                        style: TextStyle(
                          color: fg.withValues(alpha: 0.85),
                          fontSize: 11,
                          height: 1.1,
                        )),
                ],
              ),
            ),
    );
    Widget button(IconData icon, String tooltip, VoidCallback onPressed) =>
        IconButton(
          tooltip: tooltip,
          onPressed: isUpdating ? null : onPressed,
          color: fg,
          disabledColor: fg.withValues(alpha: 0.5),
          padding: EdgeInsets.zero,
          constraints: BoxConstraints.tightFor(width: height, height: height),
          icon: Icon(icon, size: iconSize),
        );
    return Container(
      height: height,
      width: fullWidth ? double.infinity : null,
      decoration: BoxDecoration(
        color: _solid ? Brand.c600 : Brand.c50,
        border: _solid ? null : Border.all(color: Brand.c600),
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      child: Row(
        mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
        children: [
          button(
            _trashAtOne ? Icons.delete_outline_rounded : Icons.remove_rounded,
            _trashAtOne ? 'Remove from cart' : 'Decrease quantity',
            onDecrease,
          ),
          if (fullWidth)
            Expanded(child: count)
          else
            SizedBox(width: height * 1.1, child: count),
          button(Icons.add_rounded, 'Increase quantity', onIncrease),
        ],
      ),
    );
  }
}
