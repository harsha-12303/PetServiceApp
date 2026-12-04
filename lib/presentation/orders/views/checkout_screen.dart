import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/network/api_config.dart';
import '../../../core/utils/currency_format.dart';
import '../../../domain/entities/models.dart';
import '../../../domain/repositories/catalog_repository.dart';
import '../../../domain/usecases/add_to_cart_use_case.dart';
import '../../../domain/usecases/get_cart_items_use_case.dart';
import '../../home/views/thermal_invoice_screen.dart';
import '../viewmodels/cart_view_model.dart';
import 'upi_payment_screen.dart';

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({
    super.key,
    required this.bearerToken,
    required this.catalogRepository,
    this.cartViewModel,
  });
  final String bearerToken;
  final CatalogRepository catalogRepository;
  final CartViewModel? cartViewModel;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  late final CartViewModel _cart;
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  bool _placingOrder = false;
  StorePaymentMode _paymentMode = StorePaymentMode.cash;

  /// Set once the order is placed (and, for ONLINE, paid).
  _PlacedOrder? _placed;
  bool get _orderPlaced => _placed != null;

  @override
  void initState() {
    super.initState();
    _cart = widget.cartViewModel ??
        CartViewModel(
          GetCartItemsUseCase(widget.catalogRepository),
          AddToCartUseCase(widget.catalogRepository),
          RemoveFromCartUseCase(widget.catalogRepository),
        );
    _cart.addListener(_refresh);
    if (widget.cartViewModel == null) _cart.load(widget.bearerToken);
  }

  @override
  void dispose() {
    _cart.removeListener(_refresh);
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _changeQuantity(CartItem item, int quantity) async {
    if (_placingOrder) return;
    final error = await _cart.changeQuantity(
      bearerToken: widget.bearerToken,
      item: item,
      quantity: quantity,
    );
    if (!mounted || error == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }

  Future<void> _placeOrder() async {
    if (_placingOrder ||
        _orderPlaced ||
        _cart.items.isEmpty ||
        _cart.updatingUpcs.isNotEmpty ||
        _formKey.currentState?.validate() != true) {
      return;
    }
    FocusScope.of(context).unfocus();
    final catalog = widget.catalogRepository;
    final mode = _paymentMode;
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    final items = List<CartItem>.of(_cart.items);
    StoreCheckoutResult? result;
    setState(() => _placingOrder = true);
    try {
      if (catalog is! StoreCheckout) {
        throw const AppException('Checkout is unavailable.');
      }
      result = await (catalog as StoreCheckout).placeOrder(
        bearerToken: widget.bearerToken,
        name: name,
        mobileNumber: phone,
        paymentMode: mode,
      );
    } on Exception catch (error) {
      if (!mounted) return;
      final message = error is AppException
          ? error.message
          : 'Could not place the order. Check your connection and try again.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _placingOrder = false);
    }
    if (result == null || !mounted) return;
    final placed = _PlacedOrder.fromCheckout(result, mode, name, phone, items);
    final qr = result.upiQr;
    if (mode == StorePaymentMode.cash || result.paymentConfirmed) {
      setState(() => _placed = placed);
      await _cart.load(widget.bearerToken);
      return;
    }
    if (qr == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('The order was created. Payment has not been confirmed.'),
      ));
      unawaited(_cart.load(widget.bearerToken));
      await Navigator.of(context).maybePop();
      return;
    }
    // ONLINE with a QR: the server cart is now empty, so refresh it.
    unawaited(_cart.load(widget.bearerToken));
    final outcome = await Navigator.of(context).push<UpiPaymentOutcome>(
      MaterialPageRoute(
        builder: (_) => UpiPaymentScreen(
          bearerToken: widget.bearerToken,
          checkout: catalog as StoreCheckout,
          qr: qr,
          amount: qr.amount ?? placed.total,
          orderNumber: result!.orderNumber,
          lookupKeys: result.lookupKeys,
        ),
      ),
    );
    if (!mounted) return;
    if (outcome == UpiPaymentOutcome.paid) {
      setState(() => _placed = placed);
      return;
    }
    // Cancelled (or left after the QR expired): leave checkout and reload
    // the cart from the server.
    unawaited(_cart.load(widget.bearerToken));
    Navigator.of(context).pop();
  }

  /// Horizontal padding that centres content on tablets; null on phones.
  static double? _tabletGutter(double width) {
    if (width < _tabletBreakpoint) return null;
    final maxContent =
        width >= _wideBreakpoint ? _wideMaxWidth : _narrowMaxWidth;
    final gutter = (width - maxContent) / 2;
    return gutter < 24 ? 24 : gutter;
  }

  Widget _customerPanel({required bool tablet}) => _CustomerDetailsPanel(
        tablet: tablet,
        formKey: _formKey,
        name: _name,
        phone: _phone,
        enabled: !_placingOrder,
      );

  Widget _orderItemsPanel() => _OrderItemsPanel(
        items: _cart.items,
        isUpdating: (upc) => _placingOrder || _cart.isUpdating(upc),
        onIncrease: (item) => _changeQuantity(item, item.quantity + 1),
        onDecrease: (item) => _changeQuantity(item, item.quantity - 1),
      );

  Widget _paymentPanel() => _PaymentPanel(
        selected: _paymentMode,
        onChanged: _placingOrder
            ? null
            : (mode) => setState(() => _paymentMode = mode),
      );

  Widget _content(num total) => LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
        final gutter = _tabletGutter(width);

        // Phone: original single-column layout, unchanged.
        if (gutter == null) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 20),
            children: [
              _customerPanel(tablet: false),
              const SizedBox(height: 12),
              _orderItemsPanel(),
              const SizedBox(height: 12),
              _BillPanel(total: total),
              const SizedBox(height: 12),
              _paymentPanel(),
            ],
          );
        }

        final padding = EdgeInsets.fromLTRB(gutter, 24, gutter, 24);

        // Wide tablet / landscape: customer details and order summary.
        if (width >= _wideBreakpoint) {
          return ListView(padding: padding, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 3, child: _customerPanel(tablet: true)),
              const SizedBox(width: 20),
              Expanded(
                flex: 2,
                child: Column(children: [
                  _orderItemsPanel(),
                  const SizedBox(height: 16),
                  _BillPanel(total: total),
                  const SizedBox(height: 16),
                  _paymentPanel(),
                ]),
              ),
            ]),
          ]);
        }

        // Portrait tablet: single centred column with a comfortable width.
        return ListView(padding: padding, children: [
          _customerPanel(tablet: true),
          const SizedBox(height: 16),
          _orderItemsPanel(),
          const SizedBox(height: 16),
          _BillPanel(total: total),
          const SizedBox(height: 16),
          _paymentPanel(),
        ]);
      });

  @override
  Widget build(BuildContext context) {
    if (_placed case final order?) return _OrderPlacedView(order: order);
    final total = _total(_cart.items);
    final footerGutter = _tabletGutter(MediaQuery.sizeOf(context).width);
    return PopScope(
      canPop: !_placingOrder,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Checkout',
              style: TextStyle(fontWeight: FontWeight.w800)),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: AppColors.border),
          ),
        ),
        body: _cart.isLoading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.primary))
            : _cart.errorMessage != null
                ? Center(child: Text(_cart.errorMessage!))
                : _cart.items.isEmpty
                    ? const Center(child: Text('Your cart is empty.'))
                    : _content(total),
        bottomNavigationBar: _cart.items.isEmpty || _cart.isLoading
            ? null
            : SafeArea(
                minimum: footerGutter == null
                    ? const EdgeInsets.fromLTRB(12, 8, 12, 8)
                    : EdgeInsets.fromLTRB(footerGutter, 10, footerGutter, 12),
                child: _CheckoutFooter(
                  total: total,
                  isPlacingOrder: _placingOrder,
                  onPlaceOrder: _placingOrder ||
                          _cart.updatingUpcs.isNotEmpty ||
                          _cart.errorMessage != null
                      ? null
                      : _placeOrder,
                ),
              ),
      ),
    );
  }
}

const double _tabletBreakpoint = 600;
const double _wideBreakpoint = 900;
const double _narrowMaxWidth = 680;
const double _wideMaxWidth = 1180;

class _CustomerDetailsPanel extends StatelessWidget {
  const _CustomerDetailsPanel({
    required this.tablet,
    required this.formKey,
    required this.name,
    required this.phone,
    required this.enabled,
  });

  final bool tablet;
  final GlobalKey<FormState> formKey;
  final TextEditingController name;
  final TextEditingController phone;
  final bool enabled;
  static final _nameCharacters = RegExp(r'[\p{L}\p{M} ]', unicode: true);
  static final _letter = RegExp(r'\p{L}', unicode: true);
  static final _mobileNumber = RegExp(r'^\d{10}$');

  @override
  Widget build(BuildContext context) {
    final nameField = _input(
      label: 'Customer name',
      hint: 'e.g. Ravi Kumar',
      icon: Icons.person_outline,
      controller: name,
      keyboardType: TextInputType.name,
      formatters: [FilteringTextInputFormatter.allow(_nameCharacters)],
      validator: (value) =>
          _letter.hasMatch(value ?? '') ? null : 'Enter a customer name',
    );
    final phoneField = _input(
      label: 'Mobile number',
      hint: '10-digit number',
      icon: Icons.phone_outlined,
      controller: phone,
      keyboardType: TextInputType.phone,
      formatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(10),
      ],
      validator: (value) => _mobileNumber.hasMatch(value ?? '')
          ? null
          : 'Enter a 10-digit mobile number',
    );
    return _Panel(
      padding: tablet ? 20 : 12,
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _PanelHeader(
              icon: Icons.person_outline,
              title: 'Customer details',
              subtitle: 'Printed on the receipt',
            ),
            const SizedBox(height: 16),
            if (tablet)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: nameField),
                  const SizedBox(width: 12),
                  Expanded(child: phoneField),
                ],
              )
            else ...[
              nameField,
              const SizedBox(height: 12),
              phoneField,
            ],
          ],
        ),
      ),
    );
  }

  Widget _input({
    required String label,
    required String hint,
    required IconData icon,
    required TextEditingController controller,
    required TextInputType keyboardType,
    required List<TextInputFormatter> formatters,
    required FormFieldValidator<String> validator,
  }) =>
      TextFormField(
        controller: controller,
        enabled: enabled,
        keyboardType: keyboardType,
        inputFormatters: formatters,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        decoration: InputDecoration(
          labelText: '$label *',
          floatingLabelBehavior: FloatingLabelBehavior.always,
          hintText: hint,
          prefixIcon: Icon(icon, size: 18),
        ),
        validator: validator,
      );
}

class _OrderItemsPanel extends StatelessWidget {
  const _OrderItemsPanel({
    required this.items,
    required this.isUpdating,
    required this.onIncrease,
    required this.onDecrease,
  });
  final List<CartItem> items;
  final bool Function(String? upc) isUpdating;
  final ValueChanged<CartItem> onIncrease;
  final ValueChanged<CartItem> onDecrease;

  @override
  Widget build(BuildContext context) => _Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _PanelHeader(
            icon: Icons.shopping_bag_outlined,
            title: 'Order items',
            subtitle:
                '${items.length} product${items.length == 1 ? '' : 's'} · Nutrition',
          ),
          const SizedBox(height: 12),
          for (var index = 0; index < items.length; index++) ...[
            _OrderItem(
              item: items[index],
              isUpdating: isUpdating(items[index].product.upc),
              onIncrease: () => onIncrease(items[index]),
              onDecrease: () => onDecrease(items[index]),
            ),
            if (index < items.length - 1)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Divider(height: 1, color: AppColors.border),
              ),
          ],
        ]),
      );
}

class _OrderItem extends StatelessWidget {
  const _OrderItem({
    required this.item,
    required this.isUpdating,
    required this.onIncrease,
    required this.onDecrease,
  });
  final CartItem item;
  final bool isUpdating;
  final VoidCallback onIncrease;
  final VoidCallback onDecrease;

  @override
  Widget build(BuildContext context) {
    final product = item.product;
    return Row(children: [
      _ProductImage(
        url: ApiConfig.resolveImageUrl(product.mainImage),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(product.cardTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          Text(product.unitLabel,
              style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
          Text(_money(_price(product.price)),
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
        ]),
      ),
      _MiniStepper(
        quantity: item.quantity,
        isUpdating: isUpdating,
        onIncrease: onIncrease,
        onDecrease: onDecrease,
      ),
    ]);
  }
}

class _BillPanel extends StatelessWidget {
  const _BillPanel({required this.total});
  final num total;

  @override
  Widget build(BuildContext context) => _Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Bill details',
              style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Row(children: [
            const Icon(Icons.receipt_long_outlined, size: 15),
            const SizedBox(width: 8),
            const Expanded(
                child: Text('Items total', style: TextStyle(fontSize: 12))),
            Text(_money(total), style: const TextStyle(fontSize: 12)),
          ]),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: AppColors.border),
          ),
          Row(children: [
            const Expanded(
                child: Text('Grand total',
                    style: TextStyle(fontWeight: FontWeight.w800))),
            Text(_money(total),
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ]),
        ]),
      );
}

class _PaymentPanel extends StatelessWidget {
  const _PaymentPanel({required this.selected, required this.onChanged});
  final StorePaymentMode selected;
  final ValueChanged<StorePaymentMode>? onChanged;

  @override
  Widget build(BuildContext context) => _Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const _PanelHeader(
            icon: Icons.credit_card_outlined,
            title: 'Payment mode',
          ),
          const SizedBox(height: 12),
          _option(
            mode: StorePaymentMode.cash,
            label: 'CASH',
            hint: 'Paid in cash at the counter',
            icon: Icons.payments_outlined,
            accent: _cashGreen,
          ),
          const SizedBox(height: 8),
          _option(
            mode: StorePaymentMode.online,
            label: 'ONLINE',
            hint: 'Customer scans a UPI QR, shown after placing the order',
            icon: Icons.qr_code_2,
            accent: AppColors.primary,
          ),
        ]),
      );

  Widget _option({
    required StorePaymentMode mode,
    required String label,
    required String hint,
    required IconData icon,
    required Color accent,
  }) {
    final isSelected = selected == mode;
    final onChanged = this.onChanged;
    return Semantics(
      selected: isSelected,
      button: true,
      child: InkWell(
        onTap: onChanged == null ? null : () => onChanged(mode),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: isSelected ? accent.withValues(alpha: 0.08) : AppColors.card,
            border: Border.all(color: isSelected ? accent : AppColors.border),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(children: [
            Icon(
                isSelected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: isSelected ? accent : AppColors.textMuted,
                size: 16),
            const SizedBox(width: 10),
            Icon(icon, color: accent, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700)),
                  Text(hint,
                      style: const TextStyle(
                          fontSize: 11, color: AppColors.textMuted)),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

const _cashGreen = Color(0xFF15803D);

class _PlacedOrder {
  const _PlacedOrder({
    required this.orderNumber,
    required this.total,
    required this.customerName,
    required this.paymentMode,
    required this.receipt,
  });

  factory _PlacedOrder.fromCheckout(StoreCheckoutResult result,
      StorePaymentMode mode, String name, String phone, List<CartItem> items) {
    final order = result.order;
    final customer = _text(order['customerName']) ?? name;
    final payment = result.paymentMode ?? mode;
    final total = num.tryParse(
            '${order['grandTotal'] ?? order['totalAmount'] ?? order['billTotal'] ?? ''}') ??
        result.upiQr?.amount ??
        _total(items);
    final receiptItems = order['items'];
    return _PlacedOrder(
      orderNumber: result.orderNumber,
      total: total,
      customerName: customer,
      paymentMode: payment,
      receipt: {
        ...order,
        'orderNo': result.orderNumber,
        'customerName': customer,
        'customerPhone':
            _text(order['customerPhone'] ?? order['mobile']) ?? phone,
        'grandTotal': total,
        'placedAt': order['placedAt'] ??
            order['createdAt'] ??
            order['invoiceDate'] ??
            order['billedOn'] ??
            DateTime.now().toUtc().toIso8601String(),
        'paymentMethod': _text(order['paymentMethod']) ??
            (payment == StorePaymentMode.online ? 'UPI' : 'CASH'),
        'items': receiptItems is List && receiptItems.isNotEmpty
            ? receiptItems
            : [
                for (final item in items)
                  {
                    'variantName': [item.product.name, item.product.unitLabel]
                        .where((text) => text.isNotEmpty)
                        .join(' '),
                    'quantity': item.quantity,
                    'mrp': item.product.mrp,
                    'unitPrice': _price(item.product.price),
                  },
              ],
      },
    );
  }

  static String? _text(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }

  final String? orderNumber;
  final num total;
  final String customerName;
  final StorePaymentMode paymentMode;
  final Map<String, dynamic> receipt;
}

class _OrderPlacedView extends StatelessWidget {
  const _OrderPlacedView({required this.order});
  final _PlacedOrder order;

  @override
  Widget build(BuildContext context) {
    final paidHow = order.paymentMode == StorePaymentMode.online
        ? 'paid online (UPI)'
        : 'paid in cash';
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F7),
      body: SafeArea(
        child: Center(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 56, 24, 24),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(children: [
                    const CircleAvatar(
                      radius: 49,
                      backgroundColor: Color(0xFFCFF6D6),
                      child: Icon(Icons.check_circle_outline_rounded,
                          size: 54, color: _cashGreen),
                    ),
                    const SizedBox(height: 22),
                    const Text('Order placed',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Colors.black,
                            fontSize: 28,
                            fontWeight: FontWeight.w800)),
                    if (order.orderNumber case final number?) ...[
                      const SizedBox(height: 18),
                      Text.rich(
                        TextSpan(text: 'Order no. ', children: [
                          TextSpan(
                              text: number,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                        ]),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 18, color: Color(0xFF657385)),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Text(
                      '${formatInr(order.total)} for ${order.customerName}, $paidHow.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 18, color: Color(0xFF657385)),
                    ),
                    const SizedBox(height: 36),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 275),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FilledButton(
                              style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: AppColors.onPrimary,
                                  shape: shape,
                                  minimumSize: const Size(0, 49),
                                  textStyle: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700)),
                              onPressed: () => Navigator.of(context).pop(true),
                              child: const Text('Done'),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFFDAE2EF),
                                  foregroundColor: AppColors.text,
                                  shape: shape,
                                  minimumSize: const Size(0, 49),
                                  textStyle: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w600)),
                              onPressed: () => Navigator.of(context)
                                  .push<void>(MaterialPageRoute(
                                builder: (_) =>
                                    ThermalInvoiceScreen(order: order.receipt),
                              )),
                              icon: const Icon(Icons.print_outlined),
                              label: const Text('Print receipt'),
                            ),
                          ]),
                    ),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckoutFooter extends StatelessWidget {
  const _CheckoutFooter({
    required this.total,
    required this.isPlacingOrder,
    required this.onPlaceOrder,
  });
  final num total;
  final bool isPlacingOrder;
  final VoidCallback? onPlaceOrder;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_money(total),
                    style: const TextStyle(
                        color: AppColors.onPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 17)),
                const Text('TOTAL',
                    style: TextStyle(color: AppColors.onPrimary, fontSize: 10)),
              ],
            ),
          ),
          FilledButton(
            onPressed: onPlaceOrder,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.background,
              foregroundColor: AppColors.primary,
              disabledBackgroundColor: AppColors.background,
              disabledForegroundColor: AppColors.disabledText,
              minimumSize: const Size(112, 38),
              textStyle: const TextStyle(fontSize: 11),
            ),
            child: Text(isPlacingOrder ? 'Placing order…' : 'Place order'),
          ),
        ]),
      );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.padding = 12});
  final Widget child;
  final double padding;
  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.all(padding),
        decoration: BoxDecoration(
          color: AppColors.card,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: child,
      );
}

class _PanelHeader extends StatelessWidget {
  const _PanelHeader({required this.icon, required this.title, this.subtitle});
  final IconData icon;
  final String title;
  final String? subtitle;
  @override
  Widget build(BuildContext context) => Row(children: [
        Container(
          height: 30,
          width: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(5),
          ),
          child: Icon(icon, size: 18, color: AppColors.primary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            if (subtitle case final text?)
              Text(text,
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 12)),
          ]),
        ),
      ]);
}

class _MiniStepper extends StatelessWidget {
  const _MiniStepper(
      {required this.quantity,
      required this.isUpdating,
      required this.onIncrease,
      required this.onDecrease});
  final int quantity;
  final bool isUpdating;
  final VoidCallback onIncrease;
  final VoidCallback onDecrease;
  @override
  Widget build(BuildContext context) => Container(
        height: 28,
        decoration: BoxDecoration(
            color: AppColors.primary, borderRadius: BorderRadius.circular(4)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _StepButton(
              icon: Icons.remove, onPressed: isUpdating ? null : onDecrease),
          SizedBox(
            width: 22,
            child: Center(
              child: Text('$quantity',
                  style: const TextStyle(
                      color: AppColors.onPrimary,
                      fontSize: 11,
                      fontWeight: FontWeight.w800)),
            ),
          ),
          _StepButton(
              icon: Icons.add, onPressed: isUpdating ? null : onIncrease),
        ]),
      );
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.onPressed});
  final IconData icon;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => IconButton(
        onPressed: onPressed,
        color: AppColors.onPrimary,
        disabledColor: AppColors.onPrimary,
        constraints: const BoxConstraints.tightFor(width: 25, height: 28),
        padding: EdgeInsets.zero,
        icon: Icon(icon, size: 14),
      );
}

class _ProductImage extends StatelessWidget {
  const _ProductImage({this.url});
  final String? url;
  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      height: 50,
      width: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(5)),
      child: const Icon(Icons.image_not_supported_outlined, size: 16),
    );
    if (url == null || url!.isEmpty) return placeholder;
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: Image.network(url!,
          height: 50,
          width: 40,
          cacheWidth: 150,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => placeholder),
    );
  }
}

num _price(Object? value) {
  if (value is num) return value;
  return num.tryParse('${value ?? ''}'.replaceAll(',', '')) ?? 0;
}

num _total(List<CartItem> items) => items.fold<num>(
    0, (sum, item) => sum + (_price(item.product.price) * item.quantity));

String _money(num value) =>
    '\u20B9${value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2)}';
