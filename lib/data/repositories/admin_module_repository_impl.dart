import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../../api/api_exception.dart';
import '../../api/blueprint/blueprint_models.dart';
import '../../api/records/record_utils.dart'
    show collectRecords, findRecordList, hasNextPage, pageSize;
import '../../core/errors/app_exception.dart';
import '../../core/network/api_config.dart';
import '../../core/utils/value_format.dart';
import '../../core/network/session_events.dart';
import '../../domain/entities/models.dart';
import '../../domain/repositories/admin_module_repository.dart';
import '../../domain/selection_actions.dart';
import '../mappers/product_image_paths.dart';
import '../mappers/product_record_mapper.dart';
import '../../domain/forms/form_rules.dart';
import 'form_payload.dart';
import 'form_prefill.dart';

class AdminModuleRepositoryImpl implements AdminModuleRepository {
  static const _productTableBlueprint =
      '/products/api/blueprint/productsDataTable';

  AdminModuleRepositoryImpl(this._getMenuItems, {http.Client? client})
      : _client = client ?? http.Client();

  final Future<List<MenuItem>> Function(String bearerToken) _getMenuItems;
  final http.Client _client;

  @override
  Future<List<MenuItem>> loadMenu(String bearerToken) =>
      _getMenuItems(bearerToken);

  @override
  Future<SearchFilterField> loadDashboardFilter(String bearerToken, Map entry,
          {void Function()? onUnauthorized}) =>
      _loadSearchField(bearerToken, entry, onUnauthorized: onUnauthorized);

  @override
  Future<AdminApiResponse> getWithHeaders(
      String bearerToken, String path) async {
    final uri = _backendUri(path);
    if (uri == null) {
      throw const AppException('The dashboard has an invalid data endpoint.');
    }
    final response = await _request(bearerToken, uri);
    return AdminApiResponse(
      _responseBody(response),
      response.headers.map((key, value) => MapEntry(key.toLowerCase(), value)),
    );
  }

  /// Search URL read from a page's search blueprint, kept only while that
  /// page is open (cleared whenever its configuration is loaded afresh), so
  /// each search costs one request instead of two.
  @override
  Future<AdminModuleConfiguration> loadConfiguration(
    String bearerToken,
    MenuItem item, {
    String? parentCode,
    bool includeSearchEndpoint = false,
  }) async {
    if (!item.isProductManagement &&
        _link(item.dataTableBlueprintUrl) == null &&
        _link(item.dataApi) == null) {
      // Sessions saved by older builds only stored menu labels and codes.
      item = await _resolveMenuItem(bearerToken, item, parentCode);
    }

    // The menu's table link decides; product management has a default.
    final blueprintUrl = _link(item.dataTableBlueprintUrl) ??
        (item.isProductManagement ? _productTableBlueprint : null);
    Map<String, dynamic> blueprint = {};
    if (blueprintUrl != null) {
      final payload = await _getBlueprint(bearerToken, blueprintUrl);
      if (payload is! Map) {
        throw const AppException(
            'The server returned an invalid table layout.');
      }
      blueprint = {
        ...Map<String, dynamic>.from(payload),
        if (payload['data'] is Map)
          ...Map<String, dynamic>.from(payload['data'] as Map),
      };
    }

    final actionGroups = {
      for (final entry in blueprint.entries)
        if (entry.key.toLowerCase().endsWith('actions') && entry.value is List)
          entry.key.toLowerCase(): (entry.value as List)
              .whereType<Map>()
              .map(Map<String, dynamic>.from),
    };
    final searchApi = _link(blueprint['searchApi']) ?? _link(item.searchApi);
    final searchBlueprint = includeSearchEndpoint &&
            searchApi == null &&
            _link(item.searchBlueprintUrl) != null
        ? await _readSearchBlueprint(bearerToken, item, parentCode)
        : null;
    return AdminModuleConfiguration(
      item: item,
      blueprint: blueprint,
      actions: [
        for (final group in actionGroups.entries)
          if (group.key != 'rowlevelactions' && group.key != 'rowactions')
            ...group.value,
      ],
      dataApi: _link(blueprint['dataApi']) ?? _link(item.dataApi),
      searchApi: searchApi ?? _link(searchBlueprint?['searchApi']),
      createApi: _link(blueprint['createApi']) ??
          _link(item.createApi) ??
          actionGroups.values
              .expand((actions) => actions)
              .map((action) => _link(action['createApi']))
              .whereType<String>()
              .firstOrNull,
    );
  }

  @override
  Future<AdminModuleData> load(
    String bearerToken,
    MenuItem item, {
    String? parentCode,
    Map<String, String> filters = const {},
    AdminModuleConfiguration? configuration,
    int page = 0,
  }) async {
    var config = configuration ??
        await loadConfiguration(bearerToken, item, parentCode: parentCode);
    // The first search on a page reads its search blueprint's searchApi
    // and keeps it on the page's configuration (no repository cache).
    if (filters.isNotEmpty &&
        config.searchApi == null &&
        _link(config.item.searchBlueprintUrl) != null) {
      config = config.withSearchApi(_link((await _readSearchBlueprint(
          bearerToken, config.item, parentCode))?['searchApi']));
    }
    item = config.item;
    final isProductManagement = item.isProductManagement;
    final blueprintRecords =
        isProductManagement ? findRecordList(config.blueprint) : null;
    final useBlueprintRecords =
        filters.isEmpty && page == 0 && blueprintRecords != null;
    var hasMore = false;
    final List? rawRecords;
    if (useBlueprintRecords) {
      rawRecords = blueprintRecords;
    } else {
      final loaded =
          await _loadRecords(bearerToken, config, filters, parentCode, page);
      rawRecords = loaded?.records;
      hasMore = loaded?.hasMore ?? false;
    }
    final blueprintImagesById = {
      for (final row in (blueprintRecords ?? const []).whereType<Map>())
        if (_recordId(row) case final id?) id: row,
    };
    if (rawRecords == null || rawRecords.any((record) => record is! Map)) {
      throw const AppException('The server returned an invalid record list.');
    }
    final records = rawRecords
        .map((record) => Map<String, dynamic>.from(record as Map))
        .toList(growable: false);
    final grid = config.blueprint['dataGrid'];
    final columns = grid is List && grid.isNotEmpty
        ? [
            for (final entry in grid.whereType<Map>())
              if (entry['display'] != false && entry['field'] is String)
                AdminModuleColumn(
                  entry['field'] as String,
                  entry['displayName']?.toString() ?? entry['field'] as String,
                  showOnMobile: blueprintFlag(entry['mobileDisplay']) != false,
                  mobileDisplay: blueprintFlag(entry['mobileDisplay']),
                  isImage: _isImageColumn(entry),
                ),
          ]
        : [
            for (final field in records.expand((row) => row.keys).toSet())
              AdminModuleColumn(
                field,
                field,
                isImage: ProductImagePaths.isImageField(field),
              ),
          ];
    if (!columns.any((column) => column.isImage) &&
        !(grid is List && grid.whereType<Map>().any(_isImageColumn)) &&
        records.any((row) {
          if (!isProductManagement) {
            return _defaultVariantImage(row, externalOnly: false) != null;
          }
          final blueprintRow = blueprintImagesById[_recordId(row)];
          return _productImageSource(row, 'mainImage') != null ||
              (blueprintRow != null &&
                  _productImageSource(blueprintRow, 'mainImage') != null);
        })) {
      columns.insert(
          0,
          const AdminModuleColumn(
            'mainImage',
            'Image',
            isImage: true,
          ));
    }
    final imageColumns = columns.where((column) => column.isImage);
    final cardImageColumn = imageColumns.firstOrNull;
    for (final column in imageColumns) {
      for (final record in records) {
        final field = column.field;
        final defaultImage = column == cardImageColumn
            ? _defaultVariantImage(record, externalOnly: isProductManagement)
            : null;
        if (defaultImage != null) {
          record[field] = defaultImage;
          continue;
        }
        if (!isProductManagement) {
          record[field] =
              ProductImagePaths.fromValue(_fieldValue(record, field));
          continue;
        }
        final blueprintRow = blueprintImagesById[_recordId(record)];
        record[field] = _productImageSource(record, field) ??
            (blueprintRow == null
                ? null
                : _productImageSource(blueprintRow, field));
      }
    }
    return AdminModuleData(
      columns: columns,
      records: records,
      configuration: config,
      page: page,
      hasMore: hasMore,
      products: isProductManagement
          ? [
              for (final record in records)
                _adminProduct(
                  record,
                  columns,
                  blueprintImagesById[_recordId(record)],
                ),
            ]
          : null,
      catalogProducts: !isProductManagement &&
              records.isNotEmpty &&
              records.every((record) => record['productName'] != null) &&
              _looksLikeCatalog(config, columns)
          ? [
              for (final record in records)
                _adminProduct(record, columns, null),
            ]
          : null,
    );
  }

  /// A product catalogue (shown as product cards) rather than another list
  /// that happens to name products (e.g. stock levels).
  static bool _looksLikeCatalog(
    AdminModuleConfiguration config,
    List<AdminModuleColumn> columns,
  ) {
    final isProducts = [config.item.name, config.item.code]
        .any((value) => value.trim().toLowerCase() == 'products');
    bool mentionsCart(Map action) => ['action', 'displayName', 'iconName']
        .any((key) => '${action[key] ?? ''}'.toLowerCase().contains('cart'));
    final hasCart = config.actions.any(mentionsCart) ||
        config.rowAction('addToCart', includeHidden: true) != null;
    final hasImage = columns.any((column) => column.isImage);
    final hasPrice = columns
        .any((column) => const {'price', ...mrpKeys}.contains(column.field));
    return isProducts || hasCart || (hasImage && hasPrice);
  }

  AdminProduct _adminProduct(
    Map<String, dynamic> record,
    List<AdminModuleColumn> columns,
    Map? blueprintRow,
  ) {
    final variant = _orderedVariants(record).firstOrNull;
    // Price: the default variant, else the first variant with an MRP.
    final priced =
        _orderedVariants(record).where((v) => mrpIn(v) != null).firstOrNull;
    final image = columns
            .where((column) => column.isImage)
            .map((column) => switch (record[column.field]) {
                  // Non-product modules store image columns as path lists.
                  final List list => list.whereType<String>().firstOrNull,
                  final value => value,
                })
            .nonNulls
            .firstOrNull ??
        _productImageSource(record, 'mainImage') ??
        (blueprintRow == null
            ? null
            : _productImageSource(blueprintRow, 'mainImage'));
    return AdminProduct(
      record: record,
      product: productFromRecord(
        {
          ...record,
          if (variant != null)
            for (final field in ['unitSize', 'unitType'])
              if (variant[field] != null) field: variant[field],
          if (priced != null) 'mrpPrice': mrpIn(priced),
        },
        imageUrls: [if (image is String) image],
      ),
      imageBytes: image is Uint8List ? image : null,
    );
  }

  Future<({List? records, bool hasMore})?> _loadRecords(
    String bearerToken,
    AdminModuleConfiguration config,
    Map<String, String> filters,
    String? parentCode,
    int page,
  ) async {
    final dataApi = filters.isEmpty
        ? config.dataApi
        : config.searchApi ?? config.dataApi;
    if (dataApi == null) {
      throw const AppException('This menu has no data endpoint configured.');
    }
    return _getRecordPage(bearerToken, dataApi, query: filters, page: page);
  }

  /// One page of a list: `GET {dataApi}?{filters}&page={n}&size=24`
  /// (0-based), and whether another page may follow ([hasNextPage]).
  Future<({List? records, bool hasMore})> _getRecordPage(
    String bearerToken,
    String path, {
    Map<String, String> query = const {},
    required int page,
  }) async {
    final uri = _backendUri(path);
    if (uri == null) {
      throw const AppException('The menu has an invalid data endpoint.');
    }
    final request = uri.replace(queryParameters: {
      ...uri.queryParametersAll,
      ...query,
      'page': '$page',
      'size': '$pageSize',
    });
    final response = await _request(bearerToken, request);
    final body =
        response.statusCode == 204 ? const [] : _responseBody(response);
    final list = findRecordList(body);
    return (
      records: list,
      hasMore: list != null &&
          list.isNotEmpty &&
          hasNextPage(
            body: body,
            headers: response.headers,
            page: page,
            received: list.length,
          ),
    );
  }

  String? _recordId(Map record) =>
      variantIdOf(record) ??
      upcOf(record) ??
      (record['id'] ?? record['sku'])?.toString();

  Object? _fieldValue(Map record, String field) => record.containsKey(field)
      ? record[field]
      : field.split('.').fold<Object?>(
          record, (value, key) => value is Map ? value[key] : null);

  Uint8List? _productImage(Map record, String field) =>
      _inlineImage(_fieldValue(record, field)) ??
      _inlineImage(record['imageData']) ??
      record.entries
          .where((entry) =>
              entry.key is String && ProductImagePaths.isImageField(entry.key))
          .map((entry) => _inlineImage(entry.value))
          .whereType<Uint8List>()
          .firstOrNull;

  Object? _defaultVariantImage(Map record, {required bool externalOnly}) {
    final variant =
        _orderedVariants(record).where(isDefaultProductVariant).firstOrNull;
    final value = variant?['mainImage'];
    final bytes = _inlineImage(value);
    if (bytes != null) return bytes;
    final paths = ProductImagePaths.fromValue(value);
    if (externalOnly) return _externalProductImageUrl(paths);
    return paths.isEmpty ? null : paths;
  }

  String? _externalProductImageUrl(Iterable<String> paths) {
    final backendHost = Uri.parse(ApiConfig.baseUrl).host;
    for (final path in paths) {
      final uri = Uri.tryParse(path);
      if (uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty &&
          uri.host != backendHost &&
          uri.userInfo.isEmpty) {
        return path;
      }
    }
    return null;
  }

  Object? _productImageSource(Map record, String field) {
    final sources = [record, ..._orderedVariants(record)];
    for (final source in sources) {
      final paths = {
        ...ProductImagePaths.fromValue(_fieldValue(source, field)),
        ...ProductImagePaths.fromRecord(source),
      };
      final url = _externalProductImageUrl(paths);
      if (url != null) return url;
    }
    return sources
        .map((source) => _productImage(source, field))
        .whereType<Uint8List>()
        .firstOrNull;
  }

  Iterable<Map> _orderedVariants(Map record) sync* {
    final rawVariants = record['variants'];
    final variants =
        rawVariants is List ? rawVariants.whereType<Map>() : const <Map>[];
    yield* variants.where((variant) =>
        isDefaultProductVariant(variant) && variant['isActive'] != false);
    yield* variants.where((variant) =>
        !isDefaultProductVariant(variant) && variant['isActive'] != false);
    yield* variants.where((variant) => variant['isActive'] == false);
  }

  bool _isImageColumn(Map entry) {
    final field = entry['field'];
    final type =
        (entry['fieldType'] ?? entry['type'])?.toString().toLowerCase();
    return (field is String && ProductImagePaths.isImageField(field)) ||
        type == 'image' ||
        type == 'thumbnail';
  }

  Uint8List? _inlineImage(Object? value) {
    if (value is Uint8List) return value;
    if (value is List) {
      return value.map(_inlineImage).whereType<Uint8List>().firstOrNull;
    }
    if (value is Map) {
      for (final key in const ['base64', 'imageData', 'data']) {
        final bytes = _inlineImage(value[key]);
        if (bytes != null) return bytes;
      }
      return null;
    }
    if (value is! String) return null;
    final raw = value.trim();
    try {
      if (raw.startsWith('data:image/')) {
        return UriData.parse(raw).contentAsBytes();
      }
      if (raw.startsWith('{')) return _inlineImage(jsonDecode(raw));
      if (const ['iVBOR', '/9j/', 'R0lGOD', 'UklGR'].any(raw.startsWith)) {
        return base64Decode(raw);
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  @override
  Future<List<SearchFilterField>?> loadSearchFilters(
    String bearerToken,
    MenuItem item, {
    String? parentCode,
    bool includeQuickSearch = false,
  }) async {
    final blueprint = await _readSearchBlueprint(bearerToken, item, parentCode);
    if (blueprint == null) return null;
    final form = blueprint['searchForm'] ??
        blueprint['searchFields'] ??
        blueprint['searchFilters'] ??
        blueprint['filters'];
    if (form is! List) {
      throw const AppException('The server returned invalid search filters.');
    }
    return Future.wait([
      for (final entry in form.whereType<Map>())
        if (entry['field'] is String &&
            (entry['field'] as String).isNotEmpty &&
            (includeQuickSearch || entry['field'] != 'q') &&
            entry['display'] != false &&
            entry['editable'] != false)
          _loadSearchField(bearerToken, entry),
    ]);
  }

  Future<Map?> _readSearchBlueprint(
    String bearerToken,
    MenuItem item,
    String? parentCode,
  ) async {
    var url = _link(item.searchBlueprintUrl);
    if (url == null) {
      final freshItem = await _resolveMenuItem(bearerToken, item, parentCode);
      url = _link(freshItem.searchBlueprintUrl);
    }
    if (url == null) return null;

    final payload = await _get(bearerToken, url);
    final blueprint =
        payload is Map && payload['data'] is Map ? payload['data'] : payload;
    if (blueprint is! Map) {
      throw const AppException('The server returned invalid search filters.');
    }
    return blueprint;
  }

  Future<SearchFilterField> _loadSearchField(
    String bearerToken,
    Map entry, {
    void Function()? onUnauthorized,
  }) async {
    final field = entry['field'] as String;
    final fieldType = entry['fieldType']?.toString().toLowerCase() ?? '';
    final isDropdown = fieldType.endsWith('dropdown');
    final radioValues = entry['values'];
    final optionApi = _link(entry['api']);
    final dependencies = (entry['valuesDependOnField']?.toString() ?? '')
        .split(',')
        .map((field) => field.trim())
        .where((field) => field.isNotEmpty)
        .toList(growable: false);
    final criteria = _link(entry['visibilityCriteria']);
    final searchParam = _link(entry['searchParam']);
    final isConditional = dependencies.isNotEmpty || criteria != null;
    final hasStaticOptions = entry['staticDropDownValues'] is List;
    Future<Map<String, String>> readOptions(Map<String, String> values) async {
      var endpoint = optionApi;
      if (endpoint != null) {
        for (final field in dependencies) {
          endpoint = endpoint!.replaceAll(
            '{$field}',
            Uri.encodeComponent(values[field] ?? ''),
          );
        }
      }
      final Object? rawOptions;
      try {
        rawOptions = optionApi == null
            ? entry['staticDropDownValues']
            : await _getRecordList(bearerToken, endpoint!);
      } on AppException catch (error) {
        if (error.statusCode == 401) onUnauthorized?.call();
        rethrow;
      }
      if (optionApi != null && rawOptions == null) {
        throw const AppException('The server returned invalid filter options.');
      }
      final options = <String, String>{};
      if (rawOptions is List) {
        for (final option in rawOptions) {
          if (option is Map) {
            final resolved = dropdownOptionFromRow(
              option,
              field: field,
              dropdownCode: _link(entry['dropdownCode']),
              dropdownValue: _link(entry['dropdownValue']),
            );
            if (resolved != null) {
              options[resolved.value] = resolved.label;
            }
          } else if (option != null && option.toString().trim().isNotEmpty) {
            final value = option.toString();
            options[value] = value;
          }
        }
      }
      return options;
    }

    Map<String, String> optionsFrom(List? rows) {
      final options = <String, String>{};
      for (final row in rows ?? const []) {
        if (row is Map) {
          final option = dropdownOptionFromRow(row,
              field: field,
              dropdownCode: _link(entry['dropdownCode']),
              dropdownValue: _link(entry['dropdownValue']));
          if (option != null) options[option.value] = option.label;
        } else if (row != null && '$row'.trim().isNotEmpty) {
          options['$row'] = '$row';
        }
      }
      return options;
    }

    // {api}&{searchParam}={text} (or ?{searchParam}= when the api has no
    // query). One request: the reply is the options.
    Future<Map<String, String>> searchOptions(String text) async {
      final separator = optionApi!.contains('?') ? '&' : '?';
      final path =
          '$optionApi$separator${Uri.encodeQueryComponent(searchParam!)}'
          '=${Uri.encodeQueryComponent(text)}';
      try {
        return optionsFrom(
            findRecordList(await _get(bearerToken, path, operation: 'search')));
      } on AppException catch (error) {
        if (error.statusCode == 401) onUnauthorized?.call();
        rethrow;
      }
    }

    return SearchFilterField(
      searchOptions: isDropdown && optionApi != null && searchParam != null
          ? searchOptions
          : null,
      field: field,
      label: entry['displayName']?.toString().trim() ?? field,
      placeholder: entry['placeholder']?.toString(),
      options: fieldType == 'radiobutton'
          ? {
              if (radioValues is List)
                for (final choice in radioValues.whereType<Map>())
                  if (_link(choice['radioValue']) case final value?)
                    value: choice['displayName']?.toString() ?? value,
            }
          // Static choices do not need to be reloaded when another field
          // changes. Keeping them as `options` also lets repeatable-group
          // children render them as dropdowns.
          : isDropdown && (hasStaticOptions || !isConditional)
              ? await readOptions(const {})
              : null,
      loadOptions:
          isDropdown && isConditional && !hasStaticOptions ? readOptions : null,
      dependencies: dependencies,
      visibilityCriteria: criteria,
      // Only `quickSearchFilter: true` is inline; everything else (including
      // fields the backend adds later) goes in the Filters box.
      quickSearch: [entry['quickSearchFilter'], entry['quickSearch']]
          .any((v) => v == true || v?.toString().toLowerCase() == 'true'),
      kind: fieldType.contains('date')
          ? SearchFieldKind.date
          : fieldType.contains('number') ||
                  fieldType.contains('numeric') ||
                  fieldType.contains('integer') ||
                  fieldType.contains('decimal')
              ? SearchFieldKind.number
              : SearchFieldKind.text,
      minLength: int.tryParse('${_formRules(entry)['minSize'] ?? ''}') ?? 1,
    );
  }

  @override
  Future<ModuleRecordForm> loadCreateForm(
    String bearerToken,
    AdminModuleConfiguration configuration, {
    Map<String, dynamic>? record,
    AdminRowAction? rowAction,
    bool preferConfiguredSubmit = false,
    String? dashboardRecordId,
  }) async {
    final isEditing = record != null;
    final readOnly = rowAction?.isView == true;
    final action = rowAction?.definition ??
        (isEditing
            ? configuration.rowAction('edit') ??
                configuration.rowAction('update')
            : configuration.createAction);
    final blueprintTemplate = _link(blueprintLinkOf(action));
    const noForm =
        AppException('This table has no form configured for this action.');
    if (blueprintTemplate == null) throw noForm;
    final (payload, _) = await _byRecordKey(
      (key) => record == null
          ? blueprintTemplate
          : configuration.recordEndpoint(blueprintTemplate, record,
              actionMappings: action?['mappings'], prefer: key),
      noForm,
      (blueprintApi) => _getBlueprint(bearerToken, blueprintApi,
          operation: 'load the record form'),
    );
    if (payload is! Map) {
      throw const AppException('The server returned an invalid record form.');
    }
    final blueprint = {
      ...payload,
      if (payload['data'] is Map) ...(payload['data'] as Map),
    };
    final form = (readOnly
            ? blueprint['viewForm']
            : isEditing
                ? blueprint['editForm']
                : blueprint['createForm']) ??
        blueprint['editForm'] ??
        blueprint['formFields'] ??
        blueprint['form'] ??
        blueprint['fields'];
    final fields = form is Map ? form['fields'] ?? form['formFields'] : form;
    final entries = fields is List
        ? fields.whereType<Map>().where((entry) =>
            entry['field'] is String &&
            (entry['field'] as String).trim().isNotEmpty &&
            entry['display'] != false)
        : const <Map>[];
    bool isGroup(Map entry) => const {'repeatablegroup', 'nonrepeatablegroup'}
        .contains(entry['fieldType']?.toString().trim().toLowerCase());
    Map? initialRecord = record;
    final formConfig = form is Map ? form : const {};
    final dataApi = _link(blueprint['dataApi']) ??
        _link(formConfig['dataApi']) ??
        _link(action?['dataApi']);
    final mappings =
        blueprint['mappings'] ?? formConfig['mappings'] ?? action?['mappings'];
    String? recordDataPath;
    // The id the record was found by, so saving uses the same one.
    var recordKey = RecordKey.variantId;
    if (record != null && dataApi != null) {
      final (details, found) = await _byRecordKey(
        (key) => dashboardRecordId != null
            ? dashboardRecordPath(dataApi, dashboardRecordId)
            : configuration.recordEndpoint(dataApi, record,
                actionMappings: mappings, prefer: key, appendId: true),
        const AppException('The selected record has no configured ID.'),
        (path) async {
          recordDataPath = path;
          return _get(bearerToken, path, operation: 'load the record');
        },
      );
      recordKey = found;
      if (details is! Map) {
        throw const AppException('The server returned an invalid record.');
      }
      initialRecord = {
        ...record,
        ...(details['data'] is Map ? details['data'] as Map : details)
      };
    } else if (record == null &&
        dataApi != null &&
        !hasRecordPlaceholder(dataApi)) {
      final reply =
          await _get(bearerToken, dataApi, operation: 'load the form data');
      initialRecord = pickPrefill(
        reply,
        fields: {
          for (final entry in entries) entry['field'] as String,
        },
        groups: {
          for (final entry in entries.where(isGroup))
            entry['field'] as String: {
              for (final child in entry['childFields'] is List
                  ? (entry['childFields'] as List).whereType<Map>()
                  : const <Map>[])
                if (_link(child['field']) case final name?) name,
            },
        },
      );
      if (initialRecord.isEmpty) initialRecord = null;
    }
    final reusesProductEditForm = !isEditing &&
        configuration.item.isProductManagement &&
        !configuration.actions.contains(action);
    const optionalProductCreateFields = {
      'lifeStage',
      'breedSize',
      'productDetails',
      'hsnCode',
    };
    final inputs = await Future.wait([
      for (final entry in entries)
        // `editable: false` fields are read-only inputs in the form.
        if (!isGroup(entry))
          _loadFormField(
            bearerToken,
            entry,
            initialRecord?[entry['field']],
            optionalForCreate: reusesProductEditForm &&
                optionalProductCreateFields.contains(entry['field']),
            readOnly: !readOnly && entry['editable'] == false,
          ),
    ]);
    final groups = await Future.wait([
      for (final entry in entries.where(isGroup))
        if (readOnly ||
            entry['editable'] != false ||
            initialRecord?[entry['field']] is List &&
                (initialRecord![entry['field']] as List).isNotEmpty ||
            initialRecord?[entry['field']] is Map)
          _loadFormGroup(bearerToken, entry, initialRecord?[entry['field']],
              isSingle: entry['fieldType']?.toString().trim().toLowerCase() ==
                  'nonrepeatablegroup'),
    ]);
    final isTransferReceipt = initialRecord?['transferNo'] != null &&
        groups.any((group) => group.isTransferReceipt);
    const transferFields = {
      'transferNo': 'Transfer number',
      'fromLocation': 'From location',
      'toLocation': 'To location',
      'status': 'Status',
      'id': 'Transfer ID',
    };
    // The form's `detailFields` ([{field, displayName}]) decide what the
    // details panel shows; a transfer receipt has a default list.
    final detailSpec = blueprint['detailFields'] ?? formConfig['detailFields'];
    final detailFields = detailSpec is List
        ? {
            for (final entry in detailSpec.whereType<Map>())
              if (_link(entry['field']) case final field?)
                field: _link(entry['displayName']) ?? field,
          }
        : isTransferReceipt
            ? transferFields
            : const <String, String>{};
    final details = {
      for (final field in detailFields.entries)
        if (initialRecord?[field.key] case final value?)
          if (!inputs.any((input) => input.input.field == field.key))
            field.value: value.toString(),
    };
    if (inputs.isEmpty && groups.isEmpty && details.isEmpty) {
      throw const AppException('The form has no editable fields configured.');
    }
    final displayOnly = readOnly ||
        inputs.every((field) => field.readOnly) &&
            groups.every((group) => group.readOnly);
    final explicitMethod = (_link(blueprint['updateMethod']) ??
            _link(formConfig['updateMethod']) ??
            _link(action?['updateMethod']))
        ?.toUpperCase();
    final writeMethod = explicitMethod ??
        (action == null ? null : AdminRowAction(action).explicitMethod);
    final hasWriteMethod = const {'POST', 'PUT', 'PATCH'}.contains(writeMethod);
    final updateApi = _link(blueprint['updateApi']) ??
        _link(formConfig['updateApi']) ??
        _link(action?['updateApi']);
    final rowCreateApi =
        rowAction != null && (!rowAction.isEdit || preferConfiguredSubmit)
            ? _link(blueprint['createApi']) ??
                _link(formConfig['createApi']) ??
                _link(action?['createApi'])
            : null;
    final editAction = action != null && AdminRowAction(action).isEdit;
    final writeTemplate = updateApi ?? rowCreateApi;
    final createsOnRow = rowCreateApi != null && updateApi == null;
    final String? saveApi;
    if (record == null) {
      saveApi = _link(blueprint['createApi']) ??
          _link(formConfig['createApi']) ??
          _link(action?['createApi']) ??
          _link(configuration.blueprint['createApi']) ??
          _link(configuration.item.createApi);
    } else if (displayOnly) {
      saveApi = null;
    } else if (editAction &&
        (!preferConfiguredSubmit || writeTemplate == null)) {
      saveApi = recordDataPath;
    } else if (writeTemplate != null) {
      saveApi = dashboardRecordId != null
          ? dashboardRecordPath(writeTemplate, dashboardRecordId)
          : configuration.recordEndpoint(writeTemplate, record,
              actionMappings: mappings, prefer: recordKey);
    } else {
      saveApi = hasWriteMethod ? recordDataPath : null;
    }
    final createTemplate = record == null ? saveApi : null;
    final deleteApi =
        _link(blueprint['deleteApi']) ?? _link(formConfig['deleteApi']);
    return ModuleRecordForm(
      fields: inputs,
      groups: groups,
      details: details,
      detailsTitle: _link(blueprint['detailsTitle']) ??
          _link(formConfig['detailsTitle']) ??
          (isTransferReceipt ? 'Transfer details' : 'Record details'),
      // Any file field, top level or in a group, needs multipart. Otherwise
      // the form's `multipart` flag decides (product management: on).
      multipart: !displayOnly &&
          (inputs.any((field) => field.isFile) ||
              groups
                  .any((group) => group.fields.any((field) => field.isFile)) ||
              switch (blueprint['multipart'] ?? formConfig['multipart']) {
                final bool flag => flag,
                _ => configuration.item.isProductManagement,
              }),
      deleteRow: displayOnly || deleteApi == null
          ? null
          : (row) async {
              final path = configuration.recordEndpoint(
                  deleteApi, Map<String, dynamic>.from(row),
                  actionMappings: mappings, appendId: true);
              final uri = path == null ? null : _backendUri(path);
              if (uri == null) {
                throw const AppException(
                    'This row has no identifier to delete it by.');
              }
              _checkWrite(await _request(bearerToken, uri, method: 'DELETE'),
                  'delete the row');
            },
      showResetButton: blueprint['resetButton'] == true,
      readOnly: displayOnly,
      // Updates are PATCH (the record URL rejects POST with 405).
      method: !isEditing
          ? 'POST'
          : editAction &&
                  !(preferConfiguredSubmit && (hasWriteMethod || createsOnRow))
              ? 'PATCH'
              : hasWriteMethod
                  ? writeMethod!
                  : (createsOnRow ? 'POST' : 'PUT'),
      createApi: saveApi,
      resolveCreateApi: createTemplate != null
          ? (values) => configuration.recordEndpoint(
                createTemplate,
                values,
                actionMappings: mappings,
              )
          : null,
    );
  }

  Future<ModuleFormField> _loadFormField(
    String bearerToken,
    Map entry,
    Object? value, {
    bool optionalForCreate = false,
    bool readOnly = false,
  }) async {
    final validation = _formRules(entry);
    final fieldType = entry['fieldType']?.toString().trim().toLowerCase() ?? '';
    final input = await _loadSearchField(bearerToken, entry);
    final isFile = fieldType == 'fileupload';
    final defaultHsn = optionalForCreate &&
        input.field == 'hsnCode' &&
        _link(validation['pattern']) == null;
    // Dropdown values may arrive as objects: use their dropdownCode.
    final raw = value is Map
        ? value[_link(entry['dropdownCode']) ?? 'code'] ??
            value['id'] ??
            value['value']
        : value;
    final fallback = validation['default'] ?? entry['default'];
    final initialValue = isFile
        ? null
        : fieldType == 'checkbox'
            ? '${isChecked(raw ?? fallback)}'
            // A read-only value is shown formatted (dates, objects, lists).
            : readOnly && raw != null && input.options == null
                ? formatCellValue(raw)
                : (raw ?? fallback)?.toString();
    return ModuleFormField(
      readOnly: readOnly,
      initialRaw: readOnly ? value : null,
      initialFiles: isFile ? imageUrlsIn(value) ?? const [] : const [],
      input: input,
      isRadio: fieldType == 'radiobutton',
      fieldType: fieldType,
      allowedValues: _link(validation['allowValues']),
      maxValueField: _link(validation['maxValueField']),
      multipleFiles: validation['multiple'] == true,
      maxFileBytes: fieldType == 'fileupload'
          ? _uploadLimit(validation['maxSize'])
          : null,
      // The rules decide; discountPercent is a percentage by default.
      isPercentage: switch (validation['percentage']) {
        final bool flag => flag,
        _ => fieldType == 'percentage' || input.field == 'discountPercent',
      },
      helperText: _link(entry['toolTip']) == input.label
          ? null
          : _link(entry['toolTip']),
      isRequired: !optionalForCreate &&
          (validation['mandatory'] == true || entry['required'] == true),
      // The rules' pattern; a product's HSN code on Create has a default.
      pattern: _link(validation['pattern']) ??
          (defaultHsn ? r'^\d{4}(?:\d{2}){0,2}$' : null),
      patternMessage: _link(validation['patternMessage']) ??
          (defaultHsn ? 'Enter a 4, 6, or 8 digit HSN code.' : null),
      initialValue:
          input.options == null || input.options!.containsKey(initialValue)
              ? initialValue
              : null,
      // The default HSN pattern allows 4, 6 or 8 digits whatever the Edit
      // form's minSize says.
      minLength: defaultHsn
          ? null
          : int.tryParse(validation['minSize']?.toString() ?? ''),
      maxLength: int.tryParse(validation['maxSize']?.toString() ?? ''),
    );
  }

  int? _uploadLimit(Object? value) {
    final match = RegExp(r'^(\d+)\s*(B|KB|MB)?$', caseSensitive: false)
        .firstMatch(value?.toString().trim() ?? '');
    if (match == null) return null;
    final factor = switch (match[2]?.toUpperCase()) {
      'MB' => 1024 * 1024,
      'KB' => 1024,
      _ => 1,
    };
    return int.parse(match[1]!) * factor;
  }

  Map _formRules(Map entry) {
    final rules = entry['rules'];
    final rule = rules is List ? rules.whereType<Map>().firstOrNull : rules;
    return rule is Map ? rule : entry;
  }

  Future<SearchFilterField> _loadFormDetailField(
          String bearerToken, Map entry) =>
      // The saved value can be shown even if its option API is unavailable.
      _loadSearchField(bearerToken, {...entry, 'api': null});

  Future<ModuleFormGroup> _loadFormGroup(
      String bearerToken, Map entry, Object? value,
      {bool isSingle = false}) async {
    final rules = _formRules(entry);
    final readOnly = entry['editable'] == false;
    final rawChildren = entry['childFields'];
    final children = rawChildren is List
        ? rawChildren.whereType<Map>().where((child) =>
            _link(child['field']) != null && child['display'] != false)
        : const <Map>[];
    final fields = await Future.wait([
      for (final child in children)
        if (!readOnly && child['editable'] != false)
          _loadFormField(bearerToken, child, null),
    ]);
    final detailFields = await Future.wait([
      for (final child in children)
        if (readOnly || child['editable'] == false)
          _loadFormDetailField(bearerToken, child),
    ]);
    return ModuleFormGroup(
      input: await _loadSearchField(bearerToken, entry),
      fields: fields,
      detailFields: detailFields,
      readOnly: readOnly,
      isSingle: isSingle,
      initialRows: [
        if (value is List)
          for (final row in value.whereType<Map>())
            Map<String, Object?>.from(row)
        else if (value is Map)
          Map<String, Object?>.from(value),
      ],
      addLabel: _link(entry['addButtonLabel']) ?? 'Add row',
      helperText: _link(entry['toolTip']),
      minItems: isSingle
          ? 1
          : int.tryParse('${rules['minItems']}') ??
              (rules['mandatory'] == true ? 1 : 0),
      maxItems: isSingle ? 1 : int.tryParse('${rules['maxItems']}'),
      uniqueBy: _link(rules['uniqueBy']),
      uniqueTogether: (_link(rules['uniqueTogether']) ?? '')
          .split(',')
          .map((field) => field.trim())
          .where((field) => field.isNotEmpty)
          .toList(),
      singleTrueField: _link(rules['singleTrueField']),
    );
  }

  @override
  Future<void> createRecord(
    String bearerToken,
    ModuleRecordForm form,
    Map<String, Object?> values,
  ) async {
    final resolveEndpoint = form.resolveCreateApi;
    final endpoint =
        resolveEndpoint == null ? form.createApi : resolveEndpoint(values);
    if (resolveEndpoint != null && endpoint == null) {
      throw const AppException(
          'Enter the record identifier required by the Create endpoint.');
    }
    final uri = endpoint == null ? null : _backendUri(endpoint);
    if (uri == null || !const {'POST', 'PUT', 'PATCH'}.contains(form.method)) {
      throw const AppException('The form has no valid Save endpoint.');
    }
    // Any fileUpload field (top level or in a group): always multipart,
    // even when no new file was picked.
    final response = form.multipart || form.hasFiles
        ? await _sendMultipart(
            bearerToken, uri, form.method, buildMultipartPayload(form, values))
        : await _request(bearerToken, uri,
            method: form.method, jsonBody: buildJsonPayload(form, values));
    _checkWrite(response, 'save record');
    await _saveFileReply(response);
  }

  /// Some Save endpoints (such as Generate CSV) reply with a file instead of
  /// JSON: hand it to the platform's save/download flow.
  Future<void> _saveFileReply(http.Response response) async {
    final type = response.headers['content-type'] ?? '';
    final disposition = response.headers['content-disposition'] ?? '';
    final isFile = disposition.toLowerCase().contains('attachment') ||
        (type.isNotEmpty && !type.toLowerCase().contains('json'));
    if (!isFile || response.bodyBytes.isEmpty) return;
    final named = RegExp(r'''filename\*?=(?:UTF-8'')?"?([^";]+)"?''',
            caseSensitive: false)
        .firstMatch(disposition)
        ?.group(1);
    final fileName = named == null
        ? (type.contains('csv') ? 'download.csv' : 'download')
        : Uri.decodeComponent(named.trim());
    await FilePicker.saveFile(
      fileName: fileName,
      bytes: response.bodyBytes,
      mimeType: type.isEmpty ? 'application/octet-stream' : type.split(';').first,
    );
  }

  Future<http.Response> _sendMultipart(
    String bearerToken,
    Uri uri,
    String method,
    MultipartPayload payload,
  ) {
    final request = http.MultipartRequest(method, uri)
      ..followRedirects = false
      ..headers['Accept'] = 'application/json'
      ..headers['Authorization'] = 'Bearer $bearerToken';
    final seen = <String>{};
    for (final (name, value) in payload.fields) {
      // http's `fields` map cannot repeat a name; repeated parts (such as
      // one `removeImages` per URL) go as string parts instead.
      if (seen.add(name) && name != 'removeImages') {
        request.fields[name] = value;
      } else {
        request.files.add(http.MultipartFile.fromString(name, value));
      }
    }
    for (final (name, file) in payload.files) {
      request.files.add(http.MultipartFile.fromBytes(
        name,
        file.bytes,
        filename: file.name,
        contentType: MediaType.parse(file.contentType),
      ));
    }
    return _client
        .send(request)
        .then(http.Response.fromStream)
        .then((response) {
      reportStatus(response.statusCode);
      return response;
      // Uploads can make the server generate a file (e.g. a CSV): allow
      // longer than ordinary requests.
    }).timeout(const Duration(minutes: 2));
  }

  @override
  Future<void> deleteRecord(
    String bearerToken,
    AdminModuleConfiguration configuration,
    Map<String, dynamic> record, {
    AdminRowAction? rowAction,
  }) async {
    final definition =
        configuration.rowAction('delete') ?? configuration.rowAction('remove');
    final action =
        rowAction ?? (definition == null ? null : AdminRowAction(definition));
    if (action == null || !action.isDelete) {
      throw const AppException('This row has no configured Delete action.');
    }
    await runRowAction(bearerToken, configuration, record, action);
  }

  @override
  Future<void> runRowAction(
    String bearerToken,
    AdminModuleConfiguration configuration,
    Map<String, dynamic> record,
    AdminRowAction action,
  ) async {
    final method = action.method;
    final template = action.endpoint;
    const missing = AppException(
        'The action endpoint, method, or record identifier is missing.');
    if (template == null ||
        method == null ||
        !const {'POST', 'PUT', 'PATCH', 'DELETE'}.contains(method)) {
      throw missing;
    }
    final payload = action.definition['payload'];
    final mappings = action.definition['payloadMapping'];
    final body = <String, Object?>{
      if (payload is Map) ...Map<String, Object?>.from(payload),
    };
    if (mappings is Map) {
      for (final entry in mappings.entries) {
        final name = entry.key;
        final field = entry.value;
        final value =
            field is String ? configuration.recordValue(record, field) : null;
        if (name is! String || value == null) {
          throw const AppException(
              'The selected record is missing a required action value.');
        }
        body[name] = value;
      }
    }
    await _byRecordKey(
      (key) => configuration.recordEndpoint(template, record,
          actionMappings: action.definition['mappings'],
          prefer: key,
          appendId: method == 'DELETE'),
      missing,
      (path) async {
        final uri = _backendUri(path);
        if (uri == null) throw missing;
        final response = await _request(
          bearerToken,
          uri,
          method: method,
          jsonBody: body.isEmpty ? null : body,
        );
        _checkWrite(response, 'run ${action.label}');
      },
    );
  }

  @override
  Future<String> runSelectionAction(
    String bearerToken,
    AdminModuleConfiguration configuration,
    AdminRowAction action,
    List<Map<String, dynamic>> records,
  ) async {
    final method = selectionMethods[action.definition['method']];
    final api = action.args.firstOrNull;
    final uri = api == null ? null : _backendUri(api);
    if (method == null || uri == null) {
      throw AppException('${action.label} has no endpoint.');
    }
    final ids = [
      for (final record in records) configuration.recordIdOf(record)
    ];
    if (ids.any((id) => id == null)) {
      throw const AppException('A selected row has no id.');
    }
    final response =
        await _request(bearerToken, uri, method: 'POST', jsonBody: {
      // The backend takes numeric ids, like the web admin's Number(id).
      method.bodyKey: [for (final id in ids) num.tryParse('$id') ?? id],
    });
    _checkWrite(response, 'run ${action.label}');
    Object? reply;
    try {
      final raw = utf8.decode(response.bodyBytes, allowMalformed: true);
      if (raw.trim().isNotEmpty) reply = jsonDecode(raw);
    } on FormatException {
      // No JSON reply: the summary counts nothing.
    }
    return method.summary(records.length, reply is Map ? reply : const {});
  }

  @override
  Future<AdminModuleData> loadRecordDetails(
    String bearerToken,
    AdminModuleConfiguration configuration,
    Map<String, dynamic> record, {
    AdminRowAction? rowAction,
  }) async {
    final action = rowAction?.definition ?? configuration.rowAction('view');
    final template = _link(action?['dataApi']) ?? rowAction?.endpoint;
    const missing =
        AppException('The View endpoint or record identifier is missing.');
    if (template == null) throw missing;
    final (payload, _) = await _byRecordKey(
      (key) => configuration.recordEndpoint(template, record,
          actionMappings: action?['mappings'], prefer: key, appendId: true),
      missing,
      (path) => _get(bearerToken, path, operation: 'load details'),
    );
    // A detail record can itself contain `items` and `payments` arrays. Those
    // are fields of the selected order, not a response collection. Only use
    // explicit record-list envelopes here, otherwise a walk-in bill becomes
    // its first line item and loses all of the order information.
    List? detailList(Object? value) {
      if (value is List) return value;
      if (value is! Map) return null;
      for (final key in const ['records', 'content', 'rows', 'results']) {
        if (value[key] is List) return value[key] as List;
      }
      final data = value['data'];
      if (data is List) return data;
      if (data is Map) {
        for (final key in const ['records', 'content', 'rows', 'results']) {
          if (data[key] is List) return data[key] as List;
        }
      }
      return null;
    }

    final list = detailList(payload);
    final details = list == null && payload is Map
        ? payload['data'] is Map
            ? payload['data']
            : payload
        : null;
    if (list == null && details is! Map ||
        list != null && list.any((row) => row is! Map)) {
      throw const AppException('The server returned invalid record details.');
    }
    final rows = list == null
        ? [
            {...record, ...Map<String, dynamic>.from(details as Map)}
          ]
        : list
            .cast<Map>()
            .map(Map<String, dynamic>.from)
            .toList(growable: false);
    final grid = action?['dataGrid'] ?? configuration.blueprint['dataGrid'];
    final columns = [
      if (grid is List)
        for (final entry in grid.whereType<Map>())
          if (entry['field'] case final String field
              when entry['display'] != false)
            AdminModuleColumn(
              field,
              entry['displayName']?.toString() ?? field,
              isImage: _isImageColumn(entry),
              showOnMobile: blueprintFlag(entry['mobileDisplay']) != false,
              mobileDisplay: blueprintFlag(entry['mobileDisplay']),
            ),
    ];
    if (grid is! List) {
      columns.addAll([
        for (final field in rows.expand((row) => row.keys).toSet())
          AdminModuleColumn(field, field,
              isImage: ProductImagePaths.isImageField(field)),
      ]);
    }
    for (final row in rows) {
      for (final column in columns.where((column) => column.isImage)) {
        row[column.field] = configuration.item.isProductManagement
            ? _productImageSource(row, column.field)
            : ProductImagePaths.fromValue(_fieldValue(row, column.field));
      }
    }
    return AdminModuleData(columns: columns, records: rows);
  }

  /// Throws the server's error for a failed write, read in the contract's
  /// order: detail, detail[].msg, errorMessages, message, else
  /// "Request failed (status)".
  void _checkWrite(http.Response response, String operation) {
    final status = response.statusCode;
    if (status >= 200 && status < 300) return;
    Object? body;
    try {
      final raw = utf8.decode(response.bodyBytes, allowMalformed: true);
      if (raw.trim().isNotEmpty) body = jsonDecode(raw);
    } on FormatException {
      // No JSON error body: the status-based message is used.
    }
    throw AppException(extractErrorMessage(body, status), status);
  }

  Future<MenuItem> _resolveMenuItem(
    String bearerToken,
    MenuItem item,
    String? parentCode,
  ) async {
    final menu = await _getMenuItems(bearerToken);
    final siblings = parentCode == null
        ? menu
        : menu
            .where((parent) => parent.code == parentCode)
            .firstOrNull
            ?.children;
    return siblings?.where((entry) => entry.code == item.code).firstOrNull ??
        item;
  }

  String? _link(Object? value) {
    if (value is! String) return null;
    final link = value.trim();
    return link.isEmpty || link == 'string' ? null : link;
  }

  Future<List<dynamic>?> _getRecordList(
    String bearerToken,
    String path, {
    Map<String, String> query = const {},
  }) {
    final uri = _backendUri(path);
    if (uri == null) {
      throw const AppException('The menu has an invalid data endpoint.');
    }
    final start = query.isEmpty
        ? uri
        : uri.replace(queryParameters: {...uri.queryParametersAll, ...query});
    return collectRecords(start, (page) async {
      final response = await _request(bearerToken, page);
      return (
        body: response.statusCode == 204 ? const [] : _responseBody(response),
        headers: response.headers,
      );
    });
  }

  Uri? _backendUri(String path) {
    final base = Uri.parse(ApiConfig.baseUrl);
    final resolvedPath =
        path.replaceAll('{version}', ApiConfig.platformVersion);
    final endpoint = Uri.tryParse(resolvedPath);
    final uri = endpoint == null ? null : base.resolveUri(endpoint);
    if (uri == null ||
        uri.scheme != base.scheme ||
        uri.host != base.host ||
        uri.port != base.port ||
        uri.userInfo.isNotEmpty ||
        resolvedPath.contains('{') ||
        resolvedPath.contains('}')) {
      return null;
    }
    return uri;
  }

  /// GETs in flight, by token and URL: two widgets asking for the same URL
  /// at once share one request. Nothing is kept once it completes.
  final _inFlight = <String, Future<http.Response>>{};

  Future<http.Response> _request(
    String bearerToken,
    Uri uri, {
    String method = 'GET',
    Map<String, Object?>? jsonBody,
  }) {
    Future<http.Response> send() => (() async {
          final request = http.Request(method, uri)
            ..followRedirects = false
            ..headers['Accept'] = 'application/json'
            ..headers['Authorization'] = 'Bearer $bearerToken';
          if (jsonBody != null) {
            request.headers['Content-Type'] = 'application/json';
            request.body = jsonEncode(jsonBody);
          }
          final response =
              await http.Response.fromStream(await _client.send(request));
          reportStatus(response.statusCode);
          return response;
        })()
            .timeout(const Duration(seconds: 30));
    if (method != 'GET' || jsonBody != null) return send();
    final key = '$bearerToken $uri';
    // A block body: returning the removed future would make the request
    // wait for itself.
    return _inFlight[key] ??= send().whenComplete(() {
      _inFlight.remove(key);
    });
  }

  /// Sends a request naming a record, trying each id the record can be
  /// named by (variant id first, then UPC; see
  /// [AdminModuleConfiguration.recordEndpoints]). It moves on to the next id
  /// only when the server says the record was not found. Returns the reply
  /// and which id worked; throws [missing] when no path can be built.
  Future<(T, RecordKey)> _byRecordKey<T>(
    String? Function(RecordKey key) pathFor,
    AppException missing,
    Future<T> Function(String path) send,
  ) async {
    final tried = <String>{};
    AppException? notFound;
    for (final key in RecordKey.values) {
      final path = pathFor(key);
      if (path == null || !tried.add(path)) continue;
      try {
        return (await send(path), key);
      } on AppException catch (error) {
        if (!_isNotFound(error)) rethrow;
        notFound = error;
      }
    }
    throw notFound ?? missing;
  }

  static bool _isNotFound(AppException error) =>
      error.statusCode == 404 ||
      error.message.toLowerCase().contains('not found');

  /// GETs a blueprint, trying [blueprintPathCandidates] in order: the next
  /// one only when the server answers 404.
  Future<Object?> _getBlueprint(String bearerToken, String path,
      {String operation = 'load the layout'}) async {
    final candidates = blueprintPathCandidates(path);
    for (final (index, candidate) in candidates.indexed) {
      try {
        return await _get(bearerToken, candidate, operation: operation);
      } on AppException catch (error) {
        if (error.statusCode != 404 || index == candidates.length - 1) {
          rethrow;
        }
      }
    }
    throw StateError('unreachable');
  }

  Future<Object?> _get(
    String bearerToken,
    String path, {
    Map<String, String> query = const {},
    String? fallbackOnNotFound,
    String operation = 'load menu data',
  }) async {
    final uri = _backendUri(path);
    if (uri == null) {
      throw const AppException('The menu has an invalid data endpoint.');
    }
    final response = await _request(
      bearerToken,
      query.isEmpty
          ? uri
          : uri.replace(queryParameters: {...uri.queryParameters, ...query}),
    );
    if (response.statusCode == 204) return const [];
    if (response.statusCode == 404 && fallbackOnNotFound != null) {
      return _get(
        bearerToken,
        fallbackOnNotFound,
        query: query,
        operation: operation,
      );
    }
    return _responseBody(response);
  }

  Object? _responseBody(http.Response response) {
    final status = response.statusCode;
    final success = status >= 200 && status < 300;
    Object? body;
    try {
      final raw = utf8.decode(response.bodyBytes);
      if (raw.trim().isNotEmpty) body = jsonDecode(raw);
    } on FormatException {
      if (success) {
        throw const AppException('The server returned invalid JSON.');
      }
    }
    if (!success) throw AppException(extractErrorMessage(body, status), status);
    return body;
  }
}

/// Server image URLs held by a file field: a URL string or a list of them.
/// Null when the field holds newly picked files (or nothing usable).
