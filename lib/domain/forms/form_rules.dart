import '../repositories/admin_module_repository.dart';

/// "Brand name is required".
String requiredMessage(String label) => '$label is required';

final _alphaNumeric = RegExp(r'^[\p{L}\p{N} ]+$', unicode: true);
final _alphaDigital = RegExp(r'^[\p{L}\p{N}._-]+$', unicode: true);
final _onlyDigital = RegExp(r'^\d+$');

/// Validates a text value against a blueprint field's rules (`rules[0]`):
/// mandatory, minSize / maxSize, allowValues (alphaNumeric, alphaDigital,
/// onlyDigital), pattern / patternMessage and maxValueField. [sibling] reads another field's current
/// value, and [labelOf] its label, for maxValueField.
String? validateFormText(
  ModuleFormField field,
  String? value, {
  String? Function(String field)? sibling,
  String Function(String field)? labelOf,
}) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) {
    return field.isRequired ? requiredMessage(field.input.label) : null;
  }
  if (field.minLength case final minimum? when text.length < minimum) {
    return 'Use at least $minimum characters.';
  }
  if (field.maxLength case final maximum? when text.length > maximum) {
    return 'Use at most $maximum characters.';
  }
  switch (field.allowedValues?.trim().toLowerCase()) {
    case 'alphanumeric' when !_alphaNumeric.hasMatch(text):
      return 'Use only letters, digits and spaces.';
    case 'alphadigital' when !_alphaDigital.hasMatch(text):
      return 'Use only letters, digits, ".", "-" and "_".';
    case 'onlydigital' when !_onlyDigital.hasMatch(text):
      return 'Use digits only.';
  }
  if (field.pattern case final pattern?) {
    final RegExp? regex;
    try {
      regex = RegExp(pattern);
    } on FormatException {
      return null; // A malformed pattern from the server is ignored.
    }
    if (!regex.hasMatch(text)) {
      return field.patternMessage ?? 'Enter a valid ${field.input.label}.';
    }
  }
  if (field.maxValueField case final other? when sibling != null) {
    final limit = num.tryParse(sibling(other)?.trim() ?? '');
    final number = num.tryParse(text);
    if (number == null) return 'Enter a number.';
    if (limit != null && number > limit) {
      return 'Must be at most ${labelOf?.call(other) ?? other}.';
    }
  }
  return null;
}

/// File extensions a fileUpload field accepts (`allowValues: "jpg,png"`).
List<String> allowedExtensions(ModuleFormField field) {
  final raw = field.allowedValues?.trim() ?? '';
  if (raw.isEmpty) return const [];
  return raw
      .split(',')
      .map((ext) => ext.trim().toLowerCase().replaceFirst('.', ''))
      .where((ext) => ext.isNotEmpty)
      .toList(growable: false);
}

/// Validates picked files: extension and size limit.
String? validateFiles(ModuleFormField field, List<ModuleFormFile> files) {
  final extensions = allowedExtensions(field);
  for (final file in files) {
    final dot = file.name.lastIndexOf('.');
    final ext = dot < 0 ? '' : file.name.substring(dot + 1).toLowerCase();
    if (extensions.isNotEmpty && !extensions.contains(ext)) {
      return '${file.name}: use ${extensions.join(', ')}.';
    }
    if (field.maxFileBytes case final max? when file.bytes.length > max) {
      return '${file.name} is larger than ${_size(max)}.';
    }
  }
  return null;
}

String _size(int bytes) => bytes >= 1024 * 1024
    ? '${(bytes / (1024 * 1024)).toStringAsFixed(bytes % (1024 * 1024) == 0 ? 0 : 1)}MB'
    : bytes >= 1024
        ? '${(bytes / 1024).round()}KB'
        : '${bytes}B';

/// Checkbox values arrive as true / "true" / 1 / "1".
bool isChecked(Object? value) =>
    value == true ||
    value == 1 ||
    '$value'.trim().toLowerCase() == 'true' ||
    '$value'.trim() == '1';
