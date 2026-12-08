import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../api/api_exception.dart' show extractErrorMessage;
import '../../core/errors/app_exception.dart';
import '../../core/network/api_config.dart';
import '../../core/network/session_events.dart';
import '../../domain/repositories/admin_module_repository.dart';

class CatalogRemoteDataSource {
  CatalogRemoteDataSource(
      {http.Client? client, AdminModuleConfiguration? configuration})
      : _configuration = configuration,
        _client = client ?? http.Client();
  final http.Client _client;
  final AdminModuleConfiguration? _configuration;

  CatalogRemoteDataSource forModule(AdminModuleConfiguration configuration) =>
      CatalogRemoteDataSource(client: _client, configuration: configuration);

  String? _actionEndpoint(String action, String key, {bool row = true}) {
    final configured =
        row ? _configuration?.rowAction(action, includeHidden: true) : null;
    final path = (configured ?? _configuration?.action(action))?[key];
    return path is String && path.trim().isNotEmpty ? path : null;
  }

  Uri _endpoint(String? path, String fallback) {
    final base = Uri.parse(ApiConfig.baseUrl);
    final value = (path ?? fallback)
        .trim()
        .replaceAll('{version}', ApiConfig.platformVersion);
    final parsed = Uri.tryParse(value);
    final uri = parsed == null ? null : base.resolveUri(parsed);
    if (uri == null ||
        uri.scheme != base.scheme ||
        uri.host != base.host ||
        uri.port != base.port ||
        uri.userInfo.isNotEmpty ||
        value.contains('{') ||
        value.contains('}')) {
      throw const AppException('The order module has an invalid API endpoint.');
    }
    return uri;
  }

  Future<http.Response> _request(String method, Uri uri, String bearerToken,
      {Map<String, Object>? body}) {
    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $bearerToken';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    return _client
        .send(request)
        .then(http.Response.fromStream)
        .then((response) {
          reportStatus(response.statusCode);
          return response;
        })
        .timeout(const Duration(seconds: 20));
  }

  /// The product page's details, through the blueprint's view action.
  ///
  /// A pack size is named by its variant id or its UPC. `{variantId}`,
  /// `{recordId}` and `{id}` try the variant id first, `{upc}` the UPC
  /// first; when the server says "not found", the other id is tried.
  Future<Map<String, dynamic>> getProductDetail(
    String bearerToken, {
    String? upc,
    String? variantId,
  }) async {
    final template = _actionEndpoint('view', 'dataApi') ??
        '/catalog/platform/{version}/api/product/{upc}';
    String? clean(String? id) =>
        id == null || id.trim().isEmpty ? null : id.trim();
    final variant = clean(variantId);
    final code = clean(upc);
    if (variant == null && code == null) {
      throw const AppException(
          'This product has no variant id or UPC to look it up by.');
    }
    // First the preferred id for each placeholder, then the other one.
    String fill({required bool swap}) =>
        template.replaceAllMapped(_idPlaceholder, (match) {
          final wantsUpc = (match[1]!.toLowerCase() == 'upc') != swap;
          final id = wantsUpc ? code ?? variant : variant ?? code;
          return Uri.encodeComponent(id!);
        });
    final paths = {fill(swap: false), fill(swap: true)};
    AppException? notFound;
    for (final path in paths) {
      try {
        return await _productDetail(bearerToken, _endpoint(path, path));
      } on AppException catch (error) {
        final missing = error.statusCode == 404 ||
            error.message.toLowerCase().contains('not found');
        if (!missing) rethrow;
        notFound = error;
      }
    }
    throw notFound!;
  }

  static final _idPlaceholder = RegExp(
      r'\{(upc|recordId|id|variantId|varientId|variant_id)\}',
      caseSensitive: false);

  Future<Map<String, dynamic>> _productDetail(
      String bearerToken, Uri uri) async {
    final response = await _request('GET', uri, bearerToken);
    Object? payload;
    try {
      payload = response.body.isEmpty ? null : jsonDecode(response.body);
    } on FormatException {
      if (response.statusCode >= 200 && response.statusCode < 300) {
        throw const AppException(
            'The product details returned by the server are invalid.');
      }
    }
    final status = response.statusCode;
    if (status < 200 || status >= 300) {
      throw AppException(extractErrorMessage(payload, status), status);
    }
    if (payload is Map && payload['data'] is Map) {
      return Map<String, dynamic>.from(payload['data'] as Map);
    }
    if (payload is Map) return Map<String, dynamic>.from(payload);
    throw const AppException('The server returned invalid product details.');
  }
}
