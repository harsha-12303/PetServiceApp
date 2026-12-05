import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../domain/entities/models.dart';
import '../../../domain/repositories/admin_module_repository.dart';
import '../../../domain/repositories/catalog_repository.dart';
import '../../../domain/usecases/get_brand_names_use_case.dart';
import '../../../domain/usecases/get_products_use_case.dart';
import 'product_detail_screen.dart';
import '../../shared/widgets/product_cart_action.dart';
import 'cart_screen.dart';
import '../viewmodels/cart_view_model.dart';
import '../viewmodels/create_order_view_model.dart';
import '../../shared/widgets/blueprint_search_bar.dart';
import '../../shared/widgets/product_card.dart';

class CreateOrderScreen extends StatefulWidget {
  const CreateOrderScreen(
      {super.key,
      required this.bearerToken,
      required this.catalogRepository,
      required this.cart,
      this.loadSearchFilters,
      this.drawer,
      this.openInSearchMode = false});
  final String bearerToken;
  final CatalogRepository catalogRepository;

  /// The session's shared cart.
  final CartViewModel cart;
  final Future<List<SearchFilterField>?> Function()? loadSearchFilters;
  final bool openInSearchMode;
  final Widget? drawer;
  @override
  State<CreateOrderScreen> createState() => _CreateOrderScreenState();
}

class _CreateOrderScreenState extends State<CreateOrderScreen> {
  late final CreateOrderViewModel _viewModel;
  Map<String, String> _filterValues = {};

  /// Search-by-name in the header (🔍); opened straight away when this
  /// screen was opened for searching.
  late final _headerSearch =
      HeaderSearchController(open: widget.openInSearchMode);
  @override
  void initState() {
    super.initState();
    _viewModel = CreateOrderViewModel(
      GetProductsUseCase(widget.catalogRepository),
      GetBrandNamesUseCase(widget.catalogRepository),
      cart: widget.cart,
    )..addListener(_refresh);
    _viewModel.cart.addListener(_refresh);
    _viewModel.load(widget.bearerToken);
  }

  @override
  void dispose() {
    _viewModel.removeListener(_refresh);
    _viewModel.cart.removeListener(_refresh);
    _viewModel.dispose();
    _headerSearch.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// Every active filter (inline and Filters box) goes as a query param.
  /// The search bar already debounces typing.
  void _applyFilters() {
    _viewModel.applyFilters(
      widget.bearerToken,
      ProductFilters(additionalParameters: _filterValues),
    );
  }

  /// Add to cart, "+" and "−" all go through the shared cart.
  Future<void> _run(Future<String?> request) async {
    final error = await request;
    if (!mounted || error == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        drawer: widget.drawer,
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
          title: HeaderSearchTitle(
            title: Text(
                widget.openInSearchMode ? 'Search products' : 'Create Order'),
            controller: _headerSearch,
            hint: 'Search products…',
          ),
          actions: [
            HeaderSearchButton(controller: _headerSearch),
            TextButton.icon(
              onPressed: _openCart,
              icon: const Icon(Icons.shopping_cart_outlined),
              label: Text(
                  'Cart${_viewModel.cartItemCount > 0 ? ' (${_viewModel.cartItemCount})' : ''}'),
              style: TextButton.styleFrom(
                  foregroundColor:
                      Theme.of(context).appBarTheme.foregroundColor ??
                          AppColors.text),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: Column(children: [
          // Quick filters inline; the rest in the Filters box.
          BlueprintSearchBar(
            load: _loadFilterFields,
            values: _filterValues,
            searchHint: 'Search products',
            onTyping: _viewModel.narrowInstantly,
            headerSearch: _headerSearch,
            onChanged: (values) {
              _filterValues = values;
              _applyFilters();
            },
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _reload,
              child: _productArea(),
            ),
          ),
        ]),
      );

  /// Reloads products (with the current filters) and the cart.
  Future<void> _reload() => _viewModel.load(widget.bearerToken);

  /// Makes [child] pullable even when it doesn't fill the screen.
  Widget _pullable(Widget child) => LayoutBuilder(
        builder: (context, constraints) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(height: constraints.maxHeight, child: child),
          ],
        ),
      );

  Widget _productArea() {
    final products = _viewModel.products;
    // First load: spinner. Searches and refreshes keep the current products
    // on screen with a thin progress bar instead of blanking the grid.
    if (_viewModel.isLoading && products.isEmpty) {
      return _pullable(const Padding(
        padding: EdgeInsets.all(32),
        child: Align(
          alignment: Alignment.topCenter,
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      ));
    }
    if (!_viewModel.isLoading &&
        (_viewModel.errorMessage != null || products.isEmpty)) {
      return _pullable(Padding(
        padding: const EdgeInsets.all(24),
        child: Align(
          alignment: Alignment.topCenter,
          child: Text(
            _viewModel.errorMessage ?? 'No products found.',
            textAlign: TextAlign.center,
          ),
        ),
      ));
    }
    return Stack(children: [
      Positioned.fill(
        child: ProductGrid(
          itemCount: _viewModel.products.length,
          itemHeight: 280,
          maxWideCardWidth: 230,
          itemBuilder: (context, index) {
            final product = _viewModel.products[index];
            final cart = _viewModel.cart;
            final quantity = cart.quantityOf(product);
            return ProductCard(
              product: product,
              onTap: product.upc?.isNotEmpty == true
                  ? () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => ProductDetailScreen(
                          product: product,
                          bearerToken: widget.bearerToken,
                          catalogRepository: widget.catalogRepository,
                          cart: cart,
                          onSearchRequested: _openProductSearch,
                        ),
                      ))
                  : null,
              imageAction: ProductCartAction(
                quantity: quantity,
                isUpdating: cart.isBusy(product),
                onIncrease: () =>
                    _run(cart.increase(widget.bearerToken, product)),
                onDecrease: () =>
                    _run(cart.decrease(widget.bearerToken, product)),
                onAdd: () => _run(cart.increase(widget.bearerToken, product)),
              ),
            );
          },
        ),
      ),
      if (_viewModel.isLoading)
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: LinearProgressIndicator(minHeight: 2),
        ),
    ]);
  }

  void _openProductSearch() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CreateOrderScreen(
        bearerToken: widget.bearerToken,
        catalogRepository: widget.catalogRepository,
        cart: widget.cart,
        loadSearchFilters: widget.loadSearchFilters,
        openInSearchMode: true,
      ),
    ));
  }

  Future<void> _openCart() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CartScreen(
        bearerToken: widget.bearerToken,
        cart: widget.cart,
      ),
    ));
  }

  Future<List<SearchFilterField>> _loadFilterFields() async {
    final fields = await widget.loadSearchFilters?.call();
    if (fields != null) return fields;
    final brands = await _viewModel.loadBrandNames(widget.bearerToken);
    return [
      const SearchFilterField(
        field: 'q',
        label: 'Search products',
        placeholder: 'Search products',
        quickSearch: true,
      ),
      SearchFilterField(
        field: 'brandName',
        label: 'Brand',
        options: {for (final brand in brands) brand: brand},
        quickSearch: false,
      ),
      const SearchFilterField(
        field: 'productType',
        label: 'Product Type',
        quickSearch: false,
        options: {
          'Food': 'Food',
          'Medicine': 'Medicine',
          'Accessories': 'Accessories',
          'Treats': 'Treats',
        },
      ),
      const SearchFilterField(
        field: 'petType',
        label: 'Pet Type',
        quickSearch: false,
        options: {'Cat': 'Cat', 'Dog': 'Dog'},
      ),
    ];
  }
}
