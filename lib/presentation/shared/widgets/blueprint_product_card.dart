import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../domain/repositories/admin_module_repository.dart';
import 'product_card.dart';

/// A product card laid out from the blueprint's `dataGrid`: only the columns
/// passed in [columns] are shown (the caller drops `display: false` columns,
/// and `mobileDisplay: false` ones on phones), each under its displayName.
///
/// Known fields get their place on the card; everything else falls into the
/// muted description line (text) or the stat line (numbers, e.g. "In Store: 3").
class BlueprintProductCard extends StatelessWidget {
  const BlueprintProductCard({
    super.key,
    required this.item,
    required this.columns,
    this.onTap,
    this.actions,
    this.compact = false,
  });

  final AdminProduct item;
  final List<AdminModuleColumn> columns;
  final VoidCallback? onTap;
  final Widget? actions;
  final bool compact;

  static const titleField = 'productName';
  static const priceField = 'finalPrice';
  static const mrpField = 'mrpPrice';
  static const sizeField = 'unitSize';
  static const unitField = 'unitType';
  static const _placed = {
    titleField,
    priceField,
    mrpField,
    sizeField,
    unitField,
  };

  /// Record fields that make up [Product.cardTitle], besides the name.
  static const _nameFields = {
    'brandName',
    'flavour',
    'lifeStage',
    'petType',
    'categoryName',
  };

  static double textHeight(double width, List<AdminModuleColumn> columns,
          {required bool compact}) =>
      CatalogProductCard.textHeight(
        width,
        compact: compact,
        withMeta: !compact ||
            columns.any((c) => !c.isImage && !_placed.contains(c.field)),
        withSizeOrPrice: !compact ||
            columns.any((c) =>
                c.field == sizeField ||
                c.field == unitField ||
                c.field == priceField),
      );

  @override
  Widget build(BuildContext context) {
    final record = item.record;
    final shown = {for (final c in columns) c.field};
    String? text(String field, [String? fallback]) =>
        shown.contains(field) ? _text(record[field]) ?? fallback : null;

    // Brand + product name + flavour + life stage + pet type + category.
    final named = text(titleField) != null;
    final title = (named ? item.product.cardTitle : null) ??
        columns
            .where((c) => !c.isImage && !_placed.contains(c.field))
            .map((c) => _text(record[c.field]))
            .nonNulls
            .firstOrNull ??
        '';
    final price = shown.contains(priceField)
        ? _num(record[priceField] ?? item.product.price)
        : null;
    final mrp = shown.contains(mrpField)
        ? _num(record[mrpField] ?? item.product.mrp)
        : null;
    final size = _size(text(sizeField, item.product.unitSize),
        text(unitField, item.product.unitType));

    final meta = <String>[];
    final stats = <String>[];
    for (final c in columns) {
      if (c.isImage || _placed.contains(c.field)) continue;
      // Already part of the name.
      if (named && _nameFields.contains(c.field)) continue;
      final value = record[c.field];
      final shownValue = _text(value);
      if (shownValue == null) continue;
      if (value is num || c.label.trim().endsWith(':')) {
        final label = c.label.trim();
        stats.add(
            '${label.endsWith(':') ? label : '$label:'} ${_numText(value)}');
      } else if (shownValue != title) {
        meta.add(shownValue);
      }
    }

    final hasImage = columns.any((c) => c.isImage);
    return CatalogProductCard(
      product: item.product,
      compact: compact,
      imageBytes: item.imageBytes,
      showImage: hasImage,
      title: title,
      meta: meta.isEmpty ? null : meta.join(' · '),
      sizeLabel: size ?? '',
      overridePrices: true,
      priceValue: price,
      mrpValue: mrp,
      footer: stats.isEmpty
          ? null
          : FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                stats.join('   '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.primary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              )),
      onTap: onTap,
      actions: actions,
    );
  }

  static String? _size(String? size, String? unit) {
    if (size == null) return unit;
    if (unit == null || size.toLowerCase().contains(unit.toLowerCase())) {
      return size;
    }
    return '$size $unit';
  }

  static String? _text(Object? v) {
    if (v == null) return null;
    if (v is List) {
      final joined = v.map(_text).nonNulls.join(', ');
      return joined.isEmpty ? null : joined;
    }
    if (v is Map) return null;
    final s = (v is num ? _numText(v) : '$v').trim();
    return s.isEmpty ? null : s;
  }

  static String _numText(Object? v) {
    final n = v is num ? v : num.tryParse('$v');
    if (n == null) return '$v';
    return n == n.roundToDouble() ? n.toInt().toString() : '$n';
  }

  static num? _num(Object? v) => v is num
      ? v
      : num.tryParse('${v ?? ''}'.replaceAll(RegExp(r'[^0-9.]'), ''));
}
