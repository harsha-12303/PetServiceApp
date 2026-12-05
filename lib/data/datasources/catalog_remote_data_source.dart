import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../api/api_exception.dart' show extractErrorMessage;
import '../../api/records/record_utils.dart' show collectRecords;
import '../../core/errors/app_exception.dart';
import '../../core/network/api_config.dart';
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

  Uri _endpoint(String? path, String fallback, {String? upc}) {
    final base = Uri.parse(ApiConfig.baseUrl);
    var value = (path ?? fallback)
        .trim()
        .replaceAll('{version}', ApiConfig.platformVersion);
    if (upc != null) {
      // Products are keyed by UPC.
      value = value.replaceAll(
          RegExp(r'\{(upc|recordId|id)\}', caseSensitive: false),
          Uri.encodeComponent(upc));
    }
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
        .timeout(const Duration(seconds: 20));
  }

  Future<List<dynamic>> getProducts(
    String bearerToken,
    Map<String, String> filters,
  ) async {
    final endpoint = _endpoint(
      filters.isEmpty
          ? _configuration?.dataApi
          : _configuration?.searchApi ?? _configuration?.dataApi,
      '/catalog/platform/{version}/api/product',
    );
    final uri = endpoint.replace(queryParameters: {
      'size': '50',
      ...endpoint.queryParametersAll,
      ...filters,
    });
    return _getCatalogRecords(uri, bearerToken, label: 'products');
  }

  Future<List<dynamic>> getBrands(String bearerToken) async {
    final uri = Uri.parse(
      '${ApiConfig.baseUrl}/catalog/platform/${ApiConfig.platformVersion}/api/brands',
    ).replace(queryParameters: const {'size': '50', 'page': '0'});
    return _getCatalogRecords(uri, bearerToken, label: 'brands');
  }

  Future<List<dynamic>> _getCatalogRecords(Uri uri, String bearerToken,
      {required String label}) async {
    final records = await collectRecords(uri, (page) async {
      final response = await _request('GET', page, bearerToken);
      final status = response.statusCode;
      final success = status >= 200 && status < 300;
      Object? body;
      try {
        final raw = utf8.decode(response.bodyBytes);
        if (raw.trim().isNotEmpty) body = jsonDecode(raw);
      } on FormatException {
        if (success) {
          throw AppException('The server returned invalid $label.');
        }
      }
      if (!success) {
        throw AppException(extractErrorMessage(body, status), status);
      }
      return (
        body: status == 204 ? const [] : body,
        headers: response.headers,
      );
    });
    if (records == null) {
      throw AppException('The server returned invalid $label.');
    }
    return records;
  }

  Future<Map<String, dynamic>> getProductDetail(
    String bearerToken,
    String upc,
  ) async {
    final uri = _endpoint(
      _actionEndpoint('view', 'dataApi'),
      '/catalog/platform/{version}/api/product/{upc}',
      upc: upc,
    );
    final response = await _request('GET', uri, bearerToken);
    Object? payload;
    try {
      payload = response.body.isEmpty ? null : jsonDecode(response.body);
    } on FormatException {
      throw const AppException(
          'The product details returned by the server are invalid.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (payload is Map && payload['detail'] is String) {
        throw AppException(payload['detail'] as String);
      }
      throw AppException(
          'Could not load product details (HTTP ${response.statusCode}).');
    }
    if (payload is Map && payload['data'] is Map) {
      return Map<String, dynamic>.from(payload['data'] as Map);
    }
    if (payload is Map) return Map<String, dynamic>.from(payload);
    throw const AppException('The server returned invalid product details.');
  }
}
