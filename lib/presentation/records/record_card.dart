import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';
import '../../domain/repositories/admin_module_repository.dart';
import 'record_cells.dart';
import 'record_list_logic.dart';
import 'record_list_logic.dart' as logic show pictureOf;

/// What every card in one grid shows, worked out once from the blueprint
/// columns and the page's records so all cards share one layout.
class CardLayout {
  CardLayout._({
    required this.columns,
    required this.picture,
    required this.title,
    required this.extras,
    required this.hasActions,
    required this.hasCart,
  });

  factory CardLayout.of(
    List<AdminModuleColumn> columns,
    List<Map<String, dynamic>> records, {
    required bool hasActions,
    bool hasCart = false,
  }) {
    final picture = pictureColumnOf(columns, records);
    final title =
        records.isEmpty ? null : titleColumnOf(records.first, columns);
    return CardLayout._(
      columns: columns,
      picture: picture,
      title: title,
      extras: cardExtraColumns(columns, picture: picture, title: title),
      hasActions: hasActions,
      hasCart: hasCart,
    );
  }

  final List<AdminModuleColumn> columns;
  final AdminModuleColumn? picture;
  final AdminModuleColumn? title;
  final List<AdminModuleColumn> extras;

  /// The record's picture. A blueprint image column (already resolved by
  /// the repository, possibly to bytes) is used as it is; otherwise the
  /// picture is worked out from the record ([pictureOf]).
  Object? pictureOf(Map<String, dynamic> record) {
    final column = picture;
    if (column != null && column.isImage) {
      final value = valueAt(record, column.field);
      return isEmptyValue(value) ? null : value;
    }
    return logic.pictureOf(record, columns);
  }

  final bool hasActions;

  /// Room is kept for the cart stepper's error text.
  final bool hasCart;

  static const _border = 1.0;
  static const _padding = 10.0;
  static const _gap = 4.0;
  static const _titleHeight = 51.0;
  static const _extraHeight = 16.0;
  static const _offerHeight = 34.0;
  static const actionsHeight = 34.0;
  static const _cartError = 28.0;

  /// The card's height at [width]; [textScale] grows the text rows.
  double heightFor(double width, {double textScale = 1}) {
    final inner = width - 2 * (_border + _padding);
    var height = 2 * (_border + _padding);
    height += inner + _gap;
    height += 6 + _titleHeight * textScale;
    height += extras.length * (_gap + _extraHeight * textScale);
    height += _gap + 4 + _offerHeight * textScale;
    if (hasActions) {
      height += _gap + 8 + actionsHeight + (hasCart ? _cartError : 0);
    }
    return height + 2;
  }
}

/// A product-style card: picture with discount badge, a 3-line title, extra
/// fields, the offer row (size, MRP, selling price) and the actions.
/// Pressing or hovering lifts it 4 px (no lift with reduced motion).
class RecordCard extends StatefulWidget {
  const RecordCard({
    super.key,
    required this.record,
    required this.layout,
    this.actions,
    this.onTap,
  });

  final Map<String, dynamic> record;
  final CardLayout layout;
  final Widget? actions;
  final VoidCallback? onTap;

  @override
  State<RecordCard> createState() => _RecordCardState();
}

class _RecordCardState extends State<RecordCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;
    final record = widget.record;
    final raised = _hovered || _pressed;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final offer = cardOfferOf(record);
    final title = cardTitleOf(record, layout.columns);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Picture(source: layout.pictureOf(record), discount: offer.discount),
        const SizedBox(height: CardLayout._gap),
        const SizedBox(height: 6),
        SizedBox(
          height: CardLayout._titleHeight * scale,
          child: Text(
            title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              height: 17 / 14,
              color: Gray.g9,
            ),
          ),
        ),
        for (final column in layout.extras) ...[
          const SizedBox(height: CardLayout._gap),
          SizedBox(
            height: CardLayout._extraHeight * scale,
            child: Row(children: [
              Flexible(
                child: Text('${column.label} ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Tone.dimmed)),
              ),
              Expanded(
                child: Text(
                  formatValue(valueAt(record, column.field)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Gray.g8),
                ),
              ),
            ]),
          ),
        ],
        const SizedBox(height: CardLayout._gap + 4),
        SizedBox(
          height: CardLayout._offerHeight * scale,
          child: _OfferRow(offer: offer),
        ),
        const Spacer(),
        if (widget.actions != null)
          Align(
            alignment: AlignmentDirectional.bottomEnd,
            child: widget.actions,
          ),
      ],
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
          duration: const Duration(milliseconds: 200),
          curve: Curves.ease,
          transform:
              Matrix4.translationValues(0, raised && !reduceMotion ? -4 : 0, 0),
          padding: const EdgeInsets.all(CardLayout._padding),
          decoration: BoxDecoration(
            color: Tone.surface,
            borderRadius: BorderRadius.circular(Radii.lg),
            border: Border.all(color: raised ? Brand.c200 : Gray.g2),
            boxShadow: raised ? Shadows.cardRaised : Shadows.card,
          ),
          child: content,
        ),
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture({required this.source, required this.discount});

  final Object? source;
  final num? discount;

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 1,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Gray.g0,
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: Stack(fit: StackFit.expand, children: [
            RecordImage(source: source, cacheWidth: 480),
            if (discount != null && discount! > 0)
              Positioned(
                top: 0,
                left: 0,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 42),
                  padding: const EdgeInsets.fromLTRB(5, 4, 5, 4),
                  decoration: const BoxDecoration(
                    color: Brand.c600,
                    borderRadius: BorderRadius.only(
                        bottomRight: Radius.circular(Radii.sm)),
                  ),
                  child: Text(
                    '${discount!.round()}%\nOFF',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                ),
              ),
          ]),
        ),
      );
}

/// Size on the left; prices on the right (MRP big, selling price small
/// above it when it differs), aligned to the bottom.
class _OfferRow extends StatelessWidget {
  const _OfferRow({required this.offer});

  final CardOffer offer;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Text(
              offer.size ?? '',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 15 / 12,
                color: Gray.g7,
              ),
            ),
          ),
          if (offer.main != null) ...[
            const SizedBox(width: 6),
            Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (offer.secondary != null)
                  Text(
                    formatCurrencyINR(offer.secondary!),
                    maxLines: 1,
                    softWrap: false,
                    style: const TextStyle(fontSize: 10, color: Tone.dimmed),
                  ),
                Text(
                  formatCurrencyINR(offer.main!),
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    height: 20 / 17,
                    color: Tone.ink,
                  ),
                ),
              ],
            ),
          ],
        ],
      );
}

/// Equal-height cards: 2 columns on phones, otherwise as many as fit at
/// 168 px or more (at most 6), 16 apart across and 22 down.
class RecordCardGrid extends StatelessWidget {
  const RecordCardGrid({
    super.key,
    required this.records,
    required this.layout,
    required this.cardBuilder,
    this.controller,
    this.padding = EdgeInsets.zero,
    this.phone = false,
  });

  /// Phone layout: always 2 columns.
  final bool phone;
  final List<Map<String, dynamic>> records;
  final CardLayout layout;
  final Widget Function(BuildContext context, int index) cardBuilder;
  final ScrollController? controller;
  final EdgeInsets padding;

  static const minCardWidth = 168.0;
  static const maxColumns = 6;
  static const gapX = 16.0;
  static const gapY = 22.0;

  /// Columns at [width]: 2 on phones (screen narrower than 600).
  static int columnsFor(double width, {required bool phone}) {
    if (phone) return 2;
    return ((width + gapX) / (minCardWidth + gapX))
        .floor()
        .clamp(1, maxColumns);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth - padding.horizontal;
          final count = columnsFor(width, phone: phone);
          final cardWidth = (width - gapX * (count - 1)) / count;
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          return CustomScrollView(
            controller: controller,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: padding,
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: count,
                    crossAxisSpacing: gapX,
                    mainAxisSpacing: gapY,
                    mainAxisExtent:
                        layout.heightFor(cardWidth, textScale: scale),
                  ),
                  delegate: SliverChildBuilderDelegate(
                    cardBuilder,
                    childCount: records.length,
                  ),
                ),
              ),
            ],
          );
        },
      );
}
