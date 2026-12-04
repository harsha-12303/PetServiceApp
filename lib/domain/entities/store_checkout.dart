import '../../core/errors/app_exception.dart';

/// How the customer pays at the store counter.
enum StorePaymentMode {
  cash('CASH'),
  online('ONLINE');

  const StorePaymentMode(this.apiValue);
  final String apiValue;

  static StorePaymentMode? tryParse(Object? value) {
    final text = '${value ?? ''}'.trim().toUpperCase();
    for (final mode in values) {
      if (mode.apiValue == text) return mode;
    }
    return null;
  }
}

/// A UPI QR returned by an ONLINE checkout.
class UpiQr {
  const UpiQr({
    required this.imageUrl,
    required this.amount,
    required this.deadline,
    required this.totalSeconds,
  });

  final String imageUrl;

  /// Amount to collect; null when the server did not send one.
  final num? amount;

  /// When the QR expires on this device's clock; null when unknown.
  final DateTime? deadline;

  /// Full validity of the QR in seconds, used to draw the countdown ring.
  final int? totalSeconds;
}

class StoreCheckoutResult {
  const StoreCheckoutResult({
    this.orderNumber,
    this.paymentMode,
    this.upiQr,
    this.lookupKeys = const [],
    this.order = const {},
    this.paymentConfirmed = false,
  });

  final String? orderNumber;

  /// Mode echoed by the server; may be null.
  final StorePaymentMode? paymentMode;
  final UpiQr? upiQr;
  final Map<String, dynamic> order;
  final bool paymentConfirmed;

  /// Keys that can identify the order in GET /orders/api/orders/{key}.
  final List<String> lookupKeys;
}

/// The server rejected an order lookup key (HTTP 400, 404, 405 or 422);
/// the key will never work and should not be tried again.
class OrderLookupRejected extends AppException {
  const OrderLookupRejected(super.message, int super.statusCode);
}

const _paidStatuses = {
  'PAID',
  'SUCCESS',
  'SUCCESSFUL',
  'CAPTURED',
  'COMPLETE',
  'COMPLETED',
};

bool isPaidPaymentStatus(String? status) =>
    status != null && _paidStatuses.contains(status.trim().toUpperCase());
