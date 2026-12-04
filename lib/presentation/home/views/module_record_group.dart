import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_config.dart';
import '../../../domain/repositories/admin_module_repository.dart';

class ModuleRecordDetails extends StatelessWidget {
  const ModuleRecordDetails({super.key, required this.details});

  final Map<String, String> details;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Wrap(spacing: 24, runSpacing: 10, children: [
      for (final detail in details.entries)
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(detail.key,
              style: text.labelMedium?.copyWith(color: AppColors.textMuted)),
          Text(detail.value.isEmpty ? '—' : detail.value,
              style: text.titleSmall),
        ]),
    ]);
  }
}

class ModuleRecordGroup extends StatefulWidget {
  const ModuleRecordGroup({
    super.key,
    required this.group,
    required this.enabled,
    required this.onSaved,
    this.canUpload = false,
  });

  final ModuleFormGroup group;
  final bool enabled;
  final bool canUpload;
  final ValueChanged<List<Map<String, Object?>>> onSaved;

  @override
  State<ModuleRecordGroup> createState() => _ModuleRecordGroupState();
}

class _ModuleRecordGroupState extends State<ModuleRecordGroup> {
  static const _imageTypes = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'gif': 'image/gif',
    'webp': 'image/webp',
  };
  bool _picking = false;
  bool get _enabled => widget.enabled && !widget.group.readOnly;
  late final _rows = widget.group.initialRows
      .map((row) => Map<String, Object?>.of(row))
      .toList();

  Map<String, Object?> _newRow() => {
        for (final field in widget.group.fields)
          if (field.fieldType == 'checkbox')
            field.input.field: field.initialValue == 'true'
          else if (field.initialValue?.isNotEmpty == true)
            field.input.field: field.initialValue,
      };

  String _text(Map<String, Object?> row, String field) =>
      row[field]?.toString().trim() ?? '';

  String? _validateRows() {
    final group = widget.group;
    if (_picking) return 'Wait for the selected images to finish loading.';
    if (widget.canUpload) {
      for (final row in _rows) {
        for (final field in group.fields) {
          if (field.fieldType == 'fileupload' &&
              field.isRequired &&
              _selectedFiles(row, field).isEmpty &&
              _existingUrls(row, field).isEmpty) {
            return 'Choose ${field.input.label} for every size.';
          }
        }
      }
    }
    if (_rows.length < group.minItems) {
      return 'Add at least ${group.minItems} size row(s).';
    }
    if (group.maxItems case final max? when _rows.length > max) {
      return 'Use at most $max size rows.';
    }
    if (group.uniqueBy case final field?) {
      if (_rows.map((row) => _text(row, field).toLowerCase()).toSet().length <
          _rows.length) {
        return 'Each size must have a unique ${_label(field)}.';
      }
    }
    if (group.uniqueTogether.isNotEmpty &&
        _rows
                .map((row) => group.uniqueTogether
                    .map((field) => _text(row, field).toLowerCase())
                    .join('\u0000'))
                .toSet()
                .length <
            _rows.length) {
      return 'Each size must have a unique ${group.uniqueTogether.map(_label).join(' and ')}.';
    }
    if (group.singleTrueField case final field?) {
      if (_rows.where((row) => _text(row, field) == 'true').length > 1) {
        return 'Select only one ${_label(field)}.';
      }
    }
    return null;
  }

  String _label(String name) =>
      widget.group.fields
          .where((field) => field.input.field == name)
          .map((field) => field.input.label)
          .firstOrNull ??
      name;

  bool _isPrice(ModuleFormField field) =>
      const {'mrpPrice', 'finalPrice'}.contains(field.input.field) ||
      field.maxValueField != null;

  List<Map<String, Object?>> _payload() => [
        for (final row in _rows)
          {
            ...row,
            for (final field in widget.group.fields)
              if (_isPrice(field) && _text(row, field.input.field).isNotEmpty)
                field.input.field: num.parse(_text(row, field.input.field))
              else if (field.allowedValues == 'onlyDigital' &&
                  _text(row, field.input.field).isNotEmpty)
                field.input.field: int.parse(_text(row, field.input.field))
              else if (field.fieldType == 'checkbox')
                field.input.field: _text(row, field.input.field) == 'true',
          },
      ];

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    return FormField<void>(
      validator: group.readOnly ? null : (_) => _validateRows(),
      onSaved: group.readOnly ? null : (_) => widget.onSaved(_payload()),
      builder: (state) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(group.input.label,
              style: Theme.of(context).textTheme.titleLarge),
          if (group.helperText case final text?) Text(text),
          for (final (index, row) in _rows.indexed) _buildRow(row, index),
          if (state.errorText case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (_enabled)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed:
                    group.maxItems != null && _rows.length >= group.maxItems!
                        ? null
                        : () => setState(() => _rows.add(_newRow())),
                label: Text(group.addLabel),
                icon: const Icon(Icons.add),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRow(Map<String, Object?> row, int index) {
    final group = widget.group;
    final label = '${group.isTransferReceipt ? 'Item' : 'Size'} ${index + 1}';
    final variantName =
        group.isTransferReceipt ? _text(row, 'variantName') : '';
    final editable = group.fields.map((field) => field.input.field).toSet();
    const receiptFields = {
      'upc': 'UPC',
      'qtyPending': 'Pending quantity',
      'qtyReceived': 'Received',
      'qtyRejected': 'Rejected',
      'rejectionReason': 'Rejection reason',
      'notes': 'Notes',
    };
    final details = {
      ...formRecordDetails(
        group.detailFields.where((field) =>
            !group.isTransferReceipt ||
            (!receiptFields.containsKey(field.field) &&
                (field.field != 'variantName' || variantName.isEmpty))),
        row,
      ),
      if (group.isTransferReceipt)
        for (final field in receiptFields.entries)
          if (row.containsKey(field.key) && !editable.contains(field.key))
            field.value: _text(row, field.key),
    };
    return Card.outlined(
      key: ObjectKey(row),
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                child: Text(
                  variantName.isEmpty ? label : variantName,
                  style: group.isTransferReceipt
                      ? Theme.of(context).textTheme.titleMedium
                      : null,
                ),
              ),
              if (_enabled)
                IconButton(
                  tooltip: 'Remove ${label.toLowerCase()}',
                  onPressed: _rows.length <= group.minItems
                      ? null
                      : () => setState(() => _rows.removeAt(index)),
                  icon: const Icon(Icons.delete_outline),
                ),
            ]),
            if (details.isNotEmpty) ModuleRecordDetails(details: details),
            for (final field in group.fields)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: _buildField(row, field),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildField(Map<String, Object?> row, ModuleFormField field) {
    final name = field.input.field;
    if (field.fieldType == 'checkbox') {
      return CheckboxListTile(
        title: Text(field.input.label),
        subtitle: field.helperText == null ? null : Text(field.helperText!),
        value: _text(row, name) == 'true',
        onChanged: !_enabled
            ? null
            : (value) => setState(() {
                  if (value == true && widget.group.singleTrueField == name) {
                    for (final other in _rows) {
                      other[name] = false;
                    }
                  }
                  row[name] = value == true;
                }),
      );
    }
    if (field.fieldType == 'fileupload') {
      if (widget.canUpload) return _uploadField(row, field);
      final value = row[name];
      final links = (value is List
              ? value.whereType<String>()
              : [if (value is String) value])
          .where((path) => Uri.tryParse(path)?.scheme == 'https');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(field.input.label),
          if (links.isEmpty) const Text('No image'),
          if (links.isNotEmpty)
            Wrap(
              spacing: 8,
              children: [
                for (final link in links)
                  Image.network(
                    ApiConfig.resolveImageUrl(link)!,
                    width: 64,
                    height: 64,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const SizedBox.square(
                      dimension: 64,
                      child: Icon(Icons.image_not_supported_outlined),
                    ),
                  ),
              ],
            ),
        ],
      );
    }
    final isPrice = _isPrice(field);
    final isInteger = field.allowedValues == 'onlyDigital';
    final options = field.input.options;
    if (options != null) {
      final current = _text(row, name);
      return DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue: options.containsKey(current) ? current : '',
        decoration: InputDecoration(
          labelText:
              field.isRequired ? '${field.input.label} *' : field.input.label,
          hintText: field.input.placeholder,
          helperText: field.helperText,
          helperMaxLines: 3,
        ),
        items: [
          const DropdownMenuItem(value: '', child: Text('Select')),
          for (final option in options.entries)
            DropdownMenuItem(value: option.key, child: Text(option.value)),
        ],
        onChanged: !_enabled
            ? null
            : (value) => setState(() {
                  if (value == null || value.isEmpty) {
                    row.remove(name);
                  } else {
                    row[name] = value;
                  }
                }),
        validator: (value) {
          final text = value?.trim() ?? '';
          return text.isEmpty && field.isRequired
              ? 'Select ${field.input.label}'
              : null;
        },
      );
    }
    return TextFormField(
      initialValue: _text(row, name),
      enabled: _enabled,
      keyboardType: isPrice || isInteger
          ? TextInputType.numberWithOptions(decimal: isPrice)
          : null,
      decoration: InputDecoration(
        labelText:
            field.isRequired ? '${field.input.label} *' : field.input.label,
        hintText: field.input.placeholder,
        helperText: field.helperText,
        helperMaxLines: 3,
      ),
      onChanged: (value) {
        final text = value.trim();
        if (text.isEmpty) {
          row.remove(name);
        } else {
          row[name] = text;
        }
      },
      validator: (value) {
        final text = value?.trim() ?? '';
        if (text.isEmpty) {
          return field.isRequired ? 'Enter ${field.input.label}' : null;
        }
        if (field.minLength case final min? when text.length < min) {
          return 'Use at least $min characters.';
        }
        if (field.maxLength case final max? when text.length > max) {
          return 'Use at most $max characters.';
        }
        if (isInteger &&
            (!RegExp(r'^\d+$').hasMatch(text) || int.tryParse(text) == null)) {
          return 'Enter a whole number.';
        }
        if (isPrice) {
          final price = num.tryParse(text);
          if (price == null || !price.isFinite || price < 0) {
            return 'Enter a valid price.';
          }
          if (field.maxValueField case final limit?) {
            final maximum = num.tryParse(_text(row, limit));
            if (maximum != null && price > maximum) {
              return 'Price must be at most ${_label(limit)}.';
            }
          }
        }
        return null;
      },
    );
  }

  List<ModuleFormFile> _selectedFiles(
      Map<String, Object?> row, ModuleFormField field) {
    final value = row[field.input.field];
    return value is List<ModuleFormFile> ? value : const [];
  }

  /// Images already on the server (when editing): a URL or a list of URLs.
  List<String> _existingUrls(Map<String, Object?> row, ModuleFormField field) {
    final value = row[field.input.field];
    if (value is List<ModuleFormFile>) return const [];
    if (value is String) return value.trim().isEmpty ? const [] : [value];
    if (value is List) {
      return [
        for (final item in value)
          if (item is String && item.trim().isNotEmpty)
            item
          else if (item is Map && item['url'] is String)
            item['url'] as String,
      ];
    }
    return const [];
  }

  String _fileName(String url) {
    final path = Uri.tryParse(url)?.pathSegments;
    return path == null || path.isEmpty ? url : Uri.decodeComponent(path.last);
  }

  Widget _uploadField(Map<String, Object?> row, ModuleFormField field) {
    final selected = _selectedFiles(row, field);
    final existing = _existingUrls(row, field);
    final enabled = _enabled && !_picking;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(field.input.label),
        if (existing.isNotEmpty)
          Wrap(
            spacing: 8,
            children: [
              for (final url in existing)
                InputChip(
                  avatar: const Icon(Icons.image_outlined, size: 18),
                  label: Text(_fileName(url), overflow: TextOverflow.ellipsis),
                  tooltip: 'Current image',
                  // Removing it sends the URL in `removeImages` on save.
                  onDeleted: !enabled
                      ? null
                      : () => setState(() {
                            row[field.input.field] = <String>[
                              for (final other in existing)
                                if (other != url) other,
                            ];
                          }),
                ),
            ],
          ),
        if (selected.isNotEmpty)
          Wrap(
            spacing: 8,
            children: [
              for (final file in selected)
                InputChip(
                  label: Text(file.name, overflow: TextOverflow.ellipsis),
                  onDeleted: !enabled
                      ? null
                      : () => setState(() {
                            row[field.input.field] = [
                              for (final other in selected)
                                if (other != file) other,
                            ];
                          }),
                ),
            ],
          ),
        OutlinedButton.icon(
          onPressed: enabled ? () => _pickImages(row, field) : null,
          icon: const Icon(Icons.upload_file_outlined),
          label: Text('Choose ${field.input.label}'),
        ),
      ],
    );
  }

  Future<void> _pickImages(
      Map<String, Object?> row, ModuleFormField field) async {
    final extensions =
        (field.allowedValues?.toLowerCase().split(',') ?? _imageTypes.keys)
            .map((value) => value.trim())
            .where(_imageTypes.containsKey)
            .toList();
    if (extensions.isEmpty) return;
    setState(() => _picking = true);
    String? error;
    try {
      final List<PlatformFile> files;
      if (field.multipleFiles) {
        files = await FilePicker.pickFiles(
            type: FileType.custom, allowedExtensions: extensions);
      } else {
        final file = await FilePicker.pickFile(
            type: FileType.custom, allowedExtensions: extensions);
        files = [if (file != null) file];
      }
      final selected = <ModuleFormFile>[];
      for (final file in files) {
        final extension = file.extension?.toLowerCase();
        final length = await file.length();
        final max = field.maxFileBytes;
        if (!extensions.contains(extension) ||
            length == 0 ||
            (max != null && length != null && length > max)) {
          error = '${file.name} does not meet the image type or size limit.';
          break;
        }
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty || (max != null && bytes.length > max)) {
          error = '${file.name} does not meet the image size limit.';
          break;
        }
        selected.add(ModuleFormFile(file.name, bytes, _imageTypes[extension]!));
      }
      if (mounted &&
          _enabled &&
          _rows.contains(row) &&
          error == null &&
          selected.isNotEmpty) {
        setState(() => row[field.input.field] = selected);
      }
    } on Exception {
      error = 'Could not open the selected images.';
    } finally {
      if (mounted) {
        setState(() => _picking = false);
        if (error != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error)));
        }
      }
    }
  }
}
