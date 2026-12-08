import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:petcare_services/api/records/record_utils.dart';
import 'package:petcare_services/data/repositories/admin_module_repository_impl.dart';
import 'package:petcare_services/domain/entities/models.dart';

void main() {
  test('admin lists load one page at a time and keep active filters', () async {
    final requests = <Uri>[];
    final client = MockClient((request) async {
      requests.add(request.url);
      final page = request.url.queryParameters['page'] ?? '0';
      return http.Response(
        jsonEncode({
          'records': [
            {'id': int.parse(page) + 1}
          ]
        }),
        200,
        headers: {'X-Total-Count': '2'},
      );
    });
    final repository =
        AdminModuleRepositoryImpl((_) async => [], client: client);
    const item = MenuItem(
        code: 'transfers',
        name: 'Transfers',
        dataApi: '/transfers?size=1',
        searchApi: '/transfers');
    final first =
        await repository.load('token', item, filters: {'status': 'RECEIVED'});
    expect(first.records.map((row) => row['id']), [1]);
    expect(first.page, 0);
    expect(first.hasMore, isTrue, reason: '1 of X-Total-Count 2');

    final second = await repository.load('token', item,
        filters: {'status': 'RECEIVED'},
        configuration: first.configuration,
        page: 1);
    expect(second.records.map((row) => row['id']), [2]);
    expect(second.hasMore, isFalse);
    expect(first.appending(second).records.map((row) => row['id']), [1, 2]);

    expect(requests.map((url) => url.queryParameters['page']), ['0', '1']);
    expect(requests.map((url) => url.queryParameters['size']), ['24', '24']);
    expect(requests.map((url) => url.queryParameters['status']),
        ['RECEIVED', 'RECEIVED']);
  });

  group('hasNextPage, in the contract order', () {
    test('hasNext wins over everything', () {
      expect(
          hasNextPage(
              body: {'hasNext': false, 'totalPages': 9}, page: 0, received: 24),
          isFalse);
      expect(
          hasNextPage(body: {'hasNext': 'true'}, page: 0, received: 1), isTrue);
    });

    test('then !last, then totalPages', () {
      expect(hasNextPage(body: {'last': true}, page: 0, received: 24), isFalse);
      expect(hasNextPage(body: {'last': false}, page: 0, received: 3), isTrue);
      expect(
          hasNextPage(body: {'totalPages': 3}, page: 1, received: 24), isTrue);
      expect(
          hasNextPage(body: {'totalPages': 3}, page: 2, received: 24), isFalse);
    });

    test('then a total from the body or the X-Total-Count header', () {
      for (final key in [
        'total',
        'totalCount',
        'totalRecords',
        'totalElements'
      ]) {
        expect(hasNextPage(body: {key: 30}, page: 0, received: 24), isTrue,
            reason: key);
        expect(hasNextPage(body: {key: '24'}, page: 0, received: 24), isFalse,
            reason: key);
      }
      expect(
          hasNextPage(
              body: [],
              headers: {'x-total-count': '50'},
              page: 1,
              received: 24),
          isTrue);
      expect(
          hasNextPage(
              body: [],
              headers: {'X-Total-Count': '48'},
              page: 1,
              received: 24),
          isFalse);
    });

    test('otherwise a full page means there may be more', () {
      expect(hasNextPage(body: [], page: 0, received: 24), isTrue);
      expect(hasNextPage(body: [], page: 0, received: 23), isFalse);
    });

    test('paging info inside data / meta / pagination counts too', () {
      expect(
          hasNextPage(body: {
            'data': {'records': [], 'hasNext': false}
          }, page: 0, received: 24),
          isFalse);
      expect(
          hasNextPage(body: {
            'pagination': {'totalPages': '2'}
          }, page: 0, received: 24),
          isTrue);
    });
  });

  test('a server that repeats an entire batch does not duplicate rows',
      () async {
    var requests = 0;
    final records =
        await collectRecords(Uri.parse('/records?size=1'), (_) async {
      requests++;
      return (
        body: const [
          {'id': 1}
        ],
        headers: const <String, String>{}
      );
    });
    expect(records, [
      {'id': 1}
    ]);
    expect(requests, 2);
  });
}
