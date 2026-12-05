import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

/// "Add +" until the product is in the cart, then a − qty + stepper.
class ProductCartAction extends StatelessWidget {
  const ProductCartAction({
    super.key,
    this.label = 'Add +',
    required this.quantity,
    required this.isUpdating,
    required this.onIncrease,
    required this.onDecrease,
    required this.onAdd,
  });

  /// The add button's text (the blueprint action's displayName).
  final String label;
  final int quantity;

  /// This line has a request in flight: buttons off, small loader shown.
  final bool isUpdating;
  final VoidCallback onIncrease;

  /// "−", which removes the line when [quantity] is 1.
  final VoidCallback onDecrease;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    if (quantity > 0) {
      return CartQuantityStepper(
        quantity: quantity,
        isUpdating: isUpdating,
        onIncrease: onIncrease,
        onDecrease: onDecrease,
      );
    }
    return SizedBox(
      height: 34,
      child: FilledButton(
        style: FilledButton.styleFrom(
          minimumSize: Size.zero,
          elevation: 3,
          shadowColor: AppColors.primaryDark.withValues(alpha: 0.35),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          textStyle: const TextStyle(fontSize: 12),
        ),
        onPressed: isUpdating ? null : onAdd,
        child: isUpdating
            ? const SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: AppColors.primary),
              )
            : Text(label),
      ),
    );
  }
}

/// − qty + for a cart line. At quantity 1 the "−" becomes a trash icon
/// (removing the line); while [isUpdating] both buttons are disabled and a
/// small loader replaces the quantity.
class CartQuantityStepper extends StatelessWidget {
  const CartQuantityStepper({
    super.key,
    required this.quantity,
    required this.isUpdating,
    required this.onIncrease,
    required this.onDecrease,
    this.height = 32,
    this.buttonWidth = 26,
    this.countWidth = 26,
    this.iconSize = 16,
    this.fontSize = 14,
    this.radius = 5,
  });

  final int quantity;
  final bool isUpdating;
  final VoidCallback onIncrease;
  final VoidCallback onDecrease;
  final double height;
  final double buttonWidth;
  final double countWidth;
  final double iconSize;
  final double fontSize;
  final double radius;

  bool get _removes => quantity <= 1;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _button(
            icon: _removes ? Icons.delete_outline_rounded : Icons.remove,
            tooltip: _removes ? 'Remove from cart' : 'Decrease quantity',
            onPressed: isUpdating ? null : onDecrease,
          ),
          SizedBox(
            width: countWidth,
            child: Center(
              child: isUpdating
                  ? SizedBox.square(
                      dimension: (fontSize + 2).clamp(10, 18),
                      child: const CircularProgressIndicator(
                          strokeWidth: 2, color: AppColors.onPrimary),
                    )
                  : Text('$quantity',
                      semanticsLabel: 'Quantity $quantity',
                      style: TextStyle(
                          color: AppColors.onPrimary,
                          fontSize: fontSize,
                          fontWeight: FontWeight.w800)),
            ),
          ),
          _button(
            icon: Icons.add,
            tooltip: 'Increase quantity',
            onPressed: isUpdating ? null : onIncrease,
          ),
        ]),
      );

  Widget _button({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
  }) =>
      IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        color: AppColors.onPrimary,
        disabledColor: AppColors.onPrimary.withValues(alpha: 0.55),
        visualDensity: VisualDensity.compact,
        constraints:
            BoxConstraints.tightFor(width: buttonWidth, height: height),
        padding: EdgeInsets.zero,
        icon: Icon(icon, size: iconSize),
      );
}
