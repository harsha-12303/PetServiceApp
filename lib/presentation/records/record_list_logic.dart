/// Pure rules for drawing blueprint lists (cards and tables): what goes
/// where on a card, how each table cell is drawn, how values and prices are
/// written, and how row actions look and when they are enabled.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_tokens.dart';
import '../../core/utils/value_format.dart' show formatDate;
import '../../domain/repositories/admin_module_repository.dart';

export '../../api/records/record_utils.dart' show hasNextPage, pageSize;

const emptyCell = '—';

// ---------------------------------------------------------------- values

final _isoDate = RegExp(
    r'^\d{4}-\d{2}-\d{2}([T ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})?)?$');
final _decimal = NumberFormat('#,##,##0.##', 'en_IN');

/// Keys that hold a nested object's readable name, best first.
const _nameKeys = ['name', 'displayName', 'label', 'title', 'value', 'code'];

/// One value as text: numbers in the Indian format with at most 2 decimals,
/// Yes / No, lists joined with ", ", nested objects by their name (else
/// compact JSON), ISO dates readable, and "—" when empty.
String formatValue(Object? value) {
  if (value == null) return emptyCell;
  if (value is bool) return value ? 'Yes' : 'No';
  if (value is num) return value.isFinite ? _decimal.format(value) : emptyCell;
  if (value is String) {
    final text = value.trim();
    if (text.isEmpty) return emptyCell;
    if (_isoDate.hasMatch(text)) return formatDate(text) ?? text;
    return text;
  }
  if (value is List) {
    final parts = value.map(formatValue).where((t) => t != emptyCell);
    return parts.isEmpty ? emptyCell : parts.join(', ');
  }
  if (value is Map) {
    final name = nameOf(value);
    if (name != null) return name;
    return value.isEmpty ? emptyCell : jsonEncode(value);
  }
  final text = '$value'.trim();
  return text.isEmpty ? emptyCell : text;
}

/// A nested object's name / label (or a plain value's text), else null.
String? nameOf(Object? value) {
  if (value is Map) {
    for (final key in _nameKeys) {
      final text = nameOf(value[key]);
      if (text != null) return text;
    }
    return null;
  }
  if (value is List) {
    final parts = value.map(nameOf).nonNulls;
    return parts.isEmpty ? null : parts.join(', ');
  }
  if (value == null || value is bool) return null;
  final text = (value is num ? formatValue(value) : '$value').trim();
  return text.isEmpty ? null : text;
}

/// "₹1,29,999.5": rupees in the Indian format, at most 2 decimals.
String formatCurrencyINR(num value) => '₹${_decimal.format(value)}';

/// A number from a value that may arrive as text like "₹1,299".
num? parseAmount(Object? value) {
  if (value is num) return value.isFinite ? value : null;
  if (value is! String) return null;
  return num.tryParse(value.replaceAll(RegExp(r'[^0-9.\-]'), ''));
}

/// The value at [field] (dotted paths reach into nested objects).
Object? valueAt(Map record, String field) {
  if (record.containsKey(field)) return record[field];
  Object? value = record;
  for (final key in field.split('.')) {
    value = value is Map ? value[key] : null;
  }
  return value;
}

bool isEmptyValue(Object? value) =>
    value == null ||
    (value is String && value.trim().isEmpty) ||
    (value is List && value.isEmpty);

// ---------------------------------------------------------------- images

final _imageExtension =
    RegExp(r'\.(png|jpe?g|webp|gif|svg|avif)(\?.*)?$', caseSensitive: false);
final _imageName =
    RegExp(r'image|photo|picture|thumbnail', caseSensitive: false);
final _url = RegExp(r'^(https?:)?//|^/|^data:image/', caseSensitive: false);

/// Whether [value] is an image URL (or path) by its extension.
bool isImageUrl(Object? value) =>
    value is String && _imageExtension.hasMatch(value.trim());

bool _isImageColumnName(AdminModuleColumn column) =>
    _imageName.hasMatch(column.field) || _imageName.hasMatch(column.label);

/// The image URL in [value] for a column named like an image: any URL.
String? _columnImage(AdminModuleColumn column, Object? value) {
  final text = value is String ? value.trim() : null;
  if (text == null || text.isEmpty) return null;
  if (isImageUrl(text)) return text;
  return _isImageColumnName(column) && _url.hasMatch(text) ? text : null;
}

/// The picture column: the first column whose values are image URLs (any
/// URL when the column is named like an image), or the blueprint's image
/// column. Null when the table has none.
AdminModuleColumn? pictureColumnOf(
    List<AdminModuleColumn> columns, List<Map<String, dynamic>> records) {
  for (final column in columns) {
    if (column.isImage) return column;
    if (records
        .any((r) => _columnImage(column, valueAt(r, column.field)) != null)) {
      return column;
    }
  }
  return null;
}

/// The record's picture: its picture column's URL, else the default
/// variant's image, else the record's own image.
String? pictureOf(Map record, List<AdminModuleColumn> columns) {
  for (final column in columns) {
    final value = valueAt(record, column.field);
    final image =
        column.isImage ? _imageIn(value) : _columnImage(column, value);
    if (image != null) return image;
  }
  final variants = _variants(record);
  final variant = variants.where((v) => v['isDefault'] == true).firstOrNull;
  return (variant == null ? null : imageOf(variant)) ??
      variants.map(imageOf).nonNulls.firstOrNull ??
      imageOf(record);
}

/// An image under an image-like key of [map]: main / primary / default
/// first, then the rest; lists give their first image, objects their
/// `url`, `src` or `imageUrl`.
String? imageOf(Map map) {
  final keys = map.keys
      .whereType<String>()
      .where((key) => _imageName.hasMatch(key))
      .toList()
    ..sort((a, b) => _rank(a).compareTo(_rank(b)));
  for (final key in keys) {
    final image = _imageIn(map[key]);
    if (image != null) return image;
  }
  return null;
}

int _rank(String key) =>
    RegExp(r'main|primary|default', caseSensitive: false).hasMatch(key) ? 0 : 1;

String? _imageIn(Object? value) {
  if (value is String) {
    final text = value.trim();
    return text.isNotEmpty && (isImageUrl(text) || _url.hasMatch(text))
        ? text
        : null;
  }
  if (value is List) return value.map(_imageIn).nonNulls.firstOrNull;
  if (value is Map) {
    for (final key in const ['url', 'src', 'imageUrl']) {
      final image = _imageIn(value[key]);
      if (image != null) return image;
    }
  }
  return null;
}

List<Map> _variants(Map record) {
  final variants = record['variants'];
  return variants is List ? variants.whereType<Map>().toList() : const [];
}

// ---------------------------------------------------------------- card title

/// The record keys that make up a card title, in order.
const titlePartKeys = [
  ['brandName', 'brand'],
  ['productName', 'name', 'product'],
  ['flavour', 'flavor'],
  ['lifeStage'],
  ['petType'],
  ['categoryName', 'category'],
];

final _titleFields = {for (final keys in titlePartKeys) ...keys};

/// The card title: brand, product name, flavour, life stage, pet type and
/// category joined with spaces (duplicates removed). Without any of them,
/// the first non-image column's value.
String cardTitleOf(Map record, List<AdminModuleColumn> columns) {
  final parts = <String>[];
  for (final keys in titlePartKeys) {
    for (final key in keys) {
      final text = nameOf(record[key]);
      if (text == null) continue;
      if (!parts.any((p) => p.toLowerCase() == text.toLowerCase())) {
        parts.add(text);
      }
      break;
    }
  }
  if (parts.isNotEmpty) return parts.join(' ');
  final column = titleColumnOf(record, columns);
  return column == null ? '' : formatValue(valueAt(record, column.field));
}

/// The column the title falls back to: the first non-image column. Null
/// when the record has title parts of its own.
AdminModuleColumn? titleColumnOf(Map record, List<AdminModuleColumn> columns) {
  if (_titleFields.any((key) => nameOf(record[key]) != null)) return null;
  return columns
      .where((c) =>
          !c.isImage && _columnImage(c, valueAt(record, c.field)) == null)
      .firstOrNull;
}

// ---------------------------------------------------------------- card offer

const _sizeKeys = ['unitSize', 'size', 'packSize', 'weight', 'sizeName'];
const _unitKeys = ['unitType', 'unit', 'measureType', 'measurementUnit'];
const _mrpKeys = ['mrpPrice', 'mrp', 'maximumRetailPrice'];
const _priceKeys = ['finalPrice', 'sellingPrice', 'salePrice', 'price'];
const _discountKeys = ['discount', 'discountPercent', 'discountPercentage'];

/// Fields the offer row shows, so cards don't repeat them as extra fields.
final offerFields = {
  ..._sizeKeys,
  ..._unitKeys,
  ..._mrpKeys,
  ..._priceKeys,
  ..._discountKeys,
};

class CardOffer {
  const CardOffer({this.size, this.mrp, this.price, this.discount});

  final String? size;
  final num? mrp;
  final num? price;

  /// Whole percent; null when there is none.
  final num? discount;

  /// The big amount: the MRP, else the selling price.
  num? get main => mrp ?? price;

  /// The small amount above it: the selling price when it differs.
  num? get secondary =>
      mrp != null && price != null && price != mrp ? price : null;
}

/// Size, MRP, selling price and discount, from the default variant, else
/// the first variant with a price or MRP, else the record itself.
CardOffer cardOfferOf(Map record) {
  final variants = _variants(record);
  final variant = variants.where((v) => v['isDefault'] == true).firstOrNull ??
      variants
          .where((v) =>
              _first(v, _priceKeys, parseAmount) != null ||
              _first(v, _mrpKeys, parseAmount) != null)
          .firstOrNull;
  T? pick<T>(List<String> keys, T? Function(Object?) read) =>
      (variant == null ? null : _first(variant, keys, read)) ??
      _first(record, keys, read);

  final size = pick(_sizeKeys, nameOf);
  final unit = pick(_unitKeys, nameOf);
  final mrp = pick(_mrpKeys, parseAmount);
  final price = pick(_priceKeys, parseAmount);
  final sent = pick(_discountKeys, parseAmount);
  final discount = sent != null && sent > 0
      ? sent.round()
      : mrp != null && price != null && mrp > price && mrp > 0
          ? ((mrp - price) / mrp * 100).round()
          : null;
  return CardOffer(
    size: _sizeText(size, unit),
    mrp: mrp,
    price: price,
    discount: discount != null && discount > 0 ? discount : null,
  );
}

T? _first<T>(Map map, List<String> keys, T? Function(Object?) read) {
  for (final key in keys) {
    final value = read(map[key]);
    if (value != null) return value;
  }
  return null;
}

String? _sizeText(String? size, String? unit) {
  if (size == null) return unit;
  if (unit == null || size.toLowerCase().contains(unit.toLowerCase())) {
    return size;
  }
  return '$size $unit';
}

/// The columns listed under the title on a card: everything but the
/// picture and title columns, title parts, offer fields, and columns hidden
/// on phones.
List<AdminModuleColumn> cardExtraColumns(
  List<AdminModuleColumn> columns, {
  AdminModuleColumn? picture,
  AdminModuleColumn? title,
}) =>
    columns
        .where((c) =>
            c != picture &&
            c != title &&
            !c.isImage &&
            c.mobileDisplay != false &&
            c.showOnMobile &&
            !_titleFields.contains(c.field) &&
            !offerFields.contains(c.field.split('.').last))
        .toList(growable: false);

// ---------------------------------------------------------------- table cells

enum ColumnKind { image, code, tag, text }

final _codeName =
    RegExp(r'code|sku|hsn|slug|(^|[^a-z])id$', caseSensitive: false);
final _tagName =
    RegExp(r'type|status|stage|gender|kind|level|group', caseSensitive: false);

/// What a column holds, from its field and display name.
ColumnKind columnKindOf(AdminModuleColumn column) {
  if (column.isImage) return ColumnKind.image;
  bool any(RegExp pattern) =>
      pattern.hasMatch(column.field.split('.').last) ||
      pattern.hasMatch(column.label);
  if (any(_codeName)) return ColumnKind.code;
  if (any(_tagName)) return ColumnKind.tag;
  return ColumnKind.text;
}

/// The row's name column: the first that is not a code, tag or image one.
AdminModuleColumn? primaryColumnOf(
        List<AdminModuleColumn> columns, AdminModuleColumn? picture) =>
    columns
        .where((c) => c != picture && columnKindOf(c) == ColumnKind.text)
        .firstOrNull;

/// Tag text longer than this is drawn as plain text.
const maxTagLength = 24;

/// A stable colour for a tag's text: the same text gets the same colour on
/// every row and page.
Color tagColorOf(String text) {
  var hash = 0;
  for (final unit in text.toLowerCase().codeUnits) {
    hash = (hash * 31 + unit) & 0xFFFFFFFF;
  }
  return tagPalette[hash % tagPalette.length];
}

// ---------------------------------------------------------------- actions

const _faIcons = <String, IconData>{
  'fa-add': Icons.add_rounded,
  'fa-plus': Icons.add_rounded,
  'fa-edit': Icons.edit_outlined,
  'fa-pen': Icons.edit_outlined,
  'fa-pencil': Icons.edit_outlined,
  'fa-pencil-alt': Icons.edit_outlined,
  'fa-trash': Icons.delete_outline_rounded,
  'fa-trash-alt': Icons.delete_outline_rounded,
  'fa-eye': Icons.visibility_outlined,
  'fa-shopping-cart': Icons.shopping_cart_outlined,
  'fa-cart-shopping': Icons.shopping_cart_outlined,
  'fa-cart-plus': Icons.add_shopping_cart_rounded,
  'fa-check': Icons.check_rounded,
  'fa-times': Icons.close_rounded,
  'fa-upload': Icons.upload_rounded,
};

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

/// The icon for an action's Font Awesome name (iconName, else iconToolTip
/// or displayName); null when unknown, so it is drawn as a text pill.
IconData? actionIcon(Map action) {
  for (final key in const ['iconName', 'iconToolTip', 'displayName']) {
    final match = RegExp(r'fa-[\w-]+')
        .firstMatch(_text(action[key])?.toLowerCase() ?? '');
    if (match != null) return _faIcons[match.group(0)];
  }
  return null;
}

/// The first of displayName / iconToolTip that isn't an `fa-` name, else
/// the action name with a capital first letter.
String actionLabel(Map action) {
  for (final key in const ['displayName', 'iconToolTip']) {
    final text = _text(action[key]);
    if (text != null && !text.toLowerCase().startsWith('fa-')) return text;
  }
  final name = _text(action['action']);
  return name == null ? 'Action' : name[0].toUpperCase() + name.substring(1);
}

String _words(Map action) =>
    '${action['action'] ?? ''} ${actionLabel(action)}'.toLowerCase();

/// Red for destructive actions, green for completing ones, brand blue for
/// sending ones; null means the default (brand for pills, neutral icons).
Color? actionColor(Map action) {
  final words = _words(action);
  if (RegExp('delete|cancel|reject|remove').hasMatch(words)) return Tone.red;
  if (RegExp('receive|approve|accept|complete').hasMatch(words)) {
    return Tone.green;
  }
  if (RegExp('dispatch|send|ship').hasMatch(words)) return Brand.c600;
  return null;
}

/// Statuses that count as a draft (not yet dispatched). The backend sends
/// "READY_TO_DISPATCH" for transfers that the web panel calls drafts.
const _draftStatuses = {
  'DRAFT',
  'READYTODISPATCH',
  'READYFORDISPATCH',
  'PENDINGDISPATCH',
};

/// When the record has a status: Dispatch and Cancel only on drafts,
/// Receive only once dispatched; every other action always.
bool isActionEnabled(Map action, Map record) {
  final raw = record['status'] ??
      record['transferStatus'] ??
      record['stockTransferStatus'];
  final status =
      '${raw ?? ''}'.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  if (status.isEmpty) return true;
  final words = _words(action);
  if (words.contains('dispatch') || words.contains('cancel')) {
    return _draftStatuses.contains(status);
  }
  if (words.contains('receiv')) return status == 'DISPATCHED';
  return true;
}
