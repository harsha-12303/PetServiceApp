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
  final bool isUpdating;
  final VoidCallback onIncrease;
  final VoidCallback onDecrease;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    if (quantity > 0) {
      return _ProductQuantityStepper(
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
        child: Text(label),
      ),
    );
  }
}

class _ProductQuantityStepper extends StatelessWidget {
  const _ProductQuantityStepper({
    required this.quantity,
    required this.isUpdating,
    required this.onIncrease,
    required this.onDecrease,
  });
  final int quantity;
  final bool isUpdating;
  final VoidCallback onIncrease;
  final VoidCallback onDecrease;

  @override
  Widget build(BuildContext context) => Container(
        height: 32,
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _ProductQuantityButton(
            icon: Icons.remove,
            tooltip: 'Decrease quantity',
            onPressed: isUpdating ? null : onDecrease,
          ),
          SizedBox(
            width: 26,
            child: Center(
              child: Text('$quantity',
                  style: const TextStyle(
                      color: AppColors.onPrimary, fontWeight: FontWeight.w800)),
            ),
          ),
          _ProductQuantityButton(
            icon: Icons.add,
            tooltip: 'Increase quantity',
            onPressed: isUpdating ? null : onIncrease,
          ),
        ]),
      );
}

class _ProductQuantityButton extends StatelessWidget {
  const _ProductQuantityButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        color: AppColors.onPrimary,
        disabledColor: AppColors.onPrimary,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(width: 26, height: 30),
        padding: EdgeInsets.zero,
        icon: Icon(icon, size: 16),
      );
}
