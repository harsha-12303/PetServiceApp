import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../domain/entities/models.dart' show mrpIn;
import 'thermal_printer.dart';

class ThermalInvoiceScreen extends StatefulWidget {
  const ThermalInvoiceScreen({
    super.key,
    required this.order,
    this.printer = const ThermalPrinter(),
  });

  final Map<String, dynamic> order;
  final ThermalPrinter printer;

  @override
  State<ThermalInvoiceScreen> createState() => _ThermalInvoiceScreenState();
}

class _ThermalInvoiceScreenState extends State<ThermalInvoiceScreen> {
  final _receiptKey = GlobalKey();
  ReceiptPaper? _paper;
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.printer.available) _print(automatic: true);
    });
  }

  void _notice(String message, {bool selectPrinter = false}) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        action: selectPrinter
            ? SnackBarAction(
                label: 'Select printer',
                onPressed: () => _print(changePrinter: true))
            : null,
      ));
  }

  Future<void> _print(
      {bool automatic = false, bool changePrinter = false}) async {
    if (_printing || !widget.printer.available) return;
    setState(() => _printing = true);
    try {
      final printer = widget.printer;
      final saved = await printer.savedPrinter();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      var selection = changePrinter ? null : saved;
      if (selection == null) {
        if (automatic) {
          _notice('Select a paired Bluetooth printer to print this bill.',
              selectPrinter: true);
          return;
        }
        selection = await showDialog<PrinterSelection>(
          context: context,
          builder: (_) => _PrinterPicker(printer: printer, previous: saved),
        );
        if (selection == null || !mounted) return;
        await printer.savePrinter(selection);
      }
      if (!mounted) return;
      final paper = selection.paper;
      setState(() => _paper = paper);
      await precacheImage(_Receipt.logo, context);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final receipt = await _capture(paper);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      await printer.send(selection, receipt);
      // The printer can still be changed from here.
      _notice('Bill sent to ${selection.device.name}.', selectPrinter: true);
    } on PlatformException catch (error) {
      _notice(error.message ?? 'Could not send the bill to the printer.',
          selectPrinter:
              error.code == 'not_paired' || error.code == 'permission');
    } on Exception {
      _notice('Could not prepare the bill for printing.');
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<Uint8List> _capture(ReceiptPaper paper) async {
    final boundary = _receiptKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary ||
        !boundary.hasSize ||
        boundary.size.isEmpty) {
      throw PlatformException(
          code: 'receipt_unavailable', message: 'The invoice is not ready.');
    }
    final ratio = (paper.dots - .01) / boundary.size.width;
    if (boundary.size.height * ratio > 6500) {
      throw PlatformException(
          code: 'large_receipt',
          message: 'This bill is too long for a single thermal receipt.');
    }
    final image = await boundary.toImage(pixelRatio: ratio);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bytes == null) {
        throw PlatformException(
            code: 'receipt_unavailable',
            message: 'Could not capture the invoice.');
      }
      return await compute(encodeThermalReceipt, (
        rgba:
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        width: image.width,
        height: image.height,
      ));
    } finally {
      image.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: const Text('Print Bill'),
          actions: [
            // Prints to the saved printer, or asks for one the first time.
            if (widget.printer.available)
              IconButton(
                  tooltip: 'Print bill',
                  icon: const Icon(Icons.print),
                  onPressed: _printing ? null : () => _print()),
          ],
        ),
        body: Column(
          children: [
            if (_printing) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 16),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width:
                          _paper?.layoutWidth ?? ReceiptPaper.mm80.layoutWidth,
                      child: RepaintBoundary(
                        key: _receiptKey,
                        child: MediaQuery.withNoTextScaling(
                          child: _Receipt(
                            order: widget.order,
                            printingWidth: _paper != null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}

class _PrinterPicker extends StatefulWidget {
  const _PrinterPicker({required this.printer, this.previous});

  final ThermalPrinter printer;
  final PrinterSelection? previous;

  @override
  State<_PrinterPicker> createState() => _PrinterPickerState();
}

class _PrinterPickerState extends State<_PrinterPicker> {
  late Future<List<PairedPrinter>> _devices = widget.printer.pairedPrinters();
  late ReceiptPaper _paper = widget.previous?.paper ?? ReceiptPaper.mm80;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Bluetooth printer'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<ReceiptPaper>(
                    initialValue: _paper,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Paper width'),
                    items: [
                      for (final paper in ReceiptPaper.values)
                        DropdownMenuItem(
                            value: paper, child: Text(paper.label)),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _paper = value);
                    },
                  ),
                  const SizedBox(height: 12),
                  FutureBuilder<List<PairedPrinter>>(
                    future: _devices,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const LinearProgressIndicator();
                      }
                      final error = snapshot.error;
                      if (error != null) {
                        return Text(error is PlatformException
                            ? error.message ?? 'Could not load paired devices.'
                            : 'Could not load paired devices.');
                      }
                      final devices = snapshot.data ?? const <PairedPrinter>[];
                      if (devices.isEmpty) {
                        return const Text(
                            'Pair your thermal printer in Android Bluetooth settings.');
                      }
                      return Column(children: [
                        for (final device in devices)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.print_outlined),
                            title: Text(device.name),
                            subtitle: Text(device.address),
                            selected: device.address ==
                                widget.previous?.device.address,
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.pop(
                                context, (device: device, paper: _paper)),
                          ),
                      ]);
                    },
                  ),
                  TextButton(
                    onPressed: () => setState(
                        () => _devices = widget.printer.pairedPrinters()),
                    child: const Text('Refresh paired devices'),
                  ),
                ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: widget.printer.openBluetoothSettings,
              child: const Text('Bluetooth settings')),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close')),
        ],
      );
}

class _Receipt extends StatelessWidget {
  const _Receipt({required this.order, required this.printingWidth});

  static const logo = AssetImage('assets/images/logo_silhouette.png');
  static final _whole = NumberFormat.decimalPattern('en_IN');
  static final _fractional = NumberFormat('#,##,##0.00', 'en_IN');
  final Map<String, dynamic> order;
  final bool printingWidth;

  static num? _number(Object? value) {
    final number =
        value is num ? value : num.tryParse('$value'.replaceAll(',', ''));
    return number?.isFinite == true ? number : null;
  }

  static String _money(num? value, {bool payable = false}) {
    if (value == null) return '—';
    final whole = value.roundToDouble() == value;
    return '₹${(whole ? _whole : _fractional).format(value)}${payable && whole ? '/-' : ''}';
  }

  static String _text(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? '—' : text;
  }

  List<Map> _rows(String key) => switch (order[key]) {
        final List values => values.whereType<Map>().toList(),
        _ => const [],
      };

  String get _date {
    final raw = order['placedAt'] ??
        order['createdAt'] ??
        order['invoiceDate'] ??
        order['billedOn'];
    final date = DateTime.tryParse(_text(raw));
    if (date == null) return _text(raw);
    final time =
        date.isUtc ? date.add(const Duration(hours: 5, minutes: 30)) : date;
    return DateFormat('d MMM yyyy, h:mm a', 'en_US')
        .format(time)
        .replaceFirst(RegExp(r' [AP]M$'), time.hour < 12 ? ' am' : ' pm');
  }

  String get _payment {
    final payments = _rows('payments');
    final methods = <String>{};
    for (final payment in payments) {
      final status = _text(payment['status']).toUpperCase();
      if (const {'—', 'PAID', 'SUCCESS', 'COMPLETED', 'CAPTURED'}
          .contains(status)) {
        final method = payment['paymentMethod'] ?? payment['paymentMode'];
        if (method != null) methods.add(_text(method).toUpperCase());
      }
    }
    return methods.isEmpty
        ? _text(order['paymentMethod'] ??
                order['paymentMode'] ??
                order['paidBy'])
            .toUpperCase()
        : methods.join(' / ');
  }

  @override
  Widget build(BuildContext context) {
    final items = _rows('items');
    num units = 0;
    num mrpTotal = 0;
    var completeMrp = items.isNotEmpty;
    for (final item in items) {
      final quantity = _number(item['quantity']);
      final mrp = _number(mrpIn(item));
      units += quantity ?? 0;
      if (quantity == null || mrp == null) {
        completeMrp = false;
      } else {
        mrpTotal += quantity * mrp;
      }
    }
    final total = _number(
        order['grandTotal'] ?? order['totalAmount'] ?? order['billTotal']);
    final mrp = _number(order['mrpTotal']) ?? (completeMrp ? mrpTotal : null);
    // What the customer saved against MRP; shown only when positive.
    final saved =
        mrp != null && total != null && mrp > total ? mrp - total : null;
    final invoice = _text(order['orderNo'] ??
        order['invoiceNumber'] ??
        order['billNo'] ??
        order['id']);
    return ColoredBox(
      color: Colors.white,
      child: Padding(
        padding: printingWidth
            // The full print width: 48 characters a line on 80 mm.
            ? const EdgeInsets.symmetric(vertical: 4)
            : const EdgeInsets.fromLTRB(16, 16, 16, 18),
        child: DefaultTextStyle(
          // Monospaced sans-serif sized like the printer's own font: 16 px
          // prints as 12x24 dots (about 9 pt), 48 characters a line on
          // 80 mm. Line height matches the printer's default 30-dot spacing.
          style: const TextStyle(
              color: Colors.black,
              fontSize: 16,
              height: 1.25,
              fontFamily: 'UbuntuMono',
              // Ubuntu Mono has no ₹ sign; the system font draws it.
              fontFamilyFallback: ['sans-serif']),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Image(
                  image: logo,
                  width: 42,
                  height: 42,
                  fit: BoxFit.contain,
                  color: Colors.black),
              const SizedBox(width: 7),
              const SizedBox(
                  width: 2, height: 34, child: ColoredBox(color: Colors.black)),
              const SizedBox(width: 7),
              const Expanded(
                  child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('PetCited',
                        style: TextStyle(
                            // The brand wordmark keeps its own font.
                            fontFamily: 'sans-serif',
                            fontSize: 33,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -1))),
              )),
              const SizedBox(width: 10),
              Flexible(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                    const Text('INVOICE',
                        style: TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 22)),
                    // One line: shrinks slightly instead of wrapping.
                    FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          invoice,
                          maxLines: 1,
                        )),
                  ])),
            ]),
            const _Rule(before: 6, after: 8),
            Text('Date: $_date'),
            const _Rule(dashed: true, before: 8, after: 14),
            _identity('Customer:', _text(order['customerName'])),
            _identity(
                'Mobile:', _text(order['customerPhone'] ?? order['mobile'])),
            const _Rule(dashed: true, before: 13, after: 6),
            const _Rule(after: 5),
            const _ItemColumns(
                name: 'ITEMS',
                qty: 'QTY',
                mrp: 'MRP',
                price: 'PRICE',
                heading: true),
            const _Rule(before: 5, after: 6),
            if (items.isEmpty) const Text('No items'),
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: _ItemColumns(
                  name: _text(item['variantName'] ??
                      item['productName'] ??
                      item['name'] ??
                      item['upc']),
                  qty: _text(item['quantity']),
                  mrp: _money(_number(mrpIn(item))),
                  price: _money(_number(item['lineTotal'] ??
                      (_number(mrpIn(item)) != null &&
                              _number(item['quantity']) != null
                          ? _number(mrpIn(item))! *
                              _number(item['quantity'])!
                          : null))),
                ),
              ),
            const _Rule(before: 3, after: 8),
            _total(
                'Total items (${_whole.format(units)} ${units == 1 ? 'unit' : 'units'})',
                _text(order['itemCount'] ?? items.length)),
            _total('MRP total', _money(mrp)),
            const _Rule(before: 8, after: 7, thickness: 4),
            _total('PAYABLE AMOUNT', _money(total, payable: true),
                payable: true),
            if (saved != null)
              Text('You saved ${_money(saved)}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w900)),
            const _Rule(before: 7, thickness: 4),
            const _Rule(dashed: true, before: 7, after: 8),
            Text.rich(
                TextSpan(text: 'Mode of payment: ', children: [
                  TextSpan(
                      text: _payment,
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
                textAlign: TextAlign.center),
            const _Rule(dashed: true, before: 9, after: 7),
            const Text('Thank you for shopping with PetCited!',
                textAlign: TextAlign.center),
            const Text('This is a computer-generated invoice.',
                textAlign: TextAlign.center),
          ]),
        ),
      ),
    );
  }

  Widget _identity(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
              width: 80, // 10 characters
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w800))),
          Expanded(child: Text(value)),
        ]),
      );

  Widget _total(String label, String value, {bool payable = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(
              child: Text(label,
                  style: payable
                      ? const TextStyle(fontWeight: FontWeight.w900)
                      : null)),
          Text(value,
              style: payable
                  ? const TextStyle(fontWeight: FontWeight.w900, fontSize: 22)
                  : null),
        ]),
      );
}

class _ItemColumns extends StatelessWidget {
  const _ItemColumns(
      {required this.name,
      required this.qty,
      required this.mrp,
      required this.price,
      this.heading = false});

  final String name;
  final String qty;
  final String mrp;
  final String price;
  final bool heading;

  @override
  Widget build(BuildContext context) {
    final style = heading ? const TextStyle(fontWeight: FontWeight.w900) : null;
    // Only the price is bold on an item line.
    final bold = style ?? const TextStyle(fontWeight: FontWeight.w800);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
          flex: 7,
          // At most three lines; a longer name ends in "…".
          child: Text(name,
              style: style,
              maxLines: heading ? null : 3,
              overflow: heading ? null : TextOverflow.ellipsis)),
      const SizedBox(width: 6),
      Expanded(
          flex: 2, child: Text(qty, textAlign: TextAlign.center, style: style)),
      Expanded(flex: 4, child: _amount(mrp, style)),
      Expanded(flex: 5, child: _amount(price, bold)),
    ]);
  }

  /// One line, right-aligned; shrinks a little rather than wrapping.
  static Widget _amount(String text, TextStyle? style) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Text(text, maxLines: 1, style: style));
}

class _Rule extends StatelessWidget {
  const _Rule(
      {this.dashed = false,
      this.thickness = 1.5,
      this.before = 0,
      this.after = 0});

  final bool dashed;
  final double thickness;
  final double before;
  final double after;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: before, bottom: after),
        child: SizedBox(
          height: dashed ? 1 : thickness,
          width: double.infinity,
          child: dashed
              ? const CustomPaint(painter: _DashPainter())
              : const ColoredBox(color: Colors.black),
        ),
      );
}

class _DashPainter extends CustomPainter {
  const _DashPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint()..color = Colors.black;
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawRect(
          Rect.fromLTWH(
              x, 0, (size.width - x).clamp(0, 4).toDouble(), size.height),
          brush);
    }
  }

  @override
  bool shouldRepaint(_DashPainter oldDelegate) => false;
}
