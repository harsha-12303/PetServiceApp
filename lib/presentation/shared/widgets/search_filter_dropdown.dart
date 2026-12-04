import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

/// Keeps the menu attached to the filter field when a selection changes.
class SearchFilterDropdown extends StatelessWidget {
  const SearchFilterDropdown({
    super.key,
    required this.options,
    required this.value,
    required this.decoration,
    required this.onChanged,
    this.emptyLabel = 'All',
  });

  final Map<String, String> options;
  final String? value;
  final InputDecoration decoration;
  final ValueChanged<String>? onChanged;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    final choices = {'': emptyLabel, ...options};
    final selected = choices.containsKey(value) ? value! : '';
    final enabled = onChanged != null;
    final radius = BorderRadius.circular(14);
    final height = math.min(240.0, MediaQuery.sizeOf(context).height * 0.36);
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final itemStyle = MenuItemButton.styleFrom(
        minimumSize: Size(width, 48),
        foregroundColor: AppColors.text,
      );
      return MenuAnchor(
        animated: true,
        alignmentOffset: const Offset(0, 4),
        crossAxisUnconstrained: false,
        style: MenuStyle(
          alignment: AlignmentDirectional.bottomStart,
          minimumSize: WidgetStatePropertyAll(Size(width, 0)),
          maximumSize: WidgetStatePropertyAll(Size(width, height)),
          padding:
              const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 4)),
          backgroundColor: const WidgetStatePropertyAll(AppColors.card),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: radius)),
        ),
        menuChildren: [
          for (final choice in choices.entries)
            MenuItemButton(
              style: itemStyle,
              requestFocusOnHover: false,
              trailingIcon: choice.key == selected
                  ? const Icon(Icons.check_rounded,
                      size: 18, color: AppColors.primary)
                  : null,
              onPressed: enabled ? () => onChanged!(choice.key) : null,
              child: Text(choice.value,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
        ],
        builder: (context, controller, child) => InkWell(
          borderRadius: radius,
          onTap: !enabled
              ? null
              : () {
                  if (controller.isOpen) {
                    controller.close();
                  } else {
                    controller.open();
                  }
                },
          child: InputDecorator(
            decoration: decoration.copyWith(enabled: enabled),
            isFocused: controller.isOpen,
            child: Row(children: [
              Expanded(
                child: Text(choices[selected]!,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              Icon(controller.isOpen
                  ? Icons.arrow_drop_up
                  : Icons.arrow_drop_down),
            ]),
          ),
        ),
      );
    });
  }
}
