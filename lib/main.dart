import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:google_fonts/google_fonts.dart';

import 'data/datasources/auth_remote_data_source.dart';
import 'data/datasources/catalog_remote_data_source.dart';
import 'data/datasources/cart_remote_data_source.dart';
import 'data/datasources/saved_credentials_store.dart';
import 'data/datasources/session_local_data_source.dart';
import 'data/repositories/auth_repository_impl.dart';
import 'data/repositories/cart_repository_impl.dart';
import 'data/repositories/admin_module_repository_impl.dart';
import 'data/repositories/catalog_repository_impl.dart';
import 'domain/entities/models.dart';
import 'presentation/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The app font ships in assets/google_fonts: never download it.
  GoogleFonts.config.allowRuntimeFetching = false;
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/google_fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(['google_fonts'], license);
  });
  final sessionCache = SessionLocalDataSource();
  var cachedSession = await sessionCache.read();
  final authRepository = AuthRepositoryImpl(AuthRemoteDataSource());
  // Submenus and their blueprint links change on the server, so a saved
  // session gets a fresh menu on every start (the saved one if offline).
  if (cachedSession != null) {
    try {
      final menuItems = await authRepository
          .getMenuItems(cachedSession.tokens.bearerToken)
          .timeout(const Duration(seconds: 8));
      cachedSession = AppSession(
        tokens: cachedSession.tokens,
        menuItems: menuItems,
        email: cachedSession.email,
      );
      await sessionCache.save(cachedSession);
    } on Exception {
      // Keep the saved menu.
    }
  }
  runApp(
    PetCareApp(
      authRepository: authRepository,
      adminModuleRepository:
          AdminModuleRepositoryImpl(authRepository.getMenuItems),
      catalogRepository: CatalogRepositoryImpl(CatalogRemoteDataSource()),
      cartRepository: CartRepositoryImpl(CartRemoteDataSource()),
      initialSession: cachedSession,
      sessionCache: sessionCache,
      credentialsStore: DeviceCredentialsStore(),
    ),
  );
}
