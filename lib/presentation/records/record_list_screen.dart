import 'package:flutter/material.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_tokens.dart';
import '../../domain/entities/models.dart';
import '../../domain/repositories/admin_module_repository.dart';
import '../../domain/repositories/catalog_repository.dart';
import '../home/dashboard/dashboard_blueprint.dart' show dashboardActionVisible;
import '../home/views/module_record_screen.dart';
import '../home/views/walk_in_bill_screen.dart';
import '../orders/viewmodels/cart_view_model.dart';
import '../orders/views/cart_screen.dart';
import '../orders/views/product_detail_screen.dart';
import '../shared/widgets/barcode_scanner_dialog.dart';
import '../shared/widgets/menu_icons.dart';
import 'action_menu.dart';
import 'cart_stepper.dart';
import 'quick_search_bar.dart';
import 'record_card.dart';
import 'record_list_logic.dart';
import 'record_table.dart';
import 'row_actions.dart';
import 'table_pager.dart';

/// Every menu item's list page, driven by its data table blueprint: the
/// header actions, a search bar, the records as a table or product cards,
/// and a pager.
class RecordListScreen extends StatefulWidget {
  const RecordListScreen({
    super.key,
    required this.item,
    required this.load,
    this.loadFiltered,
    this.loadPage,
    this.loadMore,
    this.loadSearchFields,
    this.loadCreateForm,
    this.createRecord,
    this.loadRowForm,
    this.loadActionForm,
    this.runRowAction,
    this.runSelectionAction,
    this.loadRecordDetails,
    this.bearerToken,
    this.cartCatalogFor,
    this.cart,
    this.drawer,
  });

  final MenuItem item;
  final Future<AdminModuleData> Function() load;
  final Future<AdminModuleData> Function(Map<String, String>)? loadFiltered;

  /// Like [loadFiltered], but reuses the page's already loaded
  /// configuration (table blueprint) so searches and reloads after a save
  /// cost a single request. Null configuration means load it afresh.
  final Future<AdminModuleData> Function(
    Map<String, String> filters,
    AdminModuleConfiguration? configuration,
  )? loadPage;

  /// Page [page] (0-based) of the same list, for the pager.
  final Future<AdminModuleData> Function(
    Map<String, String> filters,
    AdminModuleConfiguration configuration,
    int page,
  )? loadMore;
  final Future<List<SearchFilterField>?> Function()? loadSearchFields;
  final Future<ModuleRecordForm> Function(AdminModuleConfiguration)?
      loadCreateForm;
  final Future<void> Function(ModuleRecordForm, Map<String, Object?>)?
      createRecord;
  final Future<ModuleRecordForm> Function(
    AdminModuleConfiguration,
    Map<String, dynamic>,
    AdminRowAction,
  )? loadRowForm;

  /// The form of a top-level (header) action, which has no record.
  final Future<ModuleRecordForm> Function(
    AdminModuleConfiguration,
    AdminRowAction,
  )? loadActionForm;
  final Future<void> Function(
    AdminModuleConfiguration,
    Map<String, dynamic>,
    AdminRowAction,
  )? runRowAction;

  /// Runs a header action on the checked rows (`actionType: "javascript"`,
  /// see [AdminRowAction.isSelectionAction]); returns a one-line summary.
  final Future<String> Function(
    AdminModuleConfiguration,
    AdminRowAction,
    List<Map<String, dynamic>>,
  )? runSelectionAction;
  final Future<AdminModuleData> Function(
    AdminModuleConfiguration,
    Map<String, dynamic>,
    AdminRowAction,
  )? loadRecordDetails;

  /// Cart support, used when the blueprint has an `addToCart` row action
  /// (its createApi) and/or a header `Cart` action (its dataApi).
  final String? bearerToken;

  /// The module's catalog, for the product page of a cart product.
  final CatalogRepository Function(AdminModuleConfiguration)? cartCatalogFor;

  /// The session's shared cart.
  final CartViewModel? cart;
  final Widget? drawer;

  /// Filters and display mode per list, kept while the app runs.
  static final _sessionFilters = <String, Map<String, String>>{};
  static final _sessionModes = <String, String>{};

  /// Forgets every list's remembered filters and display mode.
  @visibleForTesting
  static void resetSession() {
    _sessionFilters.clear();
    _sessionModes.clear();
  }

  @override
  State<RecordListScreen> createState() => _RecordListScreenState();
}

class _RecordListScreenState extends State<RecordListScreen> {
  /// The page on screen (kept, at half opacity, while the next one loads).
  AdminModuleData? _data;
  bool _loading = true;
  Object? _error;
  int _page = 0;
  int _requestId = 0;
  final _scroll = ScrollController();

  late Map<String, String> _filters =
      RecordListScreen._sessionFilters[_listKey] ?? const {};
  bool _runningAction = false;
  Set<int> _selected = {};

  /// The page's blueprint, reused until the user refreshes.
  AdminModuleConfiguration? _configuration;

  /// Bumped on refresh so the search bar reloads its blueprint too.
  int _refreshCount = 0;

  /// The shared cart, once a configuration with cart actions loads.
  CartViewModel? _cart;
  CatalogRepository? _cartCatalog;

  /// The last cart error per product, shown under its stepper.
  final _cartErrors = <String, String>{};

  /// The search blueprint's UPC / barcode text filter, if it has one. Product
  /// pages with such a filter get a barcode-scanner button in the header.
  SearchFilterField? _upcField;

  String get _listKey =>
      '${widget.item.code}|${widget.item.dataTableBlueprintUrl ?? ''}';

  bool get _canSearch => widget.loadSearchFields != null;

  bool get _isWalkInOrders => [widget.item.code, widget.item.name].any(
        (value) => value
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z]'), '')
            .contains('walkinorder'),
      );

  /// The display mode: the user's choice for this list, else the
  /// blueprint's default (table when it names none).
  String get _mode {
    final modes = _configuration?.displayModes ?? const [];
    final chosen = RecordListScreen._sessionModes[_listKey];
    if (chosen != null && modes.any((m) => m.$2 == chosen)) return chosen;
    return _configuration?.defaultDisplayMode ?? 'table';
  }

  /// The screen is phone-width (set on each build from the layout).
  bool _phone = false;

  @override
  void initState() {
    super.initState();
    _load(first: true);
    _findUpcField();
  }

  @override
  void dispose() {
    _cart?.removeListener(_onCartChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _onCartChanged() {
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------- loading

  Future<AdminModuleData> _fetch(int page, {bool first = false}) {
    final config = _configuration;
    if (page > 0 && config != null && widget.loadMore != null) {
      return widget.loadMore!(_filters, config, page);
    }
    if (first && _filters.isEmpty) return widget.load();
    return widget.loadPage?.call(_filters, config) ??
        widget.loadFiltered?.call(_filters) ??
        widget.load();
  }

  /// Loads [page] of the list (or of the search results), keeping the
  /// current page on screen until it arrives. Answers to older requests
  /// are dropped.
  Future<void> _load({
    int page = 0,
    bool first = false,
    bool toTop = true,
  }) async {
    final request = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _fetch(page, first: first);
      if (!mounted || request != _requestId) return;
      _configuration = data.configuration ?? _configuration;
      _ensureCart(_configuration);
      setState(() {
        _data = data;
        _page = page;
        _loading = false;
        _selected = {};
      });
      if (toTop) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) _scroll.jumpTo(0);
        });
      }
    } on Object catch (error) {
      if (!mounted || request != _requestId) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  /// Reloads the page on screen (after an action or save).
  void _reloadRecords() => _load(page: _page, toTop: false);

  /// Pull to refresh: the current page again; on the first page the
  /// blueprints are read afresh too.
  Future<void> _refresh() {
    if (_page == 0) {
      _configuration = null;
      _refreshCount++;
      _findUpcField();
    }
    return _load(page: _page, toTop: false);
  }

  void _search(Map<String, String> filters) {
    _filters = filters;
    RecordListScreen._sessionFilters[_listKey] = filters;
    _load();
  }

  static final _upcPattern = RegExp(r'upc|barcode', caseSensitive: false);

  Future<void> _findUpcField() async {
    if (!_canSearch) return;
    try {
      final fields = await widget.loadSearchFields!() ?? const [];
      final field = fields
          .where((f) =>
              f.isText &&
              _upcPattern.hasMatch('${f.field} ${f.label} ${f.placeholder}'))
          .firstOrNull;
      if (mounted && field?.field != _upcField?.field) {
        setState(() => _upcField = field);
      }
    } on Exception {
      // No search blueprint: no scanner.
    }
  }

  /// Opens the camera, then searches by the scanned code via the UPC filter.
  Future<void> _scanBarcode() async {
    final field = _upcField;
    if (field == null) return;
    final code = await showBarcodeScanner(context);
    if (!mounted || code == null || code.isEmpty) return;
    _search({..._filters, field.field: code});
  }

  // ---------------------------------------------------------------- cart

  static bool _hasCartActions(AdminModuleConfiguration config) =>
      config.rowAction('addToCart') != null ||
      _cartHeaderAction(config) != null;

  /// The blueprint's header cart action: named "Cart", or whose label, icon
  /// or dataApi mentions a cart (e.g. `fa-shopping-cart`).
  static Map<String, dynamic>? _cartHeaderAction(
          AdminModuleConfiguration? config) =>
      config?.action('cart') ??
      config?.actions
          .where((action) => ['action', 'displayName', 'iconName', 'dataApi']
              .any((key) =>
                  action[key]?.toString().toLowerCase().contains('cart') ==
                  true))
          .firstOrNull;

  /// Opens the shop-style product page (gallery, price, pack sizes, details
  /// and add-to-cart), loading the product through the blueprint's view
  /// action with the cart's module catalog.
  Future<void> _openProductPage(AdminProduct item) async {
    final catalog = _cartCatalog;
    final token = widget.bearerToken;
    if (catalog == null || token == null || _cart == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ProductDetailScreen(
        product: item.product,
        bearerToken: token,
        catalogRepository: catalog,
        cart: _cart!,
      ),
    ));
  }

  /// Points the shared cart at this blueprint's cart endpoint the first
  /// time a configuration with cart actions arrives, and reloads it.
  void _ensureCart(AdminModuleConfiguration? config) {
    final token = widget.bearerToken;
    final cart = widget.cart;
    if (_cart != null ||
        config == null ||
        token == null ||
        cart == null ||
        !_hasCartActions(config)) {
      return;
    }
    cart
      ..useModule(config)
      ..addListener(_onCartChanged);
    _cartCatalog = widget.cartCatalogFor?.call(config);
    _cart = cart;
    cart.load(token);
    _onCartChanged();
  }

  static String _productKey(Product product) =>
      product.variantId ?? product.upc ?? product.name;

  Future<void> _runCart(
      Future<String?> Function(String token, Product product) request,
      Product product) async {
    final token = widget.bearerToken;
    if (_cart == null || token == null) return;
    setState(() => _cartErrors.remove(_productKey(product)));
    final error = await request(token, product);
    if (!mounted || error == null) return;
    setState(() => _cartErrors[_productKey(product)] = error);
  }

  Future<void> _openCart() async {
    final cart = _cart;
    final token = widget.bearerToken;
    if (cart == null || token == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CartScreen(bearerToken: token, cart: cart),
    ));
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        _phone = c.maxWidth < 600;
        return _scaffold(context);
      });

  Widget _scaffold(BuildContext context) {
    final phone = _phone;
    final config = _configuration;
    final modes = config?.displayModes ?? const <(String, String)>[];
    final search = _canSearch
        ? QuickSearchBar(
            key: ValueKey('search-$_refreshCount'),
            load: () async => await widget.loadSearchFields!() ?? const [],
            values: _filters,
            compact: phone,
            onChanged: _search,
            status: _searchStatus,
            statusIsError: _error != null,
          )
        : null;
    final toolbar = [
      if (search != null) Expanded(child: search) else const Spacer(),
      if (modes.length >= 2) ...[
        const SizedBox(width: 12),
        _ModeSwitch(
          modes: modes,
          value: _mode,
          onChanged: (mode) =>
              setState(() => RecordListScreen._sessionModes[_listKey] = mode),
        ),
      ],
    ];
    final data = _data;
    final panel = Container(
      padding: EdgeInsets.all(phone ? 12 : 20),
      decoration: BoxDecoration(
        color: Tone.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: Gray.g2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (search != null || modes.length >= 2) ...[
            Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: toolbar),
            const SizedBox(height: 16),
          ],
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refresh,
              child: _results(),
            ),
          ),
          if (data != null && _error == null)
            TablePager(
              page: _page,
              rowCount: data.records.length,
              hasNext: data.hasMore && widget.loadMore != null,
              loading: _loading,
              onPrevious: () => _load(page: _page - 1),
              onNext: () => _load(page: _page + 1),
            ),
        ],
      ),
    );
    return Scaffold(
      drawer: widget.drawer,
      backgroundColor: Tone.page,
      appBar: AppBar(
        leading: widget.drawer == null
            ? null
            : Builder(
                builder: (context) => IconButton(
                  tooltip: 'Open navigation menu',
                  icon: const Icon(Icons.menu_rounded),
                  onPressed: () => Scaffold.of(context).openDrawer(),
                ),
              ),
        title: phone ? Text(widget.item.name) : null,
        actions: [
          if (_upcField != null && _showsProducts)
            IconButton(
              key: const ValueKey('header-barcode-scanner'),
              tooltip: 'Scan barcode',
              onPressed: _scanBarcode,
              icon: const Icon(Icons.qr_code_scanner_rounded),
            ),
          if (phone) ..._appBarActions(),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              phone ? 8 : 24, phone ? 8 : 20, phone ? 8 : 24, phone ? 8 : 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!phone) ...[
                _PageHeader(title: widget.item.name, actions: _headerButtons()),
                const SizedBox(height: 16),
              ],
              Expanded(child: panel),
            ],
          ),
        ),
      ),
    );
  }

  bool get _showsProducts =>
      _data?.products != null || _data?.catalogProducts != null;

  /// The line under the search bar while a filter is active.
  String? get _searchStatus {
    if (_filters.isEmpty) return null;
    if (_loading) return 'Searching…';
    if (_error != null) return 'Search failed';
    final data = _data;
    if (data == null) return null;
    final count = _page * pageSize + data.records.length;
    final more = data.hasMore ? '+' : '';
    return '$count$more result${count == 1 && more.isEmpty ? '' : 's'}';
  }

  /// Makes [child] pullable even when it doesn't fill the area.
  Widget _pullable(Widget child) => LayoutBuilder(
        builder: (context, constraints) => ListView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
                height: constraints.maxHeight, child: Center(child: child)),
          ],
        ),
      );

  Widget _results() {
    final data = _data;
    if (_error != null && !_loading) {
      final error = _error;
      return _pullable(Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(
            error is AppException
                ? error.message
                : 'Could not load records for this menu.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Tone.red),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => _load(page: _page, toTop: false),
            child: const Text('Retry'),
          ),
        ]),
      ));
    }
    if (data == null) {
      return const Center(
        child: SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      );
    }
    final Widget content;
    if (data.records.isEmpty) {
      content = _pullable(Text(
        _filters.isNotEmpty
            ? 'No results match your search.'
            : _blueprintText(data.configuration, 'emptyMessage') ??
                'Nothing here yet.',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Tone.dimmed),
      ));
    } else {
      content = _mode == 'cards' ? _cards(data) : _table(data);
    }
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: _loading ? 0.5 : 1,
      child: IgnorePointer(ignoring: _loading, child: content),
    );
  }

  /// A text the table blueprint sets under [key], else null.
  static String? _blueprintText(AdminModuleConfiguration? config, String key) =>
      switch (config?.blueprint[key]) {
        final String text when text.trim().isNotEmpty => text.trim(),
        _ => null,
      };

  /// The product behind each record, for its cart stepper and product page.
  Map<Map<String, dynamic>, AdminProduct> _productsOf(AdminModuleData data) {
    final products = data.products ?? data.catalogProducts ?? const [];
    return Map.identity()
      ..addEntries(products.map((p) => MapEntry(p.record, p)));
  }

  AdminRowAction? _cartAction(AdminModuleConfiguration? config) =>
      config?.rowActions
          .where((action) => action.name == 'addtocart')
          .firstOrNull;

  /// The row actions drawn as buttons (the cart one becomes a stepper).
  List<AdminRowAction> _buttonActions(AdminModuleConfiguration? config) =>
      config?.rowActions
          .where((action) => action.name != 'addtocart')
          .toList(growable: false) ??
      const [];

  void _openFrom(AdminModuleData data, Map<String, dynamic> record,
      AdminProduct? product) {
    if (_runningAction) return;
    final config = data.configuration ?? _configuration;
    if (product != null) {
      _openProductCard(data, product);
    } else if (config != null) {
      _openRecord(config, record);
    }
  }

  Widget? _stepperFor(AdminProduct? product, AdminRowAction action,
      {bool fullWidth = false}) {
    final cart = _cart;
    if (cart == null || product == null) return null;
    final item = product.product;
    return CartStepper(
      label: actionLabel(action.definition),
      quantity: cart.quantityOf(item),
      isUpdating: cart.isBusy(item),
      onIncrease: () => _runCart(cart.increase, item),
      onDecrease: () => _runCart(cart.decrease, item),
      error: _cartErrors[_productKey(item)],
      fullWidth: fullWidth,
      height: fullWidth ? CardLayout.actionsHeight : 30,
    );
  }

  Widget _rowActions(AdminModuleConfiguration config,
          Map<String, dynamic> record, List<AdminRowAction> actions,
          {Color neutralIconColor = Gray.g7, double gap = 8}) =>
      RowActions(
        actions: actions,
        gap: gap,
        neutralIconColor: neutralIconColor,
        isEnabled: (action) => !_runningAction && _canRunAction(action, record),
        onRun: (action) => _runRowAction(config, record, action),
      );

  Widget _cards(AdminModuleData data) {
    final config = data.configuration ?? _configuration;
    final products = _productsOf(data);
    final cartAction = _cart == null ? null : _cartAction(config);
    final buttons = _buttonActions(config);
    final layout = CardLayout.of(
      data.columns,
      data.records,
      hasActions: buttons.isNotEmpty || cartAction != null,
      hasCart: cartAction != null,
    );
    return RecordCardGrid(
      controller: _scroll,
      phone: _phone,
      records: data.records,
      layout: layout,
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      cardBuilder: (context, index) {
        final record = data.records[index];
        final product = products[record];
        final stepper = cartAction == null
            ? null
            : _stepperFor(product, cartAction, fullWidth: true);
        final icons = config == null || buttons.isEmpty
            ? null
            : _rowActions(config, record, buttons,
                neutralIconColor: Brand.c600, gap: 6);
        return RecordCard(
          key: ValueKey((_page, index)),
          record: record,
          layout: layout,
          onTap: () => _openFrom(data, record, product),
          actions: stepper == null && icons == null
              ? null
              : stepper == null
                  ? icons
                  : LayoutBuilder(
                      builder: (context, constraints) => Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: stepper),
                          if (icons != null) ...[
                            const SizedBox(width: 6),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                  maxWidth: constraints.maxWidth / 2),
                              child: icons,
                            ),
                          ],
                        ],
                      ),
                    ),
        );
      },
    );
  }

  Widget _table(AdminModuleData data) {
    final config = data.configuration ?? _configuration;
    final products = _productsOf(data);
    final cartAction = _cart == null ? null : _cartAction(config);
    final buttons = _buttonActions(config);
    final columns = _phone
        ? data.columns
            .where((c) => c.mobileDisplay != false && c.showOnMobile)
            .toList(growable: false)
        : data.columns;
    final hasActions =
        config != null && (buttons.isNotEmpty || cartAction != null);
    return RecordTable(
      controller: _scroll,
      columns: columns,
      records: data.records,
      animationKey: (_page, _filters, _refreshCount),
      multiSelect:
          blueprintFlag(config?.blueprint['enableMultiSelect']) == true,
      selected: _selected,
      onSelectionChanged: (selected) => setState(() => _selected = selected),
      onOpen: (record) => _openFrom(data, record, products[record]),
      actionsWidth: RowActions.widthOf(buttons) +
          (cartAction == null ? 0 : 132 + (buttons.isEmpty ? 0 : 8)),
      actions: !hasActions
          ? null
          : (record) {
              final stepper = cartAction == null
                  ? null
                  : _stepperFor(products[record], cartAction);
              final icons =
                  buttons.isEmpty ? null : _rowActions(config, record, buttons);
              return Row(mainAxisSize: MainAxisSize.min, children: [
                if (stepper != null) stepper,
                if (stepper != null && icons != null) const SizedBox(width: 8),
                if (icons != null) icons,
              ]);
            },
    );
  }

  // ---------------------------------------------------------------- header

  /// The header's buttons on wide screens: every top-level blueprint action
  /// (Create last), then the cart with its unit count.
  List<Widget> _headerButtons() {
    final config = _configuration;
    if (config == null) return const [];
    final create = _visibleCreateAction(config);
    final cart = _cart;
    final cartAction = _cartHeaderAction(config);
    ButtonStyle style() => FilledButton.styleFrom(
          backgroundColor: Brand.c600,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 38),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.md)),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        );
    return [
      for (final action in _headerActions(config))
        if (action.isSelectionAction)
          // Enabled once rows are checked, with their count.
          Tooltip(
            message: _selected.isEmpty ? 'Select rows to ${action.label}' : '',
            child: FilledButton.icon(
              style: style().copyWith(
                backgroundColor: WidgetStateProperty.resolveWith((states) =>
                    states.contains(WidgetState.disabled)
                        ? null
                        : actionColor(action.definition) ?? Brand.c600),
              ),
              onPressed: _runningAction || !_canRunHeaderAction(action)
                  ? null
                  : () => _runHeaderAction(config, action),
              icon: Badge.count(
                count: _selected.length,
                isLabelVisible: _selected.isNotEmpty,
                backgroundColor: Colors.white,
                textColor: Gray.g9,
                child: _headerIcon(action.definition) ??
                    const Icon(Icons.done_all_rounded, size: 18),
              ),
              label: Text(action.label),
            ),
          )
        else
          FilledButton.icon(
            style: style(),
            onPressed: _runningAction || !_canRunHeaderAction(action)
                ? null
                : () => _runHeaderAction(config, action),
            icon: _headerIcon(action.definition),
            label: Text(action.label),
          ),
      if (create != null)
        FilledButton.icon(
          key: const ValueKey('header-create'),
          style: style(),
          onPressed: () => _openCreate(config),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text(_createLabel(create)),
        ),
      if (cart != null && cartAction != null)
        OutlinedButton.icon(
          key: const ValueKey('header-cart'),
          style: OutlinedButton.styleFrom(
            foregroundColor: Brand.c700,
            side: const BorderSide(color: Brand.c200),
            minimumSize: const Size(0, 38),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Radii.md)),
          ),
          onPressed: _openCart,
          icon: Badge.count(
            count: cart.itemCount,
            isLabelVisible: cart.itemCount > 0,
            backgroundColor: Brand.c600,
            child: const Icon(Icons.shopping_cart_outlined, size: 20),
          ),
          label: Text(actionLabel(cartAction)),
        ),
    ];
  }

  static Widget? _headerIcon(Map action) {
    final icon =
        actionIcon(action) ?? iconForName(action['iconName']?.toString());
    return icon == null ? null : Icon(icon, size: 18);
  }

  /// The icon already shows "+", so one is dropped from the label.
  static String _createLabel(Map create) =>
      (create['displayName']?.toString() ?? 'Create')
          .replaceFirst(RegExp(r'^\s*\+\s*'), '');

  /// Phones: the cart and create as white app bar icons; other actions in
  /// an overflow menu.
  List<Widget> _appBarActions() {
    final config = _configuration;
    if (config == null) return const [];
    final create = _visibleCreateAction(config);
    final cart = _cart;
    final cartAction = _cartHeaderAction(config);
    final others = _headerActions(config);
    return [
      if (create != null)
        IconButton(
          key: const ValueKey('header-create'),
          tooltip: _createLabel(create),
          onPressed: () => _openCreate(config),
          icon: const Icon(Icons.add_rounded),
        ),
      if (cart != null && cartAction != null)
        IconButton(
          key: const ValueKey('header-cart'),
          tooltip: actionLabel(cartAction),
          onPressed: _openCart,
          icon: Badge.count(
            count: cart.itemCount,
            isLabelVisible: cart.itemCount > 0,
            backgroundColor: Colors.white,
            textColor: Brand.c700,
            child: const Icon(Icons.shopping_cart_outlined),
          ),
        ),
      if (others.isNotEmpty)
        ActionMenu(entries: [
          for (final action in others)
            ActionMenuEntry(
              label: action.label,
              icon: actionIcon(action.definition) ??
                  iconForName(action.definition['iconName']?.toString()) ??
                  Icons.bolt_rounded,
              color: actionColor(action.definition),
              enabled: !_runningAction && _canRunHeaderAction(action),
              hint: action.isSelectionAction ? 'Select rows first' : null,
              count: action.isSelectionAction ? _selected.length : 0,
              onTap: () => _runHeaderAction(config, action),
            ),
        ]),
    ];
  }

  /// The blueprint's top-level actions other than create and cart, e.g.
  /// "Bulk Upload".
  List<AdminRowAction> _headerActions(AdminModuleConfiguration config) {
    final create = config.createAction;
    final cart = _cartHeaderAction(config);
    return [
      for (final action in config.actions)
        if (action['action'] is String &&
            (action['action'] as String).trim().isNotEmpty &&
            action['display'] != false &&
            !identical(action, create) &&
            !identical(action, cart))
          AdminRowAction(action),
    ];
  }

  bool _canRunHeaderAction(AdminRowAction action) {
    if (action.isSelectionAction) {
      return _selected.isNotEmpty && widget.runSelectionAction != null;
    }
    if (!action.opensDetails && action.blueprintApi != null) {
      return widget.loadActionForm != null &&
          (action.isView || widget.createRecord != null);
    }
    if (action.isView) {
      return action.endpoint != null && widget.loadRecordDetails != null;
    }
    return action.endpoint != null &&
        const {'POST', 'PUT', 'PATCH', 'DELETE'}.contains(action.method) &&
        widget.runRowAction != null;
  }

  /// Runs a top-level action like a row action, without a record: its form
  /// (`blueprintApi`), its data (a GET `dataApi`), or a confirmed write.
  Future<void> _runHeaderAction(
    AdminModuleConfiguration config,
    AdminRowAction action,
  ) async {
    if (_runningAction || !_canRunHeaderAction(action)) return;
    if (action.isSelectionAction) {
      await _confirmSelection(config, action);
      return;
    }
    const noRecord = <String, dynamic>{};
    if (!action.opensDetails && action.blueprintApi != null) {
      await _openEditor(
        title: action.label,
        load: () => widget.loadActionForm!(config, action),
      );
      return;
    }
    if (action.isView) {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => RecordListScreen(
          item: MenuItem(code: widget.item.code, name: action.label),
          load: () => widget.loadRecordDetails!(config, noRecord, action),
        ),
      ));
      return;
    }
    await _confirmAction(config, noRecord, action);
  }

  bool get _canCreate =>
      widget.loadCreateForm != null && widget.createRecord != null;

  /// The page's create action, when it can be shown and opened.
  Map<String, dynamic>? _visibleCreateAction(AdminModuleConfiguration? config) {
    final action = config?.createAction;
    return !_canCreate ||
            action == null ||
            action['display'] == false ||
            blueprintLinkOf(action) == null
        ? null
        : action;
  }

  Future<void> _openCreate(AdminModuleConfiguration configuration) =>
      _openEditor(
        title: configuration.createAction?['action']?.toString() ?? 'Create',
        load: () => widget.loadCreateForm!(configuration),
      );

  Future<void> _openEditor({
    required String title,
    required Future<ModuleRecordForm> Function() load,
    String? subtitle,
  }) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ModuleRecordScreen(
          title: title,
          sectionName: subtitle ?? widget.item.name,
          load: load,
          submit: widget.createRecord ??
              (_, __) async {
                throw const AppException('This action has no Save endpoint.');
              },
        ),
      ),
    );
    if (!mounted || saved != true) return;
    _reloadRecords();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Record saved')),
    );
  }

  // ---------------------------------------------------------------- records

  /// What tapping a record does: its "view" action (even when hidden), else
  /// its edit action (one with a form link).
  AdminRowAction? _openAction(
      AdminModuleConfiguration config, List<Map<String, dynamic>> records) {
    final view = config.rowAction('view', includeHidden: true);
    if (view != null) return AdminRowAction(view);
    return config.rowActions
        .where((action) => action.isEdit && action.blueprintApi != null)
        .firstOrNull;
  }

  Future<void> _openRecord(
      AdminModuleConfiguration config, Map<String, dynamic> record) async {
    final action = _openAction(config, [record]);
    if (action == null || !_canRunAction(action, record)) return;
    await _runRowAction(config, record, action);
  }

  Future<void> _openProductCard(AdminModuleData data, AdminProduct item) async {
    final config = data.configuration;
    if (config != null) {
      final view = config.rowAction('view', includeHidden: true);
      // Opens by variant id, else by UPC.
      if (_cartCatalog != null &&
          view != null &&
          item.product.cartLineId != null) {
        await _openProductPage(item);
        return;
      }
      final action = [
        if (view != null) AdminRowAction(view),
        ...config.rowActions
            .where((action) => action.isView && !action.isPrint),
        ...config.rowActions
            .where((action) => action.isEdit && action.blueprintApi != null),
      ].where((action) => _canRunAction(action, item.record)).firstOrNull;
      if (action != null) {
        await _runRowAction(config, item.record, action);
        return;
      }
    }
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => RecordListScreen(
        item: MenuItem(code: widget.item.code, name: 'Product Details'),
        load: () async => AdminModuleData(
          columns: data.columns,
          records: [item.record],
        ),
      ),
    ));
  }

  bool _canRunAction(AdminRowAction action, [Map<String, dynamic>? record]) {
    // The blueprint's visibilityCriteria decide; without them, the status
    // rules (Dispatch / Cancel on drafts, Receive once dispatched).
    if (record != null &&
        !(action.visibilityCriteria == null
            ? isActionEnabled(action.definition, record)
            : dashboardActionVisible(action.visibilityCriteria, record))) {
      return false;
    }
    if (_isBillPrint(action, record)) {
      return widget.loadRecordDetails != null &&
          _billViewAction(_configuration, action, record) != null;
    }
    if (!action.isDelete && action.blueprintApi != null) {
      return widget.loadRowForm != null &&
          (action.isView || widget.createRecord != null);
    }
    if (action.isView) {
      return action.endpoint != null && widget.loadRecordDetails != null;
    }
    return action.endpoint != null &&
        const {'POST', 'PUT', 'PATCH', 'DELETE'}.contains(action.method) &&
        widget.runRowAction != null;
  }

  Future<void> _runRowAction(
    AdminModuleConfiguration config,
    Map<String, dynamic> record,
    AdminRowAction action,
  ) async {
    if (_runningAction || !_canRunAction(action, record)) return;
    if (_isBillPrint(action, record)) {
      final view = _billViewAction(config, action, record);
      if (view != null) {
        await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => WalkInBillScreen(
            title: 'Print Bill',
            load: () => widget.loadRecordDetails!(config, record, view),
            startPrinting: true,
          ),
        ));
      }
      return;
    }
    // A product with several pack sizes and no variant id or UPC of its own
    // must pick one first.
    final needsVariant = config.needsVariant(action) &&
        packId(record, RecordKey.variantId) == null;
    final target = needsVariant ? await _chooseVariant(record) : record;
    if (!mounted || target == null) return;
    if (!action.isDelete &&
        !action.opensDetails &&
        action.blueprintApi != null) {
      await _openEditor(
        title: action.label,
        subtitle: recordTitle(target),
        load: () => widget.loadRowForm!(config, target, action),
      );
      return;
    }
    if (action.isView) {
      final isBillAction = action.label
              .toLowerCase()
              .replaceAll(RegExp(r'[^a-z]'), '')
              .contains('bill') &&
          target['orderNo'] != null;
      // The blueprint's openAs decides; without it, the built-in guess.
      if (action.openAs == null
          ? _isWalkInOrders ||
              target['fulfilmentType']?.toString().toUpperCase() == 'WALK_IN' ||
              isBillAction
          : action.openAs == 'bill') {
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => WalkInBillScreen(
            load: () => widget.loadRecordDetails!(config, target, action),
            allowPrinting: true,
          ),
        ));
        return;
      }
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => RecordListScreen(
          item: MenuItem(code: widget.item.code, name: action.label),
          load: () => widget.loadRecordDetails!(config, target, action),
        ),
      ));
      return;
    }
    await _confirmAction(config, target, action);
  }

  bool _isBillPrint(AdminRowAction action, [Map<String, dynamic>? row]) =>
      action.openAs != null
          ? action.openAs == 'billprint'
          : action.isPrint &&
              (_isWalkInOrders ||
                  row?['orderNo'] != null ||
                  RegExp(r'bill|receipt|invoice|order', caseSensitive: false)
                      .hasMatch('${action.name} ${action.label}'));

  AdminRowAction? _billViewAction(
    AdminModuleConfiguration? config,
    AdminRowAction print,
    Map<String, dynamic>? record,
  ) {
    if (config == null || record == null) return null;
    final view = config.rowAction('view', includeHidden: true) ??
        config.rowActions
            .where((action) =>
                action.isView && action.endpoint != null && !action.isPrint)
            .firstOrNull
            ?.definition;
    final dataApi = view == null ? null : AdminRowAction(view).endpoint;
    final path = billDetailsPath(dataApi, print.endpoint);
    if (path == null) return null;
    final mappings = (view ?? print.definition)['mappings'];
    final hasIdPlaceholder = RegExp(r'\{(?!version\})[\w.]+\}').hasMatch(path);
    final endpoint = hasIdPlaceholder
        ? config.recordEndpoint(path, record, actionMappings: mappings)
        : null;
    if (endpoint == null) {
      final field = (mappings is Map ? mappings['recordId'] : null) ??
          (config.blueprint['mappings'] is Map
              ? config.blueprint['mappings']['recordId']
              : null);
      final id = (field is String ? config.recordValue(record, field) : null) ??
          record['id'] ??
          record['orderId'] ??
          record['orderNo'];
      if (id == null || id.toString().trim().isEmpty) return null;
    }
    // The template, as View Bill sends it: loadRecordDetails fills in the
    // record id itself (a resolved URL would get the id appended twice).
    return AdminRowAction({
      'action': 'view',
      'dataApi': path,
      if (mappings != null) 'mappings': mappings,
    });
  }

  Future<Map<String, dynamic>?> _chooseVariant(
      Map<String, dynamic> record) async {
    final raw = record['variants'];
    final variants = raw is List
        ? raw
            .whereType<Map>()
            .where((variant) => packId(variant, RecordKey.variantId) != null)
            .toList(growable: false)
        : const <Map>[];
    if (variants.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No variant or UPC is available for this action.')));
      return null;
    }
    final chosen = await showDialog<Map>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Choose a variant'),
        children: [
          for (final variant in variants)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(variant),
              child: Text(
                [
                  variant['unitSize'],
                  variant['unitType'],
                  upcOf(variant) ?? variantIdOf(variant),
                ]
                    .where(
                        (value) => value?.toString().trim().isNotEmpty == true)
                    .join(' '),
              ),
            ),
        ],
      ),
    );
    if (chosen == null) return null;
    final variantId = variantIdOf(chosen);
    final upc = upcOf(chosen);
    return {
      ...record,
      if (variantId != null) 'variantId': variantId,
      if (upc != null) 'upc': upc,
    };
  }

  Future<void> _confirmAction(
    AdminModuleConfiguration config,
    Map<String, dynamic> record,
    AdminRowAction action,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(action.isDelete ? 'Delete this record?' : action.label),
        content: action.isDelete
            ? null
            : Text(record.isEmpty
                ? 'Run this action?'
                : 'Apply this action to the selected record?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action.isDelete ? 'Delete' : 'Confirm'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _runningAction) return;
    setState(() => _runningAction = true);
    try {
      await widget.runRowAction!(config, record, action);
      if (mounted) _reloadRecords();
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
          error is AppException
              ? error.message
              : 'Could not run ${action.label}.',
        )));
      }
    } finally {
      if (mounted) setState(() => _runningAction = false);
    }
  }

  /// Asks to confirm a selection action on the checked rows, runs it, then
  /// unchecks the rows, reloads, and shows the backend's summary.
  Future<void> _confirmSelection(
    AdminModuleConfiguration config,
    AdminRowAction action,
  ) async {
    final all = _data?.records ?? const [];
    final records = [
      for (final index in _selected.toList()..sort())
        if (index < all.length) all[index],
    ];
    if (records.isEmpty) return;
    final rows = '${records.length} selected row${records.length == 1 ? '' : 's'}';
    final color = actionColor(action.definition) ?? Brand.c600;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${action.label}?'),
        content: Text('${action.label} $rows?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: color),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action.label),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _runningAction) return;
    setState(() => _runningAction = true);
    String message;
    try {
      message = await widget.runSelectionAction!(config, action, records);
      if (mounted) {
        setState(() => _selected = {});
        _reloadRecords();
      }
    } on Exception catch (error) {
      message = error is AppException
          ? error.message
          : 'Could not run ${action.label}.';
    } finally {
      if (mounted) setState(() => _runningAction = false);
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

/// The page title with the blueprint's header actions on the right.
class _PageHeader extends StatelessWidget {
  const _PageHeader({required this.title, required this.actions});

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: Gray.g9,
              ),
            ),
          ),
          Wrap(spacing: 10, runSpacing: 8, children: actions),
        ],
      );
}

/// "Table | Cards": a segmented control with the selected mode raised.
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({
    required this.modes,
    required this.value,
    required this.onChanged,
  });

  final List<(String, String)> modes;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('display-mode'),
        height: 42,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Gray.g1,
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (label, mode) in modes)
            Semantics(
              selected: mode == value,
              button: true,
              child: GestureDetector(
                onTap: () => onChanged(mode),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: mode == value ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(Radii.md - 2),
                    boxShadow: mode == value ? Shadows.card : null,
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: mode == value ? Gray.g9 : Gray.g6,
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
}
