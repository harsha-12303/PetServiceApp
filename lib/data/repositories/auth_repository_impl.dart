import '../../core/errors/app_exception.dart';
import '../../domain/entities/models.dart';
import '../../domain/repositories/auth_repository.dart';
import '../datasources/auth_remote_data_source.dart';

class AuthRepositoryImpl implements AuthRepository, AccountRegistration {
  AuthRepositoryImpl(this._remote);
  final AuthRemoteDataSource _remote;

  @override
  Future<void> register({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) =>
      _remote.register(
          name: name, email: email, phone: phone, password: password);

  @override
  Future<AppSession> signIn(
      {required String email, required String password}) async {
    final tokenJson = await _remote.login(email, password);
    final bearerToken = tokenJson['bearerToken'];
    final refreshToken = tokenJson['refreshToken'];
    final expiresIn = tokenJson['expiresIn'];
    if (bearerToken is! String ||
        refreshToken is! String ||
        expiresIn == null) {
      throw const AppException(
          'The server returned incomplete authentication details.');
    }
    List<MenuItem> menuItems = const [];
    String? menuError;
    try {
      menuItems = await getMenuItems(bearerToken);
    } on Exception catch (error) {
      if (error is AppException && error.statusCode == 401) rethrow;
      menuError =
          error is AppException ? error.message : 'Could not load the menu.';
    }
    return AppSession(
      email: email,
      menuError: menuError,
      tokens: AuthTokens(
        bearerToken: bearerToken,
        refreshToken: refreshToken,
        expiresIn: expiresIn.toString(),
        expiresAt: switch (parseLooseNumber(expiresIn)) {
          final seconds? when seconds > 0 => DateTime.now()
              .add(Duration(milliseconds: (seconds * 1000).round())),
          _ => null,
        },
      ),
      menuItems: menuItems,
    );
  }

  Future<List<MenuItem>> getMenuItems(String bearerToken) async =>
      (await _remote.getMenuLinks(bearerToken))
          .whereType<Map>()
          .map((row) => _toMenuItem(row).asDashboardLeaf())
          .toList(growable: false);

  MenuItem _toMenuItem(Map record, {bool isSubmenu = false}) {
    final rawChildren = record['subMenuList'];
    final children =
        rawChildren is List ? rawChildren.whereType<Map>().toList() : <Map>[];
    int order(Map row) => int.tryParse('${row['order']}') ?? 0;
    final sorted = children.indexed.toList()
      ..sort((a, b) {
        final byOrder = order(a.$2).compareTo(order(b.$2));
        return byOrder == 0 ? a.$1.compareTo(b.$1) : byOrder;
      });
    return MenuItem(
      code:
          record[isSubmenu ? 'subMenuCode' : 'mainMenuCode']?.toString() ?? '',
      name: record[isSubmenu ? 'subMenuName' : 'mainMenuName']?.toString() ??
          'Menu',
      icon: (record['icon'] ?? record['iconName'] ?? record['menuIcon'])
          ?.toString(),
      children: [
        for (final (_, child) in sorted) _toMenuItem(child, isSubmenu: true)
      ],
      path: record['url']?.toString(),
      dataTableBlueprintUrl:
          (record['dataTableBluePrintUrl'] ?? record['dataTableBlueprintUrl'])
              ?.toString(),
      dataApi: record['dataApi']?.toString(),
      searchApi: record['searchApi']?.toString(),
      createApi: record['createApi']?.toString(),
      searchBlueprintUrl:
          (record['searchBluePrintUrl'] ?? record['searchBlueprintUrl'])
              ?.toString(),
    );
  }
}
