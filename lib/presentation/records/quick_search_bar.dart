import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';
import '../../domain/repositories/admin_module_repository.dart';
import '../shared/widgets/search_field_style.dart'
    show
        searchDateLabel,
        searchDateValue,
        searchInputFormatters,
        searchKeyboard;
import '../shared/widgets/search_filter_panel.dart';

/// The list's search bar, from the search blueprint:
///
/// - `quickSearchFilter: true` fields sit in one row (on phones only the
///   first; the rest move into the filter sheet);
/// - every other field is behind the square filter button, which shows a
///   dot while any of them is set.
///
/// Text applies 300 ms after typing stops; dropdowns and dates at once.
/// [onChanged] gets every active filter together.
class QuickSearchBar extends StatefulWidget {
  const QuickSearchBar({
    super.key,
    required this.load,
    required this.values,
    required this.onChanged,
    this.status,
    this.statusIsError = false,
    this.compact = false,
  });

  /// Phone layout: only the first quick field inline.
  final bool compact;

  final Future<List<SearchFilterField>> Function() load;
  final Map<String, String> values;
  final ValueChanged<Map<String, String>> onChanged;

  /// "Searching…", "20 results"… shown while a filter is active.
  final String? status;
  final bool statusIsError;

  @override
  State<QuickSearchBar> createState() => _QuickSearchBarState();
}

class _QuickSearchBarState extends State<QuickSearchBar> {
  static const _debounce = Duration(milliseconds: 300);

  late final Future<List<SearchFilterField>> _fields = widget.load();
  late Map<String, String> _values = Map.of(widget.values);
  Timer? _timer;

  /// Inline: `quickSearchFilter`, plus a `q` text search when the
  /// blueprint has no other inline text search.
  static bool _isQuick(SearchFilterField f, List<SearchFilterField> fields) =>
      f.quickSearch ||
      (f.isPlainText &&
          f.field == 'q' &&
          !fields.any((o) => o.quickSearch && o.isPlainText));

  @override
  void didUpdateWidget(QuickSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_same(widget.values, oldWidget.values) &&
        !_same(widget.values, _values)) {
      setState(() => _values = Map.of(widget.values));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static bool _same(Map<String, String> a, Map<String, String> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  void _set(List<SearchFilterField> fields, String field, String? value,
      {bool debounce = false}) {
    final next = Map.of(_values);
    final text = value?.trim() ?? '';
    if (text.isEmpty) {
      next.remove(field);
    } else {
      next[field] = text;
    }
    if (next[field] != _values[field]) {
      clearDependentFilterValues(next, field, fields);
    }
    _emit(next, debounce: debounce);
  }

  void _emit(Map<String, String> next, {bool debounce = false}) {
    _timer?.cancel();
    final changed = !_same(next, _values);
    setState(() => _values = next);
    if (!changed) return;
    if (debounce) {
      _timer = Timer(_debounce, () => widget.onChanged(Map.of(_values)));
    } else {
      widget.onChanged(Map.of(_values));
    }
  }

  void _onText(
      List<SearchFilterField> fields, SearchFilterField field, String text,
      {bool submitted = false}) {
    final trimmed = text.trim();
    // Too short to search yet: treat as no filter.
    final applied = trimmed.length >= field.minLength ? trimmed : '';
    _set(fields, field.field, applied, debounce: !submitted);
  }

  Future<void> _openSheet(
      List<SearchFilterField> fields, Set<String> sheetKeys) async {
    final sheetFields =
        fields.where((f) => sheetKeys.contains(f.field)).toList();
    Future<List<SearchFilterField>> load() async {
      final all = await widget.load();
      return all.where((f) => sheetKeys.contains(f.field)).toList();
    }

    final panel = SearchFilterPanel(
      load: load,
      initialValues: _values,
      initialFields: sheetFields,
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
              borderRadius:
                  BorderRadius.vertical(top: Radius.circular(Radii.lg)),
            ),
            builder: (_) => panel,
          )
        : await showDialog<Map<String, String>>(
            context: context,
            builder: (_) => Dialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Radii.lg)),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints:
                    BoxConstraints(maxWidth: 560, maxHeight: size.height * 0.8),
                child: panel,
              ),
            ),
          );
    if (!mounted || result == null) return;
    final next = {
      for (final e in _values.entries)
        if (!sheetKeys.contains(e.key)) e.key: e.value,
      ...result,
    };
    for (final key in sheetKeys) {
      if (next[key] != _values[key]) {
        final remaining = Map.of(next);
        clearDependentFilterValues(remaining, key, fields);
        next.removeWhere(
            (f, _) => !sheetKeys.contains(f) && !remaining.containsKey(f));
      }
    }
    _emit(next);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<SearchFilterField>>(
        future: _fields,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(height: 42);
          }
          // No search blueprint: no search bar.
          final fields = snapshot.data ?? const <SearchFilterField>[];
          if (fields.isEmpty) return const SizedBox.shrink();
          final phone = widget.compact;
          final quick = [
            for (final f in fields)
              if (_isQuick(f, fields) && f.isVisible(_values)) f,
          ];
          final inline = phone ? quick.take(1).toList() : quick;
          final inlineKeys = {for (final f in inline) f.field};
          final sheetKeys = {
            for (final f in fields)
              if (!inlineKeys.contains(f.field)) f.field,
          };
          final sheetActive =
              sheetKeys.any((k) => _values[k]?.isNotEmpty == true);
          final showStatus = _values.isNotEmpty && widget.status != null;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                for (final (i, f) in inline.indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(child: _control(fields, f)),
                ],
                if (inline.isEmpty) const Spacer(),
                if (sheetKeys.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  _FilterButton(
                    active: sheetActive,
                    onPressed: () => _openSheet(fields, sheetKeys),
                  ),
                ],
              ]),
              if (showStatus)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 2),
                  child: Text(
                    widget.status!,
                    key: const ValueKey('search-status'),
                    style: TextStyle(
                      fontSize: 12,
                      color: widget.statusIsError ? Tone.red : Tone.dimmed,
                    ),
                  ),
                ),
            ],
          );
        },
      );

  Widget _control(List<SearchFilterField> fields, SearchFilterField field) {
    final value = _values[field.field];
    void set(String? v) => _set(fields, field.field, v);
    if (!field.isText) {
      return _DropdownInput(
        key: ValueKey('search-${field.field}-${field.optionsKey(_values)}'),
        field: field,
        values: _values,
        onChanged: set,
      );
    }
    if (field.kind == SearchFieldKind.date) {
      return _DateInput(
        key: ValueKey('search-${field.field}'),
        field: field,
        value: value,
        onChanged: set,
      );
    }
    return _TextInput(
      key: ValueKey('search-${field.field}'),
      field: field,
      value: value ?? '',
      onChanged: (text) => _onText(fields, field, text),
      onSubmitted: (text) => _onText(fields, field, text, submitted: true),
      onClear: () => set(null),
    );
  }
}

// ---------------------------------------------------------------- inputs

const _inputHeight = 42.0;

TextStyle _valueStyle(bool filled) => TextStyle(
      fontSize: 14,
      fontWeight: filled ? FontWeight.w600 : FontWeight.w500,
      color: filled ? Brand.c800 : Gray.g9,
    );

const _placeholderStyle =
    TextStyle(fontSize: 14, fontWeight: FontWeight.w400, color: Gray.g5);

/// The input frame: grey border; brand border plus a 3 px ring when
/// focused; brand tint when it holds a value.
class _InputShell extends StatelessWidget {
  const _InputShell({
    required this.focused,
    required this.filled,
    required this.child,
  });

  final bool focused;
  final bool filled;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: _inputHeight,
        decoration: BoxDecoration(
          color: filled ? Brand.c50 : Colors.white,
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(
            color: focused
                ? Brand.c600
                : filled
                    ? Brand.c300
                    : Gray.g3,
          ),
          boxShadow: [
            if (focused)
              BoxShadow(
                color: Brand.c600.withValues(alpha: 0.18),
                spreadRadius: 3,
              )
            else
              const BoxShadow(
                  color: Color(0x0D101828),
                  offset: Offset(0, 1),
                  blurRadius: 2),
          ],
        ),
        child: child,
      );
}

Widget _icon(IconData icon, bool filled) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Icon(icon, size: 18, color: filled ? Brand.c600 : Gray.g6),
    );

Widget _clearButton(String label, VoidCallback onPressed) => IconButton(
      tooltip: 'Clear $label',
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      icon: const Icon(Icons.close_rounded, size: 16, color: Brand.c600),
    );

class _TextInput extends StatefulWidget {
  const _TextInput({
    super.key,
    required this.field,
    required this.value,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final SearchFilterField field;
  final String value;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  State<_TextInput> createState() => _TextInputState();
}

class _TextInputState extends State<_TextInput> {
  late final _controller = TextEditingController(text: widget.value);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void didUpdateWidget(_TextInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Take values set from outside (cleared filters), not mid-typing ones.
    if (widget.value != oldWidget.value &&
        widget.value != _controller.text.trim() &&
        !_focus.hasFocus) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filled = _controller.text.trim().isNotEmpty;
    final field = widget.field;
    final hint = field.placeholder?.trim().isNotEmpty == true
        ? field.placeholder!
        : field.isPlainText
            ? 'Search ${field.label.toLowerCase()}…'
            : field.label;
    return _InputShell(
      focused: _focus.hasFocus,
      filled: filled,
      child: Row(children: [
        _icon(
            field.kind == SearchFieldKind.number
                ? Icons.tag_rounded
                : Icons.search_rounded,
            filled),
        Expanded(
          child: TextField(
            controller: _controller,
            focusNode: _focus,
            textInputAction: TextInputAction.search,
            keyboardType: searchKeyboard(field),
            inputFormatters: searchInputFormatters(field),
            style: _valueStyle(filled),
            cursorColor: Brand.c600,
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: _placeholderStyle,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              isDense: true,
              contentPadding: EdgeInsets.zero,
            ),
            onChanged: (text) {
              setState(() {});
              widget.onChanged(text);
            },
            onSubmitted: widget.onSubmitted,
          ),
        ),
        if (filled)
          _clearButton(field.label, () {
            _controller.clear();
            setState(() {});
            widget.onClear();
          })
        else
          const SizedBox(width: 10),
      ]),
    );
  }
}

class _DateInput extends StatelessWidget {
  const _DateInput({
    super.key,
    required this.field,
    required this.value,
    required this.onChanged,
  });

  final SearchFilterField field;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final current = value?.trim().isNotEmpty == true ? value : null;
    final filled = current != null;
    return _InputShell(
      focused: false,
      filled: filled,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: () async {
          final now = DateTime.now();
          final picked = await showDatePicker(
            context: context,
            initialDate: DateTime.tryParse(current ?? '') ?? now,
            firstDate: DateTime(now.year - 20),
            lastDate: DateTime(now.year + 5),
            helpText: field.label,
          );
          if (picked != null) onChanged(searchDateValue(picked));
        },
        child: Row(children: [
          _icon(Icons.calendar_today_outlined, filled),
          Expanded(
            child: Text(
              filled
                  ? searchDateLabel(current)
                  : field.placeholder ?? field.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: filled ? _valueStyle(true) : _placeholderStyle,
            ),
          ),
          if (filled)
            _clearButton(field.label, () => onChanged(null))
          else
            const SizedBox(width: 10),
        ]),
      ),
    );
  }
}

/// A dropdown filter: its menu slides down and fades in; the chevron turns
/// while open; a filled one shows ✕ to clear.
class _DropdownInput extends StatefulWidget {
  const _DropdownInput({
    super.key,
    required this.field,
    required this.values,
    required this.onChanged,
  });

  final SearchFilterField field;
  final Map<String, String> values;
  final ValueChanged<String?> onChanged;

  @override
  State<_DropdownInput> createState() => _DropdownInputState();
}

class _DropdownInputState extends State<_DropdownInput>
    with SingleTickerProviderStateMixin {
  late Future<Map<String, String>> _options = _load();
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );

  Future<Map<String, String>> _load() async =>
      widget.field.options ??
      await widget.field.loadOptions!(Map.of(widget.values));

  bool get _open => _portal.isShowing;

  void _toggle() {
    if (_open) {
      _close();
    } else {
      setState(_portal.show);
      _animation.forward(from: 0);
    }
  }

  Future<void> _close() async {
    if (!_open) return;
    await _animation.reverse();
    if (mounted) setState(_portal.hide);
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, String>>(
        future: _options,
        builder: (context, snapshot) {
          final options = snapshot.data ?? const <String, String>{};
          final ready = snapshot.connectionState == ConnectionState.done;
          final failed = snapshot.hasError;
          final value = widget.values[widget.field.field];
          final filled = value != null && value.isNotEmpty;
          final label = filled ? options[value] ?? value : null;
          return LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth;
            return OverlayPortal(
              controller: _portal,
              overlayChildBuilder: (_) => _menu(options, value, width),
              child: CompositedTransformTarget(
                link: _link,
                child: _InputShell(
                  focused: _open,
                  filled: filled,
                  child: InkWell(
                    key: ValueKey('dropdown-${widget.field.field}'),
                    borderRadius: BorderRadius.circular(Radii.md),
                    onTap: !ready
                        ? null
                        : failed
                            ? () => setState(() => _options = _load())
                            : _toggle,
                    child: Row(children: [
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          failed
                              ? 'Could not load. Retry'
                              : !ready
                                  ? 'Loading…'
                                  : label ??
                                      widget.field.placeholder ??
                                      widget.field.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: filled ? _valueStyle(true) : _placeholderStyle,
                        ),
                      ),
                      if (filled)
                        _clearButton(
                            widget.field.label, () => widget.onChanged(null)),
                      AnimatedRotation(
                        turns: _open ? 0.5 : 0,
                        duration: const Duration(milliseconds: 240),
                        child: Icon(Icons.expand_more_rounded,
                            size: 20, color: filled ? Brand.c600 : Gray.g6),
                      ),
                      const SizedBox(width: 8),
                    ]),
                  ),
                ),
              ),
            );
          });
        },
      );

  Widget _menu(Map<String, String> options, String? value, double width) {
    final curved = CurvedAnimation(parent: _animation, curve: Curves.easeOut);
    return Stack(children: [
      // Taps outside close the menu.
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _close,
        ),
      ),
      CompositedTransformFollower(
        link: _link,
        targetAnchor: Alignment.bottomLeft,
        offset: const Offset(0, 6),
        child: Align(
          alignment: Alignment.topLeft,
          child: FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, -0.04),
                end: Offset.zero,
              ).animate(curved),
              child: Material(
                elevation: 6,
                shadowColor: const Color(0x33101828),
                color: Colors.white,
                borderRadius: BorderRadius.circular(Radii.md),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: width,
                    maxWidth: width < 200 ? 240 : width,
                    maxHeight: 280,
                  ),
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    shrinkWrap: true,
                    children: [
                      for (final option in options.entries)
                        InkWell(
                          onTap: () {
                            _close();
                            widget.onChanged(option.key);
                          },
                          child: Container(
                            color: option.key == value ? Brand.c50 : null,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            child: Row(children: [
                              Expanded(
                                child: Text(option.value,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: option.key == value
                                          ? Brand.c800
                                          : Gray.g8,
                                      fontWeight: option.key == value
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    )),
                              ),
                              if (option.key == value)
                                const Icon(Icons.check_rounded,
                                    size: 16, color: Brand.c600),
                            ]),
                          ),
                        ),
                      if (options.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text('No options',
                              style: TextStyle(color: Tone.dimmed)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// The square filter button, with a dot while a filter behind it is set.
class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.active, required this.onPressed});

  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Badge(
        isLabelVisible: active,
        smallSize: 9,
        backgroundColor: Brand.c600,
        child: SizedBox.square(
          dimension: _inputHeight,
          child: IconButton.outlined(
            key: const ValueKey('search-more-filters'),
            tooltip: 'Filters',
            onPressed: onPressed,
            style: IconButton.styleFrom(
              backgroundColor: active ? Brand.c50 : Colors.white,
              foregroundColor: active ? Brand.c600 : Gray.g7,
              side: BorderSide(color: active ? Brand.c300 : Gray.g3),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Radii.md)),
            ),
            icon: const Icon(Icons.tune_rounded, size: 18),
          ),
        ),
      );
}
