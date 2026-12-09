import 'dart:typed_data';

import '../entities/models.dart';
import '../selection_actions.dart';

abstract class AdminModuleRepository {
  Future<List<MenuItem>> loadMenu(String bearerToken);
  Future<AdminApiResponse> getWithHeaders(String bearerToken, String path);
  Future<SearchFilterField> loadDashboardFilter(String bearerToken, Map entry,
      {void Function()? onUnauthorized});

  /// Pass the [configuration] from an earlier load of the same open page to
  /// skip re-downloading its table blueprint (e.g. while searching).
  Future<AdminModuleData> load(
    String bearerToken,
    MenuItem item, {
    String? parentCode,
    Map<String, String> filters = const {},
    AdminModuleConfiguration? configuration,
    int page = 0,
  });

  Future<AdminModuleConfiguration> loadConfiguration(
    String bearerToken,
    MenuItem item, {
    String? parentCode,
    bool includeSearchEndpoint = false,
  });

  Future<List<SearchFilterField>?> loadSearchFilters(
    String bearerToken,
    MenuItem item, {
    String? parentCode,
    bool includeQuickSearch = false,
  });

  Future<ModuleRecordForm> loadCreateForm(
    String bearerToken,
    AdminModuleConfiguration configuration, {
    Map<String, dynamic>? record,
    AdminRowAction? rowAction,
    bool preferConfiguredSubmit = false,
    String? dashboardRecordId,
  });

  Future<void> createRecord(
    String bearerToken,
    ModuleRecordForm form,
    Map<String, Object?> values,
  );

  Future<void> deleteRecord(
    String bearerToken,
    AdminModuleConfiguration configuration,
    Map<String, dynamic> record, {
    AdminRowAction? rowAction,
  });

  Future<AdminModuleData> loadRecordDetails(
    String bearerToken,
    AdminModuleConfiguration configuration,
    Map<String, dynamic> record, {
    AdminRowAction? rowAction,
  });

  Future<void> runRowAction(
    String bearerToken,
    AdminModuleConfiguration configuration,
    Map<String, dynamic> record,
    AdminRowAction action,
  );

  /// Runs a header [AdminRowAction.isSelectionAction] on the checked
  /// [records]; returns the reply's one-line summary.
  Future<String> runSelectionAction(
    String bearerToken,
    AdminModuleConfiguration configuration,
    AdminRowAction action,
    List<Map<String, dynamic>> records,
  );
}

class AdminApiResponse {
  const AdminApiResponse(this.body, this.headers);

  final Object? body;
  final Map<String, String> headers;
}

/// Receipt preview reads the order JSON. Some menus only expose a Print action
/// with a final /print segment on the order's URL.
String? billDetailsPath(String? viewPath, String? printPath) {
  if (viewPath != null && viewPath.isNotEmpty) return viewPath;
  if (printPath == null) return null;
  final suffix = RegExp(r'/print/?(?=\?|$)', caseSensitive: false);
  return suffix.hasMatch(printPath) ? printPath.replaceFirst(suffix, '') : null;
}

/// Blueprint documents can have static paths. Record URLs require the id,
/// supplied as a placeholder or as the final path segment.
String dashboardRecordPath(String path, String id, {bool appendId = true}) {
  final encoded = Uri.encodeComponent(id);
  var found = false;
  final filled = path.replaceAllMapped(RegExp(r'\{([\w.]+)\}'), (match) {
    if (match[1] == 'version') return match[0]!;
    found = true;
    return encoded;
  });
  if (found || !appendId) return filled;
  final query = filled.indexOf('?');
  final base = query < 0 ? filled : filled.substring(0, query);
  return '${base.replaceFirst(RegExp(r'/+$'), '')}/$encoded${query < 0 ? '' : filled.substring(query)}';
}

/// The keys an action's form link may be under: the backend's casing varies.
const blueprintLinkKeys = [
  'blueprintApi',
  'bluePrintApi',
  'blueprintUrl',
  'bluePrintUrl',
  'blueprintAPI',
  'bluePrintAPI',
];

/// An action's form link under any of [blueprintLinkKeys].
String? blueprintLinkOf(Map? action) {
  if (action == null) return null;
  for (final key in blueprintLinkKeys) {
    final value = action[key];
    if (value is String &&
        value.trim().isNotEmpty &&
        value.trim() != 'string') {
      return value.trim();
    }
  }
  return null;
}

final _blueprintPath = RegExp(r'^/?([^/?#]+)/blueprint/[^/?#]+/([^?#]+)$');

/// The URLs to GET for a blueprint, in order. A path shaped like
/// `{service}/blueprint/{version}/{name}` is served at
/// `/api/{service}/blueprint/v1/{name}`, falling back (on 404) to
/// `/{service}/api/blueprint/{name}`. Any other path is used as it is.
List<String> blueprintPathCandidates(String path) {
  final match = _blueprintPath.firstMatch(path.trim());
  if (match == null) return [path];
  final service = match[1]!;
  final name = match[2]!;
  return [
    '/api/$service/blueprint/v1/$name',
    '/$service/api/blueprint/$name',
  ];
}

/// A record's display name for titles: the first non-empty text field whose
/// key ends in "name" (productName, customerName, name…), else null.
String? recordTitle(Map record) {
  for (final entry in record.entries) {
    final value = entry.value;
    if ('${entry.key}'.toLowerCase().endsWith('name') &&
        value is String &&
        value.trim().isNotEmpty) {
      return value.trim();
    }
  }
  return null;
}

/// Whether [path] has a placeholder other than `{version}`.
bool hasRecordPlaceholder(String path) =>
    RegExp(r'\{(?!version\})[\w.]+\}').hasMatch(path);

/// Icon names like "fa-pencil", which are not labels.
bool isIconName(String text) =>
    RegExp(r'^(fa[srlbd]?|fas|far|fab|bi|mdi|material|icon)[-_ ]',
            caseSensitive: false)
        .hasMatch(text.trim());

class ModuleRecordForm {
  const ModuleRecordForm({
    required this.fields,
    this.createApi,
    this.resolveCreateApi,
    this.groups = const [],
    this.details = const {},
    this.detailsTitle = 'Record details',
    this.multipart = false,
    this.showResetButton = false,
    this.method = 'POST',
    this.readOnly = false,
    this.deleteRow,
  });

  final List<ModuleFormField> fields;

  /// Deletes a loaded group row on the server (the blueprint's `deleteApi`
  /// with the row's `mappings.recordId`); null when there is no deleteApi.
  final Future<void> Function(Map<String, Object?> row)? deleteRow;

  /// Whether any field, top level or inside a group, uploads files.
  bool get hasFiles =>
      fields.any((field) => field.isFile) ||
      groups.any((group) => group.fields.any((field) => field.isFile));
  final String? createApi;
  final String? Function(Map<String, Object?> values)? resolveCreateApi;
  final List<ModuleFormGroup> groups;
  final Map<String, String> details;
  final String detailsTitle;
  final bool multipart;
  final bool showResetButton;
  final String method;
  final bool readOnly;
}

class ModuleFormField {
  const ModuleFormField({
    required this.input,
    this.isRequired = false,
    this.pattern,
    this.patternMessage,
    this.initialValue,
    this.minLength,
    this.maxLength,
    this.isRadio = false,
    this.isPercentage = false,
    this.helperText,
    this.fieldType = '',
    this.allowedValues,
    this.maxValueField,
    this.multipleFiles = false,
    this.maxFileBytes,
    this.initialFiles = const [],
    this.readOnly = false,
    this.initialRaw,
  });

  final SearchFilterField input;

  /// `editable: false`: shown with its value but not editable.
  final bool readOnly;

  /// A read-only field's value as loaded, sent back unchanged on save.
  final Object? initialRaw;

  /// Server images the record already has (file fields only).
  final List<String> initialFiles;

  bool get isFile => fieldType == 'fileupload';
  bool get isCheckbox => fieldType == 'checkbox';

  /// A free-text field: not a choice, checkbox or file.
  bool get isText =>
      !isFile &&
      !isCheckbox &&
      !isRadio &&
      input.options == null &&
      input.loadOptions == null;
  final bool isRequired;
  /// The rules' `pattern` (a regular expression the value must match) and
  /// `patternMessage` (the error shown when it does not).
  final String? pattern;
  final String? patternMessage;
  final String? initialValue;
  final int? minLength;
  final int? maxLength;
  final bool isRadio;
  final bool isPercentage;
  final String? helperText;
  final String fieldType;
  final String? allowedValues;
  final String? maxValueField;
  final bool multipleFiles;
  final int? maxFileBytes;
}

class ModuleFormFile {
  const ModuleFormFile(this.name, this.bytes, this.contentType);

  final String name;
  final Uint8List bytes;
  final String contentType;
}

class ModuleFormGroup {
  const ModuleFormGroup({
    required this.input,
    required this.fields,
    required this.initialRows,
    required this.addLabel,
    this.detailFields = const [],
    this.readOnly = false,
    this.helperText,
    this.minItems = 0,
    this.maxItems,
    this.uniqueBy,
    this.uniqueTogether = const [],
    this.singleTrueField,
    this.isSingle = false,
  });

  final SearchFilterField input;
  final List<ModuleFormField> fields;
  final List<Map<String, Object?>> initialRows;

  /// A `nonrepeatableGroup`: exactly one row, sent as a single object.
  final bool isSingle;
  final List<SearchFilterField> detailFields;
  final bool readOnly;
  final String addLabel;
  final String? helperText;
  final int minItems;
  final int? maxItems;
  final String? uniqueBy;
  final List<String> uniqueTogether;
  final String? singleTrueField;

  bool get isTransferReceipt => input.field == 'receipts';
}

Map<String, String> formRecordDetails(
    Iterable<SearchFilterField> fields, Map<String, Object?> record) {
  final values = record.map((key, value) => MapEntry(key, '${value ?? ''}'));
  final details = <String, String>{};
  for (final field in fields) {
    if (!field.isVisible(values)) continue;
    final value = record.containsKey(field.field)
        ? record[field.field]
        : field.field.split('.').fold<Object?>(
            record, (parent, key) => parent is Map ? parent[key] : null);
    if (value is String || value is num || value is bool) {
      final text = value.toString();
      details[field.label] = field.options?[text] ?? text;
    } else if (value is List) {
      final items = value.where((v) => v is String || v is num || v is bool);
      if (items.isNotEmpty) details[field.label] = items.join(', ');
    }
  }
  return details;
}

class AdminRowAction {
  const AdminRowAction(this.definition);

  final Map<String, dynamic> definition;
  String get name => definition['action']!.toString().trim().toLowerCase();
  bool get isDelete => name == 'delete' || name == 'remove';
  bool get isPrint =>
      name.startsWith('print') || label.toLowerCase().startsWith('print ');
  bool get isEdit => name == 'edit' || name == 'update';
  String? get blueprintApi => blueprintLinkOf(definition);

  /// `actionType: "javascript"` with a known `method`: a header action run
  /// on the checked rows (see [selectionMethods]).
  bool get isSelectionAction =>
      _entry('actionType')?.toLowerCase() == 'javascript' &&
      selectionMethods.containsKey(_entry('method'));

  /// The blueprint's `args`, e.g. a selection action's endpoint.
  List<String> get args => [
        if (definition['args'] case final List args)
          for (final arg in args)
            if (arg is String && arg.trim().isNotEmpty) arg.trim(),
      ];

  /// The action's `dataApi` (a view's detail URL, a delete's record URL…).
  String? get dataApi => _entry('dataApi');

  /// "view" with a dataApi opens the record's details, even when the action
  /// also links a form.
  bool get opensDetails => name == 'view' && dataApi != null;

  /// `visibilityCriteria`, e.g. "field.status == 'DISPATCHED'": the rows the
  /// action may run on. Null when the blueprint sets none.
  String? get visibilityCriteria => _entry('visibilityCriteria');

  /// `openAs`: "bill" (bill screen), "billPrint" (bill screen, printing
  /// straight away) or "details". Null when the blueprint sets none.
  String? get openAs => _entry('openAs')?.toLowerCase();
  String? get explicitMethod =>
      (_entry('httpMethod') ?? _entry('requestMethod') ?? _entry('method'))
          ?.toUpperCase();
  bool get isView =>
      name == 'view' ||
      name == 'details' ||
      (!isEdit && !isDelete && method == 'GET');
  String? get endpoint =>
      _entry('deleteApi') ??
      _entry('updateApi') ??
      _entry('createApi') ??
      _entry('dataApi');
  String? get method =>
      explicitMethod ??
      (isDelete || _entry('deleteApi') != null
          ? 'DELETE'
          : _entry('updateApi') != null
              ? 'PUT'
              : _entry('createApi') != null
                  ? 'POST'
                  : name == 'view' || name == 'details'
                      ? 'GET'
                      : null);
  String get label {
    for (final key in const ['displayName', 'iconToolTip', 'action']) {
      final value = _entry(key);
      if (value != null && !isIconName(value)) {
        return key == 'action'
            ? '${value[0].toUpperCase()}${value.substring(1)}'
            : value;
      }
    }
    return 'Row action';
  }

  String? _entry(String key) {
    final value = definition[key];
    return value is String &&
            value.trim().isNotEmpty &&
            value.trim() != 'string'
        ? value.trim()
        : null;
  }
}

class AdminModuleConfiguration {
  const AdminModuleConfiguration({
    required this.item,
    required this.blueprint,
    required this.actions,
    this.dataApi,
    this.searchApi,
    this.createApi,
  });

  final MenuItem item;
  final Map<String, dynamic> blueprint;
  final List<Map<String, dynamic>> actions;
  final String? dataApi;
  final String? searchApi;
  final String? createApi;

  bool get usesTableLayout => defaultDisplayMode == 'table';

  /// This configuration with its search endpoint known: [api], or the
  /// dataApi when the search blueprint names none.
  AdminModuleConfiguration withSearchApi(String? api) =>
      AdminModuleConfiguration(
        item: item,
        blueprint: blueprint,
        actions: actions,
        dataApi: dataApi,
        searchApi: api ?? dataApi,
        createApi: createApi,
      );

  /// `defaultDisplayMode`: "table" (the default) or "cards" (a card grid).
  String get defaultDisplayMode {
    final mode = blueprint['defaultDisplayMode']?.toString().trim();
    return mode == null || mode.isEmpty ? 'table' : mode.toLowerCase();
  }

  /// The modes the user may switch between, as (label, value), when
  /// `enableMultipleDisplayModes` is true and `availableDisplayModes` lists
  /// two or more; empty otherwise.
  List<(String, String)> get displayModes {
    if (blueprintFlag(blueprint['enableMultipleDisplayModes']) != true) {
      return const [];
    }
    final raw = blueprint['availableDisplayModes'];
    final modes = <(String, String)>[
      if (raw is List)
        for (final mode in raw)
          if (mode is Map && mode['value'] != null)
            (
              (mode['label'] ?? mode['value']).toString(),
              mode['value'].toString().trim().toLowerCase(),
            )
          else if (mode is String && mode.trim().isNotEmpty)
            (mode.trim(), mode.trim().toLowerCase()),
    ];
    return modes.length >= 2 ? modes : const [];
  }

  Map<String, dynamic>? action(String name) => actions
      .where((action) =>
          action['action']?.toString().trim().toLowerCase() ==
          name.toLowerCase())
      .firstOrNull;

  Iterable<AdminRowAction> get rowActions => _readRowActions();

  Iterable<AdminRowAction> _readRowActions({bool includeHidden = false}) sync* {
    for (final entry in blueprint.entries) {
      final key = entry.key.toLowerCase();
      final value = entry.value;
      if ((key != 'rowlevelactions' && key != 'rowactions') || value is! List) {
        continue;
      }
      for (final row in value.whereType<Map>()) {
        final action = row['action'];
        if (action is String &&
            action.trim().isNotEmpty &&
            (includeHidden || row['display'] != false)) {
          yield AdminRowAction(Map<String, dynamic>.from(row));
        }
      }
    }
  }

  Map<String, dynamic>? rowAction(String name, {bool includeHidden = false}) =>
      _readRowActions(includeHidden: includeHidden)
          .where((action) => action.name == name.toLowerCase())
          .firstOrNull
          ?.definition;

  /// Whether [action] identifies one pack size (by UPC or variant id), so a
  /// product record with several variants must pick one first.
  bool needsVariant(AdminRowAction action) {
    final mappings = blueprint['mappings'];
    final overrides = action.definition['mappings'];
    final recordId = (overrides is Map ? overrides['recordId'] : null) ??
        (mappings is Map ? mappings['recordId'] : null);
    final endpoints =
        [action.endpoint, action.blueprintApi].whereType<String>();
    final payloadMapping = action.definition['payloadMapping'];
    return endpoints.any((path) =>
            _packPlaceholder.hasMatch(path) ||
            (isVariantKeyField(recordId) && path.contains('{recordId}'))) ||
        (payloadMapping is Map && payloadMapping.values.any(isVariantKeyField));
  }

  static final _packPlaceholder =
      RegExp(r'\{(upc|variantId|varientId|variant_id)\}');

  Map<String, dynamic>? get createAction {
    bool isCreateLabel(Object? value) {
      final label = value?.toString().trim().replaceAllMapped(
            RegExp(r'([a-z0-9])([A-Z])'),
            (match) => '${match[1]} ${match[2]}',
          );
      return RegExp(r'^(create|add)(?:$|[\s_-])', caseSensitive: false)
          .hasMatch(label ?? '');
    }

    final configured = actions.where((action) =>
        isCreateLabel(action['action']) ||
        isCreateLabel(action['displayName']));
    if (configured.isEmpty && item.isProductManagement) {
      return _productCreateFromEdit();
    }
    return configured
        .where((action) =>
            action['display'] != false && blueprintLinkOf(action) != null)
        .firstOrNull;
  }

  Map<String, dynamic>? _productCreateFromEdit() {
    final editor = rowActions
        .where((action) => action.isEdit && action.blueprintApi != null)
        .firstOrNull;
    final path = editor?.blueprintApi;
    if (path == null || RegExp(r'\{(?!version\})').hasMatch(path)) return null;
    return {
      'action': 'Create Product',
      'displayName': 'Create',
      'blueprintApi': path,
    };
  }

  /// Every way [template] can name [record], best first: when its id is a
  /// pack size (a UPC or variant id field), the variant id first, then the
  /// UPC. Lookups try them in order and move on only on "not found".
  List<String> recordEndpoints(String template, Map<String, dynamic> record,
      {Object? actionMappings, bool appendId = false}) {
    final endpoints = <String>[];
    for (final prefer in RecordKey.values) {
      final path = recordEndpoint(template, record,
          actionMappings: actionMappings, prefer: prefer, appendId: appendId);
      if (path != null && !endpoints.contains(path)) endpoints.add(path);
    }
    return endpoints;
  }

  /// Fills [template]'s `{placeholders}` from [record] using the blueprint
  /// mappings. A placeholder naming a pack size (a UPC or variant id field)
  /// uses [prefer]'s id when the record has it, else the other one.
  ///
  /// With [appendId], a template without any placeholder (other than
  /// `{version}`) gets `/<record id>` appended, the id being
  /// `record[mappings.recordId]` (or the pack's id, or `id`).
  String? recordEndpoint(String template, Map<String, dynamic> record,
      {Object? actionMappings,
      RecordKey prefer = RecordKey.variantId,
      bool appendId = false}) {
    final mappings = blueprint['mappings'];
    final fields = {
      if (mappings is Map) ...mappings,
      if (actionMappings is Map) ...actionMappings,
    };
    if (appendId && !hasRecordPlaceholder(template)) {
      final field = fields['recordId'];
      final id = isVariantKeyField(field)
          ? packId(record, prefer)
          : field is String
              ? recordValue(record, field)
              : record['id'] ?? packId(record, prefer);
      final text = id is String || id is num ? '$id'.trim() : '';
      return text.isEmpty ? template : dashboardRecordPath(template, text);
    }
    var missingValue = false;
    final resolved = template.replaceAllMapped(RegExp(r'\{([\w]+)\}'), (match) {
      final parameter = match[1]!;
      if (parameter == 'version') return match[0]!;
      final field = fields[parameter] ??
          (parameter == 'recordId' && record['id'] != null ? 'id' : parameter);
      final value = isVariantKeyField(field)
          ? packId(record, prefer)
          : field is String
              ? recordValue(record, field)
              : null;
      if (value is! String && value is! num ||
          value.toString().trim().isEmpty) {
        missingValue = true;
        return match[0]!;
      }
      return Uri.encodeComponent(value.toString());
    });
    return missingValue ? null : resolved;
  }

  /// The row's id: `record[mappings.recordId]`, else `id`.
  Object? recordIdOf(Map<String, dynamic> record) {
    final mappings = blueprint['mappings'];
    final field = mappings is Map ? mappings['recordId'] : null;
    return (field is String ? recordValue(record, field) : null) ??
        record['id'];
  }

  Object? recordValue(Map<String, dynamic> record, String field) {
    if (record[field] != null) return record[field];
    final direct = field.split('.').fold<Object?>(
        record, (value, key) => value is Map ? value[key] : null);
    if (direct != null) return direct;
    if (_variantIdFields.contains(field)) return variantIdOf(record);
    if (_upcFields.contains(field)) return upcOf(record);
    return null;
  }
}

/// Which id names a pack size first when a record has both.
enum RecordKey { variantId, upc }

const _upcFields = {'upc', 'UPC', 'upcCode', 'upc_code', 'upcNumber'};
const _variantIdFields = {'variantId', 'varientId', 'variant_id', 'variant.id'};

/// Whether a blueprint field names a pack size: a UPC or a variant id.
bool isVariantKeyField(Object? field) =>
    _upcFields.contains(field) || _variantIdFields.contains(field);

String? _idText(Object? value) {
  if (value == null || value is Map || value is List) return null;
  final text = '$value'.trim();
  return text.isEmpty ? null : text;
}

String? _firstId(Map record, Iterable<String> keys) {
  for (final key in keys) {
    if (_idText(record[key]) case final value?) return value;
  }
  return null;
}

/// The record's only variant, when it has exactly one.
Map? _singleVariant(Map record) {
  final variants = record['variants'];
  if (variants is! List) return null;
  final rows = variants.whereType<Map>().toList(growable: false);
  return rows.length == 1 ? rows.single : null;
}

const _variantIdKeys = ['variantId', 'varientId', 'variant_id'];

/// A record's variant id: its own, else its nested `variant`'s, else its
/// only variant's. Never the record's own `id`.
String? variantIdOf(Map record) {
  final nested = record['variant'];
  final single = _singleVariant(record);
  return _firstId(record, _variantIdKeys) ??
      (nested is Map
          ? _firstId(nested, const ['id', ..._variantIdKeys])
          : null) ??
      (single == null
          ? null
          : _firstId(single, const [..._variantIdKeys, 'id']));
}

/// A record's UPC: its own, else its nested `variant`'s, else its only
/// variant's.
String? upcOf(Map record) {
  final nested = record['variant'];
  final single = _singleVariant(record);
  return _firstId(record, _upcFields) ??
      (nested is Map ? _firstId(nested, _upcFields) : null) ??
      (single == null ? null : _firstId(single, _upcFields));
}

/// The id naming [record]'s pack size: [prefer]'s, else the other one.
String? packId(Map record, RecordKey prefer) => switch (prefer) {
      RecordKey.variantId => variantIdOf(record) ?? upcOf(record),
      RecordKey.upc => upcOf(record) ?? variantIdOf(record),
    };

/// How a free-entry search field is typed in (dropdowns have options).
enum SearchFieldKind { text, number, date }

class SearchFilterField {
  const SearchFilterField({
    required this.field,
    required this.label,
    this.placeholder,
    this.options,
    this.loadOptions,
    this.dependencies = const [],
    this.visibilityCriteria,
    this.quickSearch = true,
    this.minLength = 1,
    this.kind = SearchFieldKind.text,
    this.searchOptions,
  });

  /// A dropdown with a `searchParam`: options matching typed text, fetched
  /// from `{api}&{searchParam}={text}`.
  final Future<Map<String, String>> Function(String text)? searchOptions;

  /// Text, number or date entry (from the blueprint's fieldType).
  final SearchFieldKind kind;

  final String field;
  final String label;
  final String? placeholder;
  final Map<String, String>? options;
  final Future<Map<String, String>> Function(Map<String, String>)? loadOptions;
  final List<String> dependencies;
  final String? visibilityCriteria;

  /// Shown inline on the page when true; otherwise in the Filters box.
  final bool quickSearch;

  /// Text filters apply once the trimmed text is at least this long
  /// (`rules[0].minSize`, default 1).
  final int minLength;

  bool get isText => options == null && loadOptions == null;

  /// Free text (not a number or date): the kind that can search by name.
  bool get isPlainText => isText && kind == SearchFieldKind.text;

  bool isVisible(Map<String, String> values) {
    if (dependencies.any((key) => values[key]?.isNotEmpty != true)) {
      return false;
    }
    return evaluateVisibility(visibilityCriteria, values);
  }

  Object optionsKey(Map<String, String> values) =>
      (this, dependencies.map((field) => values[field]).join('\u0000'));
}

final _visibilityClause =
    RegExp(r"""^\s*field\.([\w.]+)\s*(==|!=)\s*(['"])(.*?)\3\s*$""");

/// Evaluates a blueprint `visibilityCriteria` without `eval`.
///
/// Supported: clauses `field.x == 'v'` and `field.x != 'v'` joined by `&&`
/// and `||` (`||` splits alternatives, `&&` joins clauses within one). An
/// empty expression shows the field; an unreadable one hides it. A missing
/// value counts as "".
bool evaluateVisibility(String? criteria, Map<String, String> values) {
  final text = criteria?.trim() ?? '';
  if (text.isEmpty) return true;
  return text.split('||').any((alternative) {
    final clauses = alternative.split('&&');
    return clauses.every((clause) {
      final match = _visibilityClause.firstMatch(clause);
      if (match == null) return false;
      final actual = values[match[1]] ?? '';
      final equal = actual == match[4];
      return match[2] == '==' ? equal : !equal;
    });
  });
}

void clearDependentFilterValues(
  Map<String, String> values,
  String changedField,
  Iterable<SearchFilterField> fields,
) {
  final changed = {changedField};
  while (true) {
    final downstream = fields
        .where((field) => field.dependencies.any(changed.contains))
        .map((field) => field.field)
        .where(changed.add)
        .toList(growable: false);
    if (downstream.isEmpty) return;
    downstream.forEach(values.remove);
  }
}

class AdminModuleData {
  const AdminModuleData({
    required this.columns,
    required this.records,
    this.configuration,
    this.products,
    this.catalogProducts,
    this.page = 0,
    this.hasMore = false,
  });

  final List<AdminModuleColumn> columns;
  final List<Map<String, dynamic>> records;

  /// The last page loaded (0-based) and whether another may follow.
  final int page;
  final bool hasMore;

  /// This data followed by [next]'s page.
  AdminModuleData appending(AdminModuleData next) => AdminModuleData(
        columns: columns,
        records: [...records, ...next.records],
        configuration: configuration,
        products: products == null && next.products == null
            ? null
            : [...?products, ...?next.products],
        catalogProducts:
            catalogProducts == null && next.catalogProducts == null
                ? null
                : [...?catalogProducts, ...?next.catalogProducts],
        page: next.page,
        hasMore: next.hasMore,
      );
  final AdminModuleConfiguration? configuration;
  final List<AdminProduct>? products;

  /// Product records from a module other than Product Management (e.g. the
  /// Catalogue "Products" submenu), shown as cards laid out from the
  /// blueprint's dataGrid on every screen size.
  final List<AdminProduct>? catalogProducts;
}

class AdminProduct {
  const AdminProduct({
    required this.record,
    required this.product,
    this.imageBytes,
  });

  final Map<String, dynamic> record;
  final Product product;
  final Uint8List? imageBytes;
}

class AdminModuleColumn {
  const AdminModuleColumn(
    this.field,
    this.label, {
    this.showOnMobile = true,
    this.isImage = false,
    this.mobileDisplay,
  });

  final String field;
  final String label;

  /// `mobileDisplay != false`.
  final bool showOnMobile;
  final bool isImage;

  /// The blueprint's `mobileDisplay`: true, false, or null when not set.
  final bool? mobileDisplay;
}

bool? blueprintFlag(Object? value) => switch (value) {
      true || 'true' || 'TRUE' || 'True' || 1 || '1' => true,
      false || 'false' || 'FALSE' || 'False' || 0 || '0' => false,
      _ => null,
    };
