import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/network/session_events.dart';
import '../../../domain/entities/models.dart';
import '../../../domain/repositories/admin_module_repository.dart';
import '../../../domain/repositories/catalog_repository.dart';
import '../../../domain/repositories/cart_repository.dart';
import '../../orders/viewmodels/cart_view_model.dart';
import '../dashboard/dashboard_blueprint.dart';
import '../dashboard/dashboard_screen.dart';
import '../../records/record_list_screen.dart';
import 'app_drawer.dart';
import 'module_record_screen.dart';
import 'profile_dialog.dart';
import 'walk_in_bill_screen.dart';

class PetWorkHomeScreen extends StatefulWidget {
  const PetWorkHomeScreen(
      {super.key,
      required this.session,
      required this.catalogRepository,
      required this.cartRepository,
      this.adminModuleRepository,
      this.onLogout,
      this.loginScreenBuilder});

  final AppSession session;
  final CatalogRepository catalogRepository;
  final CartRepository cartRepository;
  final AdminModuleRepository? adminModuleRepository;
  final Future<void> Function()? onLogout;
  final Widget Function()? loginScreenBuilder;

  @override
  State<PetWorkHomeScreen> createState() => _PetWorkHomeScreenState();
}

class _PetWorkHomeScreenState extends State<PetWorkHomeScreen> {
  late List<MenuItem> _menus;
  MenuItem? _active;
  MenuItem? _parent;
  String? _menuError;
  bool _menuLoading = false;
  bool _loggingOut = false;
  bool _hasDashboard = false;
  int _page = 0;
  late final AppLifecycleListener _lifecycle;

  /// The one cart of this session, shared by every screen.
  late final CartViewModel _cart = CartViewModel(
    widget.cartRepository,
    onUnauthorized: () {
      if (mounted) unawaited(_logout());
    },
  );

  String get _token => widget.session.tokens.bearerToken;
  AdminModuleRepository get _repository => widget.adminModuleRepository!;
  ConfigurableOrderCatalog? get _configurableCatalog =>
      switch (widget.catalogRepository) {
        final ConfigurableOrderCatalog catalog => catalog,
        _ => null,
      };

  @override
  void initState() {
    super.initState();
    // Any 401, from any request, ends the session.
    onSessionExpired = () {
      if (mounted) unawaited(_logout());
    };
    // Read the cart as soon as the user is signed in.
    unawaited(_cart.load(_token));
    _menuError = widget.session.menuError;
    // Successful sign-in already fetched the role-specific menu.
    _installMenu(widget.session.menuItems);
    // The menu changes on the server: pick it up when the app comes back.
    _lifecycle = AppLifecycleListener(onResume: _refreshMenu);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    onSessionExpired = null;
    _cart.dispose();
    super.dispose();
  }

  void _installMenu(List<MenuItem> items) {
    _menus = items.map((item) => item.asDashboardLeaf()).toList();
    final first = _dashboardIn(_menus);
    _hasDashboard = first != null;
    _select(first?.$1 ?? _menus.firstOrNull, first?.$2);
  }

  (MenuItem, MenuItem?)? _dashboardIn(List<MenuItem> items,
      [MenuItem? parent]) {
    for (final item in items) {
      if (item.isDashboard) return (item, parent);
      final child = _dashboardIn(item.children, item);
      if (child != null) return child;
    }
    return null;
  }

  /// Reloads the menu in place: the open page stays open (and keeps its
  /// highlight when it is still in the menu). Failures keep the old menu.
  Future<void> _refreshMenu() async {
    if (_menuLoading || _loggingOut || widget.adminModuleRepository == null) {
      return;
    }
    try {
      final items = await _authorized(() => _repository.loadMenu(_token));
      if (!mounted || _loggingOut) return;
      final menus = items.map((item) => item.asDashboardLeaf()).toList();
      MenuItem? find(List<MenuItem> list, MenuItem? old) => old == null
          ? null
          : list.where((item) => item.code == old.code).firstOrNull;
      final parent = find(menus, _parent);
      final active = find(parent?.children ?? menus, _active);
      setState(() {
        _menus = menus;
        _menuError = null;
        _hasDashboard = _dashboardIn(menus) != null;
        if (active != null) {
          _active = active;
          _parent = parent;
        }
      });
    } on Exception {
      // Keep the current menu.
    }
  }

  Future<T> _authorized<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on AppException catch (error) {
      if (error.statusCode == 401 && mounted) unawaited(_logout());
      rethrow;
    }
  }

  Future<void> _retryMenu() async {
    if (_menuLoading || widget.adminModuleRepository == null) return;
    setState(() => _menuLoading = true);
    try {
      final items = await _authorized(() => _repository.loadMenu(_token));
      if (mounted) {
        setState(() {
          _menuError = null;
          _installMenu(items);
        });
      }
    } on Exception catch (error) {
      if (mounted) {
        setState(() => _menuError =
            error is AppException ? error.message : 'Could not load the menu.');
      }
    } finally {
      if (mounted) setState(() => _menuLoading = false);
    }
  }

  void _select(MenuItem? item, MenuItem? parent) {
    _active = item;
    _parent = parent;
    _page++;
  }

  Widget _drawer() => AppDrawer(
        menuItems: _menus,
        active: _active,
        activeParent: _parent,
        loading: _menuLoading,
        error: _menuError,
        onRetry: widget.adminModuleRepository == null ? null : _retryMenu,
        onSelected: (item, parent) => setState(() => _select(item, parent)),
        onHome: _hasDashboard || _menus.isEmpty
            ? null
            : () => setState(() => _select(null, null)),
        onLogout: _logout,
      );

  @override
  Widget build(BuildContext context) {
    final item = _active;
    final key = ValueKey(_page);
    final hasRepository = widget.adminModuleRepository != null;
    if (item != null && item.isDashboard && hasRepository) {
      return DashboardScreen(
        key: key,
        menu: item,
        session: widget.session,
        read: (path) =>
            _authorized(() => _repository.getWithHeaders(_token, path)),
        loadFilter: (entry) => _repository.loadDashboardFilter(_token, entry,
            onUnauthorized: () => unawaited(_logout())),
        openBlueprint: _openBlueprint,
        openRow: _openRow,
        drawer: _drawer(),
        onProfile: _openProfile,
      );
    }
    if (item != null &&
        hasRepository &&
        (_parent != null ||
            item.dataTableBlueprintUrl != null ||
            item.dataApi != null)) {
      return _module(item,
          key: key, drawer: _drawer(), parentCode: _parent?.code);
    }
    final isHome = item == null || item.isDashboard || item.children.isNotEmpty;
    return _shell(
      item != null && item.children.isEmpty ? item.name : 'PetCited',
      _drawer(),
      isHome: isHome,
      body: _menuError != null
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_menuError!),
                if (hasRepository)
                  TextButton(
                      onPressed: _retryMenu, child: const Text('Try again')),
              ]),
            )
          : null,
    );
  }

  Scaffold _shell(String title, Widget drawer,
          {Widget? body, bool isHome = false}) =>
      Scaffold(
        drawer: drawer,
        appBar: AppBar(
          leading: Builder(
              builder: (context) => IconButton(
                    tooltip: 'Open navigation menu',
                    icon: const Icon(Icons.menu_rounded),
                    onPressed: () => Scaffold.of(context).openDrawer(),
                  )),
          title: Text(title),
          actions: [
            IconButton(
                tooltip: 'Profile',
                icon: const Icon(Icons.account_circle_outlined),
                onPressed: () => _openProfile(allowLogout: isHome)),
          ],
        ),
        body: body,
      );

  Widget _module(MenuItem item,
          {Key? key, Widget? drawer, String? parentCode}) =>
      RecordListScreen(
        key: key,
        item: item,
        drawer: drawer,
        load: () => _authorized(
            () => _repository.load(_token, item, parentCode: parentCode)),
        loadMore: (filters, configuration, page) =>
            _authorized(() => _repository.load(
                  _token,
                  item,
                  parentCode: parentCode,
                  filters: filters,
                  configuration: configuration,
                  page: page,
                )),
        loadPage: (filters, configuration) =>
            _authorized(() => _repository.load(
                  _token,
                  item,
                  parentCode: parentCode,
                  filters: filters,
                  configuration: configuration,
                )),
        loadSearchFields: () => _authorized(() => _repository.loadSearchFilters(
              _token,
              item,
              parentCode: parentCode,
              includeQuickSearch: true,
            )),
        loadCreateForm: (config) =>
            _authorized(() => _repository.loadCreateForm(_token, config)),
        createRecord: _save,
        loadRowForm: (config, record, action) =>
            _authorized(() => _repository.loadCreateForm(
                  _token,
                  config,
                  record: record,
                  rowAction: action,
                )),
        loadActionForm: (config, action) => _authorized(() =>
            _repository.loadCreateForm(_token, config, rowAction: action)),
        runRowAction: (config, record, action) => _authorized(
            () => _repository.runRowAction(_token, config, record, action)),
        runSelectionAction: (config, action, records) => _authorized(() =>
            _repository.runSelectionAction(_token, config, action, records)),
        loadRecordDetails: (config, record, action) => _authorized(() =>
            _repository.loadRecordDetails(_token, config, record,
                rowAction: action)),
        bearerToken: _token,
        cartCatalogFor: _configurableCatalog?.forModule,
        cart: _cart,
      );

  Future<void> _save(ModuleRecordForm form, Map<String, Object?> values) =>
      _authorized(() => _repository.createRecord(_token, form, values));

  Future<void> _openProfile({bool allowLogout = true}) => showDialog<void>(
        context: context,
        barrierColor: Colors.black26,
        builder: (_) => ProfileDialog(
          load: () async {
            if (widget.adminModuleRepository == null) {
              throw const AppException('Could not load the profile.');
            }
            final response = await _authorized(
                () => _repository.getWithHeaders(_token, '/users/api/me'));
            return response.body;
          },
          onLogout: allowLogout ? _logout : null,
        ),
      );

  Future<void> _openBlueprint(
      String title, String path, String dashboardTitle) async {
    final item = MenuItem(code: path, name: title, dataTableBlueprintUrl: path);
    if (path.split('?').first.toLowerCase().endsWith('datatable')) {
      await Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => _module(item)));
      return;
    }
    await _openForm(
      title: title,
      subtitle: dashboardTitle,
      configuration: AdminModuleConfiguration(
        item: item,
        blueprint: const {},
        actions: [
          {'action': 'create', 'blueprintApi': path}
        ],
      ),
      action: AdminRowAction({'action': 'create', 'blueprintApi': path}),
    );
  }

  Future<void> _openForm({
    required String title,
    required String subtitle,
    required AdminModuleConfiguration configuration,
    required AdminRowAction action,
    DashboardJson? row,
    String? dashboardRecordId,
  }) async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ModuleRecordScreen(
        title: title,
        sectionName: subtitle,
        load: () => _authorized(() => _repository.loadCreateForm(
              _token,
              configuration,
              record: row,
              rowAction: action,
              preferConfiguredSubmit: true,
              dashboardRecordId: dashboardRecordId,
            )),
        submit: _save,
      ),
    ));
  }

  Future<void> _openRow(
      DashboardWidget table, DashboardAction action, DashboardJson row) async {
    final id =
        dashboardText(row[table.recordIdField]) ?? dashboardText(row['id']);
    final item = _active;
    if (id == null || item == null) return;
    final config = AdminModuleConfiguration(
      item: item,
      blueprint: {
        'mappings': {'recordId': table.recordIdField ?? 'id'}
      },
      actions: const [],
    );
    if (action.blueprintApi case final path? when !action.isPrint) {
      // Form blueprint routes are often static. Only its record endpoint
      // requires the id suffix when no placeholder is supplied.
      final blueprintPath = dashboardRecordPath(path, id, appendId: false);
      await _openForm(
          title: action.title,
          subtitle: id,
          dashboardRecordId: id,
          configuration: config,
          action: AdminRowAction({
            ...action.json,
            'action': action.name,
            'blueprintApi': blueprintPath
          }),
          row: {
            ...row,
            'id': row['id'] ?? id,
            if (table.recordIdField case final field?)
              if (row[field] == null) field: id,
          });
      return;
    }
    final endpoint = action.isPrint
        ? billDetailsPath(
            table.rowActions
                .where((action) =>
                    action.name.toLowerCase() == 'view' &&
                    action.dataApi != null)
                .firstOrNull
                ?.dataApi,
            action.dataApi,
          )
        : action.dataApi;
    if (endpoint == null) {
      throw const AppException('This table has no bill details endpoint.');
    }
    // The template: loadRecordDetails fills in the id from the row itself
    // (a resolved URL would get the id appended twice).
    final detailAction = AdminRowAction({'action': 'view', 'dataApi': endpoint});
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => WalkInBillScreen(
        title: action.title,
        load: () => _authorized(() => _repository.loadRecordDetails(
              _token,
              config,
              {
                ...row,
                'id': row['id'] ?? id,
                if (table.recordIdField case final field?)
                  if (row[field] == null) field: id,
              },
              rowAction: detailAction,
            )),
        allowPrinting: true,
        startPrinting: action.isPrint,
      ),
    ));
  }

  Future<void> _logout() async {
    if (!mounted || _loggingOut) return;
    _loggingOut = true;
    try {
      await widget.onLogout?.call();
    } finally {
      if (mounted) {
        final navigator = Navigator.of(context);
        final login = widget.loginScreenBuilder;
        if (login != null) {
          navigator.pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => login()), (_) => false);
        } else {
          navigator.pushNamedAndRemoveUntil('/', (_) => false);
        }
      }
    }
  }
}
