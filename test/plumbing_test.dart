import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:petcare_services/core/errors/app_exception.dart';
import 'package:petcare_services/core/network/session_events.dart';
import 'package:petcare_services/data/datasources/auth_remote_data_source.dart';
import 'package:petcare_services/data/repositories/admin_module_repository_impl.dart';
import 'package:petcare_services/domain/entities/models.dart';

void main() {
  tearDown(() => onSessionExpired = null);

  test('two loads of the same URL at once share one request', () async {
    var requests = 0;
    final gate = Completer<void>();
    final client = MockClient((request) async {
      requests++;
      await gate.future;
      return http.Response(
          jsonEncode({
            'records': [
              {'name': 'A'}
            ]
          }),
          200);
    });
    final repo = AdminModuleRepositoryImpl((_) async => [], client: client);
    const item = MenuItem(code: 'x', name: 'X', dataApi: '/rows');
    final first = repo.load('t', item);
    final second = repo.load('t', item);
    await Future<void>.delayed(Duration.zero);
    gate.complete();
    final results = await Future.wait([first, second]);
    expect(requests, 1);
    expect(results.every((data) => data.records.single['name'] == 'A'), isTrue);

    // Nothing is kept: a later load asks again.
    await repo.load('t', item);
    expect(requests, 2);
  });

  test('any 401 ends the session', () async {
    var expired = 0;
    onSessionExpired = () => expired++;
    final repo = AdminModuleRepositoryImpl((_) async => [],
        client: MockClient((_) async =>
            http.Response(jsonEncode({'detail': 'Token expired'}), 401)));
    await expectLater(
        repo.load('t', const MenuItem(code: 'x', name: 'X', dataApi: '/rows')),
        throwsA(anything));
    expect(expired, 1);
  });

  test('sign-up posts name, email, phone and password without a token',
      () async {
    http.Request? sent;
    final source = AuthRemoteDataSource(client: MockClient((request) async {
      sent = request;
      return http.Response('{}', 201);
    }));
    await source.register(
        name: 'Ravi',
        email: 'ravi@example.com',
        phone: '9876543210',
        password: 'secret1');
    expect(sent!.method, 'POST');
    expect(sent!.url.path, '/users/api/CustomerRegister');
    expect(sent!.headers.containsKey('authorization'), isFalse);
    expect(sent!.headers['accept'], 'application/json');
    expect(jsonDecode(sent!.body), {
      'name': 'Ravi',
      'email': 'ravi@example.com',
      'phone': '9876543210',
      'password': 'secret1',
    });
  });

  test('a rejected sign-up surfaces the server message', () async {
    final source = AuthRemoteDataSource(
        client: MockClient((_) async => http.Response(
            jsonEncode({
              'detail': [
                {
                  'msg': 'already registered',
                  'loc': ['body', 'email']
                }
              ]
            }),
            422)));
    await expectLater(
      source.register(
          name: 'Ravi', email: 'r@x.io', phone: '9876543210', password: 'x'),
      throwsA(isA<AppException>().having(
          (error) => error.message, 'message', contains('already registered'))),
    );
  });
}
