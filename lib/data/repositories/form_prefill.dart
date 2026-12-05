/// Prefill for a form that has a dataApi but no record id (e.g. a Transfer
/// form filled from the transfer cart): which parts of the reply fill which
/// fields.
library;

Map<String, Object?>? _asMap(Object? value) =>
    value is Map ? Map<String, Object?>.from(value) : null;

/// Top-level values come from whichever object (the body, `data`, `record`,
/// or a single `records[0]`) has the most of the form's field names.
///
/// Each group field takes the list stored under its own name; otherwise the
/// list whose rows share the most child field names (nested object values
/// lifted up one level); otherwise the only list in the reply.
Map<String, Object?> pickPrefill(
  Object? reply, {
  required Set<String> fields,
  Map<String, Set<String>> groups = const {},
}) {
  final candidates = <Map<String, Object?>>[];
  void addCandidate(Object? value) {
    final map = _asMap(value);
    if (map != null) candidates.add(map);
    if (map?['records'] case final List records when records.length == 1) {
      if (_asMap(records.single) case final single?) candidates.add(single);
    }
  }

  addCandidate(reply);
  final root = _asMap(reply);
  if (root != null) {
    addCandidate(root['data']);
    addCandidate(root['record']);
  }
  if (reply is List && reply.length == 1) addCandidate(reply.single);

  int score(Map<String, Object?> map) =>
      map.keys.where((key) => fields.contains(key)).length;
  Map<String, Object?> top = const {};
  var best = 0;
  for (final candidate in candidates) {
    final points = score(candidate);
    if (points > best) {
      best = points;
      top = candidate;
    }
  }

  final lists = <List>[];
  void collectLists(Object? node, int depth) {
    if (depth > 4) return;
    if (node is List) {
      if (node.any((row) => row is Map)) lists.add(node);
      for (final item in node) {
        collectLists(item, depth + 1);
      }
    } else if (node is Map) {
      for (final value in node.values) {
        collectLists(value, depth + 1);
      }
    }
  }

  collectLists(reply, 0);

  final result = <String, Object?>{...top};
  for (final MapEntry(key: group, value: children) in groups.entries) {
    final own = top[group] ?? root?[group];
    if (own is List) {
      result[group] = own;
      continue;
    }
    List<Map<String, Object?>>? bestRows;
    var bestScore = 0;
    for (final list in lists) {
      final rows = [
        for (final row in list)
          if (row is Map) liftNested(Map<String, Object?>.from(row)),
      ];
      final points = rows.isEmpty
          ? 0
          : rows.first.keys.where((key) => children.contains(key)).length;
      if (points > bestScore) {
        bestScore = points;
        bestRows = rows;
      }
    }
    if (bestRows != null) {
      result[group] = bestRows;
    } else if (lists.length == 1) {
      result[group] = [
        for (final row in lists.single)
          if (row is Map) Map<String, Object?>.from(row),
      ];
    }
  }
  return result;
}

/// A row with its nested objects' values lifted up one level (the row's own
/// values win): `{qty: 2, variant: {upc: '1'}}` → `{qty: 2, upc: '1', …}`.
Map<String, Object?> liftNested(Map<String, Object?> row) => {
      for (final value in row.values)
        if (value is Map)
          for (final entry in value.entries) '${entry.key}': entry.value,
      ...row,
    };
