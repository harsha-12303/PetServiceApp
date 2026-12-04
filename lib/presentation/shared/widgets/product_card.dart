import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_config.dart';
import '../../../domain/entities/models.dart';

class ProductGrid extends StatelessWidget {
  const ProductGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.bottomPadding,
    this.itemHeight,
    this.maxWideCardWidth,
    this.catalogLayout = false,
    this.catalogOnPhones = false,
    this.catalogExtent,
  });

  /// Use the catalogue layout on phones too (2 per row).
  final bool catalogOnPhones;

  /// Card height for a given card width in the catalogue layout.
  final double Function(double cardWidth)? catalogExtent;

  /// Tablets and larger: the catalogue layout, 5 cards per row (fewer on
  /// narrow tablets) with height following card width. Phones keep the
  /// fixed 2-column grid.
  final bool catalogLayout;

  /// Extra space below the last row (e.g. room for a floating button).
  final double? bottomPadding;
  final double? itemHeight;
  final double? maxWideCardWidth;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isTablet = width >= 600;
          final columns = width >= 1100 ? 4 : (isTablet ? 3 : 2);
          final padding = isTablet ? 24.0 : 16.0;
          const spacing = 12.0;
          if (catalogLayout && (isTablet || catalogOnPhones)) {
            final gap = isTablet ? 16.0 : 12.0;
            final count = !isTablet
                ? 2
                : width >= 900
                    ? 5
                    : (width >= 750 ? 4 : 3);
            final cardWidth = (width - 2 * padding - (count - 1) * gap) / count;
            return GridView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                  padding, padding, padding, bottomPadding ?? padding),
              itemCount: itemCount,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: count,
                mainAxisSpacing: gap,
                crossAxisSpacing: gap,
                // Square-ish image area plus title, price and action rows.
                mainAxisExtent:
                    catalogExtent?.call(cardWidth) ?? cardWidth + 170,
              ),
              itemBuilder: itemBuilder,
            );
          }
          final wideCardWidth = maxWideCardWidth;
          final gridWidth = isTablet && wideCardWidth != null
              ? math.min(
                  1200.0,
                  columns * wideCardWidth +
                      (columns - 1) * spacing +
                      2 * padding)
              : 1200.0;
          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: gridWidth),
              child: GridView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  padding,
                  padding,
                  padding,
                  bottomPadding ?? padding,
                ),
                itemCount: itemCount,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: spacing,
                  crossAxisSpacing: spacing,
                  mainAxisExtent: itemHeight ?? (isTablet ? 320 : 330),
                ),
                itemBuilder: itemBuilder,
              ),
            ),
          );
        },
      );
}

class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.product,
    this.imageBytes,
    this.onTap,
    this.actions,
    this.imageAction,
  });

  final Product product;
  final Uint8List? imageBytes;
  final VoidCallback? onTap;
  final Widget? actions;
  final Widget? imageAction;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(12);
    return Material(
      color: AppColors.card,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.12),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SizedBox(
                  height: 180,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Center(
                        child: FittedBox(
                            fit: BoxFit.scaleDown, child: _image(context)),
                      ),
                      if (imageAction != null)
                        PositionedDirectional(
                          end: 4,
                          bottom: 4,
                          child: imageAction!,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 35,
                child: Text(
                  product.cardTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                    height: 1.15,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: Text(
                    product.unitLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 15,
                        fontWeight: FontWeight.w600),
                  ),
                ),
                if (product.price != null) ...[
                  const SizedBox(width: 4),
                  Text(
                    '\u20B9${product.price}',
                    style: const TextStyle(
                        color: AppColors.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w700),
                  ),
                ],
              ]),
              if (actions != null) ...[
                const SizedBox(height: 6),
                Align(alignment: Alignment.centerRight, child: actions),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _image(BuildContext context) {
    const size = 175.0;
    final decodeSize = (size * MediaQuery.devicePixelRatioOf(context)).round();
    final placeholder = Container(
      height: size,
      width: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.imageBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(Icons.pets_outlined,
          semanticLabel: 'Product image unavailable'),
    );
    final bytes = imageBytes;
    final url = ApiConfig.resolveImageUrl(product.mainImage);
    final ImageProvider<Object> provider;
    if (bytes != null) {
      provider = MemoryImage(bytes);
    } else if (url != null) {
      provider = NetworkImage(url);
    } else {
      return placeholder;
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image(
        image: ResizeImage.resizeIfNeeded(decodeSize, null, provider),
        width: size,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        height: size,
        fit: BoxFit.contain,
        semanticLabel: 'Product image',
        errorBuilder: (_, __, ___) => placeholder,
      ),
    );
  }
}

/// Catalogue card: discount badge, large image, title, size on the left with
/// the struck-through MRP over the price on the right, and actions at the
/// bottom right.
///
/// With no overrides it shows [product]'s own fields. [BlueprintProductCard]
/// passes [title], [meta], [sizeLabel], [footer] and the prices
/// ([overridePrices]) so only the blueprint's columns appear.
class CatalogProductCard extends StatelessWidget {
  const CatalogProductCard({
    super.key,
    required this.product,
    this.imageBytes,
    this.onTap,
    this.actions,
    this.showImage = true,
    this.title,
    this.meta,
    this.sizeLabel,
    this.footer,
    this.overridePrices = false,
    this.priceValue,
    this.mrpValue,
    this.compact = false,
  });

  final Product product;
  final Uint8List? imageBytes;
  final VoidCallback? onTap;
  final Widget? actions;
  final bool showImage;
  final String? title;

  /// Muted description line under the title (e.g. "Veg Dog Food · Pedigree").
  final String? meta;
  final String? sizeLabel;

  /// Left side of the bottom row, next to [actions] (e.g. "In Store: 3").
  final Widget? footer;
  final bool overridePrices;
  final num? priceValue;
  final num? mrpValue;
  final bool compact;

  /// Space reserved for padding and content below the image at [width].
  static double textHeight(double width,
          {bool withMeta = false,
          bool withSizeOrPrice = true,
          bool compact = false}) =>
      18 +
      (compact ? 8 : 12) +
      (width < 200 ? 40 : 60) +
      (withMeta ? 38 : 0) +
      (withSizeOrPrice ? 48 : 4) +
      44;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    final price = overridePrices ? priceValue : _asNum(product.price);
    final mrp = overridePrices ? mrpValue : _asNum(product.mrp);
    final rawPrice = overridePrices ? priceValue : product.price;
    final size = sizeLabel ?? product.unitLabel;
    final showSizeOrPrice = !compact || size.isNotEmpty || rawPrice != null;
    final off = price != null && mrp != null && mrp > 0 && price < mrp
        ? ((mrp - price) * 100 / mrp).round()
        : null;
    return Material(
      color: AppColors.card,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: radius,
            border: Border.all(color: const Color(0xFFE6EAF0)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: LayoutBuilder(builder: (context, constraints) {
              final narrow = constraints.maxWidth + 24 < 200;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (showImage)
                          _CatalogImage(
                              product: product, imageBytes: imageBytes),
                        if (off != null && off > 0)
                          Positioned(
                            left: 0,
                            top: 0,
                            child: _DiscountBadge(percent: off),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(height: compact ? 8 : 12),
                  SizedBox(
                    height: compact ? null : (narrow ? 40 : 60),
                    child: Text(
                      title ?? product.cardTitle,
                      maxLines: narrow ? 2 : 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: const Color(0xFF1F2430),
                        fontSize: narrow ? 14 : 15.5,
                        fontWeight: FontWeight.w500,
                        height: 1.25,
                      ),
                    ),
                  ),
                  if (meta != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: SizedBox(
                        height: compact ? null : 34,
                        child: Text(
                          meta!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF6B7280),
                            fontSize: 12.5,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ),
                  SizedBox(height: showSizeOrPrice ? 6 : 4),
                  if (showSizeOrPrice)
                    SizedBox(
                      height: 42,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Text(
                              size,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF3A3F4B),
                                fontSize: 14,
                              ),
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.end,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              if (off != null)
                                Text(
                                  '₹${formatRupees(mrp!)}',
                                  style: const TextStyle(
                                    color: Color(0xFF9AA0AA),
                                    fontSize: 11.5,
                                    decoration: TextDecoration.lineThrough,
                                    decorationColor: Color(0xFF9AA0AA),
                                  ),
                                ),
                              if (rawPrice != null)
                                Text(
                                  price == null
                                      ? '₹$rawPrice'
                                      : '₹${formatRupees(price)}',
                                  style: TextStyle(
                                    color: const Color(0xFF1F2430),
                                    fontSize: narrow ? 15.5 : 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  SizedBox(
                    height: 44,
                    child: Row(children: [
                      Expanded(child: footer ?? const SizedBox.shrink()),
                      if (actions != null) actions!,
                    ]),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _DiscountBadge extends StatelessWidget {
  const _DiscountBadge({required this.percent});
  final int percent;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          '$percent%\nOFF',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            height: 1.1,
          ),
        ),
      );
}

class _CatalogImage extends StatelessWidget {
  const _CatalogImage({required this.product, this.imageBytes});
  final Product product;
  final Uint8List? imageBytes;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final decodeWidth =
              (constraints.maxWidth * MediaQuery.devicePixelRatioOf(context))
                  .round();
          final placeholder = DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.imageBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Center(
              child: Icon(Icons.pets_outlined,
                  size: 40, semanticLabel: 'Product image unavailable'),
            ),
          );
          final bytes = imageBytes;
          final url = ApiConfig.resolveImageUrl(product.mainImage);
          final ImageProvider<Object> provider;
          if (bytes != null) {
            provider = MemoryImage(bytes);
          } else if (url != null) {
            provider = NetworkImage(url);
          } else {
            return placeholder;
          }
          return Image(
            image: ResizeImage.resizeIfNeeded(decodeWidth, null, provider),
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            fit: BoxFit.contain,
            semanticLabel: 'Product image',
            errorBuilder: (_, __, ___) => placeholder,
          );
        },
      );
}

num? _asNum(Object? v) => v is num
    ? v
    : num.tryParse('${v ?? ''}'.replaceAll(RegExp(r'[^0-9.]'), ''));

/// Indian digit grouping: 4528 -> "4,528", 123456 -> "1,23,456".
/// Whole amounts drop the decimals; others keep two.
String formatRupees(num value) {
  final whole = value == value.roundToDouble();
  final fixed = whole ? value.round().toString() : value.toStringAsFixed(2);
  final negative = fixed.startsWith('-');
  final parts = (negative ? fixed.substring(1) : fixed).split('.');
  var digits = parts.first;
  var grouped = digits;
  if (digits.length > 3) {
    grouped = ',${digits.substring(digits.length - 3)}';
    digits = digits.substring(0, digits.length - 3);
    while (digits.length > 2) {
      grouped = ',${digits.substring(digits.length - 2)}$grouped';
      digits = digits.substring(0, digits.length - 2);
    }
    grouped = '$digits$grouped';
  }
  final decimals = parts.length > 1 ? '.${parts[1]}' : '';
  return '${negative ? '-' : ''}$grouped$decimals';
}
