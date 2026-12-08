import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/models.dart';

/// Stores a successful session on the device. The tokens go to secure
/// storage (Android Keystore / iOS Keychain); the menu, email and expiry to
/// the app's preferences. Passwords are never persisted. A session past its
/// expiry is treated as signed out.
class SessionLocalDataSource {
  SessionLocalDataSource({
    SharedPreferencesAsync? preferences,
    FlutterSecureStorage? secureStorage,
  })  : _preferences = preferences ?? SharedPreferencesAsync(),
        _secure = secureStorage ?? const FlutterSecureStorage();

  static const _sessionKey = 'petcare.cached_session';
  static const _bearerKey = 'petcare.session.bearer';
  static const _refreshKey = 'petcare.session.refresh';
  final SharedPreferencesAsync _preferences;
  final FlutterSecureStorage _secure;

  Future<void> save(AppSession session) async {
    await _secure.write(key: _bearerKey, value: session.tokens.bearerToken);
    await _secure.write(key: _refreshKey, value: session.tokens.refreshToken);
    await _preferences.setString(
      _sessionKey,
      jsonEncode({
        'expiresIn': session.tokens.expiresIn,
        'expiresAt': session.tokens.expiresAt?.toUtc().toIso8601String(),
        'email': session.email,
        'menuError': session.menuError,
        'menuItems': session.menuItems.map(_menuToJson).toList(),
      }),
    );
  }

  Future<AppSession?> read() async {
    final raw = await _preferences.getString(_sessionKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final value = jsonDecode(raw);
      if (value is! Map) return null;
      final expiresAt =
          DateTime.tryParse('${value['expiresAt'] ?? ''}')?.toLocal();
      if (expiresAt != null && !DateTime.now().isBefore(expiresAt)) {
        await clear();
        return null;
      }
      // Sessions saved by older builds kept the token in preferences.
      final bearerToken = await _secure.read(key: _bearerKey) ??
          value['bearerToken']?.toString() ??
          '';
      if (bearerToken.isEmpty) return null;
      final menuItems = value['menuItems'] is List
          ? (value['menuItems'] as List)
              .whereType<Map>()
              .map(_menuFromJson)
              .toList(growable: false)
          : const <MenuItem>[];
      return AppSession(
        tokens: AuthTokens(
          bearerToken: bearerToken,
          refreshToken: await _secure.read(key: _refreshKey) ??
              value['refreshToken']?.toString() ??
              '',
          expiresIn: value['expiresIn']?.toString() ?? '',
          expiresAt: expiresAt,
        ),
        menuItems: menuItems,
        email: value['email']?.toString(),
        menuError: value['menuError']?.toString(),
      );
    } on FormatException {
      await clear();
      return null;
    }
  }

  Future<void> clear() async {
    await _preferences.remove(_sessionKey);
    await _secure.delete(key: _bearerKey);
    await _secure.delete(key: _refreshKey);
  }

  static Map<String, Object?> _menuToJson(MenuItem item) => {
        'code': item.code,
        'name': item.name,
        'icon': item.icon,
        'path': item.path,
        'dashboardHint': item.dashboardHint,
        'dataTableBlueprintUrl': item.dataTableBlueprintUrl,
        'dataApi': item.dataApi,
        'searchBlueprintUrl': item.searchBlueprintUrl,
        'searchApi': item.searchApi,
        'createApi': item.createApi,
        'children': item.children.map(_menuToJson).toList(),
      };

  static MenuItem _menuFromJson(Map value) => MenuItem(
        code: value['code']?.toString() ?? '',
        name: value['name']?.toString() ?? '',
        icon: value['icon']?.toString(),
        path: value['path']?.toString(),
        dashboardHint: value['dashboardHint']?.toString(),
        dataTableBlueprintUrl: value['dataTableBlueprintUrl']?.toString(),
        dataApi: value['dataApi']?.toString(),
        searchBlueprintUrl: value['searchBlueprintUrl']?.toString(),
        searchApi: value['searchApi']?.toString(),
        createApi: value['createApi']?.toString(),
        children: value['children'] is List
            ? (value['children'] as List)
                .whereType<Map>()
                .map(_menuFromJson)
                .toList(growable: false)
            : const [],
      );
}
