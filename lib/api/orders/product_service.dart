import '../api_client.dart';
import '../blueprint/blueprint_models.dart';
import '../records/record_utils.dart';

/// Keys a 13-digit UPC may live under. Cart operations use the UPC.
const upcKeys = ['upc', 'UPC', 'upcCode', 'upc_code'];

/// The UPC of a product row: its own, else the default variant's, else the
/// first variant's that has one.
String? upcOf(Map record) {
  final own = firstIdIn(record, upcKeys);
  if (own != null) return own;
  final variants = record['variants'];
  if (variants is! List) return null;
  final maps = variants.whereType<Map>().toList();
  final defaults = maps.where((v) =>
      v['isDefault'] == true || '${v['isDefault']}'.toLowerCase() == 'true');
  for (final v in [...defaults, ...maps]) {
    final upc = firstIdIn(v, upcKeys);
    if (upc != null) return upc;
  }
  return null;
}

String? firstIdIn(Map map, List<String> keys) {
  for (final k in keys) {
    final v = map[k];
    if (v != null && '$v'.trim().isNotEmpty) return '$v'.trim();
  }
  return null;
}

final _idPlaceholder =
    RegExp(r'\{(upc|recordId|id)\}', caseSensitive: false);

/// Fills the first `{upc}` / `{recordId}` / `{id}` placeholder with the
/// url-encoded [upc].
String fillUpcPlaceholder(String dataApi, String upc) =>
    dataApi.replaceFirst(_idPlaceholder, Uri.encodeComponent(upc));

class ProductService {
  ProductService(this._client);
  final ApiClient _client;

  /// Runs the row's "view" action (usually `display: false`, triggered when a
  /// product card is tapped). Returns the product with its variants.
  Future<Map<String, dynamic>?> fetchProductDetails(
    BlueprintAction viewAction,
    Map<String, dynamic> record,
  ) async {
    final dataApi = viewAction.dataApi;
    if (dataApi == null) throw StateError('The view action has no dataApi.');
    final upc = upcOf(record);
    if (upc == null) throw StateError('This product has no UPC.');
    final path = _client.env.resolveApiPath(fillUpcPlaceholder(dataApi, upc));
    return unwrapRecord(await _client.get(path));
  }

  /// The row action that opens a product, if the blueprint has one.
  static BlueprintAction? viewActionOf(TableBlueprint table) {
    for (final a in table.rowActions) {
      if (a.isView && a.dataApi != null) return a;
    }
    return null;
  }
}
