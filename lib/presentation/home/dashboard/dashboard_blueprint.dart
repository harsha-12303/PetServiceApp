import '../../../domain/repositories/admin_module_repository.dart';

typedef DashboardJson = Map<String, dynamic>;

DashboardJson dashboardMap(Object? value) =>
    value is Map<String, dynamic> ? value : const {};

Iterable<DashboardJson> dashboardObjects(Object? value) sync* {
  if (value is List) yield* value.whereType<DashboardJson>();
}

String? dashboardText(Object? value) {
  if (value is! String && value is! num) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

List<String> _strings(Object? value) => value is List
    ? value.whereType<String>().toList(growable: false)
    : const [];

class DashboardBlueprint {
  DashboardBlueprint.fromJson(DashboardJson json)
      : header = dashboardMap(json['dashboard']),
        variables = dashboardMap(json['variables']),
        sources = dashboardMap(json['dataSources']).map(
          (key, value) =>
              MapEntry(key, DashboardSource.fromJson(dashboardMap(value))),
        ),
        filters = dashboardObjects(json['filters'])
            .where((field) =>
                dashboardText(field['field']) != null &&
                field['display'] != false &&
                field['editable'] != false)
            .toList(),
        sections = dashboardObjects(json['sections'])
            .map(DashboardSection.fromJson)
            .toList();

  static DashboardBlueprint? parse(Object? body) {
    final root = dashboardMap(body);
    final json = root['dashboard'] is Map ? root : dashboardMap(root['data']);
    if (json['dashboard'] is! DashboardJson || json['sections'] is! List) {
      return null;
    }
    return DashboardBlueprint.fromJson(json);
  }

  final DashboardJson header;
  final DashboardJson variables;
  final Map<String, DashboardSource> sources;
  final List<DashboardJson> filters;
  final List<DashboardSection> sections;

  String? get code => dashboardText(header['code']);
  String? get title => dashboardText(header['title']);
  String? get subtitle => dashboardText(header['subTitle']);
  String? get audience => dashboardText(header['audience']);
  int get refreshSeconds =>
      dashNumber(header['refreshIntervalSeconds'])?.toInt() ?? 0;
}

class DashboardSection {
  DashboardSection.fromJson(DashboardJson json)
      : title = dashboardText(json['title']),
        widgets = dashboardObjects(json['widgets'])
            .map(DashboardWidget.fromJson)
            .where((widget) => const {
                  'kpi',
                  'chart',
                  'datatable',
                  'quickactions'
                }.contains(widget.type))
            .toList();

  final String? title;
  final List<DashboardWidget> widgets;
}

class DashboardSource {
  DashboardSource.fromJson(DashboardJson json)
      : api = dashboardText(json['dataApi']),
        reference = dashboardText(json['dataSource']),
        tooltip = dashboardText(json['toolTip']),
        filters = json['applyFilters'] is List
            ? _strings(json['applyFilters'])
            : null,
        fromHeader = json['valueSource'] == 'header',
        countHeader = dashboardText(json['countHeader']) ?? 'x-total-count';

  final String? api;
  final String? reference;
  final String? tooltip;
  final List<String>? filters;
  final bool fromHeader;
  final String countHeader;

  String? path(DashboardBlueprint blueprint, Map<String, String> vars,
      Map<String, String> values,
      {List<String>? inheritedFilters}) {
    final source = api != null ? this : blueprint.sources[reference];
    final url = source?.api;
    if (url == null) return null;
    return buildApiPath(
        url,
        vars,
        source!.filters ??
            (identical(source, this) ? inheritedFilters : null) ??
            const [],
        values);
  }
}

class DashboardWidget {
  DashboardWidget.fromJson(this.json)
      : source = DashboardSource.fromJson(json),
        type = dashboardText(json['widgetType'])?.toLowerCase() ?? '',
        colSpan = (dashNumber(json['colSpan'])?.toInt() ?? 12).clamp(1, 12),
        mobileDisplay = json['mobileDisplay'] != false,
        series = dashboardObjects(json['series'])
            .map(DashboardSeries.fromJson)
            .toList(),
        columns = dashboardObjects(json['dataGrid'])
            .map(DashboardColumn.fromJson)
            .where((column) => column.field.isNotEmpty)
            .toList(),
        actions = dashboardObjects(json['actions'])
            .map(DashboardAction.fromJson)
            .toList(),
        rowActions =
            dashboardObjects(json['rowLevelactions'] ?? json['rowLevelActions'])
                .map(DashboardAction.fromJson)
                .toList(),
        alert = json['alertWhen'] is DashboardJson
            ? DashboardAlert.fromJson(dashboardMap(json['alertWhen']))
            : null;

  final DashboardJson json;
  final DashboardSource source;
  final String type;
  final int colSpan;
  final bool mobileDisplay;
  final List<DashboardSeries> series;
  final List<DashboardColumn> columns;
  final List<DashboardAction> actions;
  final List<DashboardAction> rowActions;
  final DashboardAlert? alert;

  String get id => text('widgetId') ?? title;
  String get title => text('displayName') ?? _humanize(text('widgetId')) ?? '';
  String? get viewAll =>
      dashboardText(blueprintLinkOf(dashboardMap(json['viewAll'])));
  String? get recordIdField =>
      dashboardText(dashboardMap(json['mappings'])['recordId']);
  String? text(String key) => dashboardText(json[key]);
}

/// `warehouseActions` / `low_stock` -> `Warehouse Actions` / `Low Stock`.
String? _humanize(String? id) {
  if (id == null) return null;
  final words = id
      .replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .split(RegExp(r'[\s_\-]+'))
      .where((word) => word.isNotEmpty);
  return words
      .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
      .join(' ');
}

class DashboardSeries {
  DashboardSeries.fromJson(DashboardJson json)
      : label = dashboardText(json['label']) ?? '',
        valueField = dashboardText(json['valueField']),
        source = DashboardSource.fromJson(json);

  final String label;
  final String? valueField;
  final DashboardSource source;
}

class DashboardColumn {
  DashboardColumn.fromJson(DashboardJson json)
      : field = dashboardText(json['field']) ?? '',
        label = dashboardText(json['displayName']) ??
            dashboardText(json['field']) ??
            '',
        mobileDisplay = json['mobileDisplay'] != false,
        format = dashboardText(json['format']);

  final String field;
  final String label;
  final bool mobileDisplay;
  final String? format;
}

class DashboardAction {
  DashboardAction.fromJson(this.json);
  final DashboardJson json;
  String get name => dashboardText(json['action']) ?? '';
  String get title => dashboardText(json['displayName']) ?? name;
  String? get blueprintApi => dashboardText(blueprintLinkOf(json));
  String? get dataApi => dashboardText(json['dataApi']);
  String? get icon =>
      dashboardText(json['iconName']) ?? dashboardText(json['iconToolTip']);
  bool get isPrint => '$name $title'.toLowerCase().contains('print');
  bool visible(DashboardJson row) =>
      dashboardActionVisible(dashboardText(json['visibilityCriteria']), row);
}

class DashboardAlert {
  DashboardAlert.fromJson(DashboardJson json)
      : operator = dashboardText(json['operator']),
        value = dashNumber(json['value']),
        tone = dashboardText(json['tone']);
  final String? operator;
  final num? value;
  final String? tone;

  bool matches(num? actual) {
    final threshold = value;
    if (actual == null || threshold == null) return false;
    return switch (operator) {
      '>' => actual > threshold,
      '>=' => actual >= threshold,
      '<' => actual < threshold,
      '<=' => actual <= threshold,
      '==' => actual == threshold,
      '!=' => actual != threshold,
      _ => false,
    };
  }
}

final _placeholder = RegExp(r'\{([\w.]+)\}');

String fillDashboardText(String text, Map<String, String> vars) =>
    text.replaceAllMapped(_placeholder, (match) => vars[match[1]] ?? match[0]!);

const istOffset = Duration(hours: 5, minutes: 30);

Map<String, String> resolveDashboardVariables(DashboardJson declarations,
    {required DateTime now, String? location}) {
  final ist = now.toUtc().add(istOffset);
  String start(int days) {
    final date = DateTime.utc(ist.year, ist.month, ist.day - days);
    return '${date.toIso8601String().split('T').first}T00:00:00+05:30';
  }

  final dates = {'todayStart': 0, 'last7DaysStart': 6, 'last30DaysStart': 29};
  return {
    for (final entry in declarations.entries)
      if (dates[entry.key] case final days?)
        entry.key: start(days)
      else if (entry.value is num)
        entry.key: entry.value.toString()
      else if (entry.value == 'session.locationCode' && location != null)
        entry.key: location,
    if (location != null) 'session.locationCode': location,
  };
}

String buildApiPath(String path, Map<String, String> vars,
    List<String> applyFilters, Map<String, String> values) {
  final separator = path.indexOf('?');
  final base = separator < 0 ? path : path.substring(0, separator);
  String fill(String text) => text.replaceAllMapped(_placeholder, (match) {
        final value = vars[match[1]];
        return value == null ? match[0]! : Uri.encodeComponent(value);
      });

  final query = [
    if (separator >= 0)
      for (final param in path.substring(separator + 1).split('&'))
        if (param.isNotEmpty &&
            _placeholder
                .allMatches(param)
                .every((match) => vars[match[1]]?.isNotEmpty == true))
          fill(param),
    for (final filter in applyFilters)
      if (values[filter]?.trim() case final value? when value.isNotEmpty)
        '${Uri.encodeQueryComponent(filter)}=${Uri.encodeQueryComponent(value)}',
  ];
  return query.isEmpty ? fill(base) : '${fill(base)}?${query.join('&')}';
}

Object? dashboardValueAt(Object? body, String? path) {
  if (path == null || path.isEmpty) return body;
  Object? walk(Object? node) {
    for (final key in path.split('.')) {
      node = node is Map ? node[key] : null;
    }
    return node;
  }

  final direct = walk(body);
  if (direct != null || body is! Map) return direct;
  for (final key in const ['data', 'summary', 'record', 'result']) {
    if (walk(body[key]) case final value?) return value;
  }
  final records = body['records'];
  return records is List && records.length == 1 ? walk(records.single) : null;
}

num? dashNumber(Object? value) {
  final number = switch (value) {
    num number => number,
    String text => num.tryParse(text.replaceAll(RegExp(r'[^0-9.\-]'), '')),
    _ => null,
  };
  return number != null && number.isFinite ? number : null;
}

List<dynamic> dashboardRows(Object? body) {
  if (body is List) return body;
  if (body is Map) {
    for (final key in const [
      'records',
      'items',
      'data',
      'content',
      'results'
    ]) {
      if (body[key] case final List rows) return rows;
    }
  }
  return const [];
}

num dashboardCount(AdminApiResponse response,
    [String header = 'x-total-count']) {
  if (dashNumber(response.headers[header.toLowerCase()]) case final value?) {
    return value;
  }
  final body = dashboardMap(response.body);
  for (final key in const [
    'total',
    'totalCount',
    'totalRecords',
    'totalElements',
    'count'
  ]) {
    if (dashNumber(body[key]) case final value?) return value;
  }
  return dashboardRows(response.body).length;
}

bool dashboardActionVisible(String? criteria, DashboardJson row) {
  if (criteria == null || criteria.trim().isEmpty) return true;
  final clause = RegExp(r"^field\.(\w+)\s*(==|!=)\s*'([^']*)'$");
  final parsed = [
    for (final group in criteria.split('||'))
      [
        for (final expression in group.split('&&'))
          clause.firstMatch(expression.trim())
      ],
  ];
  if (parsed.any((group) => group.contains(null))) return false;
  return parsed.any((group) => group.every((match) {
        final equals = row[match![1]]?.toString() == match[3];
        return match[2] == '==' ? equals : !equals;
      }));
}
