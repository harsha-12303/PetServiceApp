/// One formatter for backend values, shared by every list, card and detail
/// view: nested objects, lists, booleans and dates are shown generically,
/// and empty values as "—".
library;

const emptyValue = '—';

final _isoDate = RegExp(
    r'^\d{4}-\d{2}-\d{2}([T ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})?)?$');
final _imagePath =
    RegExp(r'\.(png|jpe?g|gif|webp|bmp|svg)(\?.*)?$', caseSensitive: false);

/// Keys that usually hold an object's readable name, tried first.
const _labelKeys = ['displayName', 'name', 'label', 'title', 'code', 'value'];

String formatCellValue(Object? value) {
  if (value == null) return emptyValue;
  if (value is bool) return value ? 'Yes' : 'No';
  if (value is num) return _number(value);
  if (value is String) {
    final text = value.trim();
    if (text.isEmpty) return emptyValue;
    final lower = text.toLowerCase();
    if (lower == 'true') return 'Yes';
    if (lower == 'false') return 'No';
    if (_isoDate.hasMatch(text)) return formatDate(text) ?? text;
    return text;
  }
  if (value is Map) {
    for (final key in _labelKeys) {
      final label = value[key];
      if (label != null && label is! Map && label is! List) {
        final text = formatCellValue(label);
        if (text != emptyValue) return text;
      }
    }
    final parts = [
      for (final entry in value.values)
        if (entry != null && entry is! Map && entry is! List)
          formatCellValue(entry),
    ].where((text) => text != emptyValue);
    return parts.isEmpty ? emptyValue : parts.join(', ');
  }
  if (value is List) {
    final parts =
        value.map(formatCellValue).where((text) => text != emptyValue);
    return parts.isEmpty ? emptyValue : parts.join(', ');
  }
  final text = value.toString().trim();
  return text.isEmpty ? emptyValue : text;
}

/// "4 Dec 2026", or "4 Dec 2026 · 14:05" when the value has a time.
String? formatDate(String raw) {
  final date = DateTime.tryParse(raw.trim());
  if (date == null) return null;
  final local = date.isUtc || raw.contains(RegExp(r'Z|[+-]\d{2}:?\d{2}$'))
      ? date.toLocal()
      : date;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final day = '${local.day} ${months[local.month - 1]} ${local.year}';
  if (!raw.contains(RegExp(r'[T ]\d{2}:\d{2}'))) return day;
  String two(int n) => n.toString().padLeft(2, '0');
  return '$day · ${two(local.hour)}:${two(local.minute)}';
}

String _number(num value) {
  if (!value.isFinite) return emptyValue;
  if (value == value.roundToDouble()) return value.toInt().toString();
  return value.toString();
}

/// Whether [value] looks like an image URL or path.
bool isImageValue(Object? value) {
  if (value is! String) return false;
  final text = value.trim();
  if (text.isEmpty) return false;
  if (text.startsWith('data:image/')) return true;
  return _imagePath.hasMatch(text) &&
      (text.startsWith('http') || text.startsWith('/') || !text.contains(' '));
}
