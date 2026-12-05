import 'dart:async';

import 'package:flutter/material.dart';

/// A select whose options come from the server as the user types: after
/// [minChars] characters and a [debounce] pause, [search] is called and its
/// reply becomes the options. Before that, [initialOptions] are filtered
/// locally. The value is the selected option's key.
class SearchableOptionField extends StatefulWidget {
  const SearchableOptionField({
    super.key,
    required this.search,
    required this.decoration,
    this.initialOptions = const {},
    this.initialValue,
    this.enabled = true,
    this.validator,
    this.onSaved,
    this.onChanged,
    this.style,
    this.minChars = 2,
    this.debounce = const Duration(milliseconds: 300),
  });

  final Future<Map<String, String>> Function(String text) search;
  final InputDecoration decoration;
  final Map<String, String> initialOptions;
  final String? initialValue;
  final bool enabled;
  final FormFieldValidator<String>? validator;
  final FormFieldSetter<String>? onSaved;
  final ValueChanged<String?>? onChanged;
  final TextStyle? style;
  final int minChars;
  final Duration debounce;

  @override
  State<SearchableOptionField> createState() => _SearchableOptionFieldState();
}

class _SearchableOptionFieldState extends State<SearchableOptionField> {
  /// Every option seen so far, so a chosen value keeps its label.
  late final Map<String, String> _labels = {...widget.initialOptions};
  String _latestQuery = '';

  Future<Iterable<MapEntry<String, String>>> _options(String text) async {
    final query = text.trim();
    _latestQuery = query;
    if (query.length < widget.minChars) {
      final lower = query.toLowerCase();
      return widget.initialOptions.entries
          .where((option) => option.value.toLowerCase().contains(lower));
    }
    await Future<void>.delayed(widget.debounce);
    // A newer keystroke replaced this query.
    if (query != _latestQuery) return const [];
    try {
      final found = await widget.search(query);
      _labels.addAll(found);
      return query == _latestQuery ? found.entries : const [];
    } on Exception {
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) => FormField<String>(
        initialValue: widget.initialValue,
        validator: widget.validator,
        onSaved: widget.onSaved,
        enabled: widget.enabled,
        builder: (state) => Autocomplete<MapEntry<String, String>>(
          initialValue:
              TextEditingValue(text: _labels[state.value] ?? state.value ?? ''),
          displayStringForOption: (option) => option.value,
          optionsBuilder: (value) => _options(value.text),
          onSelected: (option) {
            state.didChange(option.key);
            widget.onChanged?.call(option.key);
          },
          fieldViewBuilder: (context, controller, focusNode, onSubmitted) =>
              TextField(
            controller: controller,
            focusNode: focusNode,
            enabled: widget.enabled,
            style: widget.style,
            decoration: widget.decoration.copyWith(
              errorText: state.errorText,
              suffixIcon: const Icon(Icons.search_rounded),
            ),
            onChanged: (text) {
              // Typing clears the choice until an option is picked again.
              if (state.value != null && text != _labels[state.value]) {
                state.didChange(null);
                widget.onChanged?.call(null);
              }
            },
          ),
        ),
      );
}
