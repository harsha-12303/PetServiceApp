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
const _dashboardGap = 16.0;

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
            backgroundColor: DashboardTones.page,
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
                    _hero(data),
                    if (_filterLoads.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _toolbar(),
                    ],
                    const SizedBox(height: 16),
                    ..._sections(data, phone, constraints.maxWidth - 32),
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

  /// One quiet line: subtitle on the left, freshness + refresh on the right.
  Widget _hero(DashboardSetup data) {
    final text = Theme.of(context).textTheme;
    // The app bar already shows the title, so only the subtitle is repeated.
    final headline = data.blueprint.subtitle;
    return Row(children: [
      Expanded(
        child: headline == null
            ? const SizedBox.shrink()
            : Text(headline,
                style: text.bodyLarge?.copyWith(
                    color: AppColors.text, fontWeight: FontWeight.w500)),
      ),
      if (_updatedAt case final updated?)
        Text('Updated ${dashboardRelativeTime(updated)}',
            style: text.bodySmall
                ?.copyWith(color: AppColors.textMuted.withValues(alpha: .75))),
      const SizedBox(width: 4),
      IconButton(
          tooltip: 'Refresh dashboard',
          onPressed: _refresh,
          color: AppColors.primary,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.refresh_rounded, size: 20)),
    ]);
  }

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

  double _actionsPanelWidth(double width) => math.min(420.0, width / 3);

  Iterable<Widget> _sections(
      DashboardSetup data, bool phone, double width) sync* {
    final sections = data.blueprint.sections;
    for (var index = 0; index < sections.length; index++) {
      final section = sections[index];
      final last = section.widgets.lastOrNull;
      final next = index + 1 < sections.length ? sections[index + 1] : null;
      final actions = next?.widgets ?? const <DashboardWidget>[];
      final tableWidth = width -
          _actionsPanelWidth(width) -
          _dashboardGap -
          DashboardPanel.contentPadding.horizontal;
      final pairActions = !phone &&
          width >= 960 &&
          last != null &&
          last.type == 'datatable' &&
          tableWidth >= _DashboardTable.minimumWidth(last) &&
          actions.isNotEmpty &&
          actions.every((spec) => spec.type == 'quickactions');
      yield _section(data, section, phone, width, index,
          sideActions: pairActions ? actions : const []);
      if (pairActions) index++;
    }
  }

  Widget _section(DashboardSetup data, DashboardSection section, bool phone,
      double width, int index,
      {required List<DashboardWidget> sideActions}) {
    final cards =
        section.widgets.where((spec) => !phone || spec.mobileDisplay).toList();
    if (cards.isEmpty) return const SizedBox.shrink();
    const gap = _dashboardGap;
    final title = data.blueprint.title ?? widget.menu.name;
    Future<void> open(String name, String path) =>
        _open(() => widget.openBlueprint(name, path, title));
    Widget tile(DashboardWidget spec,
            {Color? accent, bool stackActions = false}) =>
        _DashboardTile(
          key: ObjectKey(spec),
          spec: spec,
          setup: data,
          phone: phone,
          loader: _loader,
          version: _version,
          filters: _filters,
          accent: accent,
          stackActions: stackActions,
          openBlueprint: open,
          openRow: (action, row) =>
              _open(() => widget.openRow(spec, action, row)),
        );

    // KPIs of a section share one panel titled with the section name; every
    // other widget is its own panel titled with the widget name.
    final kpis = cards.where((spec) => spec.type == 'kpi').toList();
    final others = cards.where((spec) => spec.type != 'kpi').toList();
    final pairedTable = sideActions.isEmpty ? null : others.removeLast();
    const tileGap = 14.0;
    final inner =
        math.max(0.0, width - DashboardPanel.contentPadding.horizontal);
    return Padding(
      key: ValueKey(index),
      padding: const EdgeInsets.only(bottom: gap),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (kpis.isNotEmpty)
          DashboardPanel(
            title: section.title,
            child: Column(
                children: _fitRows(
              inner,
              tileGap,
              [for (final spec in kpis) _kpiWidth(spec, phone, inner, tileGap)],
              (index) => tile(kpis[index], accent: dashboardAccent(index)),
            ).toList()),
          ),
        if (others.isNotEmpty || pairedTable != null) ...[
          if (kpis.isNotEmpty)
            const SizedBox(height: gap)
          else if (section.title case final title?)
            Padding(
              padding: const EdgeInsets.only(bottom: 10, left: 2),
              child: Text(title.toUpperCase(),
                  style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: .8,
                      color: DashboardTones.muted)),
            ),
          ..._fitRows(
              width,
              gap,
              [for (final spec in others) _cardWidth(spec, phone, width, gap)],
              (index) => tile(others[index])),
          if (pairedTable != null) ...[
            if (others.isNotEmpty) const SizedBox(height: gap),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: tile(pairedTable)),
              const SizedBox(width: gap),
              SizedBox(
                width: _actionsPanelWidth(width),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: gap,
                  children: [
                    for (final action in sideActions)
                      tile(action, stackActions: true),
                  ],
                ),
              ),
            ]),
          ],
        ],
      ]),
    );
  }

  /// Keep blueprint spans as preferred widths and share any spare row space.
  Iterable<Widget> _fitRows(double width, double gap, List<double> preferred,
      Widget Function(int) tile) sync* {
    var start = 0;
    while (start < preferred.length) {
      var end = start + 1;
      var used = preferred[start];
      while (end < preferred.length &&
          used + gap + preferred[end] <= width + 0.01) {
        used += gap + preferred[end];
        end++;
      }
      if (start > 0) yield SizedBox(height: gap);
      yield Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var index = start; index < end; index++) ...[
          if (index > start) SizedBox(width: gap),
          if (index == end - 1)
            Expanded(child: tile(index))
          else
            SizedBox(
              width: preferred[index] +
                  math.max(0.0, width - used) / (end - start),
              child: tile(index),
            ),
        ],
      ]);
      start = end;
    }
  }

  /// Stat tiles: two per row on phones, otherwise the blueprint's colSpan
  /// (3 -> four per row, 4 -> three per row) when there is room for it.
  double _kpiWidth(DashboardWidget spec, bool phone, double width, double gap) {
    final span = phone || width < 700
        ? 6
        : spec.colSpan <= 4
            ? spec.colSpan
            : 6;
    return math.max(0, (width + gap) * span / 12 - gap);
  }

  double _cardWidth(
      DashboardWidget spec, bool phone, double width, double gap) {
    final span = phone ? 12 : (spec.colSpan <= 4 ? 6 : spec.colSpan);
    final cardWidth = math.max(0.0, (width + gap) * span / 12 - gap);
    return spec.type == 'datatable' &&
            cardWidth - DashboardPanel.contentPadding.horizontal <
                _DashboardTable.minimumWidth(spec)
        ? width
        : cardWidth;
  }
}

class _PlaceholderCard extends StatelessWidget {
  const _PlaceholderCard({required this.height});
  final double height;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(
          color: DashboardTones.divider,
          borderRadius: BorderRadius.circular(6),
        ),
      );
}

class _DashboardTile extends StatefulWidget {
  const _DashboardTile({
    super.key,
    required this.spec,
    required this.setup,
    required this.phone,
    required this.loader,
    required this.version,
    required this.filters,
    required this.stackActions,
    required this.openBlueprint,
    required this.openRow,
    this.accent,
  });
  final DashboardWidget spec;
  final bool stackActions;
  final Color? accent;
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
          accent: widget.accent,
          error: _hasData ? null : message);
    }
    Widget card(Widget child) => DashboardCard(
          spec: spec,
          tip: filled,
          onOpen: open,
          accent: widget.accent,
          child: child,
        );
    if (spec.type == 'datatable' && _hasData) {
      final rows = _data as List<DashboardJson>;
      final columns = widget.phone
          ? spec.columns.where((column) => column.mobileDisplay).toList()
          : spec.columns;
      return LayoutBuilder(builder: (context, constraints) {
        final useTable = !widget.phone &&
            rows.isNotEmpty &&
            constraints.maxWidth - DashboardPanel.contentPadding.horizontal >=
                _DashboardTable.minimumWidth(spec);
        return card(_DashboardTable(
          spec: spec,
          columns: columns,
          stacked: !useTable,
          rows: rows,
          onAction: widget.openRow,
        ));
      });
    }
    return card(switch (spec.type) {
      'quickactions' => _quickActions(),
      _ when !_hasData && error != null => DashboardEmpty(message),
      _ when !_hasData =>
        _PlaceholderCard(height: spec.type == 'kpi' ? 30 : 128),
      'chart' =>
        DashboardChart(spec: spec, points: _data as List<DashboardPoint>),
      _ => const SizedBox.shrink(),
    });
  }

  Widget _quickActions() {
    final children = [
      for (final (index, action) in widget.spec.actions
          .where((action) => action.blueprintApi != null)
          .indexed)
        _QuickAction(
          title: action.title,
          icon: dashboardIcon(action.icon),
          color: dashboardAccent(index),
          onTap: () => widget.openBlueprint(action.title, action.blueprintApi!),
        ),
    ];
    return widget.stackActions
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: children)
        : Wrap(spacing: 12, runSpacing: 12, children: children);
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction(
      {required this.title,
      required this.icon,
      required this.color,
      required this.onTap});
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: DashboardTones.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              DashboardIconBadge(icon: icon, color: color, size: 34),
              const SizedBox(width: 12),
              Flexible(
                child: Text(title,
                    style: const TextStyle(
                        color: DashboardTones.heading,
                        fontWeight: FontWeight.w500,
                        fontSize: 14)),
              ),
            ]),
          ),
        ),
      );
}

class _DashboardTable extends StatelessWidget {
  const _DashboardTable(
      {required this.spec,
      required this.columns,
      required this.stacked,
      required this.rows,
      required this.onAction});
  final DashboardWidget spec;
  final List<DashboardColumn> columns;
  final bool stacked;
  final List<DashboardJson> rows;
  final Future<void> Function(DashboardAction, DashboardJson) onAction;

  static const _body = Color(0xFF374151);
  static const _actionSize = 40.0;
  static const _actionGap = 4.0;

  static double _actionsWidth(DashboardWidget spec) =>
      switch (spec.rowActions.length) {
        0 => 0,
        1 => 64,
        _ => _actionSize * 2 + _actionGap,
      };

  static double minimumWidth(DashboardWidget spec) =>
      spec.columns.length * _FittedDashboardColumnWidth.minimumLimit +
      _actionsWidth(spec);

  bool _numeric(DashboardColumn column) =>
      const {'currency', 'number'}.contains(column.format) ||
      RegExp(r'qty|quantity|onhand|reserved|available|rejected',
              caseSensitive: false)
          .hasMatch(column.field);

  bool _code(DashboardColumn column) =>
      RegExp(r'no$|code|upc|sku', caseSensitive: false).hasMatch(column.field);

  bool _status(DashboardColumn column) =>
      column.format == null &&
      RegExp(r'status|payment', caseSensitive: false)
          .hasMatch('${column.field} ${column.label}');

  bool _descriptive(DashboardColumn column) =>
      !_numeric(column) &&
      !_status(column) &&
      !_code(column) &&
      column.format == null;

  Widget _tableCell(DashboardColumn column, EdgeInsets padding, Widget child) =>
      ConstrainedBox(
        constraints: BoxConstraints(maxWidth: _descriptive(column) ? 440 : 220),
        child: Padding(padding: padding, child: child),
      );

  Widget _cell(DashboardJson row, DashboardColumn column,
      {bool primary = false}) {
    final value = row[column.field] ?? dashboardValueAt(row, column.field);
    final display = dashboardFormat(value, column.format);
    if (_status(column) && value != null) {
      final normalized = display.replaceAll('_', ' ').toLowerCase();
      final color = switch (normalized) {
        final s
            when RegExp(r'pending|await|draft|partial|unpaid').hasMatch(s) =>
          DashboardTones.amber,
        final s when RegExp(r'cancel|fail|reject|refund|expired').hasMatch(s) =>
          DashboardTones.rose,
        final s
            when RegExp(r'paid|success|complete|received|delivered|confirmed')
                .hasMatch(s) =>
          DashboardTones.emerald,
        final s
            when RegExp(r'dispatch|transit|packed|shipped|open').hasMatch(s) =>
          AppColors.primary,
        _ => DashboardTones.muted,
      };
      final label = normalized.isEmpty
          ? display
          : '${normalized[0].toUpperCase()}${normalized.substring(1)}';
      return Align(
        alignment: Alignment.centerLeft,
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
                color: color.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(20)),
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: color, fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        ),
      );
    }
    final numeric = _numeric(column);
    final date =
        column.format == 'relativeTime' ? DateTime.tryParse('$value') : null;
    final strong = numeric || primary || _code(column);
    final text = Text(display,
        maxLines: _code(column) ? 1 : 2,
        overflow: TextOverflow.ellipsis,
        textAlign: numeric ? TextAlign.end : null,
        style: TextStyle(
          fontSize: 14,
          color: strong ? DashboardTones.heading : _body,
          fontWeight: strong ? FontWeight.w500 : FontWeight.w400,
        ));
    final tip = date == null
        ? (display.length > 40 || _code(column) ? display : null)
        : date.toUtc().add(istOffset).toString().replaceFirst('Z', ' IST');
    return tip == null ? text : Tooltip(message: tip, child: text);
  }

  Widget _actions(DashboardJson row) {
    final id =
        dashboardText(row[spec.recordIdField]) ?? dashboardText(row['id']);
    return Wrap(spacing: _actionGap, children: [
      if (id != null)
        for (final action
            in spec.rowActions.where((action) => action.visible(row)))
          if (action.dataApi != null || action.blueprintApi != null)
            SizedBox.square(
              dimension: _actionSize,
              child: IconButton(
                tooltip: action.title,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: AppColors.primary,
                onPressed: () => onAction(action, row),
                icon: Icon(dashboardIcon(
                    action.icon ?? (action.isPrint ? 'fa-print' : 'fa-eye'))),
              ),
            ),
    ]);
  }

  Widget _stackedRows(List<DashboardColumn> columns) => Column(children: [
        for (final (index, row) in rows.indexed)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              border: index == 0
                  ? null
                  : const Border(
                      top: BorderSide(color: DashboardTones.divider)),
            ),
            child: Column(children: [
              for (final (col, column) in columns.indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(children: [
                    Expanded(
                        child: Text(column.label.toUpperCase(),
                            style: const TextStyle(
                                fontSize: 11.5,
                                letterSpacing: .3,
                                fontWeight: FontWeight.w500,
                                color: DashboardTones.muted))),
                    const SizedBox(width: 8),
                    Flexible(
                        flex: 2,
                        child: Align(
                            alignment: Alignment.centerRight,
                            child: _cell(row, column, primary: col == 0))),
                  ]),
                ),
              if (spec.rowActions.isNotEmpty)
                Align(alignment: Alignment.centerRight, child: _actions(row)),
            ]),
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return DashboardEmpty(spec.text('emptyMessage') ?? 'Nothing here');
    }
    if (stacked) return _stackedRows(columns);
    final hasActions = spec.rowActions.isNotEmpty;
    if (columns.isEmpty && !hasActions) return const SizedBox.shrink();
    return _table(columns, hasActions);
  }

  Widget _table(List<DashboardColumn> columns, bool hasActions) {
    const headPadding = EdgeInsets.fromLTRB(0, 4, 12, 8);
    const cellPadding = EdgeInsets.fromLTRB(0, 8, 12, 8);
    const headerStyle = TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
        letterSpacing: .4,
        color: DashboardTones.muted);
    // The first free-text column (e.g. product name) reads as the row label.
    final primaryColumn = columns.indexWhere(_descriptive);

    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      defaultColumnWidth: const _FittedDashboardColumnWidth(),
      columnWidths: {
        for (final (index, column) in columns.indexed)
          if (_descriptive(column))
            index: const _FittedDashboardColumnWidth(flex: 1),
        if (hasActions) columns.length: FixedColumnWidth(_actionsWidth(spec)),
      },
      children: [
        TableRow(
          decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: DashboardTones.line))),
          children: [
            for (final column in columns)
              _tableCell(
                column,
                headPadding,
                Text(column.label.toUpperCase(),
                    textAlign: _numeric(column) ? TextAlign.end : null,
                    style: headerStyle),
              ),
            if (hasActions)
              const Padding(
                  padding: headPadding,
                  child: Text('ACTIONS',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: headerStyle)),
          ],
        ),
        for (final (index, row) in rows.indexed)
          TableRow(
            decoration: index == rows.length - 1
                ? null
                : const BoxDecoration(
                    border: Border(
                        bottom: BorderSide(color: DashboardTones.divider))),
            children: [
              for (final (col, column) in columns.indexed)
                _tableCell(column, cellPadding,
                    _cell(row, column, primary: col == primaryColumn)),
              if (hasActions)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: _actions(row)),
            ],
          ),
      ],
    );
  }
}

/// Keeps each column's preferred width while letting the table fit narrow cards.
class _FittedDashboardColumnWidth extends IntrinsicColumnWidth {
  const _FittedDashboardColumnWidth({super.flex});

  static const minimumLimit = 72.0;

  @override
  double minIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) =>
      math.min(minimumLimit, super.minIntrinsicWidth(cells, containerWidth));
}
