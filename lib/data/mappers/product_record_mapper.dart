import '../../domain/entities/models.dart';
import 'product_image_paths.dart';

/// Keys a UPC may live under.
const upcKeys = ['upc', 'UPC', 'upcCode', 'upc_code'];

String? upcIn(Map? map) {
  if (map == null) return null;
  for (final key in upcKeys) {
    final value = map[key]?.toString().trim();
    if (value != null && value.isNotEmpty) return value;
  }
  return null;
}

/// Keys a variant id may live under (never the product's own `id`).
const variantIdKeys = ['variantId', 'varientId', 'variant_id'];

String? variantIdIn(Map? map) {
  if (map == null) return null;
  for (final key in variantIdKeys) {
    final value = map[key]?.toString().trim();
    if (value != null && value.isNotEmpty) return value;
  }
  return null;
}

/// The variant id that belongs with [upcOfRecord]: the record's own, else
/// that of the variant carrying the chosen UPC.
String? variantIdOfRecord(Map record) {
  final own = variantIdIn(record);
  if (own != null) return own;
  // A row for one pack size may nest it: {variant: {id: …}}.
  final nested = record['variant'];
  if (nested is Map) {
    final id = variantIdIn(nested) ?? nested['id']?.toString().trim();
    if (id != null && id.isNotEmpty) return id;
  }
  final upc = upcOfRecord(record);
  final variants = record['variants'];
  if (upc == null || variants is! List) return null;
  for (final v in variants.whereType<Map>()) {
    if (upcIn(v) == upc) return variantIdIn(v);
  }
  return null;
}

bool isDefaultProductVariant(Map variant) =>
    variant['isDefault']?.toString().toLowerCase() == 'true';

/// The record's own UPC, else its default variant's, else its first variant's.
String? upcOfRecord(Map record) {
  final own = upcIn(record);
  if (own != null) return own;
  final variants = record['variants'];
  if (variants is! List) return null;
  final maps = variants.whereType<Map>().toList(growable: false);
  final preferred = maps.where(isDefaultProductVariant);
  for (final v in [...preferred, ...maps]) {
    final upc = upcIn(v);
    if (upc != null) return upc;
  }
  return null;
}

Product productFromRecord(Map record, {List<String>? imageUrls}) {
  final images = imageUrls ?? ProductImagePaths.fromRecord(record);
  return Product(
    name: record['productName']?.toString() ?? 'Unnamed product',
    upc: upcOfRecord(record),
    variantId: variantIdOfRecord(record),
    mainImage: images.firstOrNull,
    imageUrls: images,
    description: record['productDetails']?.toString(),
    category: record['categoryName']?.toString(),
    brand: record['brandName']?.toString(),
    flavour: record['flavour']?.toString(),
    breedSize: record['breedSize']?.toString(),
    petType: record['petType']?.toString(),
    lifeStage: record['lifeStage']?.toString(),
    unitSize: record['unitSize']?.toString(),
    unitType: record['unitType']?.toString(),
    price: record['finalPrice'],
    mrp: record['mrpPrice'] ?? record['mrp'],
    variants: [
      if (record['variants'] is List)
        for (final v in (record['variants'] as List).whereType<Map>())
          ProductVariant(
            upc: upcIn(v),
            variantId: variantIdIn(v),
            unitSize: v['unitSize']?.toString(),
            unitType: v['unitType']?.toString(),
            price: v['finalPrice'] ?? v['price'],
            mrp: v['mrpPrice'] ?? v['mrp'],
            images: ProductImagePaths.fromRecord(v),
            isDefault: isDefaultProductVariant(v),
          ),
    ],
  );
}
