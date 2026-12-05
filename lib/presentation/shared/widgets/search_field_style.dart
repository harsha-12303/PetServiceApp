import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../../../domain/repositories/admin_module_repository.dart';

/// The look shared by every search control (inline quick filters and the
/// Filters box): soft filled fields with rounded corners, a hairline border
/// and the brand colour when focused. Only search filters use it, so the
/// app-wide input theme (create / edit forms) is unchanged.
InputDecoration searchFieldDecoration({
  String? label,
  String? hint,
  IconData? icon,
  Widget? suffix,
}) {
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    isDense: true,
    labelText: label,
    hintText: hint,
    filled: true,
    fillColor: Colors.white,
    labelStyle: const TextStyle(
        color: AppColors.textMuted, fontWeight: FontWeight.w600),
    floatingLabelStyle:
        const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700),
    hintStyle: TextStyle(color: AppColors.text.withValues(alpha: 0.45)),
    prefixIcon:
        icon == null ? null : Icon(icon, size: 20, color: AppColors.primary),
    prefixIconConstraints: const BoxConstraints(minWidth: 42, minHeight: 40),
    suffixIcon: suffix,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    border: border(AppColors.border),
    enabledBorder: border(AppColors.border),
    focusedBorder: border(AppColors.primary, 1.6),
    disabledBorder: border(AppColors.border.withValues(alpha: 0.5)),
  );
}

/// Icon hinting what a field filters by.
IconData searchFieldIcon(SearchFilterField field) => switch (field.kind) {
      SearchFieldKind.date => Icons.event_outlined,
      SearchFieldKind.number => Icons.tag_rounded,
      SearchFieldKind.text when field.isText => Icons.search_rounded,
      _ => Icons.filter_list_rounded,
    };

/// Keyboard and input rules for free-entry fields.
TextInputType searchKeyboard(SearchFilterField field) =>
    field.kind == SearchFieldKind.number
        ? const TextInputType.numberWithOptions(decimal: true)
        : TextInputType.text;

List<TextInputFormatter>? searchInputFormatters(SearchFilterField field) =>
    field.kind == SearchFieldKind.number
        ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]'))]
        : null;

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// `yyyy-MM-dd`, the value sent to the server.
String searchDateValue(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// "05 Dec 2026" for a `yyyy-MM-dd` value (the value itself otherwise).
String searchDateLabel(String value) {
  final date = DateTime.tryParse(value);
  if (date == null) return value;
  return '${date.day.toString().padLeft(2, '0')} '
      '${_months[date.month - 1]} ${date.year}';
}

/// A date filter: tap to pick from a calendar, ✕ to clear.
class SearchDateField extends StatelessWidget {
  const SearchDateField({
    super.key,
    required this.field,
    required this.value,
    required this.onChanged,
    this.compact = false,
  });

  final SearchFilterField field;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final current = value?.trim().isNotEmpty == true ? value : null;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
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
      child: InputDecorator(
        isEmpty: current == null,
        decoration: searchFieldDecoration(
          label: field.label,
          hint: field.placeholder ?? 'Select date',
          icon: compact ? null : Icons.event_outlined,
          suffix: current == null
              ? null
              : IconButton(
                  tooltip: 'Clear ${field.label}',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => onChanged(null),
                ),
        ),
        child: Text(
          current == null ? '' : searchDateLabel(current),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
