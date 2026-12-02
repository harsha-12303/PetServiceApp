import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../domain/repositories/admin_module_repository.dart';
import '../../shared/widgets/product_card.dart' show formatRupees;

/// Builds one cell's content for a record.
typedef RecordCellBuilder = Widget Function(
    Map<String, dynamic> record, AdminModuleColumn column);

/// Text of a record field, for titles and avatars.
typedef RecordTextOf = String Function(
    Map<String, dynamic> record, AdminModuleColumn column);

class WalkInOrderList extends StatelessWidget {
  const WalkInOrderList({
    super.key,
    required this.columns,
    required this.records,
    required this.textOf,
    required this.actions,
  });

  final List<AdminModuleColumn> columns;
  final List<Map<String, dynamic>> records;
  final RecordTextOf textOf;
  final Widget Function(Map<String, dynamic> record) actions;

  AdminModuleColumn? _column(Set<String> names) => columns
      .where((column) => [column.field.split('.').last, column.label].any(
          (value) => names
              .contains(value.toLowerCase().replaceAll(RegExp(r'[^a-z]'), ''))))
      .firstOrNull;

  String _billedOn(BuildContext context, String raw) {
    final date = DateTime.tryParse(raw)?.toLocal();
    if (date == null) return raw;
    final localizations = MaterialLocalizations.of(context);
    final day = localizations.formatShortDate(date);
    if (!raw.contains('T') && !raw.contains(':')) return day;
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(date),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '$day · $time';
  }

  String _total(String raw) {
    final value = num.tryParse(raw.replaceAll(',', ''));
    return value == null || !value.isFinite ? raw : '₹${formatRupees(value)}';
  }

  @override
  Widget build(BuildContext context) {
    final bill =
        _column({'billno', 'billnumber', 'invoiceno', 'invoicenumber'});
    final billedOn =
        _column({'billedon', 'billdate', 'invoicedate', 'createdat'});
    final total = _column({'total', 'grandtotal', 'totalamount', 'billtotal'});
    final fields = columns
        .where((column) =>
            !column.isImage &&
            column != bill &&
            column != billedOn &&
            column != total)
        .toList(growable: false);
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: records.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final record = records[index];
        return Card(
          margin: EdgeInsets.zero,
          color: AppColors.card,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: AppColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 9, 10, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (bill != null)
                            Text(
                              textOf(record, bill),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: AppColors.text,
                              ),
                            ),
                          if (billedOn != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                _billedOn(context, textOf(record, billedOn)),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    actions(record),
                  ],
                ),
                if (fields.isNotEmpty || total != null) ...[
                  const Divider(height: 16, color: AppColors.border),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 16,
                          runSpacing: 6,
                          children: [
                            for (final column in fields)
                              _Field(
                                label: column.label,
                                child: Text(textOf(record, column)),
                              ),
                          ],
                        ),
                      ),
                      if (total != null) ...[
                        const SizedBox(width: 10),
                        _Field(
                          label: total.label,
                          child: Text(
                            _total(textOf(record, total)),
                            style: const TextStyle(
                              color: AppColors.primaryDark,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Phone layout: one rounded card per record with an avatar (image or
/// initials), a bold title, the other fields as label/value pairs, and the
/// row actions on the right. Cards fade in one after another.
class RecordCardList extends StatelessWidget {
  const RecordCardList({
    super.key,
    required this.columns,
    required this.records,
    required this.cell,
    required this.textOf,
    required this.actions,
  });

  final List<AdminModuleColumn> columns;
  final List<Map<String, dynamic>> records;
  final RecordCellBuilder cell;
  final RecordTextOf textOf;
  final Widget Function(Map<String, dynamic> record) actions;

  @override
  Widget build(BuildContext context) {
    final image = columns.where((c) => c.isImage).firstOrNull;
    final textColumns = columns.where((c) => !c.isImage).toList();
    final title = textColumns.firstOrNull;
    final details = textColumns.skip(1).toList();
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      itemCount: records.length,
      itemBuilder: (context, index) {
        final record = records[index];
        final titleText = title == null ? '' : textOf(record, title);
        return _FadeIn(
          index: index,
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(18),
              border:
                  Border.all(color: AppColors.border.withValues(alpha: 0.7)),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primaryDark.withValues(alpha: 0.06),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                image != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox.square(
                          dimension: 56,
                          child: cell(record, image),
                        ),
                      )
                    : InitialsAvatar(text: titleText),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (title != null) ...[
                        Text(
                          title.label.toUpperCase(),
                          style: TextStyle(
                            fontSize: 10.5,
                            letterSpacing: 0.8,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary.withValues(alpha: 0.65),
                          ),
                        ),
                        const SizedBox(height: 2),
                      ],
                      if (title != null)
                        DefaultTextStyle.merge(
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.text,
                          ),
                          child: cell(record, title),
                        ),
                      if (details.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 18,
                          runSpacing: 8,
                          children: [
                            for (final column in details)
                              _Field(
                                label: column.label,
                                child: cell(record, column),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                actions(record),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The responsive card view for a blueprint whose default mode is table.
class BlueprintRecordCards extends StatefulWidget {
  const BlueprintRecordCards({
    super.key,
    required this.columns,
    required this.records,
    required this.cell,
    required this.textOf,
    required this.actions,
    required this.hasCreateButton,
    this.onOpen,
  });

  final List<AdminModuleColumn> columns;
  final List<Map<String, dynamic>> records;
  final RecordCellBuilder cell;
  final RecordTextOf textOf;
  final List<Widget> Function(Map<String, dynamic> record) actions;
  final bool hasCreateButton;
  final ValueChanged<Map<String, dynamic>>? onOpen;

  @override
  State<BlueprintRecordCards> createState() => _BlueprintRecordCardsState();
}

class _BlueprintRecordCardsState extends State<BlueprintRecordCards> {
  static const _pageSize = 6;
  final _scrollController = ScrollController();
  int _page = 0;

  @override
  void didUpdateWidget(BlueprintRecordCards oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.records, widget.records)) _goToPage(0);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    _page = page;
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 600 ? 2 : 1;
          final wide = columns == 2;
          final records = widget.records;
          final pages = (records.length / _pageSize).ceil();
          final start = wide ? _page * _pageSize : 0;
          final end = wide
              ? (start + _pageSize).clamp(start, records.length)
              : records.length;
          final pageList = ListView.builder(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              widget.hasCreateButton && !wide ? 88 : 16,
            ),
            itemCount: ((end - start) / columns).ceil(),
            itemBuilder: (context, index) {
              final first = start + index * columns;
              Widget card(int position) {
                final record = records[position];
                return _BlueprintRecordCard(
                  index: position,
                  columns: widget.columns,
                  record: record,
                  cell: widget.cell,
                  textOf: widget.textOf,
                  actions: widget.actions(record),
                  onOpen: widget.onOpen == null
                      ? null
                      : () => widget.onOpen!(record),
                );
              }

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: card(first)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: first + 1 < end
                                ? card(first + 1)
                                : const SizedBox.shrink(),
                          ),
                        ],
                      )
                    : card(first),
              );
            },
          );
          if (!wide) return pageList;
          final pageStart = (_page - 1).clamp(0, (pages - 3).clamp(0, pages));
          final pageEnd = (pageStart + 3).clamp(pageStart, pages);
          return Column(
            children: [
              Expanded(child: pageList),
              SafeArea(
                top: false,
                minimum: EdgeInsets.fromLTRB(
                    16, 4, 16, widget.hasCreateButton ? 72 : 8),
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text(
                          'Showing ${start + 1} – $end of ${records.length} records'),
                      if (pages > 1)
                        Wrap(
                          spacing: 6,
                          children: [
                            OutlinedButton(
                              onPressed: _page == 0
                                  ? null
                                  : () => setState(() => _goToPage(_page - 1)),
                              child: const Text('Previous'),
                            ),
                            for (var page = pageStart; page < pageEnd; page++)
                              _page == page
                                  ? FilledButton(
                                      onPressed: () {},
                                      child: Text('${page + 1}'),
                                    )
                                  : OutlinedButton(
                                      onPressed: () =>
                                          setState(() => _goToPage(page)),
                                      child: Text('${page + 1}'),
                                    ),
                            OutlinedButton(
                              onPressed: _page + 1 >= pages
                                  ? null
                                  : () => setState(() => _goToPage(_page + 1)),
                              child: const Text('Next'),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      );
}

class _BlueprintRecordCard extends StatelessWidget {
  const _BlueprintRecordCard({
    required this.index,
    required this.columns,
    required this.record,
    required this.cell,
    required this.textOf,
    required this.actions,
    this.onOpen,
  });

  final int index;
  final List<AdminModuleColumn> columns;
  final Map<String, dynamic> record;
  final RecordCellBuilder cell;
  final RecordTextOf textOf;
  final List<Widget> actions;
  final VoidCallback? onOpen;

  static const _accents = [
    Color(0xFF1579D5),
    Color(0xFFC0650D),
    Color(0xFF7349BB),
    Color(0xFF187789),
  ];
  static const _titleFields = [
    'invoicenumber',
    'invoiceno',
    'billno',
    'billnumber',
    'transfernumber',
    'transferno',
    'transferid',
    'ordernumber',
    'orderno',
    'productname',
    'categoryname',
    'brandname',
    'name',
  ];
  static const _dateFields = [
    'billedon',
    'billdate',
    'invoicedate',
    'createdat',
    'createdon',
    'transactiondate',
    'transferdate',
    'orderdate',
    'movementdate',
    'date',
  ];
  static const _statusFields = [
    'status',
    'transferstatus',
    'orderstatus',
    'paymentstatus',
    'paymentmode',
    'paidby',
  ];
  static const _moneyFields = {
    'totalamount',
    'grandtotal',
    'billtotal',
    'finalprice',
    'mrpprice',
    'unitprice',
    'price',
    'amount',
  };
  static const _quantityFields = {'qty', 'quantity', 'changequantity'};
  static final _nonLetters = RegExp(r'[^a-z]');

  String _name(String field) =>
      field.split('.').last.toLowerCase().replaceAll(_nonLetters, '');

  bool _matches(AdminModuleColumn column, String name) =>
      !column.isImage &&
      (_name(column.field) == name || _name(column.label) == name);

  String _text(AdminModuleColumn column) => textOf(record, column).trim();

  AdminModuleColumn? _find(List<String> names) {
    for (final name in names) {
      for (final column in columns) {
        if (_matches(column, name) &&
            _text(column).isNotEmpty &&
            _text(column) != '—') {
          return column;
        }
      }
    }
    return null;
  }

  String _date(BuildContext context, AdminModuleColumn column) {
    final raw = _text(column);
    final date = DateTime.tryParse(raw)?.toLocal();
    if (date == null) return raw;
    final localizations = MaterialLocalizations.of(context);
    final day = localizations.formatShortDate(date);
    if (!raw.contains(':')) return day;
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(date),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '$day · $time';
  }

  @override
  Widget build(BuildContext context) {
    final date = _find(_dateFields);
    final status = _find(_statusFields);
    final namedTitle = _find(_titleFields);
    final title = namedTitle ??
        columns
            .where((column) =>
                !column.isImage &&
                column != date &&
                column != status &&
                _text(column) != '—' &&
                _text(column).isNotEmpty)
            .firstOrNull;
    final hasPayment = _find(const ['paymentmode', 'paidby']) != null;
    final fields = columns
        .where((column) =>
            column != title &&
            column != date &&
            (column != status ||
                _matches(column, 'paymentmode') ||
                _matches(column, 'paidby')))
        .toList();
    final accent = _accents[index % _accents.length];
    final titleStyle = Theme.of(context).textTheme.titleMedium?.copyWith(
          color: AppColors.primaryDark,
          fontWeight: FontWeight.w800,
        );
    final positiveStatus = status != null &&
        const {'cash', 'received', 'completed', 'paid'}
            .contains(_text(status).toLowerCase());
    return Card(
      margin: EdgeInsets.zero,
      color: AppColors.card,
      surfaceTintColor: Colors.transparent,
      shadowColor: AppColors.primaryDark.withValues(alpha: 0.20),
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  border: BorderDirectional(
                      start: BorderSide(color: accent, width: 5)),
                ),
                child: Padding(
                  padding:
                      const EdgeInsetsDirectional.only(start: 12, bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (title != null || status != null)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (title != null && namedTitle == null)
                                    Text(title.label,
                                        style: const TextStyle(
                                          color: AppColors.textMuted,
                                          fontSize: 12,
                                        )),
                                  if (title != null)
                                    Tooltip(
                                      message: _text(title),
                                      excludeFromSemantics: true,
                                      child: Text(
                                        _text(title),
                                        style: titleStyle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  if (date != null)
                                    Text(_date(context, date),
                                        style: const TextStyle(
                                            color: AppColors.textMuted)),
                                ],
                              ),
                            ),
                            if (status != null) ...[
                              const SizedBox(width: 8),
                              Flexible(
                                child: Align(
                                  alignment: AlignmentDirectional.topEnd,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: positiveStatus
                                          ? const Color(0xFFD8F3DC)
                                          : AppColors.primaryTint,
                                      borderRadius: BorderRadius.circular(30),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 5),
                                      child: Text(
                                        _text(status),
                                        style: TextStyle(
                                            color: positiveStatus
                                                ? const Color(0xFF185829)
                                                : AppColors.primaryDark,
                                            fontWeight: FontWeight.w800),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        )
                      else if (date != null)
                        Text(_date(context, date)),
                      if (fields.isNotEmpty) ...[
                        const Divider(height: 18, color: AppColors.border),
                        LayoutBuilder(builder: (context, constraints) {
                          final count = fields.length
                              .clamp(1, constraints.maxWidth >= 240 ? 3 : 2);
                          final width =
                              (constraints.maxWidth / count).floorToDouble();
                          return Wrap(
                            runSpacing: 10,
                            children: [
                              for (final (position, column) in fields.indexed)
                                SizedBox(
                                  width: width,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      border: position % count == 0
                                          ? null
                                          : const BorderDirectional(
                                              start: BorderSide(
                                                  color: AppColors.border)),
                                    ),
                                    child: Padding(
                                      padding: EdgeInsetsDirectional.only(
                                        start: position % count == 0 ? 0 : 10,
                                        end: 6,
                                      ),
                                      child: _Field(
                                        label: column.label,
                                        uppercase: false,
                                        child: column.isImage
                                            ? cell(record, column)
                                            : _value(column, hasPayment),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        }),
                      ],
                    ],
                  ),
                ),
              ),
              if (actions.isNotEmpty) ...[
                const Divider(height: 8, color: AppColors.border),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _value(AdminModuleColumn column, bool hasPayment) {
    final raw = _text(column);
    final value = num.tryParse(raw.replaceAll(',', ''));
    final isMoney = _moneyFields.any((name) => _matches(column, name)) ||
        (hasPayment && _matches(column, 'total'));
    final isNegativeQuantity = (value ?? 0) < 0 &&
        _quantityFields.any((name) => _matches(column, name));
    String text = raw;
    if (isMoney && value != null && value.isFinite) {
      final price = formatRupees(value);
      text = '₹$price${price.contains('.') ? '' : '.00'}';
    }
    return Text(
      text,
      style: TextStyle(
        color: isNegativeQuantity
            ? const Color(0xFFB52626)
            : AppColors.primaryDark,
        fontWeight: FontWeight.w800,
        fontSize: 15,
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field(
      {required this.label, required this.child, this.uppercase = true});
  final String label;
  final Widget child;
  final bool uppercase;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            uppercase ? label.toUpperCase() : label,
            style: TextStyle(
              fontSize: uppercase ? 10.5 : 12,
              letterSpacing: uppercase ? 0.8 : null,
              fontWeight: FontWeight.w700,
              color: AppColors.primary.withValues(alpha: 0.65),
            ),
          ),
          const SizedBox(height: 2),
          DefaultTextStyle.merge(
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: AppColors.text,
            ),
            child: child,
          ),
        ],
      );
}

/// A soft gradient circle with the first letters of [text].
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({super.key, required this.text, this.size = 48});
  final String text;
  final double size;

  static const _palettes = [
    [Color(0xFF2D518F), Color(0xFF4F7BC8)],
    [Color(0xFF00897B), Color(0xFF26A69A)],
    [Color(0xFF8E24AA), Color(0xFFBA68C8)],
    [Color(0xFFEF6C00), Color(0xFFFFA726)],
    [Color(0xFFC2185B), Color(0xFFF06292)],
    [Color(0xFF3949AB), Color(0xFF7986CB)],
  ];

  String get _initials {
    final words = text
        .trim()
        .split(RegExp(r'[\s_-]+'))
        .where((w) => w.isNotEmpty && w != '—')
        .toList();
    if (words.isEmpty) return '•';
    final letters = words.take(2).map((w) => w.characters.first).join();
    return letters.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final colors = _palettes[text.hashCode.abs() % _palettes.length];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: ExcludeSemantics(
        child: Text(
          _initials,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: size * 0.36,
          ),
        ),
      ),
    );
  }
}

/// Fades and lifts an item in, slightly after the one before it.
class _FadeIn extends StatelessWidget {
  const _FadeIn({required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 240 + 40 * index.clamp(0, 10)),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 10 * (1 - t)),
            child: child,
          ),
        ),
        child: child,
      );
}
