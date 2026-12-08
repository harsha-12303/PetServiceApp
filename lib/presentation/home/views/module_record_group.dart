import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/network/api_config.dart';
import '../../../domain/forms/form_rules.dart';
import '../../../domain/repositories/admin_module_repository.dart';
import '../../shared/widgets/blueprint_dropdown.dart';
import '../../shared/widgets/searchable_option_field.dart';
import 'record_form_layout.dart';

/// Read-only label/value pairs, laid out as an even grid of tiles.
class ModuleRecordDetails extends StatelessWidget {
  const ModuleRecordDetails({
    super.key,
    required this.details,
    this.maxColumns = 2,
    this.minTileWidth = 120,
  });

  final Map<String, String> details;
  final int maxColumns;
  final double minTileWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          const gap = 10.0;
          var columns = maxColumns.clamp(1, details.length.clamp(1, 99));
          while (columns > 1 &&
              (constraints.maxWidth - gap * (columns - 1)) / columns <
                  minTileWidth) {
            columns--;
          }
          final width = ((constraints.maxWidth - gap * (columns - 1)) / columns)
              .floorToDouble();
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final detail in details.entries)
                Container(
                  width: width,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: AppColors.border.withValues(alpha: 0.6)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        detail.key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary.withValues(alpha: 0.8),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        detail.value.isEmpty ? '—' : detail.value,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.text,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      );
}

class ModuleRecordGroup extends StatefulWidget {
  const ModuleRecordGroup({
    super.key,
    required this.group,
    required this.enabled,
    required this.onSaved,
    this.canUpload = false,
    this.metrics = FormMetrics.phone,
    this.onDeleteRow,
  });

  final ModuleFormGroup group;
  final bool enabled;
  final bool canUpload;

  /// Deletes a loaded row on the server (the form's deleteApi); rows added
  /// in the form are just dropped.
  final Future<void> Function(Map<String, Object?> row)? onDeleteRow;
  final FormMetrics metrics;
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
  FormMetrics get _m => widget.metrics;
  late final List<Map<String, Object?>> _rows = _initialRows();

  /// The rows that came from the server (by identity).
  final Set<Map<String, Object?>> _loaded = Set.identity();
  final Set<Map<String, Object?>> _deleting = Set.identity();

  List<Map<String, Object?>> _initialRows() {
    final rows = [
      for (final row in widget.group.initialRows) Map<String, Object?>.of(row),
    ];
    _loaded.addAll(rows);
    // A new form starts with minItems rows (a nonrepeatableGroup with one).
    if (widget.enabled && !widget.group.readOnly) {
      while (rows.length < widget.group.minItems) {
        rows.add(_newRow());
      }
    }
    return rows;
  }

  Future<void> _removeRow(int index) async {
    final row = _rows[index];
    final delete = widget.onDeleteRow;
    if (delete == null || !_loaded.contains(row)) {
      setState(() => _rows.removeAt(index));
      return;
    }
    setState(() => _deleting.add(row));
    try {
      await delete(row);
      if (mounted) setState(() => _rows.remove(row));
    } on Exception catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(error is AppException
              ? error.message
              : 'Could not delete the row.')));
    } finally {
      if (mounted) setState(() => _deleting.remove(row));
    }
  }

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
            return 'Choose ${field.input.label} for every row.';
          }
        }
      }
    }
    if (_rows.length < group.minItems) {
      return 'Add at least ${group.minItems} row${group.minItems == 1 ? '' : 's'}.';
    }
    if (group.maxItems case final max? when _rows.length > max) {
      return 'Use at most $max row${max == 1 ? '' : 's'}.';
    }
    if (group.uniqueBy case final field?) {
      if (_rows.map((row) => _text(row, field).toLowerCase()).toSet().length <
          _rows.length) {
        return 'Each row must have a unique ${_label(field)}.';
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
      return 'Each row must have a unique ${group.uniqueTogether.map(_label).join(' and ')}.';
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
    final canAdd = group.maxItems == null || _rows.length < group.maxItems!;
    final addButton = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: Size(0, _m.buttonHeight),
        side: const BorderSide(color: AppColors.primary, width: 1.2),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
      onPressed: canAdd ? () => setState(() => _rows.add(_newRow())) : null,
      label: Text(group.addLabel),
      icon: const Icon(Icons.add),
    );
    return FormField<void>(
      validator: group.readOnly ? null : (_) => _validateRows(),
      onSaved: group.readOnly ? null : (_) => widget.onSaved(_payload()),
      builder: (state) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormSectionHeader(
            title: group.input.label,
            icon: group.isTransferReceipt
                ? Icons.inventory_2_outlined
                : Icons.straighten_outlined,
            metrics: _m,
            subtitle: group.helperText,
            trailing: group.isSingle ? null : _countBadge(),
          ),
          SizedBox(height: _m.isPhone ? 4 : 8),
          if (_rows.isEmpty) _emptyState(),
          for (final (index, row) in _rows.indexed) _buildRow(row, index),
          if (state.errorText case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(children: [
                Icon(Icons.error_outline,
                    size: 18, color: Theme.of(context).colorScheme.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontWeight: FontWeight.w600,
                      )),
                ),
              ]),
            ),
          if (_enabled && !group.isSingle) ...[
            SizedBox(height: _m.isPhone ? 12 : 16),
            if (_m.isPhone)
              addButton
            else
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: addButton,
              ),
          ],
        ],
      ),
    );
  }

  Widget _countBadge() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.primaryTint,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          widget.group.maxItems == null
              ? '${_rows.length}'
              : '${_rows.length} / ${widget.group.maxItems}',
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: AppColors.primary,
          ),
        ),
      );

  Widget _emptyState() => Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(children: [
          Icon(Icons.layers_outlined,
              color: AppColors.primary.withValues(alpha: 0.6), size: 28),
          const SizedBox(height: 6),
          Text(
            widget.group.isTransferReceipt
                ? 'No items yet'
                : 'No sizes added yet',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: AppColors.text,
            ),
          ),
        ]),
      );

  Widget _buildRow(Map<String, Object?> row, int index) {
    final group = widget.group;
    final label = group.isSingle
        ? group.input.label
        : '${group.isTransferReceipt ? 'Item' : 'Row'} ${index + 1}';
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
    final pad = _m.isPhone ? 14.0 : 18.0;
    return Container(
      key: ObjectKey(row),
      margin: EdgeInsets.only(top: _m.isPhone ? 12 : 16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: AppColors.primarySoft,
            padding: EdgeInsets.fromLTRB(pad, 8, 4, 8),
            child: Row(children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '${index + 1}',
                  style: const TextStyle(
                    color: AppColors.onPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  variantName.isEmpty ? label : variantName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: _m.isPhone ? 15 : 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
              if (_enabled && !group.isSingle)
                _deleting.contains(row)
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : IconButton(
                        tooltip: 'Remove ${label.toLowerCase()}',
                        color: const Color(0xFFB3261E),
                        onPressed: _rows.length <= group.minItems
                            ? null
                            : () => _removeRow(index),
                        icon: const Icon(Icons.delete_outline),
                      )
              else
                const SizedBox(height: 40),
            ]),
          ),
          const Divider(height: 1, color: AppColors.border),
          Padding(
            padding: EdgeInsets.all(pad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (details.isNotEmpty) ...[
                  ModuleRecordDetails(
                    details: details,
                    maxColumns: _m.detailColumns,
                  ),
                  if (group.fields.isNotEmpty) SizedBox(height: _m.fieldGap),
                ],
                FormFieldGrid(
                  maxColumns: _m.groupColumns,
                  minColumnWidth: _m.isPhone ? 140 : 190,
                  rowGap: _m.isPhone ? 14 : 18,
                  columnGap: _m.isPhone ? 12 : 16,
                  items: [
                    // Hidden fields (visibilityCriteria, or a conditional
                    // dropdown waiting for its parent) are not shown, so
                    // they are not validated either.
                    for (final field in group.fields)
                      if (field.input.isVisible(_rowValues(row)))
                        FormGridItem(
                          _buildField(row, field),
                          key: ValueKey(field.input.field),
                          fullWidth: field.fieldType == 'checkbox' ||
                              field.fieldType == 'fileupload',
                        ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// A row's values as text, for visibility rules and dependent options.
  Map<String, String> _rowValues(Map<String, Object?> row) => {
        for (final entry in row.entries)
          if (entry.value != null &&
              entry.value is! List &&
              entry.value is! Map)
            entry.key: '${entry.value}',
      };

  /// Whether any child field reacts to its siblings.
  late final bool _reactive = widget.group.fields.any((field) =>
      field.input.dependencies.isNotEmpty ||
      field.input.visibilityCriteria != null);

  /// Sets [name] in [row] and resets the fields whose options depend on
  /// it (valuesDependOnField), then re-evaluates the row.
  void _changeRow(Map<String, Object?> row, String name, String? value,
      {bool rebuild = true}) {
    if (value == null || value.isEmpty) {
      row.remove(name);
    } else {
      row[name] = value;
    }
    final changed = {name};
    var grew = true;
    while (grew) {
      grew = false;
      for (final field in widget.group.fields) {
        final child = field.input.field;
        if (!changed.contains(child) &&
            field.input.dependencies.any(changed.contains)) {
          row.remove(child);
          changed.add(child);
          grew = true;
        }
      }
    }
    if (rebuild) setState(() {});
  }

  Widget _buildField(Map<String, Object?> row, ModuleFormField field) {
    final name = field.input.field;
    Widget shell(Widget child) => FormFieldShell(
          label: field.input.label,
          isRequired: field.isRequired,
          metrics: _m,
          child: child,
        );
    if (field.fieldType == 'checkbox') {
      return Material(
        color: AppColors.primarySoft,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: CheckboxListTile(
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          dense: _m.isPhone,
          title: Text(field.input.label,
              style: TextStyle(
                fontSize: _m.labelSize + 0.5,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              )),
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
        ),
      );
    }
    if (field.fieldType == 'fileupload') {
      if (widget.canUpload) {
        return shell(_uploadField(row, field));
      }
      final value = row[name];
      final links = (value is List
              ? value.whereType<String>()
              : [if (value is String) value])
          .where((path) => Uri.tryParse(path)?.scheme == 'https');
      return shell(_imageBox(
        children: [
          for (final link in links)
            _thumbnail(
              image: Image.network(
                ApiConfig.resolveImageUrl(link)!,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) =>
                    const Icon(Icons.image_not_supported_outlined),
              ),
            ),
        ],
        empty: 'No image',
      ));
    }
    final isPrice = _isPrice(field);
    final isInteger = field.allowedValues == 'onlyDigital';
    final options = field.input.options;
    final decoration = _m.decoration(
      hint: field.input.placeholder,
      helper: field.helperText,
    );
    String? requireChoice(String? value) =>
        (value?.trim() ?? '').isEmpty && field.isRequired
            ? requiredMessage(field.input.label)
            : null;
    if (field.input.searchOptions case final search?) {
      return shell(SearchableOptionField(
        search: search,
        initialOptions: options ?? const {},
        initialValue: _text(row, name).isEmpty ? null : _text(row, name),
        decoration: decoration,
        style: _m.inputStyle,
        enabled: _enabled,
        validator: requireChoice,
        onChanged: (value) => _changeRow(row, name, value),
      ));
    }
    if (field.input.loadOptions != null) {
      final values = _rowValues(row);
      return shell(BlueprintDropdown(
        key: ValueKey((name, field.input.optionsKey(values))),
        field: field.input,
        values: values,
        decoration: decoration,
        style: _m.inputStyle,
        emptyLabel: 'Select',
        enabled: _enabled,
        onChanged: (value) => _changeRow(row, name, value),
        validator: requireChoice,
      ));
    }
    if (options != null) {
      final current = _text(row, name);
      return shell(DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue: options.containsKey(current) ? current : '',
        decoration: decoration,
        style: _m.inputStyle,
        borderRadius: BorderRadius.circular(12),
        items: [
          const DropdownMenuItem(value: '', child: Text('Select')),
          for (final option in options.entries)
            DropdownMenuItem(
                value: option.key,
                child: Text(option.value, overflow: TextOverflow.ellipsis)),
        ],
        onChanged:
            !_enabled ? null : (value) => _changeRow(row, name, value),
        validator: requireChoice,
      ));
    }
    return shell(TextFormField(
      initialValue: _text(row, name),
      enabled: _enabled,
      style: _m.inputStyle,
      textInputAction: TextInputAction.next,
      keyboardType: isPrice || isInteger
          ? TextInputType.numberWithOptions(decimal: isPrice)
          : null,
      decoration: decoration.copyWith(
        prefixText: isPrice ? '₹ ' : null,
        prefixStyle:
            isPrice ? _m.inputStyle.copyWith(color: AppColors.primary) : null,
      ),
      // Re-evaluates the row only when a sibling depends on it.
      onChanged: (value) =>
          _changeRow(row, name, value.trim(), rebuild: _reactive),
      validator: (value) {
        final text = value?.trim() ?? '';
        // mandatory, sizes, allowValues (maxValueField: prices below).
        final error = validateFormText(
          isPrice
              ? ModuleFormField(
                  input: field.input,
                  isRequired: field.isRequired,
                  minLength: field.minLength,
                  maxLength: field.maxLength,
                  allowedValues: field.allowedValues,
                )
              : field,
          text,
          sibling: (name) => _text(row, name),
          labelOf: _label,
        );
        if (error != null || text.isEmpty) return error;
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
    ));
  }

  List<ModuleFormFile> _selectedFiles(
      Map<String, Object?> row, ModuleFormField field) {
    final value = row[field.input.field];
    return value is List
        ? value.whereType<ModuleFormFile>().toList()
        : const [];
  }

  /// Images already on the server (when editing): a URL or a list of URLs.
  List<String> _existingUrls(Map<String, Object?> row, ModuleFormField field) {
    final value = row[field.input.field];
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

  /// A bordered area holding image thumbnails, or a placeholder message.
  Widget _imageBox({
    required List<Widget> children,
    required String empty,
    Widget? action,
  }) =>
      Container(
        padding: EdgeInsets.all(_m.isPhone ? 12 : 14),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (children.isEmpty)
              Row(children: [
                Icon(Icons.image_outlined,
                    color: AppColors.primary.withValues(alpha: 0.6)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(empty,
                      style: TextStyle(
                        color: AppColors.primary.withValues(alpha: 0.8),
                      )),
                ),
              ])
            else
              Wrap(spacing: 10, runSpacing: 10, children: children),
            if (action != null) ...[
              const SizedBox(height: 12),
              _m.isPhone
                  ? action
                  : Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: action,
                    ),
            ],
          ],
        ),
      );

  Widget _thumbnail({
    required Widget image,
    String? name,
    String? tooltip,
    VoidCallback? onRemove,
  }) {
    final size = _m.thumbnail;
    return SizedBox(
      width: size,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Tooltip(
                message: tooltip ?? name ?? '',
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: image,
                ),
              ),
              if (onRemove != null)
                Positioned(
                  top: -8,
                  right: -8,
                  child: Material(
                    color: const Color(0xFFB3261E),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: onRemove,
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.close, size: 16, color: Colors.white),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (name != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: AppColors.primary),
              ),
            ),
        ],
      ),
    );
  }

  /// Like the web form: the current server images under a badge, then a
  /// dashed box with the newly picked files and an Upload tile. A single
  /// image field replaces its current image; a multi-file field adds to it.
  Widget _uploadField(Map<String, Object?> row, ModuleFormField field) {
    final name = field.input.field;
    final selected = _selectedFiles(row, field);
    final existing = _existingUrls(row, field);
    final enabled = _enabled && !_picking;
    final multiple = field.multipleFiles;
    // Keeps the server images and picked files together in the row value.
    void store(List<String> urls, List<ModuleFormFile> files) =>
        setState(() => row[name] = <Object>[...urls, ...files]);
    Widget current() => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Flexible(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: multiple
                          ? const Color(0xFFD3F5E6)
                          : const Color(0xFFDDE4F0),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Current ${field.input.label}'.toUpperCase(),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: multiple
                            ? const Color(0xFF146C4A)
                            : AppColors.primary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${existing.length} image${existing.length == 1 ? '' : 's'}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ]),
              const SizedBox(height: 10),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final url in existing)
                  _thumbnail(
                    name: _fileName(url),
                    tooltip: 'Current image',
                    image: Image.network(
                      ApiConfig.resolveImageUrl(url) ?? url,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Icon(
                          Icons.image_outlined,
                          color: AppColors.primary),
                    ),
                    // Removing it sends the URL in `removeImages` on save.
                    onRemove: !enabled
                        ? null
                        : () => store([
                              for (final other in existing)
                                if (other != url) other
                            ], selected),
                  ),
              ]),
            ],
          ),
        );
    final upload = Tooltip(
      message: 'Upload ${field.input.label}',
      child: Material(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: enabled ? () => _pickImages(row, field) : null,
          child: CustomPaint(
            painter: _DashedBorder(AppColors.border, radius: 10),
            child: SizedBox.square(
              dimension: _m.thumbnail,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _picking
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_photo_alternate_outlined,
                          color: AppColors.primary),
                  const SizedBox(height: 6),
                  const Text('Upload',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      )),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (existing.isNotEmpty) ...[
          current(),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              multiple
                  ? 'New files are added to the current images.'
                  : 'A new file replaces the current image.',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),
        ],
        CustomPaint(
          painter: _DashedBorder(AppColors.border, radius: 12),
          child: Padding(
            padding: EdgeInsets.all(_m.isPhone ? 12 : 14),
            child: Wrap(spacing: 10, runSpacing: 10, children: [
              for (final file in selected)
                _thumbnail(
                  name: file.name,
                  image: Image.memory(
                    file.bytes,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const Icon(
                        Icons.image_outlined,
                        color: AppColors.primary),
                  ),
                  onRemove: !enabled
                      ? null
                      : () => store(existing, [
                            for (final other in selected)
                              if (other != file) other
                          ]),
                ),
              // A single image field holds one new file at a time.
              if (multiple || selected.isEmpty) upload,
            ]),
          ),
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
        // Several files: added to what the row has. One: replaces it.
        setState(() => row[field.input.field] = field.multipleFiles
            ? <Object>[
                ..._existingUrls(row, field),
                ..._selectedFiles(row, field),
                ...selected,
              ]
            : selected);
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

/// A dashed rounded-rectangle outline around its child.
class _DashedBorder extends CustomPainter {
  const _DashedBorder(this.color, {required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final outline = Path()
      ..addRRect(
          RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)));
    for (final metric in outline.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      old.color != color || old.radius != radius;
}
