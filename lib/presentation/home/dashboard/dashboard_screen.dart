import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_exception.dart';
import '../../../domain/entities/models.dart';
import '../../../domain/repositories/admin_module_repository.dart';
import '../../shared/widgets/blueprint_dropdown.dart';
import 'dashboard_blueprint.dart';
import 'dashboard_cards.dart';
import 'dashboard_data.dart';

final dashboardRouteObserver = RouteObserver<ModalRoute<dynamic>>();

typedef OpenDashboardBlueprint = Future<void> Function(
    String title, String path, String dashboardTitle);
typedef OpenDashboardRow = Future<void> Function(
    DashboardWidget table, DashboardAction action, DashboardJson row);

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.menu,
    required this.session,
    required this.read,
    required this.loadFilter,
    required this.openBlueprint,
    required this.openRow,
    required this.drawer,
    required this.onLogout,
    this.onProfile,
  });

  final MenuItem menu;
  final AppSession session;
  final DashboardRead read;
  final Future<SearchFilterField> Function(DashboardJson) loadFilter;
  final OpenDashboardBlueprint openBlueprint;
  final OpenDashboardRow openRow;
  final Widget drawer;
  final VoidCallback onLogout;
  final VoidCallback? onProfile;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver, RouteAware {
  late Future<DashboardSetup> _setup;
  late DashboardLoader _loader;
  final _filters = <String, String>{};
  final _filterLoads = <Future<SearchFilterField>>[];
  final _filterFields = <String, SearchFilterField>{};
  Timer? _clock;
  Timer? _auto;
  ModalRoute<dynamic>? _route;
  bool _routeVisible = true;
  bool _drillDown = false;
  bool _foreground = true;
  int _version = 0;
  DateTime? _updatedAt;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    _foreground = binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    _setup = _load();
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_canAutoRefresh && mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route == _route) return;
    dashboardRouteObserver.unsubscribe(this);
    _route = route;
    if (route != null) dashboardRouteObserver.subscribe(this, route);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    dashboardRouteObserver.unsubscribe(this);
    _clock?.cancel();
    _auto?.cancel();
    super.dispose();
  }

  @override
  void didPushNext() => _routeVisible = false;

  @override
  void didPopNext() => _routeVisible = true;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _foreground = state == AppLifecycleState.resumed;

  bool get _canAutoRefresh =>
      _foreground &&
      _routeVisible &&
      !_drillDown &&
      (_route?.isCurrent ?? true);

  Future<DashboardSetup> _load() async {
    final data = await loadDashboard(widget.menu, widget.session, widget.read);
    if (!mounted) return data;
    _loader = DashboardLoader(widget.read);
    _filters.clear();
    _filterFields.clear();
    _filterLoads.clear();
    for (final entry in data.blueprint.filters) {
      final rules = entry['rules'];
      final rule = rules is List ? rules.firstOrNull : rules;
      final defaultValue = dashboardText(dashboardMap(rule)['default']);
      if (defaultValue != null) {
        _filters[entry['field'] as String] = defaultValue;
      }
      _filterLoads.add(Future.sync(() => widget.loadFilter({
            ...entry,
            'fieldType': entry['fieldType'] ?? 'dropDown',
            if (entry['api'] is String)
              'api': fillDashboardText(entry['api'] as String, data.variables),
          })).then((field) {
        if (mounted) _filterFields[field.field] = field;
        return field;
      }));
      // FutureBuilder handles the error after the blueprint appears.
      _filterLoads.last.ignore();
    }
    _updatedAt = DateTime.now();
    _auto?.cancel();
    final seconds = data.blueprint.refreshSeconds;
    if (seconds > 0) {
      _auto = Timer.periodic(Duration(seconds: math.max(seconds, 15)), (_) {
        if (_canAutoRefresh) unawaited(_refresh());
      });
    }
    return data;
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() {
      _loader = DashboardLoader(widget.read);
      _version++;
      _updatedAt = DateTime.now();
    });
  }

  Future<void> _open(Future<void> Function() open) async {
    if (_drillDown) return;
    _drillDown = true;
    try {
      await open();
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_errorText(error))));
      }
    } finally {
      _drillDown = false;
      await _refresh();
    }
  }

  String _errorText(Object? error) =>
      error is AppException ? error.message : 'Could not load dashboard data.';

  @override
  Widget build(BuildContext context) => FutureBuilder<DashboardSetup>(
        future: _setup,
        builder: (context, snapshot) {
          final data = snapshot.data;
          return Scaffold(
            backgroundColor: AppColors.primarySoft,
            drawer: widget.drawer,
            appBar: AppBar(
              leading: Builder(
                  builder: (context) => IconButton(
                        tooltip: 'Open navigation menu',
                        icon: const Icon(Icons.menu_rounded),
                        onPressed: () => Scaffold.of(context).openDrawer(),
                      )),
              title: Text(data?.blueprint.title ?? widget.menu.name),
              actions: [
                if (widget.onProfile != null)
                  IconButton(
                      tooltip: 'Profile',
                      icon: const Icon(Icons.account_circle_outlined),
                      onPressed: widget.onProfile),
                IconButton(
                    tooltip: 'Sign out',
                    icon: const Icon(Icons.logout),
                    onPressed: widget.onLogout),
              ],
            ),
            body: LayoutBuilder(builder: (context, constraints) {
              final phone = constraints.maxWidth < 600;
              if (snapshot.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: MaterialBanner(
                    content: Text(_errorText(snapshot.error)),
                    leading: const Icon(Icons.error_outline),
                    actions: [
                      TextButton(
                        child: const Text('Try again'),
                        onPressed: () => setState(() => _setup = _load()),
                      )
                    ],
                  ),
                );
              }
              if (data == null) return _skeleton(phone);
              return RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  children: [
                    if (data.blueprint.subtitle case final subtitle?)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(subtitle)),
                    _toolbar(),
                    const SizedBox(height: 16),
                    for (final (index, section)
                        in data.blueprint.sections.indexed)
                      _section(data, section, phone, constraints.maxWidth - 32,
                          index),
                  ],
                ),
              );
            }),
          );
        },
      );

  Widget _skeleton(bool phone) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (var row = 0; row < (phone ? 4 : 2); row++)
            Row(children: [
              for (var col = 0; col < (phone ? 2 : 4); col++)
                const Expanded(
                    child: Padding(
                        padding: EdgeInsets.all(4),
                        child: _PlaceholderCard(height: 88))),
            ]),
          for (var index = 0; index < 2; index++)
            const Padding(
                padding: EdgeInsets.all(4),
                child: _PlaceholderCard(height: 190)),
        ],
      );

  Widget _toolbar() => Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final future in _filterLoads)
            FutureBuilder<SearchFilterField>(
              future: future,
              builder: (context, snapshot) {
                if (snapshot.hasError) return Text(_errorText(snapshot.error));
                final field = snapshot.data;
                if (field == null) {
                  return const SizedBox(
                      width: 180, child: LinearProgressIndicator());
                }
                if (!field.isVisible(_filters)) return const SizedBox.shrink();
                return SizedBox(width: 230, child: _dropdown(field));
              },
            ),
          if (_updatedAt case final updated?)
            Text('Updated ${dashboardRelativeTime(updated)}',
                style: Theme.of(context).textTheme.bodySmall),
          IconButton(
              tooltip: 'Refresh dashboard',
              onPressed: _refresh,
              icon: const Icon(Icons.refresh)),
        ],
      );

  Widget _dropdown(SearchFilterField field) {
    final all = field.placeholder?.trim().isNotEmpty == true
        ? field.placeholder!
        : 'All ${field.label.toLowerCase()}';
    final decoration = InputDecoration(
      labelText: field.label,
      prefixIcon: Icon(field.field.toLowerCase().contains('location')
          ? Icons.location_on_outlined
          : Icons.filter_list),
    );
    void changed(String? value) {
      setState(() {
        if (value == null || value.isEmpty) {
          _filters.remove(field.field);
        } else {
          _filters[field.field] = value;
        }
        clearDependentFilterValues(_filters, field.field, _filterFields.values);
      });
    }

    if (field.loadOptions != null) {
      return BlueprintDropdown(
        key: ValueKey(field.optionsKey(_filters)),
        field: field,
        values: _filters,
        decoration: decoration,
        emptyLabel: all,
        onChanged: changed,
      );
    }
    final choices = field.options ?? const <String, String>{};
    final current = _filters[field.field];
    return DropdownButtonFormField<String>(
      key: ValueKey((field.field, current)),
      isExpanded: true,
      initialValue: current ?? '',
      decoration: decoration,
      items: [
        DropdownMenuItem(value: '', child: Text(all)),
        if (current != null && !choices.containsKey(current))
          DropdownMenuItem(
              value: current,
              child: Text(current, overflow: TextOverflow.ellipsis)),
        for (final option in choices.entries)
          DropdownMenuItem(
              value: option.key,
              child: Text(option.value, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: changed,
    );
  }

  Widget _section(DashboardSetup data, DashboardSection section, bool phone,
      double width, int index) {
    final cards =
        section.widgets.where((spec) => !phone || spec.mobileDisplay).toList();
    if (cards.isEmpty) return const SizedBox.shrink();
    const gap = 12.0;
    final title = data.blueprint.title ?? widget.menu.name;
    Future<void> open(String name, String path) =>
        _open(() => widget.openBlueprint(name, path, title));
    return Padding(
      key: ValueKey(index),
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (section.title case final title?)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(title.toUpperCase(),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w800,
                      letterSpacing: .8,
                    )),
          ),
        Wrap(spacing: gap, runSpacing: gap, children: [
          for (final (index, spec) in cards.indexed)
            SizedBox(
              key: ValueKey((spec.id, index)),
              width: _cardWidth(spec, phone, width, gap),
              child: _DashboardTile(
                spec: spec,
                setup: data,
                phone: phone,
                loader: _loader,
                version: _version,
                filters: _filters,
                openBlueprint: open,
                openRow: (action, row) =>
                    _open(() => widget.openRow(spec, action, row)),
              ),
            ),
        ]),
      ]),
    );
  }

  double _cardWidth(
      DashboardWidget spec, bool phone, double width, double gap) {
    final span = phone
        ? (spec.type == 'kpi' ? 6 : 12)
        : (spec.colSpan <= 4 ? 6 : spec.colSpan);
    return math.max(0, (width + gap) * span / 12 - gap);
  }
}

class _PlaceholderCard extends StatelessWidget {
  const _PlaceholderCard({required this.height});
  final double height;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(
          color: AppColors.primaryTint,
          borderRadius: BorderRadius.circular(12),
        ),
      );
}

class _DashboardTile extends StatefulWidget {
  const _DashboardTile({
    required this.spec,
    required this.setup,
    required this.phone,
    required this.loader,
    required this.version,
    required this.filters,
    required this.openBlueprint,
    required this.openRow,
  });
  final DashboardWidget spec;
  final DashboardSetup setup;
  final bool phone;
  final DashboardLoader loader;
  final int version;
  final Map<String, String> filters;
  final Future<void> Function(String, String) openBlueprint;
  final Future<void> Function(DashboardAction, DashboardJson) openRow;

  @override
  State<_DashboardTile> createState() => _DashboardTileState();
}

class _DashboardTileState extends State<_DashboardTile> {
  Object? _data;
  Object? _error;
  bool _hasData = false;
  DashboardLoader? _lastLoader;
  String? _key;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(_DashboardTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reload();
  }

  void _reload() {
    final spec = widget.spec;
    if (spec.type == 'quickactions') return;
    final sources = spec.series.isEmpty
        ? [spec.source]
        : spec.series.map((s) => s.source).toList();
    final paths = [
      for (final source in sources)
        source.path(
            widget.setup.blueprint, widget.setup.variables, widget.filters,
            inheritedFilters: spec.source.filters),
    ];
    final key = '${widget.version}|${paths.join('|')}';
    if (key == _key && identical(_lastLoader, widget.loader)) return;
    _key = key;
    _lastLoader = widget.loader;
    _error = null;
    unawaited(_read(spec, sources, paths));
  }

  Future<void> _read(DashboardWidget spec, List<DashboardSource> sources,
      List<String?> paths) async {
    final loader = widget.loader;
    final request = _key;
    try {
      if (paths.any((path) => path == null)) {
        // Yield so a missing source discovered in initState/didUpdateWidget
        // follows the same lifecycle as a network error.
        await Future<void>.value();
        throw const AppException('This widget has no data source.');
      }
      final results = await Future.wait(paths.map((path) => loader.get(path!)));
      if (!mounted || _key != request || !identical(loader, _lastLoader)) {
        return;
      }
      setState(() {
        _data = _decode(spec, sources, results);
        _hasData = true;
      });
    } on Exception catch (error) {
      if (mounted && _key == request && identical(loader, _lastLoader)) {
        setState(() => _error = error);
      }
    }
  }

  Object? _decode(DashboardWidget spec, List<DashboardSource> sources,
      List<AdminApiResponse> results) {
    final response = results.first;
    if (spec.type == 'kpi') {
      if (spec.source.fromHeader) {
        return dashboardCount(response, spec.source.countHeader);
      }
      final value = dashboardValueAt(response.body, spec.text('valuePath'));
      return spec.text('format') == 'relativeTime' ? value : dashNumber(value);
    }
    if (spec.type == 'datatable') {
      return dashboardRows(response.body).whereType<DashboardJson>().toList();
    }
    if (spec.series.isNotEmpty) {
      return <DashboardPoint>[
        for (final (index, series) in spec.series.indexed)
          (
            label: series.label,
            value: (sources[index].fromHeader
                    ? dashboardCount(results[index], sources[index].countHeader)
                    : dashNumber(dashboardValueAt(results[index].body,
                            series.valueField ?? spec.text('valueField'))) ??
                        0)
                .toDouble()
          ),
      ];
    }
    final items = dashboardValueAt(response.body, spec.text('itemsPath'));
    return <DashboardPoint>[
      for (final item in dashboardObjects(items))
        (
          label: dashboardChartLabel(
              spec,
              dashboardText(dashboardValueAt(item, spec.text('labelField'))) ??
                  dashboardValueAt(item, spec.text('fallbackLabelField'))),
          value:
              (dashNumber(dashboardValueAt(item, spec.text('valueField'))) ?? 0)
                  .toDouble()
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    final tip = spec.text('toolTip') ??
        widget.setup.blueprint.sources[spec.source.reference]?.tooltip;
    final filled =
        tip == null ? null : fillDashboardText(tip, widget.setup.variables);
    final viewAll = spec.viewAll;
    final open = viewAll == null
        ? null
        : () => widget.openBlueprint(spec.title, viewAll);
    final error = _error;
    final message = error is AppException
        ? error.message
        : 'Could not load dashboard data.';
    if (spec.type == 'kpi' && (_hasData || error != null)) {
      return DashboardKpi(
          spec: spec,
          tip: filled,
          value: _data,
          onOpen: open,
          error: _hasData ? null : message);
    }
    final child = switch (spec.type) {
      'quickactions' => Wrap(spacing: 8, runSpacing: 8, children: [
          for (final action in spec.actions)
            if (action.blueprintApi case final path?)
              OutlinedButton.icon(
                onPressed: () => widget.openBlueprint(action.title, path),
                icon: Icon(dashboardIcon(action.icon)),
                label: Text(action.title),
              ),
        ]),
      _ when !_hasData && error != null => Text(message),
      _ when !_hasData =>
        _PlaceholderCard(height: spec.type == 'kpi' ? 37 : 128),
      'chart' =>
        DashboardChart(spec: spec, points: _data as List<DashboardPoint>),
      'datatable' => _DashboardTable(
          spec: spec,
          phone: widget.phone,
          rows: _data as List<DashboardJson>,
          onAction: widget.openRow),
      _ => const SizedBox.shrink(),
    };
    return DashboardCard(spec: spec, tip: filled, onOpen: open, child: child);
  }
}

class _DashboardTable extends StatelessWidget {
  const _DashboardTable(
      {required this.spec,
      required this.phone,
      required this.rows,
      required this.onAction});
  final DashboardWidget spec;
  final bool phone;
  final List<DashboardJson> rows;
  final Future<void> Function(DashboardAction, DashboardJson) onAction;

  bool _numeric(DashboardColumn column) =>
      const {'currency', 'number'}.contains(column.format) ||
      RegExp(r'qty|quantity|onhand|reserved|available|rejected',
              caseSensitive: false)
          .hasMatch(column.field);

  Widget _cell(DashboardJson row, DashboardColumn column) {
    final value = row[column.field] ?? dashboardValueAt(row, column.field);
    final display = dashboardFormat(value, column.format);
    final status = RegExp(r'status|payment', caseSensitive: false)
        .hasMatch('${column.field} ${column.label}');
    if (status && column.format == null && value != null) {
      final normalized = display.replaceAll('_', ' ').toLowerCase();
      final color = switch (normalized) {
        final s
            when RegExp(r'pending|await|draft|partial|unpaid').hasMatch(s) =>
          Colors.orange.shade900,
        final s when RegExp(r'cancel|fail|reject|refund|expired').hasMatch(s) =>
          Colors.red.shade800,
        final s
            when RegExp(r'paid|success|complete|received|delivered|confirmed')
                .hasMatch(s) =>
          Colors.teal.shade800,
        final s
            when RegExp(r'dispatch|transit|packed|shipped|open').hasMatch(s) =>
          Colors.indigo,
        _ => Colors.grey.shade800,
      };
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
            color: color.withValues(alpha: .10),
            borderRadius: BorderRadius.circular(12)),
        child: Text(
            normalized.isEmpty
                ? display
                : '${normalized[0].toUpperCase()}${normalized.substring(1)}',
            style: TextStyle(color: color, fontSize: 12)),
      );
    }
    final monospace = RegExp(r'no$|code|upc|sku', caseSensitive: false)
        .hasMatch(column.field);
    final date =
        column.format == 'relativeTime' ? DateTime.tryParse('$value') : null;
    final text = Text(display,
        textAlign: _numeric(column) ? TextAlign.end : null,
        style: monospace ? const TextStyle(fontFamily: 'monospace') : null);
    return date == null
        ? text
        : Tooltip(
            message: date
                .toUtc()
                .add(istOffset)
                .toString()
                .replaceFirst('Z', ' IST'),
            child: text);
  }

  Widget _actions(DashboardJson row) {
    final id =
        dashboardText(row[spec.recordIdField]) ?? dashboardText(row['id']);
    return Wrap(children: [
      if (id != null)
        for (final action
            in spec.rowActions.where((action) => action.visible(row)))
          if (action.dataApi != null || action.blueprintApi != null)
            IconButton(
              tooltip: action.title,
              onPressed: () => onAction(action, row),
              icon: Icon(dashboardIcon(
                  action.icon ?? (action.isPrint ? 'fa-print' : 'fa-eye'))),
            ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return Text(spec.text('emptyMessage') ?? 'Nothing here');
    final columns =
        spec.columns.where((column) => !phone || column.mobileDisplay).toList();
    if (phone) {
      return Column(children: [
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(children: [
                  for (final column in columns)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [
                        Expanded(
                            child: Text(column.label,
                                style: Theme.of(context).textTheme.bodySmall)),
                        const SizedBox(width: 8),
                        Flexible(child: _cell(row, column)),
                      ]),
                    ),
                  if (spec.rowActions.isNotEmpty)
                    Align(
                        alignment: Alignment.centerRight, child: _actions(row)),
                ]),
              ),
            ),
          ),
      ]);
    }
    final hasActions = spec.rowActions.isNotEmpty;
    if (columns.isEmpty && !hasActions) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 20,
        columns: [
          for (final column in columns)
            DataColumn(label: Text(column.label), numeric: _numeric(column)),
          if (hasActions) const DataColumn(label: Text('Actions')),
        ],
        rows: [
          for (final row in rows)
            DataRow(cells: [
              for (final column in columns) DataCell(_cell(row, column)),
              if (hasActions) DataCell(_actions(row)),
            ]),
        ],
      ),
    );
  }
}
