import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:petcare_services/api/records/record_utils.dart';
import 'package:petcare_services/data/datasources/catalog_remote_data_source.dart';
import 'package:petcare_services/data/repositories/admin_module_repository_impl.dart';
import 'package:petcare_services/domain/entities/models.dart';

void main() {
  test('admin lists combine server batches and retain active filters',
      () async {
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
    final data = await repository.load(
      'token',
      const MenuItem(
          code: 'transfers',
          name: 'Transfers',
          dataApi: '/transfers?size=1',
          searchApi: '/transfers'),
      filters: {'status': 'RECEIVED'},
    );
    expect(data.records.map((row) => row['id']), [1, 2]);
    expect(requests.map((url) => url.queryParameters['page']), [null, '1']);
    expect(requests.map((url) => url.queryParameters['status']),
        ['RECEIVED', 'RECEIVED']);
  });

  test('the catalogue includes products beyond its 50-record batch', () async {
    final requests = <Uri>[];
    final source = CatalogRemoteDataSource(client: MockClient((request) async {
      requests.add(request.url);
      final second = request.url.queryParameters['page'] == '1';
      final records = [
        for (var id = second ? 51 : 1; id <= (second ? 51 : 50); id++)
          {'id': id, 'productName': 'Product $id'},
      ];
      return http.Response(jsonEncode({'records': records}), 200);
    }));
    final records = await source.getProducts('token', {'petType': 'Dog'});
    expect(records.length, 51);
    expect(records.last['id'], 51);
    expect(requests.length, 2);
    expect(requests.last.queryParameters,
        {'size': '50', 'petType': 'Dog', 'page': '1'});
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
