import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/network/api_config.dart';
import '../../../core/utils/value_format.dart';
import '../../../domain/entities/models.dart';
import '../../../domain/repositories/admin_module_repository.dart';
import '../../../domain/repositories/catalog_repository.dart';
import '../../orders/viewmodels/cart_view_model.dart';
import '../../orders/views/cart_screen.dart';
import '../../orders/views/product_detail_screen.dart';
import '../../shared/widgets/barcode_scanner_dialog.dart';
import '../../shared/widgets/blueprint_product_card.dart';
import '../../shared/widgets/blueprint_search_bar.dart';
import '../../shared/widgets/product_card.dart';
import '../../shared/widgets/menu_icons.dart';
import '../../shared/widgets/product_cart_action.dart';
import '../dashboard/dashboard_blueprint.dart' show dashboardActionVisible;
import 'module_record_screen.dart';
import 'record_views.dart';
import 'walk_in_bill_screen.dart';

class AdminModuleScreen extends StatefulWidget {
  const AdminModuleScreen({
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

  /// The next page (0-based) of the same list, for infinite scroll.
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

  @override
  State<AdminModuleScreen> createState() => _AdminModuleScreenState();
}

class _AdminModuleScreenState extends State<AdminModuleScreen> {
  late Future<AdminModuleData> _data;
  bool _loadingMore = false;

  /// Loads the next page when the list is scrolled near its end.
  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.vertical &&
        notification.metrics.extentAfter < 600) {
      _loadNextPage();
    }
    return false;
  }

  Future<void> _loadNextPage() async {
    final data = _lastLoaded;
    final config = _configuration;
    final loadMore = widget.loadMore;
    if (data == null ||
        !data.hasMore ||
        _loadingMore ||
        loadMore == null ||
        config == null) {
      return;
    }
    final filters = Map.of(_filters);
    setState(() => _loadingMore = true);
    try {
      final next = await loadMore(filters, config, data.page + 1);
      // Ignore a page of a list that has since been reloaded or refiltered.
      if (!mounted || !identical(_lastLoaded, data)) return;
      final merged = data.appending(next);
      _lastLoaded = merged;
      if (filters.isEmpty) _unfiltered = merged;
      setState(() => _data = Future.value(merged));
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(error is AppException
                ? error.message
                : 'Could not load more records.')));
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Map<String, String> _filters = const {};
  bool _runningAction = false;

  /// Search-by-name in the header (🔍).
  final _headerSearch = HeaderSearchController();
  final _recordSearchFocus = FocusNode();

  /// The page's blueprint, reused until the user refreshes.
  AdminModuleConfiguration? _configuration;

  /// The last unfiltered result, used to narrow the list instantly while
  /// the user types (the server search then replaces it).
  AdminModuleData? _unfiltered;
  AdminModuleData? _lastLoaded;
  bool _usesTableLayout = false;

  /// The display mode the user picked (null: the blueprint's default).
  String? _displayMode;

  bool _isTable(AdminModuleConfiguration? config) =>
      config != null && (_displayMode ?? config.defaultDisplayMode) == 'table';
  String _localRecordQuery = '';

  /// Bumped on refresh so the search bar reloads its blueprint too.
  int _refreshCount = 0;

  /// The shared cart, once a configuration with cart actions loads.
  CartViewModel? _cart;
  CatalogRepository? _cartCatalog;

  /// The search blueprint's UPC / barcode text filter, if it has one. Product
  /// pages with such a filter get a barcode-scanner button in the header.
  SearchFilterField? _upcField;
  bool _showsProducts = false;

  bool get _canSearch =>
      (widget.loadFiltered != null || widget.loadPage != null) &&
      widget.loadSearchFields != null;

  String get _moduleCode => widget.item.code.trim().toLowerCase();
  bool get _isCategories => _moduleCode == 'categories';
  bool get _isOffers => _moduleCode == 'offers';
  bool get _isWalkInOrders => [widget.item.code, widget.item.name].any(
        (value) => value
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z]'), '')
            .contains('walkinorder'),
      );
  /// A text the table blueprint sets under [key], else null.
  static String? _blueprintText(AdminModuleConfiguration? config, String key) =>
      switch (config?.blueprint[key]) {
        final String text when text.trim().isNotEmpty => text.trim(),
        _ => null,
      };

  String get _searchHint =>
      _blueprintText(_configuration, 'searchPlaceholder') ??
      _defaultSearchHint;

  String get _defaultSearchHint => _isCategories
      ? 'Search category name…'
      : _moduleCode == 'brands'
          ? 'Search brand name…'
          : widget.item.isProductManagement
              ? 'Search products…'
              : 'Search…';

  @override
  void initState() {
    super.initState();
    _data = _remember(widget.load());
    _findUpcField();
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
    _filters = {..._filters, field.field: code};
    _reloadRecords();
  }

  @override
  void dispose() {
    _cart?.removeListener(_onCartChanged);
    _headerSearch.dispose();
    _recordSearchFocus.dispose();
    super.dispose();
  }

  void _onCartChanged() {
    if (mounted) setState(() {});
  }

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

  Future<void> _runCart(
      Future<String?> Function(String token, Product product) request,
      Product product) async {
    final token = widget.bearerToken;
    if (_cart == null || token == null) return;
    final error = await request(token, product);
    if (!mounted || error == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }

  Future<void> _openCart() async {
    final cart = _cart;
    final token = widget.bearerToken;
    if (cart == null || token == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CartScreen(bearerToken: token, cart: cart),
    ));
  }

  Future<AdminModuleData> _remember(Future<AdminModuleData> data) {
    final unfiltered = _filters.isEmpty;
    return data.then((value) {
      final firstConfiguration =
          _configuration == null && value.configuration != null;
      _configuration = value.configuration ?? _configuration;
      // The header (search hint, actions) reads the blueprint.
      if (mounted && firstConfiguration) setState(() {});
      _ensureCart(_configuration);
      _lastLoaded = value;
      if (unfiltered) _unfiltered = value;
      final showsProducts =
          value.catalogProducts != null || value.products != null;
      if (mounted && showsProducts != _showsProducts) {
        setState(() => _showsProducts = showsProducts);
      }
      final useTable = _isTable(_configuration);
      if (mounted && useTable != _usesTableLayout) {
        setState(() => _usesTableLayout = useTable);
      }
      return useTable && _localRecordQuery.isNotEmpty
          ? narrowAdminData(value, _localRecordQuery)
          : value;
    });
  }

  /// Instant feedback while typing: narrow the already loaded list by the
  /// text, before the server search (debounced) comes back.
  void _narrowInstantly(String text, {bool localOnly = false}) {
    if (localOnly) _localRecordQuery = text;
    final base = localOnly ? _lastLoaded : _unfiltered;
    if (base == null) return;
    setState(() {
      _data = Future.value(narrowAdminData(base, text));
    });
  }

  /// Reloads everything from the server, blueprints included.
  Future<void> _refresh() {
    _configuration = null;
    _localRecordQuery = '';
    _refreshCount++;
    _reloadRecords();
    _findUpcField();
    return _data.then((_) {}, onError: (_) {});
  }

  /// Makes [child] pullable even when it doesn't fill the screen.
  Widget _pullable(Widget child) => LayoutBuilder(
        builder: (context, constraints) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(height: constraints.maxHeight, child: child),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final list = FutureBuilder<AdminModuleData>(
      future: _data,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState != ConnectionState.done;
        // First load: spinner. Later reloads keep the current list on screen
        // with a thin progress bar instead of blanking it.
        if (loading && !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (!loading && snapshot.hasError) {
          final error = snapshot.error;
          return _pullable(Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    error is AppException
                        ? error.message
                        : 'Could not load records for this menu.',
                    textAlign: TextAlign.center,
                  ),
                  TextButton(
                    onPressed: _refresh,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ));
        }
        final data = snapshot.requireData;
        return Stack(children: [
          Positioned.fill(child: _recordsView(data)),
          if (loading)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(minHeight: 2),
            ),
        ]);
      },
    );
    final records = NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Column(children: [
        Expanded(child: list),
        if (_loadingMore) const LinearProgressIndicator(minHeight: 2),
      ]),
    );
    final body = RefreshIndicator(onRefresh: _refresh, child: records);
    return Scaffold(
      drawer: widget.drawer,
      backgroundColor: _usesTableLayout ? AppColors.primarySoft : null,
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
        title: _canSearch && !_usesTableLayout
            ? HeaderSearchTitle(
                title: Text(widget.item.name),
                controller: _headerSearch,
                hint: _searchHint,
              )
            : Text(widget.item.name),
        actions: _appBarActions(),
      ),
      floatingActionButton: _floatingButtons(),
      body: _canSearch
          ? Column(
              children: [
                BlueprintSearchBar(
                  key: ValueKey('search-$_refreshCount-$_usesTableLayout'),
                  load: () async =>
                      await widget.loadSearchFields!() ?? const [],
                  values: _filters,
                  searchHint: _searchHint,
                  onTyping: _narrowInstantly,
                  onLocalTyping: (text) =>
                      _narrowInstantly(text, localOnly: true),
                  headerSearch: _usesTableLayout ? null : _headerSearch,
                  recordSearchFocus:
                      _usesTableLayout ? _recordSearchFocus : null,
                  onChanged: (values) {
                    _filters = values;
                    _reloadRecords();
                  },
                ),
                Expanded(child: body),
              ],
            )
          : body,
    );
  }

  Widget _recordsView(AdminModuleData data) {
    if (data.records.isEmpty) {
      return _pullable(Center(
          child: Text(_blueprintText(data.configuration, 'emptyMessage') ??
              (_isOffers ? 'Nothing here yet.' : 'No records found.'))));
    }
    final products = data.products ?? data.catalogProducts;
    // Product cards, unless the user switched this page to the table view.
    if (products != null && _displayMode != 'table') {
      return _blueprintProductGrid(data, products);
    }
    if (_isTable(data.configuration) ||
        products != null && data.configuration != null) {
      final config = data.configuration!;
      return LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth >= 600
            ? data.columns
            : phoneColumns(data.columns);
        if (columns.isEmpty) {
          return _pullable(
              const Center(child: Text('No display fields configured.')));
        }
        return BlueprintRecordCards(
          columns: columns,
          records: data.records,
          cell: _cell,
          textOf: (record, column) => _displayValue(record, column.field),
          actions: (record) => _recordActions(config, record),
          bottomPadding: _floatingButtonsPadding(config),
          onOpen: _openAction(config, data.records) == null
              ? null
              : (record) => _openRecord(config, record),
        );
      });
    }
    return _nonProductRecords(data);
  }

  Widget _nonProductRecords(AdminModuleData data) {
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 600;
    Widget actions(Map<String, dynamic> record) => _rowActions(
          data.configuration,
          record,
          availableWidth: (width * 0.5).clamp(0.0, 260.0).toDouble(),
        );
    final columns = isWide ? data.columns : phoneColumns(data.columns);
    if (columns.isEmpty) {
      return const Center(child: Text('No display fields configured.'));
    }
    if (!isWide && _isWalkInOrders) {
      return WalkInOrderList(
        columns: columns,
        records: data.records,
        textOf: (record, column) => _displayValue(record, column.field),
        actions: actions,
        bottomPadding: _floatingButtonsPadding(data.configuration),
      );
    }
    final config = data.configuration;
    return RecordCardList(
      columns: columns,
      records: data.records,
      cell: _cell,
      textOf: (record, column) => _displayValue(record, column.field),
      actions: actions,
      bottomPadding: _floatingButtonsPadding(config),
      onOpen: config == null || _openAction(config, data.records) == null
          ? null
          : (record) => _openRecord(config, record),
    );
  }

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

  /// Cards showing exactly the blueprint's columns: `display: false` ones are
  /// already dropped, and `mobileDisplay: false` ones are hidden on phones.
  Widget _blueprintProductGrid(
      AdminModuleData data, List<AdminProduct> products) {
    final config = data.configuration;
    final rowActions = config?.rowActions.toList() ?? const <AdminRowAction>[];
    final compact = rowActions.any(
            (action) => action.isView || action.isEdit || action.isDelete) &&
        !rowActions.any((action) => action.name == 'addtocart');
    return LayoutBuilder(builder: (context, constraints) {
      final isWide = constraints.maxWidth >= 600;
      final columns = data.columns
          .where((column) => isWide || column.showOnMobile)
          .toList(growable: false);
      return ProductGrid(
        bottomPadding: _floatingButtonsPadding(config),
        catalogLayout: true,
        catalogOnPhones: true,
        catalogExtent: (width) =>
            (width - 24) * 0.85 +
            BlueprintProductCard.textHeight(width, columns, compact: compact),
        itemCount: products.length,
        itemBuilder: (context, index) {
          final item = products[index];
          return LayoutBuilder(
            builder: (context, constraints) => BlueprintProductCard(
              item: item,
              columns: columns,
              compact: compact,
              onTap: _runningAction ? null : () => _openProductCard(data, item),
              actions: config != null && rowActions.isNotEmpty
                  ? _cardActions(config, item, constraints.maxWidth - 24)
                  : null,
            ),
          );
        },
      );
    });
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
      builder: (_) => AdminModuleScreen(
        item: MenuItem(code: widget.item.code, name: 'Product Details'),
        load: () async => AdminModuleData(
          columns: data.columns,
          records: [item.record],
        ),
      ),
    ));
  }

  /// Row actions as the blueprint names them: a labelled button (e.g.
  /// "Add +"), or a plain icon for edit / delete.
  Widget _cardActions(AdminModuleConfiguration config, AdminProduct item,
      double availableWidth) {
    final record = item.record;
    final actions = config.rowActions.toList(growable: false);
    final cart = _cart;
    if (cart == null || !actions.any((action) => action.name == 'addtocart')) {
      return _rowActions(config, record,
          availableWidth: availableWidth, plain: true);
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (final action in actions)
        if (action.name == 'addtocart')
          _recordCartAction(item.product, action)
        else if (action.isDelete || action.isEdit)
          IconButton(
            tooltip: action.label,
            iconSize: 20,
            visualDensity: VisualDensity.compact,
            color:
                action.isDelete ? const Color(0xFFC0392B) : AppColors.primary,
            icon: Icon(action.isDelete
                ? Icons.delete_outline_rounded
                : Icons.edit_outlined),
            onPressed: _runningAction || !_canRunAction(action, record)
                ? null
                : () => _runRowAction(config, record, action),
          )
        else
          FilledButton.tonal(
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: const Size(0, 34),
              textStyle:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            onPressed: _runningAction || !_canRunAction(action, record)
                ? null
                : () => _runRowAction(config, record, action),
            child: Text(action.label),
          ),
    ]);
  }

  List<Widget> _appBarActions() {
    final cart = _cart;
    final cartAction = _cartHeaderAction(_configuration);
    final label = cartAction?['displayName']?.toString().trim();
    final modes = _configuration?.displayModes ?? const [];
    final currentMode =
        _displayMode ?? _configuration?.defaultDisplayMode ?? 'cards';
    return [
      if (modes.length > 1)
        PopupMenuButton<String>(
          key: const ValueKey('display-mode'),
          tooltip: 'Display mode',
          icon: Icon(currentMode == 'table'
              ? Icons.view_list_rounded
              : Icons.grid_view_rounded),
          onSelected: (mode) => setState(() {
            _displayMode = mode;
            _usesTableLayout = mode == 'table';
          }),
          itemBuilder: (_) => [
            for (final (label, value) in modes)
              CheckedPopupMenuItem(
                value: value,
                checked: value == currentMode,
                child: Text(label),
              ),
          ],
        ),
      if (_canSearch)
        if (_usesTableLayout)
          IconButton(
            tooltip: 'Search',
            onPressed: () => _recordSearchFocus.requestFocus(),
            icon: const Icon(Icons.search_rounded),
          )
        else
          HeaderSearchButton(controller: _headerSearch),
      if (_upcField != null && _showsProducts)
        IconButton(
          key: const ValueKey('header-barcode-scanner'),
          tooltip: 'Scan barcode',
          onPressed: _scanBarcode,
          icon: const Icon(Icons.qr_code_scanner_rounded),
        ),
      if (cart != null && cartAction != null) ...[
        IconButton(
          key: const ValueKey('header-cart'),
          tooltip: label == null || label.isEmpty ? 'Cart' : label,
          onPressed: _openCart,
          icon: Badge.count(
            count: cart.itemCount,
            isLabelVisible: cart.itemCount > 0,
            child: const Icon(Icons.shopping_cart_outlined),
          ),
        ),
        const SizedBox(width: 4),
      ],
    ];
  }

  /// The blueprint's top-level actions other than create (the floating
  /// button) and cart (the cart icon), e.g. "Bulk Upload".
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
        builder: (_) => AdminModuleScreen(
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
  Map<String, dynamic>? _visibleCreateAction(
      AdminModuleConfiguration? config) {
    final action = config?.createAction;
    return !_canCreate ||
            action == null ||
            action['display'] == false ||
            blueprintLinkOf(action) == null
        ? null
        : action;
  }

  /// Room the lists leave at the bottom so the floating buttons never
  /// cover the last record; null when there are no buttons.
  double? _floatingButtonsPadding(AdminModuleConfiguration? config) {
    final count = (config == null ? 0 : _headerActions(config).length) +
        (_visibleCreateAction(config) == null ? 0 : 1);
    return count == 0 ? null : count * 66.0 + 30;
  }

  /// Every top-level blueprint action as a compact floating button, stacked
  /// in the bottom right with "+ Create …" at the bottom. New blueprint
  /// actions show up here automatically.
  Widget _floatingButtons() => FutureBuilder<AdminModuleData>(
        future: _data,
        builder: (context, snapshot) {
          final config = snapshot.data?.configuration ?? _configuration;
          if (config == null) return const SizedBox.shrink();
          final create = _visibleCreateAction(config);
          final buttons = [
            for (final action in _headerActions(config))
              _floatingButton(
                label: action.label,
                icon: iconForName(action.definition['iconName']?.toString()),
                onPressed: _runningAction || !_canRunHeaderAction(action)
                    ? null
                    : () => _runHeaderAction(config, action),
              ),
            if (create != null)
              _floatingButton(
                // The icon already shows "+", so drop one from the label.
                label: (create['displayName']?.toString() ?? 'Create')
                    .replaceFirst(RegExp(r'^\s*\+\s*'), ''),
                icon: Icons.add_rounded,
                onPressed: () => _openCreate(config),
              ),
          ];
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (index, button) in buttons.indexed) ...[
                if (index > 0) const SizedBox(height: 10),
                button,
              ],
            ],
          );
        },
      );

  Widget _floatingButton({
    required String label,
    required IconData? icon,
    required VoidCallback? onPressed,
  }) =>
      FloatingActionButton.extended(
        heroTag: null,
        onPressed: onPressed,
        backgroundColor: onPressed == null
            ? AppColors.primary.withValues(alpha: 0.5)
            : AppColors.primary,
        foregroundColor: AppColors.onPrimary,
        elevation: 3,
        extendedPadding: const EdgeInsets.symmetric(horizontal: 16),
        extendedIconLabelSpacing: 6,
        extendedTextStyle: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
        icon: icon == null ? null : Icon(icon, size: 20),
        label: Text(label),
      );

  Future<AdminModuleData> _loadRecords() => _remember(
        widget.loadPage?.call(_filters, _configuration) ??
            widget.loadFiltered?.call(_filters) ??
            widget.load(),
      );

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

  List<Widget> _recordActions(
    AdminModuleConfiguration config,
    Map<String, dynamic> record,
  ) =>
      [
        for (final action in config.rowActions)
          Tooltip(
            message: action.label,
            excludeFromSemantics: true,
            child: TextButton(
              style: TextButton.styleFrom(
                textStyle: const TextStyle(fontWeight: FontWeight.w800),
              ),
              onPressed: _runningAction || !_canRunAction(action, record)
                  ? null
                  : () => _runRowAction(config, record, action),
              child: Text(action.label),
            ),
          ),
      ];

  Widget _recordCartAction(
    Product product,
    AdminRowAction action,
  ) {
    final cart = _cart!;
    return ProductCartAction(
      label: action.label,
      quantity: cart.quantityOf(product),
      isUpdating: cart.isBusy(product),
      onAdd: () => _runCart(cart.increase, product),
      onIncrease: () => _runCart(cart.increase, product),
      onDecrease: () => _runCart(cart.decrease, product),
    );
  }

  /// One field of a record: a thumbnail for image columns, else its text.
  Widget _cell(Map<String, dynamic> record, AdminModuleColumn column) =>
      column.isImage || isImageValue(record[column.field])
          ? _AdminThumbnail(source: record[column.field])
          : Text(
              _displayValue(record, column.field),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            );

  IconData? _actionIcon(AdminRowAction action, {bool plain = false}) {
    if (iconForName(action.definition['iconName']?.toString())
        case final icon?) {
      return icon;
    }
    if (_isBillPrint(action)) return Icons.print_outlined;
    if (action.isDelete) return Icons.delete_outline_rounded;
    if (action.isView) return Icons.visibility_outlined;
    if (action.isEdit || action.blueprintApi != null) {
      return plain ? Icons.edit_outlined : Icons.edit_rounded;
    }
    return null;
  }

  Widget _rowActions(
    AdminModuleConfiguration? config,
    Map<String, dynamic> record, {
    required double availableWidth,
    bool plain = false,
  }) {
    if (config == null) return const SizedBox.shrink();
    final actions = config.rowActions.toList(growable: false);
    if (actions.isEmpty) return const SizedBox.shrink();
    final minimumWidth = actions.fold(
      0.0,
      (width, action) => width + (_actionIcon(action) == null ? 80 : 44),
    );
    if (actions.length > 3 || availableWidth < minimumWidth) {
      return PopupMenuButton<AdminRowAction>(
        tooltip: 'Row actions',
        enabled: !_runningAction,
        onSelected: (action) => _runRowAction(config, record, action),
        itemBuilder: (_) => [
          for (final action in actions)
            PopupMenuItem(
              value: action,
              enabled: _canRunAction(action, record),
              child: Text(action.label),
            ),
        ],
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: availableWidth),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: actions.map((action) {
          final icon = _actionIcon(action, plain: plain);
          final available = _canRunAction(action, record);
          final tooltip =
              available ? action.label : '${action.label} unavailable';
          final onPressed = _runningAction || !available
              ? null
              : () => _runRowAction(config, record, action);
          if (icon == null) {
            return Flexible(
              child: Tooltip(
                message: tooltip,
                excludeFromSemantics: available,
                child: TextButton(
                  onPressed: onPressed,
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                  child: Text(
                    action.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            );
          }
          return IconButton(
            tooltip: tooltip,
            iconSize: 20,
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(
              backgroundColor: plain
                  ? Colors.transparent
                  : action.isDelete
                      ? const Color(0xFFFDECEA)
                      : AppColors.primaryTint,
              foregroundColor:
                  action.isDelete ? const Color(0xFFC0392B) : AppColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: Icon(icon),
            onPressed: onPressed,
          );
        }).toList(growable: false),
      ),
    );
  }

  bool _canRunAction(AdminRowAction action, [Map<String, dynamic>? record]) {
    // The blueprint's visibilityCriteria decide; without them, the built-in
    // transfer status rules.
    if (record != null &&
        !(action.visibilityCriteria == null
            ? _allowsActionForStatus(record, action)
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

  /// Transfer status is returned by the API, so these choices are identical
  /// for every account and device once the list refreshes after an action.
  bool _allowsActionForStatus(
      Map<String, dynamic> record, AdminRowAction action) {
    // Viewing a record is read-only and remains available at every stage.
    if (action.isView) return true;

    final rawStatus = record['transferStatus'] ??
        record['stockTransferStatus'] ??
        record['status'];
    final status = rawStatus
        ?.toString()
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (status == null || status.isEmpty) return true;

    final actionText = '${action.name}${action.label}'
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final isDispatch = actionText.contains('DISPATCH');
    final isReceive = actionText.contains('RECEIV');
    final isCancel = actionText.contains('CANCEL');

    return switch (status) {
      'READYTODISPATCH' ||
      'READYFORDISPATCH' ||
      'PENDINGDISPATCH' =>
        isDispatch || isCancel,
      'DISPATCHED' => isReceive,
      'RECEIVED' || 'COMPLETED' || 'CANCELLED' || 'CANCELED' => false,
      _ => true,
    };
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
              target['fulfilmentType']?.toString().toUpperCase() ==
                  'WALK_IN' ||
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
        builder: (_) => AdminModuleScreen(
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

  void _reloadRecords() {
    final records = _loadRecords();
    setState(() {
      _data = records;
    });
  }

  String _displayValue(Map<String, dynamic> record, String field) {
    Object? value = record[field];
    if (!record.containsKey(field)) {
      value = record;
      for (final key in field.split('.')) {
        value = value is Map ? value[key] : null;
      }
    }
    return formatCellValue(value);
  }
}

class _AdminThumbnail extends StatelessWidget {
  const _AdminThumbnail({required this.source});

  final Object? source;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox.square(dimension: 72, child: _buildImage()),
        ),
      );

  Widget _buildImage() {
    const placeholder = Icon(
      Icons.image_not_supported_outlined,
      semanticLabel: 'Product image unavailable',
    );
    final image = source;
    if (image is Uint8List) {
      return Image.memory(
        image,
        cacheWidth: 216,
        fit: BoxFit.contain,
        semanticLabel: 'Product image',
        errorBuilder: (_, __, ___) => placeholder,
      );
    }
    // Product Management supplies a complete URL. Other modules may still
    // supply relative image paths through their table blueprints.
    final url = switch (image) {
      String url => url,
      List<String> paths =>
        paths.map(ApiConfig.resolveImageUrl).whereType<String>().where((url) {
          final uri = Uri.tryParse(url);
          return uri != null &&
              (uri.scheme == 'https' || uri.scheme == 'http') &&
              uri.host.isNotEmpty;
        }).firstOrNull,
      _ => null,
    };
    if (url == null) return placeholder;
    return Image.network(
      url,
      cacheWidth: 216,
      fit: BoxFit.contain,
      semanticLabel: 'Product image',
      errorBuilder: (_, __, ___) => placeholder,
    );
  }
}

/// Records (and product cards) whose text contains [text], case-insensitive.
AdminModuleData narrowAdminData(AdminModuleData data, String text) {
  final q = text.trim().toLowerCase();
  if (q.isEmpty) return data;
  bool contains(Object? value) => switch (value) {
        Map() => value.values.any(contains),
        List() => value.any(contains),
        String() || num() => value.toString().toLowerCase().contains(q),
        _ => false,
      };
  bool matches(Map record) => contains(record);
  final products = data.products ?? data.catalogProducts;
  if (products != null) {
    final kept = products
        .where((p) =>
            p.product.name.toLowerCase().contains(q) || matches(p.record))
        .toList(growable: false);
    return AdminModuleData(
      columns: data.columns,
      records: [for (final p in kept) p.record],
      configuration: data.configuration,
      products: data.products == null ? null : kept,
      catalogProducts: data.catalogProducts == null ? null : kept,
    );
  }
  return AdminModuleData(
    columns: data.columns,
    records: data.records.where(matches).toList(growable: false),
    configuration: data.configuration,
  );
}
