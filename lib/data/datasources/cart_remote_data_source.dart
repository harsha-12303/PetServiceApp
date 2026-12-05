import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../api/api_exception.dart' show extractErrorMessage;
import '../../core/errors/app_exception.dart';
import '../../core/network/api_config.dart';
import '../../core/network/session_events.dart';
import '../../domain/entities/models.dart';
import '../../domain/entities/store_checkout.dart';
import '../../domain/repositories/admin_module_repository.dart';
import '../mappers/cart_parser.dart';

/// HTTP for the cart, checkout, payment status and payment cancellation,
/// following the backend cart contract (the same one the web admin uses).
class CartRemoteDataSource {
  CartRemoteDataSource({
    http.Client? client,
    AdminModuleConfiguration? configuration,
  })  : _client = client ?? http.Client(),
        _configuration = configuration;

  final http.Client _client;
  final AdminModuleConfiguration? _configuration;

  static const timeout = Duration(seconds: 30);
  static const defaultCartApi = '/orders/platform/{version}/api/cart';

  CartRemoteDataSource forModule(AdminModuleConfiguration configuration) =>
      CartRemoteDataSource(client: _client, configuration: configuration);

  /// `CART_API`. The backend uses one path to read the cart and to change
  /// quantities. A blueprint may name it twice: its cart action's `dataApi`
  /// (read) and its add-to-cart action's `createApi` (write). Each falls
  /// back to the other, then to [defaultCartApi], so a blueprint naming
  /// only one, or neither, still uses a single path.
  String get readApi => _cartDataApi ?? _addToCartApi ?? defaultCartApi;

  /// Where quantities are POSTed and lines DELETEd (see [readApi]).
  String get writeApi => _addToCartApi ?? _cartDataApi ?? defaultCartApi;

  String? get _cartDataApi =>
      _path(_configuration?.action('cart')?['dataApi']) ?? _headerCartDataApi();

  String? get _addToCartApi =>
      _path(_configuration?.rowAction('addToCart',
          includeHidden: true)?['createApi']) ??
      _path(_configuration?.action('addToCart')?['createApi']);

  static String? _path(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  /// dataApi of a header action that mentions "cart" in its name, label or
  /// icon (e.g. `"iconName": "fa-shopping-cart"`).
  String? _headerCartDataApi() {
    for (final action in _configuration?.actions ?? const <Map>[]) {
      final mentionsCart = ['action', 'displayName', 'iconName', 'iconToolTip']
          .any((key) => '${action[key] ?? ''}'.toLowerCase().contains('cart'));
      final path = _path(action['dataApi']);
      if (mentionsCart && path != null) return path;
    }
    return null;
  }

  // ---- Cart ------------------------------------------------------------

  Future<CartSnapshot> fetchCart(String bearerToken) async {
    final reply = await _send('GET', _cartUri(readApi), bearerToken);
    return parseCart(reply);
  }

  /// [quantity] is the line's new total and must be at least 1: the POST
  /// rejects 0, so removing a line always goes through [removeLine].
  Future<void> setQuantity(
      String bearerToken, CartLineId line, int quantity) async {
    if (quantity < 1) {
      throw ArgumentError.value(
          quantity, 'quantity', 'Use removeLine to remove a cart line');
    }
    await _send('POST', _cartUri(writeApi), bearerToken,
        body: {line.field: line.value, 'quantity': quantity});
  }

  Future<void> removeLine(String bearerToken, CartLineId line) async {
    final cart = _cartUri(writeApi);
    var path = cart.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    final uri = cart.replace(
      path: '$path/${Uri.encodeComponent(line.value)}',
      query: null,
    );
    try {
      await _send('DELETE', uri, bearerToken);
    } on AppException catch (error) {
      // Already gone: that is what we wanted.
      if (error.statusCode == 404 ||
          error.message.toLowerCase().contains('not found')) {
        return;
      }
      rethrow;
    }
  }

  Uri _cartUri(String api) {
    final base = Uri.parse(ApiConfig.baseUrl);
    final value = api.replaceAll('{version}', ApiConfig.platformVersion);
    final parsed = Uri.tryParse(value);
    final uri = parsed == null ? null : base.resolveUri(parsed);
    if (uri == null ||
        uri.scheme != base.scheme ||
        uri.host != base.host ||
        uri.port != base.port ||
        uri.userInfo.isNotEmpty ||
        value.contains('{') ||
        value.contains('}')) {
      throw const AppException('The cart has an invalid API endpoint.');
    }
    return uri;
  }

  // ---- Checkout and payment ---------------------------------------------

  Future<StoreCheckoutResult> checkout({
    required String bearerToken,
    required String cartId,
    required String name,
    required String mobileNumber,
    required StorePaymentMode paymentMode,
  }) async {
    final reply = await _send(
      'POST',
      _orders('/orders/api/storecart/checkout'),
      bearerToken,
      body: {
        'cartId': cartId,
        'name': name,
        'mobileNumber': mobileNumber,
        'paymentMode': paymentMode.apiValue,
      },
    );
    return parseCheckoutResult(reply);
  }

  Future<String?> fetchPaymentStatus(String bearerToken, String key) async {
    try {
      final reply = await _send(
          'GET',
          _orders('/orders/api/orders/${Uri.encodeComponent(key)}'),
          bearerToken);
      return parsePaymentStatus(reply);
    } on AppException catch (error) {
      if (const {400, 404, 405, 422}.contains(error.statusCode)) {
        throw OrderLookupRejected(error.message, error.statusCode!);
      }
      rethrow;
    }
  }

  Future<void> cancelPayment(String bearerToken, String orderNumber) => _send(
      'POST',
      _orders(
          '/orders/api/orders/${Uri.encodeComponent(orderNumber)}/cancel-payment'),
      bearerToken);

  Uri _orders(String path) {
    final base = Uri.tryParse(ApiConfig.checkoutBaseUrl);
    if (base == null ||
        !const {'http', 'https'}.contains(base.scheme) ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty) {
      throw const AppException('The checkout server URL is invalid.');
    }
    return base.resolve(path);
  }

  // ---- Transport ---------------------------------------------------------

  /// Sends one request and returns the decoded JSON body (null when empty or
  /// not JSON). Non-2xx replies throw an [AppException] carrying the status
  /// (401 means the session expired) and the server's message.
  Future<Object?> _send(String method, Uri uri, String bearerToken,
      {Map<String, Object>? body}) async {
    final request = http.Request(method, uri)
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $bearerToken'
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(timeout);
    final reply = _decode(response);
    final status = response.statusCode;
    reportStatus(status);
    if (status < 200 || status >= 300) {
      throw AppException(extractErrorMessage(reply, status), status);
    }
    return reply;
  }

  static Object? _decode(http.Response response) {
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (text.trim().isEmpty) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }
}

// ---- Reply parsing (top level, or inside "data" or "order") --------------

List<Map> _orderScopes(Object? reply) {
  if (reply is! Map) return const [];
  final data = reply['data'];
  return [
    reply,
    if (data is Map) data,
    if (reply['order'] is Map) reply['order'] as Map,
    if (data is Map && data['order'] is Map) data['order'] as Map,
  ];
}

String? _text(Object? value) {
  if (value == null || value is Map || value is List) return null;
  final text = '$value'.trim();
  return text.isEmpty ? null : text;
}

StoreCheckoutResult parseCheckoutResult(Object? reply) {
  final scopes = _orderScopes(reply);
  String? first(List<String> keys) {
    for (final key in keys) {
      for (final scope in scopes) {
        if (_text(scope[key]) case final value?) return value;
      }
    }
    return null;
  }

  final lookupKeys = <String>[];
  for (final key in const ['orderId', 'id', '_id', 'orderNumber', 'orderNo']) {
    for (final scope in scopes) {
      final value = _text(scope[key]);
      if (value != null && !lookupKeys.contains(value)) lookupKeys.add(value);
    }
  }

  // Deeper scopes (the order itself) win over the envelope.
  final order = <String, dynamic>{
    for (final scope in scopes)
      for (final entry in scope.entries)
        if (entry.value != null) '${entry.key}': entry.value,
  };
  final data = reply is Map ? reply['data'] : null;
  final qr = _upiQr(reply is Map ? reply['upiQr'] : null) ??
      _upiQr(data is Map ? data['upiQr'] : null);
  return StoreCheckoutResult(
    orderNumber:
        first(const ['orderNumber', 'orderNo', 'orderCode', 'orderId', 'id']),
    paymentMode: StorePaymentMode.tryParse(first(const ['paymentMode'])),
    upiQr: qr,
    lookupKeys: lookupKeys,
    order: order,
    paymentConfirmed: isPaidPaymentStatus(_statusIn(scopes)),
  );
}

UpiQr? _upiQr(Object? value) {
  if (value is! Map) return null;
  final imageUrl = _text(value['imageUrl']);
  if (imageUrl == null) return null;
  final now = DateTime.now();
  final seconds = parseLooseNumber(value['expiresInSeconds']);
  DateTime? deadline;
  int? totalSeconds;
  if (seconds != null && seconds > 0) {
    // Relative expiry does not depend on the device clock.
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
    amount: parseLooseNumber(value['amount']),
    deadline: deadline,
    totalSeconds: totalSeconds,
  );
}

/// `paymentStatus`, `payment_status` or `payment.status` of an order reply.
String? parsePaymentStatus(Object? reply) => _statusIn(_orderScopes(reply));

String? _statusIn(List<Map> scopes) {
  for (final scope in scopes) {
    final payment = scope['payment'];
    final status = _text(scope['paymentStatus']) ??
        _text(scope['payment_status']) ??
        (payment is Map ? _text(payment['status']) : null);
    if (status != null) return status;
  }
  return null;
}
