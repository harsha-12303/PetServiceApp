import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/network/api_config.dart';
import '../../../domain/entities/models.dart';
import '../../../domain/repositories/admin_module_repository.dart';
import 'dashboard_blueprint.dart';

typedef DashboardRead = Future<AdminApiResponse> Function(String path);

class DashboardLoader {
  DashboardLoader(this.read);

  final DashboardRead read;
  final _requests = <String, Future<AdminApiResponse>>{};

  Future<AdminApiResponse> get(String path) {
    final url = Uri.parse(ApiConfig.baseUrl).resolve(path).toString();
    return _requests.putIfAbsent(url, () => Future.sync(() => read(path)));
  }
}

class DashboardSetup {
  const DashboardSetup(this.blueprint, this.variables);

  final DashboardBlueprint blueprint;
  final Map<String, String> variables;
}

Future<DashboardSetup> loadDashboard(
    MenuItem menu, AppSession session, DashboardRead read) async {
  await initializeDateFormatting('en_IN');
  final url = dashboardText(menu.dataTableBlueprintUrl);
  Object? raw;
  DashboardBlueprint? blueprint;
  if (url != null) {
    try {
      raw = (await read(url)).body;
      blueprint = DashboardBlueprint.parse(raw);
    } on Exception catch (error) {
      if (error is AppException && error.statusCode == 401) rethrow;
    }
  }
  if (blueprint == null) {
    final match =
        '${url ?? ''} ${menu.name} ${menu.code} ${menu.dashboardHint ?? ''}'
            .toLowerCase();
    final candidates = await Future.wait([
      for (final name in ['storeDashboard', 'adminDashboard'])
        rootBundle.loadString('assets/dashboards/$name.json').then(jsonDecode),
    ]);
    bool matches(String? value) =>
        value != null && match.contains(value.toLowerCase());
    final layouts = candidates
        .map(DashboardBlueprint.parse)
        .whereType<DashboardBlueprint>();
    final menuIdentity =
        '${menu.name} ${menu.code} ${menu.dashboardHint ?? ''}'.toLowerCase();
    blueprint = layouts.where((b) => matches(b.code)).firstOrNull;
    if (blueprint == null && !menuIdentity.contains('warehouse')) {
      blueprint = layouts
              .where((b) =>
                  b.audience != null &&
                  menuIdentity.contains(b.audience!.toLowerCase()))
              .firstOrNull ??
          layouts.where((b) => matches(b.audience)).firstOrNull;
    }
    if (blueprint == null) {
      throw AppException(url == null
          ? 'No dashboard is set up for this menu.'
          : 'The dashboard layout from the server could not be read.');
    }
    raw = candidates.firstWhere(
        (body) => DashboardBlueprint.parse(body)?.code == blueprint!.code);
  }

  final location = jsonEncode(raw).contains('session.locationCode')
      ? await _userLocation(session, read)
      : null;
  return DashboardSetup(blueprint, {
    ...resolveDashboardVariables(blueprint.variables,
        now: DateTime.now(), location: location),
    'version': ApiConfig.platformVersion,
  });
}

Future<String?> _userLocation(AppSession session, DashboardRead read) async {
  DashboardJson claims = const {};
  final segments = session.tokens.bearerToken.split('.');
  if (segments.length == 3) {
    try {
      claims = dashboardMap(jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(segments[1])))));
    } on FormatException {
      // Older sessions and opaque tokens have no readable claims.
    }
  }
  String? location(DashboardJson data) {
    for (final key in const [
      'usersLocationsCodes',
      'userLocationCodes',
      'locationCodes',
      'locationCode'
    ]) {
      final raw = data[key];
      final values = raw is List ? raw : [raw];
      for (final value in values) {
        if (dashboardText(value is Map ? value['locationCode'] : value)
            case final code?) {
          return code;
        }
      }
    }
    return null;
  }

  final fromToken = location(claims);
  if (fromToken != null) return fromToken;
  final email = dashboardText(session.email) ?? dashboardText(claims['email']);
  if (email == null) return null;
  try {
    final body = (await read(
            '/users/api/users?email=${Uri.encodeQueryComponent(email)}&size=1'))
        .body;
    final records = dashboardRows(body);
    final users = records.isEmpty && body is DashboardJson
        ? [body]
        : records.whereType<DashboardJson>();
    final user = users
            .where((user) =>
                dashboardText(user['email'])?.toLowerCase() ==
                email.toLowerCase())
            .firstOrNull ??
        (users.length == 1 ? users.single : null);
    return user == null ? null : location(user);
  } on Exception catch (error) {
    if (error is AppException && error.statusCode == 401) rethrow;
    return null;
  }
}
