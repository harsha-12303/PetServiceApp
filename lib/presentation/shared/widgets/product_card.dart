/// Indian digit grouping: 4528 -> "4,528", 123456 -> "1,23,456".
/// Whole amounts drop the decimals; others keep two.
String formatRupees(num value) {
  final whole = value == value.roundToDouble();
  final fixed = whole ? value.round().toString() : value.toStringAsFixed(2);
  final negative = fixed.startsWith('-');
  final parts = (negative ? fixed.substring(1) : fixed).split('.');
  var digits = parts.first;
  var grouped = digits;
  if (digits.length > 3) {
    grouped = ',${digits.substring(digits.length - 3)}';
    digits = digits.substring(0, digits.length - 3);
    while (digits.length > 2) {
      grouped = ',${digits.substring(digits.length - 2)}$grouped';
      digits = digits.substring(0, digits.length - 2);
    }
    grouped = '$digits$grouped';
  }
  final decimals = parts.length > 1 ? '.${parts[1]}' : '';
  return '${negative ? '-' : ''}$grouped$decimals';
}
