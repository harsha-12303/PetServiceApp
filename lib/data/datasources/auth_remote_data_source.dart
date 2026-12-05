import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../api/api_exception.dart';
import '../../core/errors/app_exception.dart';
import '../../core/network/api_config.dart';

class AuthRemoteDataSource {
  AuthRemoteDataSource({http.Client? client})
      : _client = client ?? http.Client();
  final http.Client _client;

  Future<Map<String, dynamic>> login(String email, String password) async {
    final response = await _client
        .post(
          Uri.parse('${ApiConfig.baseUrl}/users/api/login'),
          headers: const {
            'Content-Type': 'application/json',
            'Accept': 'application/json'
          },
          body: jsonEncode({'email': email, 'password': password}),
        )
        .timeout(const Duration(seconds: 30));
    return _readObject(response);
  }

  /// Public sign-up: `POST /users/api/CustomerRegister` (no bearer token).
  Future<void> register({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) async {
    final response = await _client
        .post(
          Uri.parse('${ApiConfig.baseUrl}/users/api/CustomerRegister'),
          headers: const {
            'Content-Type': 'application/json',
            'Accept': 'application/json'
          },
          body: jsonEncode({
            'name': name,
            'email': email,
            'phone': phone,
            'password': password,
          }),
        )
        .timeout(const Duration(seconds: 30));
    _readPayload(response);
  }

  Future<List<dynamic>> getMenuLinks(String bearerToken) async {
    final response = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/users/api/menulinks'),
      headers: {
        'Authorization': 'Bearer $bearerToken',
        'Accept': 'application/json'
      },
    ).timeout(const Duration(seconds: 30));
    final payload = _readPayload(response);
    if (payload is Map &&
        (payload['records'] == null ||
            payload['records'] is List &&
                (payload['records'] as List).isEmpty) &&
        payload['errorMessages'] is List &&
        (payload['errorMessages'] as List).isNotEmpty) {
      throw AppException(extractErrorMessage(payload, response.statusCode));
    }
    if (payload is Map && payload['records'] is List) {
      return payload['records'] as List;
    }
    if (payload is List) {
      return payload;
    }
    throw const AppException('The server returned invalid menu links.');
  }

  Map<String, dynamic> _readObject(http.Response response) {
    final payload = _readPayload(response);
    if (payload is Map) return Map<String, dynamic>.from(payload);
    throw const AppException('The server returned an invalid response.');
  }

  Object? _readPayload(http.Response response) {
    Object? payload;
    try {
      payload = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      if (response.statusCode >= 200 && response.statusCode < 300) {
        throw const AppException('The server returned invalid JSON.');
      }
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return payload;
    throw AppException(
        extractErrorMessage(payload, response.statusCode), response.statusCode);
  }
}
