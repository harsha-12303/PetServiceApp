import 'package:flutter_test/flutter_test.dart';
import 'package:petcare_services/domain/entities/models.dart';
import 'package:petcare_services/domain/repositories/admin_module_repository.dart';
import 'package:petcare_services/domain/selection_actions.dart';

void main() {
  test('a javascript action with a known method is a selection action', () {
    const approve = AdminRowAction({
      'action': 'Approve',
      'actionType': 'javascript',
      'method': 'approveStagingRows',
      'args': ['inventory/api/staging-products/commit'],
    });
    expect(approve.isSelectionAction, isTrue);
    expect(approve.args, ['inventory/api/staging-products/commit']);
    const unknown = AdminRowAction(
        {'action': 'X', 'actionType': 'javascript', 'method': 'nope'});
    expect(unknown.isSelectionAction, isFalse);
    const http = AdminRowAction({'action': 'Sync', 'createApi': '/sync'});
    expect(http.isSelectionAction, isFalse);
    expect(http.args, isEmpty);
  });

  test('row ids come from mappings.recordId, else id', () {
    const item = MenuItem(code: 'c', name: 'n');
    const mapped = AdminModuleConfiguration(
        item: item,
        blueprint: {
          'mappings': {'recordId': 'stagingId'}
        },
        actions: []);
    expect(mapped.recordIdOf({'stagingId': 7, 'id': 1}), 7);
    const plain =
        AdminModuleConfiguration(item: item, blueprint: {}, actions: []);
    expect(plain.recordIdOf({'id': 1}), 1);
  });

  test('approve summary: committed, failed, skipped', () {
    final approve = selectionMethods['approveStagingRows']!;
    expect(approve.bodyKey, 'stagingIds');
    expect(
      approve.summary(5, {
        'committed': 2,
        'failed': 1,
        'rows': [{}, {}, {}],
      }),
      '2 rows committed, 1 row failed (see Issues), 2 rows skipped (not READY).',
    );
    expect(approve.summary(1, {'committed': 1, 'rows': [{}]}),
        '1 row committed.');
  });

  test('reject summary: rejected, skipped', () {
    final reject = selectionMethods['rejectStagingRows']!;
    expect(reject.summary(3, {'rejected': 3}), '3 rows rejected.');
    expect(reject.summary(3, {'rejected': 1}),
        '1 row rejected, 2 rows skipped (already committed).');
    expect(reject.summary(1, {}),
        '0 rows rejected, 1 row skipped (already committed).');
  });
}
