import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../domain/entities/models.dart' show mrpIn;
import '../../../domain/repositories/admin_module_repository.dart';
import '../../shared/widgets/product_card.dart' show formatRupees;
import 'thermal_invoice_screen.dart';

/// Receipt-style details for a completed walk-in order.
///
/// The order endpoint returns the order fields together with nested `items`
/// and `payments`, which cannot be meaningfully shown by the generic record
/// table.
class WalkInBillScreen extends StatefulWidget {
  const WalkInBillScreen({
    super.key,
    required this.load,
    this.title = 'View Bill',
    this.allowPrinting = false,
    this.startPrinting = false,
  });

  final Future<AdminModuleData> Function() load;
  final String title;
  final bool allowPrinting;
  final bool startPrinting;

  @override
  State<WalkInBillScreen> createState() => _WalkInBillScreenState();
}

class _WalkInBillScreenState extends State<WalkInBillScreen> {
  late final Future<AdminModuleData> _bill = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<AdminModuleData>(
        future: _bill,
        builder: (context, snapshot) {
          final record = snapshot.data?.records.singleOrNull;
          if (record != null && widget.startPrinting) {
            return ThermalInvoiceScreen(order: record);
          }
          return Scaffold(
            backgroundColor: AppColors.primarySoft,
            appBar: AppBar(
              title: Text(widget.title),
              actions: [
                if (widget.allowPrinting && record != null)
                  IconButton(
                      tooltip: 'Print bill',
                      icon: const Icon(Icons.print),
                      onPressed: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                                builder: (_) =>
                                    ThermalInvoiceScreen(order: record)),
                          )),
              ],
            ),
            body: _body(context, snapshot, record),
          );
        },
      );

  Widget _body(BuildContext context, AsyncSnapshot<AdminModuleData> snapshot,
      Map<String, dynamic>? record) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Could not load this bill.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      );
    }
    if (record == null) {
      return const Center(child: Text('No bill details found.'));
    }
    return _BillBody(record: record);
  }
}

class _BillBody extends StatelessWidget {
  const _BillBody({required this.record});

  final Map<String, dynamic> record;

  String _text(String key, {String empty = '—'}) {
    final value = record[key]?.toString().trim();
    return value == null || value.isEmpty || value == 'null' ? empty : value;
  }

  num _number(String key) => switch (record[key]) {
        num value => value,
        final Object? value => num.tryParse(value?.toString() ?? '') ?? 0,
      };

  List<Map> _rows(String key) =>
      (record[key] as List?)?.whereType<Map>().toList(growable: false) ??
      const [];

  String _date(BuildContext context, String key) {
    final raw = _text(key, empty: '');
    final value = DateTime.tryParse(raw)?.toLocal();
    if (value == null) return raw.isEmpty ? '—' : raw;
    final localizations = MaterialLocalizations.of(context);
    final day = localizations.formatShortDate(value);
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(value),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '$day · $time';
  }

  @override
  Widget build(BuildContext context) {
    final items = _rows('items');
    final payments = _rows('payments');
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        _section(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Text(
                    _text('orderNo'),
                    style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                _Status(label: _text('paymentStatus')),
              ]),
              const SizedBox(height: 6),
              Text(
                _date(context, 'placedAt'),
                style: const TextStyle(color: AppColors.textMuted),
              ),
              const Divider(height: 24),
              Wrap(
                spacing: 28,
                runSpacing: 12,
                children: [
                  _Detail(label: 'Customer', value: _text('customerName')),
                  _Detail(label: 'Phone', value: _text('customerPhone')),
                  _Detail(label: 'Location', value: _text('locationCode')),
                  _Detail(label: 'Fulfilment', value: _text('fulfilmentType')),
                  _Detail(label: 'Order status', value: _text('orderStatus')),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _heading('Items (${_text('itemCount', empty: '${items.length}')})'),
        const SizedBox(height: 8),
        if (items.isEmpty)
          _section(child: const Text('No items are recorded for this bill.'))
        else
          _section(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, item) in items.indexed) ...[
                  _BillItem(item: item),
                  if (index + 1 < items.length)
                    const Divider(height: 1, color: AppColors.border),
                ],
              ],
            ),
          ),
        const SizedBox(height: 14),
        _heading('Bill summary'),
        const SizedBox(height: 8),
        _section(
          child: Column(children: [
            _Amount(label: 'Subtotal', value: _number('subtotal')),
            _Amount(label: 'Discount', value: _number('discountTotal')),
            _Amount(label: 'Delivery fee', value: _number('deliveryFee')),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Divider(height: 1),
            ),
            _Amount(
              label: 'Grand total',
              value: _number('grandTotal'),
              strong: true,
            ),
          ]),
        ),
        if (payments.isNotEmpty) ...[
          const SizedBox(height: 14),
          _heading('Payment'),
          const SizedBox(height: 8),
          for (final payment in payments) ...[
            _Payment(payment: payment),
            if (payment != payments.last) const SizedBox(height: 8),
          ],
        ],
        if (_text('notes', empty: '').isNotEmpty) ...[
          const SizedBox(height: 14),
          _heading('Notes'),
          const SizedBox(height: 8),
          _section(child: Text(_text('notes'))),
        ],
      ],
    );
  }

  Widget _heading(String text) => Text(text,
      style: const TextStyle(
          color: AppColors.text, fontSize: 16, fontWeight: FontWeight.w800));

  Widget _section(
          {required Widget child,
          EdgeInsets padding = const EdgeInsets.all(16)}) =>
      Container(
        padding: padding,
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: child,
      );
}

class _BillItem extends StatelessWidget {
  const _BillItem({required this.item});
  final Map item;

  String _text(String key) => item[key]?.toString().trim().isNotEmpty == true
      ? item[key].toString()
      : '—';
  num _number(String key) => item[key] is num
      ? item[key] as num
      : num.tryParse(item[key]?.toString() ?? '') ?? 0;

  num get _mrp => switch (mrpIn(item)) {
        final num value => value,
        final value => num.tryParse('${value ?? ''}') ?? 0,
      };

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_text('variantName'),
              style: const TextStyle(
                  color: AppColors.text,
                  fontWeight: FontWeight.w800,
                  fontSize: 15)),
          const SizedBox(height: 4),
          Text('UPC: ${_text('upc')}',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
          const SizedBox(height: 12),
          Row(children: [
            _Detail(label: 'Qty', value: _text('quantity')),
            const SizedBox(width: 28),
            _Detail(
                label: 'Unit price',
                value: '₹${formatRupees(_mrp)}'),
            const Spacer(),
            _Detail(
              label: 'Total',
              value: '₹${formatRupees(_number('lineTotal'))}',
              strong: true,
              alignEnd: true,
            ),
          ]),
        ]),
      );
}

class _Payment extends StatelessWidget {
  const _Payment({required this.payment});
  final Map payment;

  String _text(String key, {String empty = '—'}) {
    final value = payment[key]?.toString().trim();
    return value == null || value.isEmpty || value == 'null' ? empty : value;
  }

  num _number(String key) => payment[key] is num
      ? payment[key] as num
      : num.tryParse(payment[key]?.toString() ?? '') ?? 0;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text('${_text('paymentMode')} · ${_text('paymentMethod')}',
                  style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w800)),
            ),
            _Status(label: _text('status')),
          ]),
          const SizedBox(height: 10),
          _Detail(
              label: 'Amount',
              value: '₹${formatRupees(_number('amount'))}',
              strong: true),
          if (_text('gateway', empty: '').isNotEmpty) ...[
            const SizedBox(height: 8),
            _Detail(label: 'Gateway', value: _text('gateway')),
          ],
          if (_text('gatewayPaymentId', empty: '').isNotEmpty) ...[
            const SizedBox(height: 8),
            _Detail(label: 'Payment ID', value: _text('gatewayPaymentId')),
          ],
        ]),
      );
}

class _Detail extends StatelessWidget {
  const _Detail({
    required this.label,
    required this.value,
    this.strong = false,
    this.alignEnd = false,
  });
  final String label;
  final String value;
  final bool strong;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment:
            alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
          const SizedBox(height: 2),
          Text(value,
              textAlign: alignEnd ? TextAlign.end : null,
              style: TextStyle(
                color: AppColors.text,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
              )),
        ],
      );
}

class _Amount extends StatelessWidget {
  const _Amount(
      {required this.label, required this.value, this.strong = false});
  final String label;
  final num value;
  final bool strong;

  @override
  Widget build(BuildContext context) => Row(children: [
        Text(label,
            style: TextStyle(
              color: AppColors.text,
              fontWeight: strong ? FontWeight.w800 : FontWeight.w500,
            )),
        const Spacer(),
        Text('₹${formatRupees(value)}',
            style: TextStyle(
              color: AppColors.primaryDark,
              fontSize: strong ? 18 : 15,
              fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
            )),
      ]);
}

class _Status extends StatelessWidget {
  const _Status({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final success = const {'PAID', 'SUCCESS', 'COMPLETED'}.contains(label);
    final color = success ? const Color(0xFF16803C) : AppColors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(label,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w800)),
    );
  }
}
