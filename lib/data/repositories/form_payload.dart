import 'dart:convert';

import '../../domain/forms/form_rules.dart';
import '../../domain/repositories/admin_module_repository.dart';

/// Server image URLs in a file field's value: a URL, a list of URLs, or a
/// list of `{url}` objects. Null when the value is newly picked files.
List<String>? imageUrlsIn(Object? value) {
  if (value is List<ModuleFormFile>) return null;
  if (value is String) return value.trim().isEmpty ? const [] : [value.trim()];
  if (value is List) {
    return [
      for (final item in value)
        if (item is String && item.trim().isNotEmpty)
          item.trim()
        else if (item is Map && item['url'] is String)
          (item['url'] as String).trim(),
    ];
  }
  return null;
}

/// Newly picked files in a file field's value.
List<ModuleFormFile> pickedFilesIn(Object? value) => [
      if (value is ModuleFormFile) value,
      if (value is List)
        for (final item in value)
          if (item is ModuleFormFile) item,
    ];

/// Keys the form engine adds for itself; never sent.
bool _isInternal(Object? key) => '$key'.startsWith('_');

Object? _topLevelValue(ModuleFormField field, Object? value) {
  // Read-only: the value as loaded, never its on-screen text.
  if (field.readOnly) return field.initialRaw;
  if (field.isCheckbox) return isChecked(value);
  if (field.isText) {
    final text = value?.toString().trim() ?? '';
    if (field.isPercentage && text.isNotEmpty) {
      return num.tryParse(text) ?? text;
    }
    return text;
  }
  if (value == null || (value is String && value.trim().isEmpty)) return null;
  return value;
}

Map<String, Object?> _row(ModuleFormGroup group, Map<String, Object?> row) {
  final fileFields = {
    for (final field in group.fields)
      if (field.isFile) field.input.field: field,
  };
  return {
    for (final entry in row.entries)
      if (!_isInternal(entry.key) && !fileFields.containsKey(entry.key))
        entry.key: entry.value,
    // A loaded row keeps its remaining server images: a URL, or a list
    // when the field takes several files.
    for (final MapEntry(key: name, value: field) in fileFields.entries)
      if (imageUrlsIn(row[name]) case final urls?)
        name: field.multipleFiles ? urls : urls.firstOrNull,
  };
}

Object _groupValue(ModuleFormGroup group, Object? value) {
  final rows = [
    if (value is List)
      for (final row in value)
        if (row is Map) _row(group, Map<String, Object?>.from(row)),
  ];
  if (group.isSingle) return rows.firstOrNull ?? <String, Object?>{};
  return rows;
}

/// Server images the user deleted: those the form opened with that are not
/// kept any more, top level and in group rows.
List<String> removedImages(ModuleRecordForm form, Map<String, Object?> values) {
  final kept = <String>{};
  final initial = <String>[];
  for (final field in form.fields.where((field) => field.isFile)) {
    initial.addAll(field.initialFiles);
    kept.addAll(imageUrlsIn(values[field.input.field]) ??
        [
          for (final item in values[field.input.field] as List? ?? const [])
            if (item is String) item,
        ]);
  }
  for (final group in form.groups) {
    final names = [
      for (final field in group.fields)
        if (field.isFile) field.input.field,
    ];
    if (names.isEmpty) continue;
    for (final row in group.initialRows) {
      for (final name in names) {
        initial.addAll(imageUrlsIn(row[name]) ?? const []);
      }
    }
    final rows = values[group.input.field];
    for (final row in rows is List ? rows : const []) {
      if (row is! Map) continue;
      for (final name in names) {
        final value = row[name];
        kept.addAll(imageUrlsIn(value) ??
            [
              for (final item in value is List ? value : const [])
                if (item is String) item,
            ]);
      }
    }
  }
  return [
    for (final url in initial.toSet())
      if (!kept.contains(url)) url,
  ];
}

/// The JSON body of a form without file fields. Every blueprint field is
/// sent, empty ones included: text trimmed ("" when empty), unset choices
/// as null, checkboxes as booleans, groups as a list of rows (a single
/// object for a nonrepeatableGroup).
Map<String, Object?> buildJsonPayload(
    ModuleRecordForm form, Map<String, Object?> values) {
  final groups = {for (final group in form.groups) group.input.field: group};
  final fields = {for (final field in form.fields) field.input.field: field};
  final body = <String, Object?>{
    for (final entry in values.entries)
      if (!_isInternal(entry.key) &&
          !groups.containsKey(entry.key) &&
          !fields.containsKey(entry.key))
        entry.key: entry.value,
    for (final field in form.fields)
      if (!field.isFile)
        field.input.field: _topLevelValue(field, values[field.input.field]),
    for (final group in form.groups)
      if (!group.readOnly)
        group.input.field: _groupValue(group, values[group.input.field]),
  };
  final removed = removedImages(form, values);
  if (removed.isNotEmpty) body['removeImages'] = removed;
  return body;
}

/// A multipart/form-data body: text parts and file parts, in order.
class MultipartPayload {
  const MultipartPayload(this.fields, this.files);

  /// (part name, value). Names may repeat (e.g. `removeImages`).
  final List<(String, String)> fields;

  /// (part name, file).
  final List<(String, ModuleFormFile)> files;
}

/// The multipart body of a form with any fileUpload field:
/// - each top-level file is a part named after its field;
/// - groups go as a JSON string in the part named after the group, their
///   picked files as `group[i][field]` (or `group[field]` for a
///   nonrepeatableGroup);
/// - checkboxes as "true" / "false", text trimmed, unset choices omitted;
/// - every deleted server image as its own `removeImages` part.
MultipartPayload buildMultipartPayload(
    ModuleRecordForm form, Map<String, Object?> values) {
  final parts = <(String, String)>[];
  final files = <(String, ModuleFormFile)>[];
  final groups = {for (final group in form.groups) group.input.field: group};
  final fields = {for (final field in form.fields) field.input.field: field};

  for (final entry in values.entries) {
    if (_isInternal(entry.key) ||
        groups.containsKey(entry.key) ||
        fields.containsKey(entry.key) ||
        entry.value == null) {
      continue;
    }
    parts.add((entry.key, '${entry.value}'));
  }
  final sentNames = <String>{};
  for (final field in form.fields) {
    final name = field.input.field;
    // Fields that share a name (shown under different conditions) are one
    // value: send it once.
    if (!sentNames.add(name)) continue;
    final value = values[name];
    if (field.isFile) {
      for (final file in pickedFilesIn(value)) {
        files.add((name, file));
      }
      continue;
    }
    final sent = _topLevelValue(field, value);
    if (sent == null) continue;
    parts.add((
      name,
      sent is Map || sent is List ? jsonEncode(sent) : sent.toString(),
    ));
  }
  for (final group in form.groups) {
    if (group.readOnly) continue;
    final name = group.input.field;
    final raw = values[name];
    final rows = [
      for (final row in raw is List ? raw : const [])
        if (row is Map) Map<String, Object?>.from(row),
    ];
    final fileFields = [
      for (final field in group.fields)
        if (field.isFile) field.input.field,
    ];
    for (final (index, row) in rows.indexed) {
      for (final field in fileFields) {
        for (final file in pickedFilesIn(row[field])) {
          files.add((
            group.isSingle ? '$name[$field]' : '$name[$index][$field]',
            file,
          ));
        }
      }
    }
    parts.add((name, jsonEncode(_groupValue(group, rows))));
  }
  for (final url in removedImages(form, values)) {
    parts.add(('removeImages', url));
  }
  return MultipartPayload(parts, files);
}
