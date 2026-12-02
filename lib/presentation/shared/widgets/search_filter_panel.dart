import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../domain/repositories/admin_module_repository.dart';
import 'blueprint_dropdown.dart';
import 'search_field_style.dart';

/// The Filters box: every non-quick search field, in one column on phones
/// and two on tablets, with Clear / Apply pinned at the bottom.
///
/// Pops with the chosen values (`{}` for Clear) or null when dismissed.
class SearchFilterPanel extends StatefulWidget {
  const SearchFilterPanel({
    super.key,
    required this.load,
    required this.initialValues,
    this.initialFields,
  });

  /// Loads fresh fields (and options) each time the box opens.
  final Future<List<SearchFilterField>> Function() load;
  final Map<String, String> initialValues;

  /// Fields already on hand, shown at once while [load] refreshes them.
  final List<SearchFilterField>? initialFields;

  @override
  State<SearchFilterPanel> createState() => _SearchFilterPanelState();
}

class _SearchFilterPanelState extends State<SearchFilterPanel> {
  late Future<List<SearchFilterField>> _fields;
  late final Map<String, String> _values;

  @override
  void initState() {
    super.initState();
    _values = Map.of(widget.initialValues);
    _fields = widget.load();
  }

  void _retry() {
    final fields = widget.load();
    setState(() => _fields = fields);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: FutureBuilder<List<SearchFilterField>>(
          future: _fields,
          initialData: widget.initialFields,
          builder: (context, snapshot) {
            final fields = snapshot.data;
            final loading = snapshot.connectionState != ConnectionState.done;
            final visible = fields
                    ?.where((field) => field.isVisible(_values))
                    .toList(growable: false) ??
                const <SearchFilterField>[];
            final active =
                visible.where((f) => _selectedValue(f) != null).length;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(active),
                if (loading)
                  const LinearProgressIndicator(minHeight: 2)
                else
                  const Divider(height: 2, thickness: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      18,
                      20,
                      18 + MediaQuery.viewInsetsOf(context).bottom,
                    ),
                    child: fields == null
                        ? snapshot.hasError
                            ? _error()
                            : const Padding(
                                padding: EdgeInsets.all(24),
                                child:
                                    Center(child: CircularProgressIndicator()),
                              )
                        : fields.isEmpty
                            ? const Text('No filters configured.')
                            : _grid(visible, fields),
                  ),
                ),
                if (fields != null) _footer(visible, fields),
              ],
            );
          },
        ),
      );

  Widget _header(int active) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 8, 10),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.primaryTint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.tune_rounded,
                size: 20, color: AppColors.primary),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text('Filters',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          ),
          if (active > 0)
            Container(
              margin: const EdgeInsets.only(right: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.primaryTint,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text('$active selected',
                  style: const TextStyle(
                      color: AppColors.primary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700)),
            ),
          IconButton(
            tooltip: 'Close filters',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ]),
      );

  Widget _error() => Column(children: [
        const Text('Could not load search filters.'),
        TextButton(onPressed: _retry, child: const Text('Retry')),
      ]);

  Widget _grid(List<SearchFilterField> visible, List<SearchFilterField> all) =>
      LayoutBuilder(builder: (context, constraints) {
        const gap = 14.0;
        final columns = constraints.maxWidth >= 520 ? 2 : 1;
        final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final field in visible)
              SizedBox(
                key: ValueKey('filter-box-${field.field}'),
                width: width,
                child: _buildField(field, all),
              ),
          ],
        );
      });

  Widget _footer(
          List<SearchFilterField> visible, List<SearchFilterField> fields) =>
      DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(
              top: BorderSide(color: AppColors.border.withValues(alpha: 0.6))),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Row(children: [
            if (fields.isNotEmpty)
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () =>
                      Navigator.of(context).pop(const <String, String>{}),
                  icon: const Icon(Icons.restart_alt_rounded, size: 20),
                  label: const Text('Clear'),
                ),
              ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => Navigator.of(context).pop({
                  for (final field in visible)
                    if (_selectedValue(field) case final value?)
                      field.field: value,
                }),
                icon: const Icon(Icons.check_rounded, size: 20),
                label: const Text('Apply filters'),
              ),
            ),
          ]),
        ),
      );

  String? _selectedValue(SearchFilterField field) {
    final value = _values[field.field]?.trim();
    if (value == null || value.isEmpty) return null;
    if (field.options != null && !field.options!.containsKey(value)) {
      return null;
    }
    return value;
  }

  Widget _buildField(SearchFilterField field, List<SearchFilterField> fields) {
    void change(String? value) {
      if (_values[field.field] == value) return;
      setState(() {
        _values[field.field] = value ?? '';
        clearDependentFilterValues(_values, field.field, fields);
      });
    }

    final decoration = searchFieldDecoration(
      label: field.label,
      hint: field.placeholder,
      icon: searchFieldIcon(field),
    );
    if (field.loadOptions != null) {
      return BlueprintDropdown(
        // Keyed by name and parent values (not the field object), so the
        // refreshed blueprint doesn't fetch the same options a second time.
        key: ValueKey('${field.field}|'
            '${field.dependencies.map((d) => _values[d]).join('|')}'),
        field: field,
        values: _values,
        decoration: decoration,
        onChanged: change,
      );
    }
    final options = field.options;
    if (options == null) {
      if (field.kind == SearchFieldKind.date) {
        return SearchDateField(
          field: field,
          value: _values[field.field],
          onChanged: change,
        );
      }
      return TextFormField(
        key: ValueKey('filter-text-${field.field}'),
        initialValue: _selectedValue(field),
        decoration: decoration,
        keyboardType: searchKeyboard(field),
        inputFormatters: searchInputFormatters(field),
        textInputAction: TextInputAction.next,
        onChanged: change,
      );
    }
    return DropdownButtonFormField<String>(
      key: ObjectKey(field),
      initialValue: _selectedValue(field) ?? '',
      isExpanded: true,
      decoration: decoration,
      borderRadius: BorderRadius.circular(14),
      items: [
        const DropdownMenuItem(value: '', child: Text('All')),
        for (final option in options.entries)
          DropdownMenuItem(
            value: option.key,
            child: Text(option.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: change,
    );
  }
}
