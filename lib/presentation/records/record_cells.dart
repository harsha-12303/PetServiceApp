import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/network/api_config.dart';
import '../../core/theme/app_tokens.dart';
import '../../domain/repositories/admin_module_repository.dart';
import 'record_list_logic.dart';

/// An image from a URL, a relative path (resolved against the API), a list
/// of either (the first usable one), or bytes; [placeholder] otherwise.
class RecordImage extends StatelessWidget {
  const RecordImage({
    super.key,
    required this.source,
    this.cacheWidth,
    this.placeholderSize = 32,
  });

  final Object? source;
  final int? cacheWidth;
  final double placeholderSize;

  static String? urlOf(Object? source) => switch (source) {
        final String path => ApiConfig.resolveImageUrl(path),
        final List paths => paths
            .whereType<String>()
            .map(ApiConfig.resolveImageUrl)
            .nonNulls
            .firstOrNull,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final placeholder = Center(
      child: Icon(Icons.hide_image_outlined,
          size: placeholderSize, color: Tone.dimmed, semanticLabel: 'No image'),
    );
    final image = source;
    if (image is Uint8List) {
      return Image.memory(image,
          fit: BoxFit.contain,
          cacheWidth: cacheWidth,
          errorBuilder: (_, __, ___) => placeholder);
    }
    final url = urlOf(image);
    if (url == null) return placeholder;
    return Image.network(
      url,
      fit: BoxFit.contain,
      cacheWidth: cacheWidth,
      semanticLabel: 'Image',
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : const ColoredBox(color: Gray.g0),
      errorBuilder: (_, __, ___) => placeholder,
    );
  }
}

/// A 48×48 image tile for table cells.
class Thumbnail extends StatelessWidget {
  const Thumbnail({super.key, required this.source, this.size = 48});

  final Object? source;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Gray.g0,
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(color: Gray.g2),
        ),
        child: RecordImage(
          source: source,
          cacheWidth: (size * 3).round(),
          placeholderSize: size * 0.45,
        ),
      );
}

/// A light pill whose colour comes from its text (see [tagColorOf]).
class TagPill extends StatelessWidget {
  const TagPill({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final color = tagColorOf(text);
    return _Pill(
      background: color.withValues(alpha: 0.12),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Color.lerp(color, Colors.black, 0.3),
        ),
      ),
    );
  }
}

/// "● Yes" (teal) or "● No" (grey).
class BoolPill extends StatelessWidget {
  const BoolPill({super.key, required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    final color = value ? Tone.teal : Gray.g6;
    return _Pill(
      background: value ? Tone.teal.withValues(alpha: 0.12) : Gray.g1,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
            child: Text(
          value ? 'Yes' : 'No',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: value ? Color.lerp(color, Colors.black, 0.25) : Gray.g7,
          ),
        )),
      ]),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.background, required this.child});

  final Color background;
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(Radii.xl),
          ),
          child: child,
        ),
      );
}

/// A monospace chip for codes, SKUs and ids; brighter on row hover.
class CodeChip extends StatelessWidget {
  const CodeChip({super.key, required this.text, this.highlighted = false});

  final String text;
  final bool highlighted;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: highlighted ? Colors.white : Gray.g0,
            borderRadius: BorderRadius.circular(Radii.sm),
            border: Border.all(color: highlighted ? Brand.c200 : Gray.g2),
          ),
          child: Text(
            text,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'monospace',
              fontFamilyFallback: const ['UbuntuMono', 'Courier'],
              fontSize: 12.5,
              color: highlighted ? Brand.c800 : Gray.g7,
            ),
          ),
        ),
      );
}

/// One table cell, drawn by the column's kind and the value.
class CellValue extends StatelessWidget {
  const CellValue({
    super.key,
    required this.record,
    required this.column,
    this.isPrimary = false,
    this.isPicture = false,
    this.highlighted = false,
  });

  final Map<String, dynamic> record;
  final AdminModuleColumn column;

  /// The row's name column.
  final bool isPrimary;

  /// The table's picture column (falls back to the record's variant image).
  final bool isPicture;

  /// The row is hovered or pressed.
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final value = valueAt(record, column.field);
    if (isImageUrl(value) || column.isImage || isPicture) {
      // A blueprint image column was already resolved by the repository;
      // other picture columns fall back to the record's variant image.
      final source = isEmptyValue(value)
          ? (isPicture && !column.isImage ? pictureOf(record, const []) : null)
          : value;
      if (source != null || column.isImage || isPicture) {
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: Thumbnail(source: source),
        );
      }
    }
    if (value is bool) return BoolPill(value: value);
    if (isEmptyValue(value)) {
      return const Text(emptyCell, style: TextStyle(color: Tone.dimmed));
    }
    final text = formatValue(value);
    final kind = columnKindOf(column);
    if (kind == ColumnKind.code) {
      return CodeChip(text: text, highlighted: highlighted);
    }
    if (kind == ColumnKind.tag && text.length <= maxTagLength) {
      return TagPill(text: text);
    }
    return AnimatedDefaultTextStyle(
      duration: const Duration(milliseconds: 220),
      style: DefaultTextStyle.of(context).style.merge(isPrimary
          ? TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: highlighted ? Brand.c700 : Gray.g9,
            )
          : const TextStyle(
              fontSize: 14,
              color: Gray.g8,
              fontFeatures: [FontFeature.tabularFigures()],
            )),
      child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
    );
  }
}
