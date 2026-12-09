import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/theme/app_tokens.dart';
import '../../domain/repositories/admin_module_repository.dart';
import 'record_cells.dart';
import 'record_list_logic.dart';

/// The records as a table in a rounded white frame, at least [minWidth]
/// wide and never squeezing columns below their minimum; when that is
/// wider than the space, it scrolls sideways. Rows highlight on
/// hover / press with a brand accent bar, and fade in one after another.
class RecordTable extends StatelessWidget {
  const RecordTable({
    super.key,
    required this.columns,
    required this.records,
    this.actions,
    this.actionsWidth = 0,
    this.onOpen,
    this.multiSelect = false,
    this.selected = const {},
    this.onSelectionChanged,
    this.controller,
    this.animationKey,
  });

  /// The columns to show (hidden and phone-hidden ones already dropped).
  final List<AdminModuleColumn> columns;
  final List<Map<String, dynamic>> records;

  /// A row's actions; null when the table has none (no actions column).
  final Widget Function(Map<String, dynamic> record)? actions;
  final double actionsWidth;

  /// Tapping a row (not its actions or checkbox).
  final ValueChanged<Map<String, dynamic>>? onOpen;
  final bool multiSelect;

  /// Indexes of the selected rows on this page.
  final Set<int> selected;
  final ValueChanged<Set<int>>? onSelectionChanged;
  final ScrollController? controller;

  /// Changes when a new page or search arrives, to replay the entry
  /// animation.
  final Object? animationKey;

  static const minWidth = 600.0;
  static const _checkboxWidth = 48.0;
  static const _imageWidth = 80.0;
  static const _flexUnitWidth = 60.0;

  @override
  Widget build(BuildContext context) {
    final picture = pictureColumnOf(columns, records);
    final primary = primaryColumnOf(columns, picture);
    final hasActions = actions != null;
    final cells = <_ColumnSpec>[
      for (final column in columns)
        _ColumnSpec(
          column: column,
          fixedWidth: column == picture || column.isImage ? _imageWidth : null,
          flex: column == primary ? 3 : 2,
        ),
    ];
    final allSelected = records.isNotEmpty && selected.length == records.length;

    Widget header(double actionsWidth) => Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Gray.g0, Color(0xFFF3F6FB)],
            ),
            border: Border(bottom: BorderSide(color: Brand.c100)),
          ),
          child: _RowLayout(
            cells: cells,
            multiSelect: multiSelect,
            hasActions: hasActions,
            actionsWidth: actionsWidth,
            checkbox: Checkbox(
              tristate: true,
              value: allSelected
                  ? true
                  : selected.isEmpty
                      ? false
                      : null,
              onChanged: (_) => onSelectionChanged?.call(allSelected
                  ? <int>{}
                  : {for (var i = 0; i < records.length; i++) i}),
            ),
            cell: (spec) => Text(
              spec.column.label.toUpperCase(),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 12 * 0.06,
                color: Gray.g6,
              ),
            ),
            actions: const SizedBox.shrink(),
          ),
        );

    return LayoutBuilder(builder: (context, constraints) {
      // Columns never squeeze below their natural minimum; the table
      // scrolls sideways instead.
      final natural = (multiSelect ? _checkboxWidth : 0) +
          cells.fold<double>(0,
              (sum, c) => sum + (c.fixedWidth ?? c.flex * _flexUnitWidth)) +
          (hasActions ? actionsWidth + 30 : 0) +
          2;
      final width = [constraints.maxWidth, minWidth, natural]
          .reduce((a, b) => a > b ? a : b);
      final table = Container(
        width: width,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Tone.surface,
          borderRadius: BorderRadius.circular(Radii.lg),
          border: Border.all(color: Gray.g2),
          boxShadow: Shadows.tableFrame,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            header(actionsWidth),
            for (final (index, record) in records.indexed)
              _EntryAnimation(
                key: ValueKey((animationKey, index)),
                index: index,
                child: _TableRow(
                  index: index,
                  isLast: index == records.length - 1,
                  selected: selected.contains(index),
                  cells: cells,
                  multiSelect: multiSelect,
                  hasActions: hasActions,
                  actionsWidth: actionsWidth,
                  record: record,
                  primary: primary,
                  picture: picture,
                  actions: actions,
                  onTap: onOpen == null ? null : () => onOpen!(record),
                  onSelected: (on) {
                    final next = {...selected};
                    on ? next.add(index) : next.remove(index);
                    onSelectionChanged?.call(next);
                  },
                ),
              ),
          ],
        ),
      );
      return SingleChildScrollView(
        controller: controller,
        physics: const AlwaysScrollableScrollPhysics(),
        child: width > constraints.maxWidth
            ? SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: table,
              )
            : table,
      );
    });
  }
}

class _ColumnSpec {
  const _ColumnSpec({required this.column, this.fixedWidth, this.flex = 2});
  final AdminModuleColumn column;
  final double? fixedWidth;
  final int flex;
}

/// One row's cells laid out like every other row, so columns line up.
class _RowLayout extends StatelessWidget {
  const _RowLayout({
    required this.cells,
    required this.multiSelect,
    required this.hasActions,
    required this.actionsWidth,
    required this.checkbox,
    required this.cell,
    required this.actions,
  });

  final List<_ColumnSpec> cells;
  final bool multiSelect;
  final bool hasActions;
  final double actionsWidth;
  final Widget checkbox;
  final Widget Function(_ColumnSpec spec) cell;
  final Widget actions;

  @override
  Widget build(BuildContext context) {
    final lastIsActions = hasActions;
    EdgeInsets padding(int i, int count) => EdgeInsets.fromLTRB(
          i == 0 && !multiSelect ? 22 : 10,
          14,
          i == count - 1 && !lastIsActions ? 20 : 10,
          14,
        );
    return Row(children: [
      if (multiSelect)
        Padding(
          padding: const EdgeInsets.only(left: 12),
          child:
              SizedBox(width: RecordTable._checkboxWidth - 12, child: checkbox),
        ),
      for (final (i, spec) in cells.indexed)
        if (spec.fixedWidth != null)
          SizedBox(
            width: spec.fixedWidth,
            child:
                Padding(padding: padding(i, cells.length), child: cell(spec)),
          )
        else
          Expanded(
            flex: spec.flex,
            child:
                Padding(padding: padding(i, cells.length), child: cell(spec)),
          ),
      if (hasActions)
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 20, 8),
          child: SizedBox(
            width: actionsWidth,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: actions,
            ),
          ),
        ),
    ]);
  }
}

class _TableRow extends StatefulWidget {
  const _TableRow({
    required this.index,
    required this.isLast,
    required this.selected,
    required this.cells,
    required this.multiSelect,
    required this.hasActions,
    required this.actionsWidth,
    required this.record,
    required this.primary,
    required this.picture,
    required this.actions,
    required this.onTap,
    required this.onSelected,
  });

  final int index;
  final bool isLast;
  final bool selected;
  final List<_ColumnSpec> cells;
  final bool multiSelect;
  final bool hasActions;
  final double actionsWidth;
  final Map<String, dynamic> record;
  final AdminModuleColumn? primary;
  final AdminModuleColumn? picture;
  final Widget Function(Map<String, dynamic> record)? actions;
  final VoidCallback? onTap;
  final ValueChanged<bool> onSelected;

  @override
  State<_TableRow> createState() => _TableRowState();
}

class _TableRowState extends State<_TableRow> {
  bool _hovered = false;
  bool _pressed = false;
  static const _duration = Duration(milliseconds: 220);

  @override
  Widget build(BuildContext context) {
    final active = _hovered || _pressed;
    final background = active || widget.selected
        ? Brand.c50
        : widget.index.isOdd
            ? const Color(0xFFFCFCFE)
            : Tone.surface;
    // Without a mouse there is no hover, so actions stay fully visible.
    final mouse = RendererBinding.instance.mouseTracker.mouseIsConnected;
    final row = _RowLayout(
      cells: widget.cells,
      multiSelect: widget.multiSelect,
      hasActions: widget.hasActions,
      actionsWidth: widget.actionsWidth,
      checkbox: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: Checkbox(
          value: widget.selected,
          onChanged: (on) => widget.onSelected(on ?? false),
        ),
      ),
      cell: (spec) => CellValue(
        record: widget.record,
        column: spec.column,
        isPrimary: spec.column == widget.primary,
        isPicture: spec.column == widget.picture,
        highlighted: active,
      ),
      actions: widget.actions == null
          ? const SizedBox.shrink()
          : AnimatedOpacity(
              duration: _duration,
              opacity: active || !mouse ? 1 : 0.6,
              child: AnimatedContainer(
                duration: _duration,
                transform:
                    Matrix4.translationValues(active && mouse ? -2 : 0, 0, 0),
                child: widget.actions!(widget.record),
              ),
            ),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor:
          widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        child: AnimatedContainer(
          duration: _duration,
          decoration: BoxDecoration(
            color: background,
            border: widget.isLast
                ? null
                : const Border(bottom: BorderSide(color: Gray.g1)),
          ),
          child: Stack(children: [
            row,
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: AnimatedContainer(
                duration: _duration,
                width: active ? 3 : 0,
                color: Brand.c600,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Fades a row in while it rises 6 px, 28 ms after the one before it (only
/// the first 12 rows wait). Skipped when animations are reduced.
class _EntryAnimation extends StatelessWidget {
  const _EntryAnimation({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  static const _length = 380;
  static const _stagger = 28;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final delay = _stagger * (index < 12 ? index : 12);
    final total = _length + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: Curves.easeOutCubic),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child:
            Transform.translate(offset: Offset(0, 6 * (1 - t)), child: child),
      ),
      child: child,
    );
  }
}
