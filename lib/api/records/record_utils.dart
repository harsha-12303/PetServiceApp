import 'dart:convert';

/// Batch size for the typed record API. Pages start at 0.
const pageSize = 24;

/// Recognizes the list envelopes used by blueprint and catalogue endpoints.
List<dynamic>? findRecordList(Object? payload) {
  if (payload is List) return payload;
  if (payload is! Map) return null;
  for (final key in const [
    'records',
    'content',
    'items',
    'rows',
    'results',
    'data'
  ]) {
    final rows = findRecordList(payload[key]);
    if (rows != null) return rows;
  }
  return null;
}

typedef RecordBatch = ({Object? body, Map<String, String> headers});

/// Reads a complete list for a scrolling screen. Follow-up requests keep
/// the endpoint's original filters and size, with only the page incremented.
Future<List<dynamic>?> collectRecords(
  Uri endpoint,
  Future<RecordBatch> Function(Uri) fetch,
) async {
  final rows = <dynamic>[];
  final seenBatches = <String>{};
  final query = endpoint.queryParametersAll;
  final firstPage = _positiveInt(endpoint.queryParameters['page']) ?? 0;
  final requestedSize = _positiveInt(endpoint.queryParameters['size']);
  int? total;
  int? totalPages;
  int? initialOffset;
  var page = firstPage;
  var uri = endpoint;
  while (true) {
    final batch = await fetch(uri);
    final list = findRecordList(batch.body);
    if (list == null) return null;
    if (list.isEmpty) return rows;

    // Some endpoints accept a page parameter but always serve the same list.
    if (!seenBatches.add(jsonEncode(list))) return rows;
    rows.addAll(list);

    final metadata = _recordPageMetadata(batch.body);
    final totalHeader = batch.headers.entries
        .where((header) => header.key.toLowerCase() == 'x-total-count')
        .firstOrNull;
    total = _positiveInt(totalHeader?.value) ??
        _positiveInt(metadata['totalElements'] ??
            metadata['totalRecords'] ??
            metadata['totalCount'] ??
            metadata['total']) ??
        total;
    totalPages = _positiveInt(metadata['totalPages']) ?? totalPages;
    final reportedSize = _positiveInt(metadata['pageSize'] ?? metadata['size']);
    initialOffset ??=
        firstPage * (reportedSize ?? requestedSize ?? list.length);
    final hasNext = metadata['hasNext'];
    final isLast = metadata['last'];
    final more = switch ((hasNext, isLast, totalPages, total)) {
      (final bool next, _, _, _) => next,
      (_, final bool last, _, _) => !last,
      (_, _, final int pages, _) => page + 1 < pages,
      (_, _, _, final int count) => initialOffset + rows.length < count,
      _ => requestedSize != null &&
          requestedSize > 0 &&
          list.length == requestedSize,
    };
    if (!more) return rows;
    page++;
    uri = endpoint.replace(queryParameters: {...query, 'page': '$page'});
  }
}

int? _positiveInt(Object? value) {
  final parsed = int.tryParse('$value');
  return parsed != null && parsed >= 0 ? parsed : null;
}

Map _recordPageMetadata(Object? body) {
  if (body is! Map) return const {};
  return {
    if (body['data'] is Map) ...(body['data'] as Map),
    if (body['meta'] is Map) ...(body['meta'] as Map),
    if (body['pagination'] is Map) ...(body['pagination'] as Map),
    if (body['page'] is Map) ...(body['page'] as Map),
    ...body,
  };
}

/// A list response is a bare array or `{ "records": [...] }`; anything else
/// is an empty list.
List<Map<String, dynamic>> extractRecords(Object? body) {
  final list = body is List ? body : (body is Map ? body['records'] : null);
  if (list is! List) return [];
  return list.whereType<Map>().map(Map<String, dynamic>.from).toList();
}

/// Unfiltered-list paging, in priority order: `hasNext` → `totalPages` →
/// `total` → a full page.
bool computeHasNext(Object? body, int page, int recordCount) {
  if (body is Map) {
    final hasNext = body['hasNext'];
    if (hasNext is bool) return hasNext;
    final totalPages = _num(body['totalPages']);
    if (totalPages != null) return page + 1 < totalPages;
    final total = _num(body['total']);
    if (total != null) return (page + 1) * pageSize < total;
  }
  return recordCount == pageSize;
}

/// A single-record response may be bare, `[ {...} ]`, `{records: [...]}`,
/// `{record: {...}}` or `{data: {...}}`.
Map<String, dynamic>? unwrapRecord(Object? body) {
  if (body is List) {
    return body.isNotEmpty && body.first is Map
        ? unwrapRecord(body.first)
        : null;
  }
  if (body is! Map) return null;
  final records = body['records'];
  if (records is List) return unwrapRecord(records);
  for (final key in const ['record', 'data']) {
    final inner = body[key];
    if (inner is Map) return Map<String, dynamic>.from(inner);
  }
  return Map<String, dynamic>.from(body);
}

num? _num(Object? v) => v is num ? v : num.tryParse('${v ?? ''}');
