import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../domain/repositories/admin_module_repository.dart';
import 'blueprint_dropdown.dart';
import 'search_field_style.dart';
import 'search_filter_panel.dart';
import 'search_filter_dropdown.dart';

/// The search area of a list page, driven by the search blueprint:
///
/// - `quickSearchFilter: true` fields are shown inline on the page.
/// - Every other field (including ones the backend adds later) lives in a
///   small Filters box behind the filter button, whose badge counts the
///   active ones.
///
/// Text applies once it reaches the field's minimum length, 200 ms after
/// typing stops; dropdown picks apply immediately. [onChanged] receives the
/// complete set of active filters (quick and box together).
/// If the search blueprint can't be loaded, nothing is shown.
class BlueprintSearchBar extends StatefulWidget {
  const BlueprintSearchBar({
    super.key,
    required this.load,
    required this.values,
    required this.onChanged,
    this.searchHint = 'Search…',
    this.autofocus = false,
    this.onTyping,
    this.onLocalTyping,
    this.headerSearch,
    this.recordSearchFocus,
  });

  /// When given, search-by-name lives in the page header (see
  /// [HeaderSearchTitle] / [HeaderSearchButton]) instead of on the page:
  /// inline text boxes are hidden and the header's text drives the name
  /// filter (same debounce, minimum length and instant narrowing).
  final HeaderSearchController? headerSearch;
  final FocusNode? recordSearchFocus;

  final Future<List<SearchFilterField>> Function() load;
  final Map<String, String> values;
  final ValueChanged<Map<String, String>> onChanged;
  final String searchHint;
  final bool autofocus;

  /// Called on every keystroke in an inline search box (no delay) while no
  /// other filter is active, so the page can narrow what it already shows
  /// right away; [onChanged] then follows with the server search.
  final ValueChanged<String>? onTyping;
  final ValueChanged<String>? onLocalTyping;

  @override
  State<BlueprintSearchBar> createState() => _BlueprintSearchBarState();
}

class _BlueprintSearchBarState extends State<BlueprintSearchBar> {
  bool get _isRecordSearch => widget.recordSearchFocus != null;

  /// Short pause after typing before searching the server.
  static const _debounce = Duration(milliseconds: 300);

  /// Inline on the page: `quickSearchFilter: true`, plus the name search box
  /// (`q`) when the blueprint has no other inline text search, so every
  /// list page gets search-by-name.
  static bool _isInline(SearchFilterField f, List<SearchFilterField> fields) =>
      f.quickSearch ||
      (f.isPlainText &&
          f.field == 'q' &&
          !fields.any((o) => o.quickSearch && o.isPlainText));

  late final Future<List<SearchFilterField>> _fields = widget.load()
    ..then((fields) => _loaded = fields, onError: (_) => _loaded = const []);

  /// The loaded fields (empty when the search blueprint failed).
  List<SearchFilterField>? _loaded;
  String _headerText = '';

  @override
  void initState() {
    super.initState();
    widget.headerSearch?.text.addListener(_onHeaderText);
  }

  /// The field the header search writes to: the page's inline text search,
  /// else any `q` text field, else a plain `q`.
  static SearchFilterField _nameField(List<SearchFilterField> fields) =>
      fields
          .where((f) => f.isPlainText && _isInline(f, fields))
          .followedBy(fields.where((f) => f.isPlainText && f.field == 'q'))
          .firstOrNull ??
      const SearchFilterField(field: 'q', label: 'Search');

  SearchFilterField? _recordNameField(List<SearchFilterField> fields) => fields
      .where((field) => field.isPlainText && _isInline(field, fields))
      .followedBy(fields.where((field) => field.isPlainText))
      .firstOrNull;

  bool _isBoxField(SearchFilterField field, List<SearchFilterField> fields) =>
      !_isInline(field, fields) &&
      (!_isRecordSearch || field.field != _recordNameField(fields)?.field);

  void _onHeaderText() {
    final text = widget.headerSearch!.text.text;
    if (text == _headerText) return; // cursor moves also notify
    _headerText = text;
    final fields = _loaded ?? const <SearchFilterField>[];
    _onTextChanged(fields, _nameField(fields), text);
  }

  late Map<String, String> _values = Map.of(widget.values);
  final _controllers = <String, TextEditingController>{};
  Timer? _timer;

  @override
  void didUpdateWidget(BlueprintSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only take values from the page when the page itself changed them; a
    // plain rebuild mid-typing must not undo what the user just typed.
    if (!_sameValues(widget.values, oldWidget.values) &&
        !_sameValues(widget.values, _values)) {
      _values = Map.of(widget.values);
      for (final entry in _controllers.entries) {
        final text = _values[entry.key] ?? '';
        if (entry.value.text.trim() != text) entry.value.text = text;
      }
    }
  }

  @override
  void dispose() {
    widget.headerSearch?.text.removeListener(_onHeaderText);
    _timer?.cancel();
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  static bool _sameValues(Map<String, String> a, Map<String, String> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  void _set(List<SearchFilterField> fields, String field, String? value,
      {bool debounce = false}) {
    final next = Map.of(_values);
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      next.remove(field);
    } else {
      next[field] = trimmed;
    }
    if (next[field] != _values[field]) {
      clearDependentFilterValues(next, field, fields);
    }
    _emit(next, debounce: debounce);
  }

  void _emit(Map<String, String> next, {bool debounce = false}) {
    _timer?.cancel();
    final changed = !_sameValues(next, _values);
    setState(() => _values = next);
    if (!changed) return;
    if (debounce) {
      _timer = Timer(_debounce, () => widget.onChanged(Map.of(_values)));
    } else {
      widget.onChanged(Map.of(_values));
    }
  }

  void _onTextChanged(
      List<SearchFilterField> fields, SearchFilterField field, String text,
      {bool submitted = false}) {
    final trimmed = text.trim();
    final othersActive = fields.any((f) =>
        !f.isText &&
        f.field != field.field &&
        _values[f.field]?.isNotEmpty == true);
    if (!othersActive) widget.onTyping?.call(trimmed);
    // Too short to search yet: treat as no filter.
    final applied = trimmed.length >= field.minLength ? trimmed : '';
    _set(fields, field.field, applied, debounce: !submitted);
  }

  Future<void> _openFilterBox(List<SearchFilterField> fields) async {
    final boxFields = fields.where((f) => _isBoxField(f, fields)).toList();
    // Reload the blueprint each time the box opens so options are fresh.
    Future<List<SearchFilterField>> loadBoxFields() async {
      final all = await widget.load();
      return all.where((f) => _isBoxField(f, all)).toList();
    }

    final panel = SearchFilterPanel(
      load: loadBoxFields,
      initialValues: _values,
      initialFields: boxFields,
    );
    final size = MediaQuery.sizeOf(context);
    final result = size.width < 600
        ? await showModalBottomSheet<Map<String, String>>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            showDragHandle: true,
            backgroundColor: Colors.white,
            constraints: BoxConstraints(maxHeight: size.height * 0.85),
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            builder: (context) => panel,
          )
        : await showDialog<Map<String, String>>(
            context: context,
            builder: (context) => Dialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              insetPadding: const EdgeInsets.all(24),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 600,
                  maxHeight: size.height * 0.8,
                ),
                child: panel,
              ),
            ),
          );
    if (!mounted || result == null) return;
    final boxKeys = boxFields.map((f) => f.field).toSet();
    final next = {
      for (final e in _values.entries)
        if (!boxKeys.contains(e.key)) e.key: e.value,
      ...result,
    };
    // The panel already applied dependencies between its own fields.
    for (final key in boxKeys) {
      if (next[key] != _values[key]) {
        final remaining = Map.of(next);
        clearDependentFilterValues(remaining, key, fields);
        next.removeWhere(
          (field, _) =>
              !boxKeys.contains(field) && !remaining.containsKey(field),
        );
      }
    }
    _emit(next);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<SearchFilterField>>(
        future: _fields,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator(minHeight: 2);
          }
          // No search blueprint: show the list without search.
          if (snapshot.hasError && !_isRecordSearch) {
            return const SizedBox.shrink();
          }
          final fields = snapshot.data ?? const <SearchFilterField>[];
          final recordField = _isRecordSearch ? _recordNameField(fields) : null;
          final nameField = _nameField(fields);
          final quick = fields
              .where((f) =>
                  _isInline(f, fields) &&
                  f.isVisible(_values) &&
                  f.field != recordField?.field &&
                  // Name search is in the header (🔍) when there's one.
                  !(widget.headerSearch != null &&
                      f.isPlainText &&
                      f.field == nameField.field))
              .toList();
          // Table pages focus the primary record search from the app-bar
          // search button. It still belongs alongside the blueprint's other
          // inline searches, rather than consuming a row by itself.
          final recordControls = [
            if (recordField != null) recordField,
            ...quick,
          ];
          final hasBox = fields.any((f) => _isBoxField(f, fields));
          if (!_isRecordSearch && quick.isEmpty && !hasBox) {
            return const SizedBox.shrink();
          }
          final activeInBox = fields
              .where((f) =>
                  _isBoxField(f, fields) &&
                  _values[f.field]?.isNotEmpty == true)
              .length;
          final seen = <String>{};
          // One chip per field (a blueprint may list a field twice with
          // different visibility rules).
          final boxActive = [
            for (final f in fields)
              if (_isBoxField(f, fields) &&
                  _values[f.field]?.isNotEmpty == true &&
                  seen.add(f.field))
                f,
          ];
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _isRecordSearch
                          ? recordField == null
                              ? TextField(
                                  focusNode: widget.recordSearchFocus,
                                  decoration: searchFieldDecoration(
                                    hint: widget.searchHint,
                                    icon: Icons.search_rounded,
                                  ),
                                  onChanged: widget.onLocalTyping,
                                )
                              : _quickControls(fields, recordControls,
                                  recordField: recordField)
                          : quick.isEmpty
                              ? Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Text(
                                    activeInBox == 0
                                        ? 'No filters applied'
                                        : '$activeInBox filter${activeInBox == 1 ? '' : 's'} applied',
                                    style:
                                        Theme.of(context).textTheme.bodyMedium,
                                  ),
                                )
                              : _quickControls(fields, quick),
                    ),
                    if (hasBox) ...[
                      const SizedBox(width: 10),
                      _FilterButton(
                        active: activeInBox,
                        showLabel: _isRecordSearch &&
                            MediaQuery.sizeOf(context).width >= 600,
                        onPressed: () => _openFilterBox(fields),
                      ),
                    ],
                  ],
                ),
                if (_isRecordSearch &&
                    recordField == null &&
                    quick.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _quickControls(fields, quick),
                ],
                if (boxActive.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final f in boxActive)
                          InputChip(
                            key: ValueKey('filter-chip-${f.field}'),
                            label: Text(
                              '${f.label}: ${_valueLabel(f, _values[f.field]!)}',
                              overflow: TextOverflow.ellipsis,
                            ),
                            labelStyle: const TextStyle(
                                color: AppColors.primary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600),
                            backgroundColor: AppColors.primaryTint,
                            side: BorderSide.none,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20)),
                            visualDensity: VisualDensity.compact,
                            deleteIcon:
                                const Icon(Icons.close_rounded, size: 16),
                            deleteIconColor: AppColors.primary,
                            deleteButtonTooltipMessage: 'Remove ${f.label}',
                            onDeleted: () => _set(fields, f.field, null),
                          ),
                        if (boxActive.length > 1)
                          ActionChip(
                            label: const Text('Clear all'),
                            labelStyle: const TextStyle(
                                fontSize: 12.5, fontWeight: FontWeight.w600),
                            side: const BorderSide(color: AppColors.border),
                            backgroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20)),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _emit({
                              for (final e in _values.entries)
                                if (!boxActive.any((f) => f.field == e.key))
                                  e.key: e.value,
                            }),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      );

  /// What a chip shows for a value: the option's label, a readable date,
  /// or the value itself.
  static String _valueLabel(SearchFilterField field, String value) =>
      field.options?[value] ??
      (field.kind == SearchFieldKind.date ? searchDateLabel(value) : value);

  Widget _quickControls(
    List<SearchFilterField> fields,
    List<SearchFilterField> quick, {
    SearchFilterField? recordField,
  }) {
    final searches = quick.where((field) => field.isText).toList();
    final dropdowns = quick.where((field) => !field.isText).toList();
    final pairSearches = searches.length >= 2;
    final pairDropdowns = dropdowns.length >= 2;
    return LayoutBuilder(builder: (context, constraints) {
      const spacing = 12.0;
      final width = constraints.maxWidth;
      final columns = width >= 420
          ? quick.length.clamp(
              1,
              width >= 1000
                  ? 4
                  : width >= 680
                      ? 3
                      : 2)
          : pairSearches ||
                  pairDropdowns ||
                  (dropdowns.isNotEmpty && width >= 300)
              ? 2
              : 1;
      final columnWidth = (width - (columns - 1) * spacing) / columns;
      Widget control(SearchFilterField field, double controlWidth) => SizedBox(
            key: ValueKey(field.field),
            width: controlWidth,
            child: _control(
              fields,
              field,
              compact: controlWidth < 145,
              useFieldHint: pairSearches,
              autofocus: widget.autofocus && field == searches.firstOrNull,
              focusNode: field == recordField ? widget.recordSearchFocus : null,
            ),
          );

      // Wrap each pair as a unit so mixed searches and dropdowns stay paired.
      List<Widget> pairedControls(List<SearchFilterField> group,
              {required double singleWidth}) =>
          [
            for (var i = 0; i + 1 < group.length; i += 2)
              Row(
                key: ValueKey((group[i].field, group[i + 1].field)),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  control(group[i], columnWidth),
                  const SizedBox(width: spacing),
                  control(group[i + 1], columnWidth),
                ],
              ),
            if (group.length.isOdd)
              control(
                  group.last, group.length == 1 ? singleWidth : columnWidth),
          ];

      final searchControls = pairedControls(searches,
          singleWidth: pairDropdowns && columns == 2 ? width : columnWidth);
      final filterControls = pairedControls(dropdowns,
          singleWidth: pairSearches && width < 420 ? width : columnWidth);
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          if (recordField != null) ...searchControls,
          ...filterControls,
          if (recordField == null) ...searchControls,
        ],
      );
    });
  }

  Widget _control(List<SearchFilterField> fields, SearchFilterField field,
      {bool autofocus = false,
      FocusNode? focusNode,
      bool compact = false,
      bool useFieldHint = false}) {
    if (field.kind == SearchFieldKind.date && field.isText) {
      return SearchDateField(
        key: ValueKey('search-${field.field}'),
        field: field,
        value: _values[field.field],
        compact: compact,
        onChanged: (value) => _set(fields, field.field, value),
      );
    }
    if (field.isText) {
      final controller = _controllers.putIfAbsent(
        field.field,
        () => TextEditingController(text: _values[field.field] ?? ''),
      );
      return TextField(
        key: ValueKey('search-${field.field}'),
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus && field.isText,
        textInputAction: TextInputAction.search,
        keyboardType: searchKeyboard(field),
        inputFormatters: searchInputFormatters(field),
        decoration: searchFieldDecoration(
          label: field.isPlainText ? null : field.label,
          hint: field.placeholder?.trim().isNotEmpty == true
              ? field.placeholder
              : field.isPlainText
                  ? (useFieldHint ? field.label : widget.searchHint)
                  : null,
          icon: compact ? null : searchFieldIcon(field),
          suffix: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () {
                    controller.clear();
                    _set(fields, field.field, null);
                  },
                ),
        ),
        onChanged: (text) => _onTextChanged(fields, field, text),
        onSubmitted: (text) =>
            _onTextChanged(fields, field, text, submitted: true),
      );
    }
    final decoration = searchFieldDecoration(
      label: field.label,
      icon: compact ? null : Icons.filter_list_rounded,
    );
    if (field.loadOptions != null) {
      return BlueprintDropdown(
        key: ValueKey(field.optionsKey(_values)),
        field: field,
        values: _values,
        decoration: decoration,
        onChanged: (value) => _set(fields, field.field, value),
        useAnchoredMenu: true,
      );
    }
    return SearchFilterDropdown(
      value: _values[field.field],
      decoration: decoration,
      options: field.options!,
      onChanged: (value) => _set(fields, field.field, value),
    );
  }
}

/// The ⚙ Filters button beside the quick filters, with a count badge;
/// filled when filters in the box are applied.
class _FilterButton extends StatelessWidget {
  const _FilterButton({
    required this.active,
    required this.onPressed,
    this.showLabel = false,
  });
  final bool showLabel;
  final int active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final on = active > 0;
    return Badge.count(
      count: active,
      isLabelVisible: on,
      backgroundColor: AppColors.primaryDark,
      child: Material(
        color: on ? AppColors.primary : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: on ? AppColors.primary : AppColors.border),
        ),
        child: InkWell(
          key: const ValueKey('search-more-filters'),
          borderRadius: BorderRadius.circular(14),
          onTap: onPressed,
          child: Tooltip(
            message: 'Filters',
            child: showLabel
                ? SizedBox(
                    height: 48,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Text('Filter',
                              style: TextStyle(
                                color: on ? Colors.white : AppColors.primary,
                                fontWeight: FontWeight.w700,
                              )),
                          const SizedBox(width: 8),
                          Icon(Icons.expand_more_rounded,
                              color: on ? Colors.white : AppColors.primary),
                        ],
                      ),
                    ),
                  )
                : SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(Icons.tune_rounded,
                        color: on ? Colors.white : AppColors.primary),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Shared state between the header's search field and the page's
/// [BlueprintSearchBar].
class HeaderSearchController extends ChangeNotifier {
  HeaderSearchController({bool open = false}) : _open = open;

  final text = TextEditingController();
  bool _open;
  bool get isOpen => _open;

  void open() {
    if (_open) return;
    _open = true;
    notifyListeners();
  }

  /// Closes the field and clears the search.
  void close() {
    text.clear();
    if (!_open) return;
    _open = false;
    notifyListeners();
  }

  void toggle() => _open ? close() : open();

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }
}

/// The header title, swapped (animated) for a search field while searching.
class HeaderSearchTitle extends StatelessWidget {
  const HeaderSearchTitle({
    super.key,
    required this.title,
    required this.controller,
    this.hint = 'Search by name…',
  });

  final Widget title;
  final HeaderSearchController controller;
  final String hint;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) => AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SizeTransition(
              sizeFactor: animation,
              axis: Axis.horizontal,
              child: child,
            ),
          ),
          child: controller.isOpen
              ? SizedBox(
                  key: const ValueKey('search-open'),
                  height: 42,
                  child: TextField(
                    key: const ValueKey('header-search'),
                    controller: controller.text,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    style: const TextStyle(fontSize: 15),
                    decoration: InputDecoration(
                      hintText: hint,
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white,
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                )
              : KeyedSubtree(
                  key: const ValueKey('search-closed'), child: title),
        ),
      );
}

/// 🔍 in the header; turns into ✕ (close and clear) while searching.
class HeaderSearchButton extends StatelessWidget {
  const HeaderSearchButton({super.key, required this.controller});
  final HeaderSearchController controller;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) => IconButton(
          tooltip: controller.isOpen ? 'Close search' : 'Search',
          onPressed: controller.toggle,
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            transitionBuilder: (child, animation) => RotationTransition(
              turns: Tween(begin: 0.75, end: 1.0).animate(animation),
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: Icon(
              controller.isOpen ? Icons.close_rounded : Icons.search_rounded,
              key: ValueKey(controller.isOpen),
            ),
          ),
        ),
      );
}
