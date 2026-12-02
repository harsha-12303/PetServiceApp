import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../api/api_exception.dart' show extractErrorMessage;
import '../../core/errors/app_exception.dart';
import '../../core/network/api_config.dart';
import '../../domain/entities/store_checkout.dart';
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

  /// dataApi of a header action that mentions "cart" in its name, label or
  /// icon (e.g. `"iconName": "fa-shopping-cart"`).
  String? _headerCartDataApi() {
    for (final action in _configuration?.actions ?? const <Map>[]) {
      final mentionsCart = ['action', 'displayName', 'iconName', 'iconToolTip']
          .any((key) => '${action[key] ?? ''}'.toLowerCase().contains('cart'));
      final path = action['dataApi'];
      if (mentionsCart && path is String && path.trim().isNotEmpty) {
        return path;
      }
    }
    return null;
  }

  Uri _endpoint(String? path, String fallback, {String? upc}) {
    final base = Uri.parse(ApiConfig.baseUrl);
    var value = (path ?? fallback)
        .trim()
        .replaceAll('{version}', ApiConfig.platformVersion);
    if (upc != null) {
      // Products and cart lines are keyed by UPC.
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
      ...endpoint.queryParameters,
      ...filters,
    });
    final response = await _request('GET', uri, bearerToken);
    Object? payload;
    try {
      payload = response.body.isEmpty ? null : jsonDecode(response.body);
    } on FormatException {
      throw const AppException(
          'The product data returned by the server is invalid.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (payload is Map && payload['detail'] is String) {
        throw AppException(payload['detail'] as String);
      }
      throw AppException(
          'Could not load products (HTTP ${response.statusCode}).');
    }
    if (payload is List) {
      return payload;
    }
    if (payload is Map && payload['records'] is List) {
      return payload['records'] as List;
    }
    throw const AppException('The server returned an invalid product list.');
  }

  Future<List<dynamic>> getBrands(String bearerToken) async {
    final uri = Uri.parse(
      '${ApiConfig.baseUrl}/catalog/platform/${ApiConfig.platformVersion}/api/brands',
    ).replace(queryParameters: const {'size': '50', 'page': '0'});
    final response = await _request('GET', uri, bearerToken);
    Object? payload;
    try {
      payload = response.body.isEmpty ? null : jsonDecode(response.body);
    } on FormatException {
      throw const AppException(
          'The brand data returned by the server is invalid.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AppException(
          'Could not load brands (HTTP ${response.statusCode}).');
    }
    if (payload is List) {
      return payload;
    }
    if (payload is Map && payload['records'] is List) {
      return payload['records'] as List;
    }
    if (payload is Map && payload['data'] is List) {
      return payload['data'] as List;
    }
    throw const AppException('The server returned an invalid brand list.');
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

  Future<void> addToCart({
    required String bearerToken,
    required String upc,
    required int quantity,
  }) async {
    final uri = _endpoint(
      _actionEndpoint('addToCart', 'createApi'),
      '/orders/platform/{version}/api/cart',
    );
    final response = await _request(
      'POST',
      uri,
      bearerToken,
      body: {'upc': upc, 'quantity': quantity},
    );
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    try {
      final payload = jsonDecode(response.body);
      if (payload is Map && payload['detail'] is String) {
        throw AppException(payload['detail'] as String);
      }
    } on FormatException {
      // Fall through to a status-based message.
    }
    throw AppException(
        'Could not add the product to cart (HTTP ${response.statusCode}).');
  }

  Future<void> removeFromCart({
    required String bearerToken,
    required String upc,
  }) async {
    final uri = _endpoint(
      _actionEndpoint('removeFromCart', 'deleteApi'),
      // Removes the whole line; {recordId} is the item's UPC.
      '/orders/api/storecart/{recordId}',
      upc: upc,
    );
    final response = await _request('DELETE', uri, bearerToken);
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    try {
      final payload = jsonDecode(response.body);
      if (payload is Map && payload['detail'] is String) {
        throw AppException(payload['detail'] as String);
      }
    } on FormatException {
      // Fall through to a status-based message.
    }
    throw AppException(
        'Could not remove the product from cart (HTTP ${response.statusCode}).');
  }

  Future<List<dynamic>> getCartItems(String bearerToken) async {
    final payload = await _getCartPayload(bearerToken);
    final records = _cartRecords(payload);
    if (records != null) return records;
    throw const AppException('The server returned an invalid cart.');
  }

  Future<StoreCheckoutResult> placeOrder({
    required String bearerToken,
    required String name,
    required String mobileNumber,
    StorePaymentMode paymentMode = StorePaymentMode.cash,
  }) async {
    final payload = await _getCartPayload(bearerToken);
    final cartId = _cartId(payload);
    if (cartId == null) {
      throw const AppException('The server did not return a cart ID.');
    }
    if (_cartRecords(payload)?.isEmpty == true) {
      throw const AppException('Your cart is empty.');
    }
    final response = await _request(
      'POST',
      _checkoutBase().resolve('/orders/api/storecart/checkout'),
      bearerToken,
      body: {
        'cartId': cartId,
        'name': name,
        'mobileNumber': mobileNumber,
        'paymentMode': paymentMode.apiValue,
      },
    );
    final reply = _decodeOrNull(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AppException(extractErrorMessage(reply, response.statusCode));
    }
    return _checkoutResult(reply);
  }

  /// GET /orders/api/orders/{orderNumber}/payment-status and returns the
  /// order's payment status (e.g. "PAID").
  Future<String?> getOrderPaymentStatus({
    required String bearerToken,
    required String key,
  }) async {
    final response = await _request(
      'GET',
      _checkoutBase().resolve(
          '/orders/api/orders/${Uri.encodeComponent(key)}/payment-status'),
      bearerToken,
    );
    final payload = _decodeOrNull(response.body);
    final status = response.statusCode;
    if (const {400, 404, 405, 422}.contains(status)) {
      throw OrderLookupRejected(extractErrorMessage(payload, status), status);
    }
    if (status < 200 || status >= 300) {
      throw AppException(extractErrorMessage(payload, status));
    }
    // The body may be a bare status: "PAID" (JSON string) or PAID (text).
    if (payload is String) return _text(payload);
    if (payload == null && !response.body.trimLeft().startsWith('{')) {
      return _text(response.body);
    }
    if (payload is Map && payload['data'] is String) {
      return _text(payload['data']);
    }
    final order = _unwrapOrder(payload);
    if (order == null) return null;
    final payment = order['payment'];
    final paidFlag = order['paid'] ?? order['isPaid'];
    return _text(order['paymentStatus']) ??
        _text(order['payment_status']) ??
        (payment is Map
            ? _text(payment['status']) ?? _text(payment['paymentStatus'])
            : _text(payment)) ??
        _text(order['status']) ??
        (paidFlag == true ? 'PAID' : null);
  }

  /// POST /orders/api/orders/{orderNumber}/cancel-payment (no body).
  Future<void> cancelPayment({
    required String bearerToken,
    required String orderNumber,
  }) async {
    final response = await _request(
      'POST',
      _checkoutBase().resolve(
          '/orders/api/orders/${Uri.encodeComponent(orderNumber)}/cancel-payment'),
      bearerToken,
    );
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    throw AppException(extractErrorMessage(
        _decodeOrNull(response.body), response.statusCode));
  }

  Uri _checkoutBase() {
    final base = Uri.tryParse(ApiConfig.checkoutBaseUrl);
    if (base == null ||
        !const {'http', 'https'}.contains(base.scheme) ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty) {
      throw const AppException('The checkout server URL is invalid.');
    }
    return base;
  }

  static Object? _decodeOrNull(String body) {
    if (body.trim().isEmpty) return null;
    try {
      return jsonDecode(body);
    } on FormatException {
      return null;
    }
  }

  static String? _text(Object? value) {
    if (value == null) return null;
    final text = '$value'.trim();
    return text.isEmpty ? null : text;
  }

  static num? _number(Object? value) =>
      value is num ? value : num.tryParse('${value ?? ''}'.trim());

  /// Unwraps `{data: …}`, `{record: …}` and `{records: [ … ]}` envelopes.
  static Map? _unwrapOrder(Object? payload) {
    var current = payload;
    for (var depth = 0; depth < 4; depth++) {
      if (current is List) {
        current = current.isEmpty ? null : current.first;
        continue;
      }
      if (current is! Map) return null;
      if (current.containsKey('paymentStatus') ||
          current.containsKey('payment_status') ||
          current.containsKey('payment')) {
        return current;
      }
      final inner = current['data'] ?? current['record'] ?? current['records'];
      if (inner is! Map && inner is! List) return current;
      current = inner;
    }
    return current is Map ? current : null;
  }

  static StoreCheckoutResult _checkoutResult(Object? reply) {
    final root = reply is Map ? reply : const {};
    final scopes = <Map>[
      root,
      if (root['data'] is Map) root['data'] as Map,
      if (root['order'] is Map) root['order'] as Map,
    ];

    String? first(List<String> keys) {
      for (final scope in scopes) {
        for (final key in keys) {
          final value = _text(scope[key]);
          if (value != null) return value;
        }
      }
      return null;
    }

    final lookupKeys = <String>[];
    for (final scope in scopes) {
      for (final key in const ['orderId', 'id', '_id', 'orderNumber', 'orderNo']) {
        final value = _text(scope[key]);
        if (value != null && !lookupKeys.contains(value)) lookupKeys.add(value);
      }
    }

    return StoreCheckoutResult(
      orderNumber:
          first(const ['orderNumber', 'orderNo', 'orderCode', 'orderId', 'id']),
      paymentMode: StorePaymentMode.tryParse(first(const ['paymentMode'])),
      upiQr: _upiQr(root['upiQr'] ??
          (root['data'] is Map ? (root['data'] as Map)['upiQr'] : null)),
      lookupKeys: lookupKeys,
    );
  }

  static UpiQr? _upiQr(Object? value) {
    if (value is! Map) return null;
    final imageUrl = _text(value['imageUrl']) ??
        _text(value['image']) ??
        _text(value['qrImageUrl']) ??
        _text(value['url']);
    if (imageUrl == null) return null;
    final now = DateTime.now();
    final seconds = _number(value['expiresInSeconds']);
    DateTime? deadline;
    int? totalSeconds;
    if (seconds != null && seconds > 0) {
      // Relative expiry is immune to device clock skew.
      deadline = now.add(Duration(milliseconds: (seconds * 1000).round()));
      totalSeconds = seconds.round();
    } else if (DateTime.tryParse('${value['expiresAt'] ?? ''}')
        case final expiresAt?) {
      deadline = expiresAt.toLocal();
      final left = deadline.difference(now).inSeconds;
      totalSeconds = left > 0 ? left : null;
    }
    return UpiQr(
      imageUrl: imageUrl,
      amount: _number(value['amount']),
      deadline: deadline,
      totalSeconds: totalSeconds,
    );
  }

  String? _cartId(Object? payload) {
    if (payload is List) {
      return payload.map(_cartId).whereType<String>().firstOrNull;
    }
    if (payload is! Map) return null;
    final id = payload['cartId'];
    if (id is String && id.trim().isNotEmpty) return id.trim();
    return _cartEnvelopeKeys
        .map((key) => _cartId(payload[key]))
        .whereType<String>()
        .firstOrNull;
  }

  static const _cartEnvelopeKeys = [
    'data',
    'cart',
    'records',
    'items',
    'cartItems'
  ];

  Future<Object?> _getCartPayload(String bearerToken) async {
    final uri = _endpoint(
      _actionEndpoint('cart', 'dataApi', row: false) ?? _headerCartDataApi(),
      '/orders/platform/{version}/api/cart',
    );
    final response = await _request('GET', uri, bearerToken);
    Object? payload;
    try {
      payload = response.body.isEmpty ? null : jsonDecode(response.body);
    } on FormatException {
      throw const AppException(
          'The cart data returned by the server is invalid.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (payload is Map && payload['detail'] is String) {
        throw AppException(payload['detail'] as String);
      }
      throw AppException('Could not load cart (HTTP ${response.statusCode}).');
    }
    return payload;
  }

  List<dynamic>? _cartRecords(Object? payload) {
    if (payload is List) return payload;
    if (payload is! Map) return null;
    for (final key in const ['records', 'items', 'cartItems', 'data', 'cart']) {
      final value = payload[key];
      if (value is List) return value;
      if (value is Map) {
        final nested = _cartRecords(value);
        if (nested != null) return nested;
      }
    }
    return null;
  }
}
