import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

/// Which device class the record form is laid out for.
enum FormDevice { phone, tablet, desktop }

/// Sizes and spacing for the create/edit record form. Phones and tablets
/// are tuned separately: phones get a compact single column, tablets a
/// centred two-column grid with roomier type and touch targets.
@immutable
class FormMetrics {
  const FormMetrics._({
    required this.device,
    required this.gutter,
    required this.maxContentWidth,
    required this.panelPadding,
    required this.panelRadius,
    required this.panelGap,
    required this.fieldGap,
    required this.columnGap,
    required this.fieldColumns,
    required this.groupColumns,
    required this.detailColumns,
    required this.minColumnWidth,
    required this.labelSize,
    required this.inputSize,
    required this.inputPadding,
    required this.sectionIcon,
    required this.sectionTitleSize,
    required this.appBarHeight,
    required this.appBarTitleSize,
    required this.buttonHeight,
    required this.thumbnail,
  });

  static const phone = FormMetrics._(
    device: FormDevice.phone,
    gutter: 12,
    maxContentWidth: double.infinity,
    panelPadding: 16,
    panelRadius: 16,
    panelGap: 12,
    fieldGap: 16,
    columnGap: 12,
    fieldColumns: 1,
    groupColumns: 1,
    detailColumns: 2,
    minColumnWidth: 140,
    labelSize: 13.5,
    inputSize: 15,
    inputPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    sectionIcon: 36,
    sectionTitleSize: 17,
    appBarHeight: 60,
    appBarTitleSize: 18,
    buttonHeight: 48,
    thumbnail: 72,
  );

  static const tablet = FormMetrics._(
    device: FormDevice.tablet,
    gutter: 24,
    maxContentWidth: 900,
    panelPadding: 24,
    panelRadius: 20,
    panelGap: 20,
    fieldGap: 20,
    columnGap: 20,
    fieldColumns: 2,
    groupColumns: 3,
    detailColumns: 3,
    minColumnWidth: 220,
    labelSize: 14.5,
    inputSize: 16,
    inputPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    sectionIcon: 42,
    sectionTitleSize: 20,
    appBarHeight: 72,
    appBarTitleSize: 22,
    buttonHeight: 52,
    thumbnail: 88,
  );

  static const desktop = FormMetrics._(
    device: FormDevice.desktop,
    gutter: 24,
    maxContentWidth: 1240,
    panelPadding: 24,
    panelRadius: 20,
    panelGap: 20,
    fieldGap: 20,
    columnGap: 20,
    fieldColumns: 2,
    groupColumns: 4,
    detailColumns: 4,
    minColumnWidth: 220,
    labelSize: 14,
    inputSize: 15,
    inputPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    sectionIcon: 42,
    sectionTitleSize: 20,
    appBarHeight: 74,
    appBarTitleSize: 23,
    buttonHeight: 48,
    thumbnail: 88,
  );

  /// Phones below 600 logical px, tablets up to 1200, desktop beyond.
  static FormMetrics forWidth(double width) => width >= 1200
      ? desktop
      : width >= 600
          ? tablet
          : phone;

  static FormMetrics of(BuildContext context) =>
      forWidth(MediaQuery.sizeOf(context).width);

  final FormDevice device;
  final double gutter;
  final double maxContentWidth;
  final double panelPadding;
  final double panelRadius;
  final double panelGap;
  final double fieldGap;
  final double columnGap;
  final int fieldColumns;
  final int groupColumns;
  final int detailColumns;
  final double minColumnWidth;
  final double labelSize;
  final double inputSize;
  final EdgeInsets inputPadding;
  final double sectionIcon;
  final double sectionTitleSize;
  final double appBarHeight;
  final double appBarTitleSize;
  final double buttonHeight;
  final double thumbnail;

  bool get isPhone => device == FormDevice.phone;

  /// Decoration for inputs whose label is drawn above them by [FormFieldShell].
  InputDecoration decoration({String? hint, String? helper}) => InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(
          color: AppColors.primary.withValues(alpha: 0.55),
          fontWeight: FontWeight.w400,
        ),
        helperText: helper,
        helperMaxLines: 4,
        errorMaxLines: 3,
        contentPadding: inputPadding,
        fillColor: AppColors.background,
      );

  TextStyle get inputStyle => TextStyle(
        fontSize: inputSize,
        fontWeight: FontWeight.w500,
        color: AppColors.text,
      );
}

const _requiredColor = Color(0xFFC62828);

/// A field with its label above the input, which reads more easily on
/// small screens than a label sitting in the input border.
class FormFieldShell extends StatelessWidget {
  const FormFieldShell({
    super.key,
    required this.label,
    required this.child,
    required this.metrics,
    this.isRequired = false,
  });

  final String label;
  final Widget child;
  final FormMetrics metrics;
  final bool isRequired;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 7),
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: label),
                if (isRequired)
                  const TextSpan(
                    text: ' *',
                    style: TextStyle(color: _requiredColor),
                  ),
              ]),
              style: TextStyle(
                fontSize: metrics.labelSize,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
                height: 1.25,
              ),
            ),
          ),
          child,
        ],
      );
}

/// One cell of a [FormFieldGrid].
class FormGridItem {
  const FormGridItem(this.child, {this.fullWidth = false, this.key});

  final Widget child;
  final bool fullWidth;
  final Key? key;
}

/// Lays fields out in up to [maxColumns] columns, never narrower than
/// [minColumnWidth]. Full-width items always take a row of their own.
class FormFieldGrid extends StatelessWidget {
  const FormFieldGrid({
    super.key,
    required this.items,
    required this.maxColumns,
    required this.minColumnWidth,
    required this.rowGap,
    required this.columnGap,
  });

  final List<FormGridItem> items;
  final int maxColumns;
  final double minColumnWidth;
  final double rowGap;
  final double columnGap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          var columns = maxColumns;
          while (columns > 1 &&
              (constraints.maxWidth - columnGap * (columns - 1)) / columns <
                  minColumnWidth) {
            columns--;
          }
          final rows = <Widget>[];
          var pending = <FormGridItem>[];
          void flush() {
            if (pending.isEmpty) return;
            final cells = pending;
            pending = [];
            rows.add(columns == 1
                ? KeyedSubtree(key: cells.single.key, child: cells.single.child)
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < columns; i++) ...[
                        if (i > 0) SizedBox(width: columnGap),
                        Expanded(
                          child: i < cells.length
                              ? KeyedSubtree(
                                  key: cells[i].key, child: cells[i].child)
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ));
          }

          for (final item in items) {
            if (item.fullWidth || columns == 1) {
              flush();
              pending = [item];
              flush();
            } else {
              pending.add(item);
              if (pending.length == columns) flush();
            }
          }
          flush();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, row) in rows.indexed) ...[
                if (index > 0) SizedBox(height: rowGap),
                row,
              ],
            ],
          );
        },
      );
}

/// Icon, title and optional subtitle at the top of a form panel.
class FormSectionHeader extends StatelessWidget {
  const FormSectionHeader({
    super.key,
    required this.title,
    required this.icon,
    required this.metrics,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final FormMetrics metrics;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Container(
            width: metrics.sectionIcon,
            height: metrics.sectionIcon,
            decoration: BoxDecoration(
              color: AppColors.primaryTint,
              borderRadius: BorderRadius.circular(metrics.sectionIcon * 0.3),
            ),
            child: Icon(icon,
                color: AppColors.primary, size: metrics.sectionIcon * 0.5),
          ),
          SizedBox(width: metrics.isPhone ? 10 : 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: metrics.sectionTitleSize,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryDark,
                    height: 1.2,
                  ),
                ),
                if (subtitle case final text?)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      text,
                      style: TextStyle(
                        fontSize: metrics.isPhone ? 12 : 13,
                        color: AppColors.primary.withValues(alpha: 0.8),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      );
}
