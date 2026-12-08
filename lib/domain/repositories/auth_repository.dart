import '../entities/models.dart';

abstract class AuthRepository {
  Future<AppSession> signIn({required String email, required String password});
}

/// Public sign-up, offered on the sign-in screen when available.
abstract interface class AccountRegistration {
  Future<void> register({
    required String name,
    required String email,
    required String phone,
    required String password,
  });
}
