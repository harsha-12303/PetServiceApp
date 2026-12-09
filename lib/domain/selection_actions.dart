/// Header actions with `actionType: "javascript"` run the blueprint's
/// `method` on the checked rows, as in the web admin's selectionActions.ts:
/// the rows' ids are POSTed as `{bodyKey: [ids]}` to the action's
/// `args[0]`, and the reply becomes a one-line summary for the user.
class SelectionMethod {
  const SelectionMethod(this.bodyKey, this.summary);

  /// The request body's key for the ids.
  final String bodyKey;

  /// The summary of [reply] after running on [count] rows.
  final String Function(int count, Map reply) summary;
}

/// The `method`s the blueprint may name, by name.
const selectionMethods = <String, SelectionMethod>{
  // Only READY rows are committed; a refused product's rows come back
  // FAILED with the reason in Issues.
  'approveStagingRows': SelectionMethod('stagingIds', _approveSummary),
  // COMMITTED rows are left as they are.
  'rejectStagingRows': SelectionMethod('stagingIds', _rejectSummary),
};

String _approveSummary(int count, Map reply) {
  final rows = reply['rows'];
  final failed = _count(reply['failed']);
  final skipped = count - (rows is List ? rows.length : 0);
  return _sentence([
    _rows(_count(reply['committed']), 'committed'),
    if (failed > 0) '${_rows(failed, 'failed')} (see Issues)',
    if (skipped > 0) '${_rows(skipped, 'skipped')} (not READY)',
  ]);
}

String _rejectSummary(int count, Map reply) {
  final rejected = _count(reply['rejected']);
  final skipped = count - rejected;
  return _sentence([
    _rows(rejected, 'rejected'),
    if (skipped > 0) '${_rows(skipped, 'skipped')} (already committed)',
  ]);
}

int _count(Object? value) => value is num ? value.toInt() : 0;
String _rows(int n, String what) => '$n row${n == 1 ? '' : 's'} $what';
String _sentence(List<String> parts) => '${parts.join(', ')}.';
