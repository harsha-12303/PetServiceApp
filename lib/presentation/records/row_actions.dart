import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';
import '../../domain/repositories/admin_module_repository.dart';
import 'record_list_logic.dart';

/// A record's actions: icon buttons for actions with a known Font Awesome
/// icon (tooltip / long-press shows the label), small solid pills for the
/// rest. Disabled ones do nothing and never open the row underneath.
class RowActions extends StatelessWidget {
  const RowActions({
    super.key,
    required this.actions,
    required this.isEnabled,
    required this.onRun,
    this.special,
    this.gap = 8,
    this.iconSize = 18,
    this.neutralIconColor = Gray.g7,
  });

  final List<AdminRowAction> actions;
  final bool Function(AdminRowAction action) isEnabled;
  final ValueChanged<AdminRowAction> onRun;

  /// A custom widget for an action (e.g. the cart stepper); null to draw
  /// the action normally.
  final Widget? Function(AdminRowAction action)? special;
  final double gap;
  final double iconSize;

  /// Icon colour for actions without a colour of their own.
  final Color neutralIconColor;

  @override
  Widget build(BuildContext context) {
    final children = [
      for (final action in actions)
        special?.call(action) ??
            _ActionButton(
              action: action,
              enabled: isEnabled(action),
              onRun: () => onRun(action),
              iconSize: iconSize,
              neutralIconColor: neutralIconColor,
            ),
    ];
    // Absorbs taps between and on disabled buttons so they never open the
    // row or card underneath.
    // Scales down rather than overflowing when space is short.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerEnd,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, child) in children.indexed) ...[
              if (i > 0) SizedBox(width: gap),
              child,
            ],
          ],
        ),
      ),
    );
  }

  /// The width [actions] take in a row, for sizing a table's actions column.
  static double widthOf(List<AdminRowAction> actions,
          {double gap = 8, double iconSize = 18}) =>
      actions.fold<double>(
          0,
          (width, a) =>
              width +
              (actionIcon(a.definition) == null
                  // A pill: padding plus ~7.5 px per 12 px character.
                  ? 26 + actionLabel(a.definition).length * 7.5
                  : iconSize + 16)) +
      gap * (actions.length - 1).clamp(0, 99);
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.action,
    required this.enabled,
    required this.onRun,
    required this.iconSize,
    required this.neutralIconColor,
  });

  final AdminRowAction action;
  final bool enabled;
  final VoidCallback onRun;
  final double iconSize;
  final Color neutralIconColor;

  @override
  Widget build(BuildContext context) {
    final definition = action.definition;
    final label = actionLabel(definition);
    final icon = actionIcon(definition);
    final color = actionColor(definition);
    if (icon != null) {
      final fg = color ?? neutralIconColor;
      return Opacity(
        opacity: enabled ? 1 : 0.35,
        child: IconButton(
          tooltip: label,
          onPressed: enabled ? onRun : null,
          iconSize: iconSize,
          padding: EdgeInsets.zero,
          constraints: BoxConstraints.tightFor(
              width: iconSize + 16, height: iconSize + 16),
          style: IconButton.styleFrom(
            foregroundColor: fg,
            disabledForegroundColor: fg,
            backgroundColor: Colors.transparent,
            hoverColor: fg.withValues(alpha: 0.1),
            highlightColor: fg.withValues(alpha: 0.16),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Radii.md)),
          ),
          icon: Icon(icon),
        ),
      );
    }
    final bg = color ?? Brand.c600;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: SizedBox(
        height: 28,
        child: FilledButton(
          onPressed: enabled ? onRun : null,
          style: FilledButton.styleFrom(
            backgroundColor: bg,
            foregroundColor: Colors.white,
            disabledBackgroundColor: bg,
            disabledForegroundColor: Colors.white,
            minimumSize: Size.zero,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Radii.xl)),
            textStyle:
                const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }
}
