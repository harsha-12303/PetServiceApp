/// Formats [value] as rupees with Indian (en-IN) digit grouping,
/// e.g. 1485 → ₹1,485 and 123456.5 → ₹1,23,456.50.
String formatInr(num value) {
  final negative = value < 0;
  final whole = value == value.roundToDouble();
  final fixed = value.abs().toStringAsFixed(whole ? 0 : 2);
  final parts = fixed.split('.');
  final digits = parts.first;
  String grouped;
  if (digits.length <= 3) {
    grouped = digits;
  } else {
    final head = digits.substring(0, digits.length - 3);
    final tail = digits.substring(digits.length - 3);
    final buffer = StringBuffer();
    final offset = head.length % 2;
    for (var i = 0; i < head.length; i++) {
      if (i > 0 && (i - offset) % 2 == 0) buffer.write(',');
      buffer.write(head[i]);
    }
    grouped = '$buffer,$tail';
  }
  final decimals = parts.length > 1 ? '.${parts[1]}' : '';
  return '${negative ? '-' : ''}₹$grouped$decimals';
}
