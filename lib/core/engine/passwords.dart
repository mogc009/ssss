import 'package:flutter/services.dart';

/// One saved website login. [pass] is empty in the results of [Passwords.list].
class SavedLogin {
  final String host, user, pass;
  const SavedLogin({required this.host, required this.user, this.pass = ''});

  factory SavedLogin.fromMap(Map<dynamic, dynamic> m) => SavedLogin(
        host: (m['host'] as String?) ?? '',
        user: (m['user'] as String?) ?? '',
        pass: (m['pass'] as String?) ?? '',
      );
}

/// Saved website logins, encrypted on the device with a key kept in the Android Keystore.
/// Pass `requireAuth: true` to ask for the fingerprint / screen lock before reading.
class Passwords {
  Passwords._();
  static const _c = MethodChannel('ibetoo/passwords');

  static Future<void> save({required String host, required String user, required String pass}) =>
      _c.invokeMethod('save', {'host': host, 'user': user, 'pass': pass});

  /// Logins saved for [host] (the same site or one of its sub-domains), exact matches first.
  static Future<List<SavedLogin>> find(String host, {bool requireAuth = false}) async {
    final raw = await _c.invokeListMethod<dynamic>('find', {'host': host, 'requireAuth': requireAuth}) ?? const <dynamic>[];
    return [for (final e in raw) SavedLogin.fromMap(e as Map<dynamic, dynamic>)];
  }

  /// Every saved site and user name, without the passwords.
  static Future<List<SavedLogin>> list({bool requireAuth = false}) async {
    final raw = await _c.invokeListMethod<dynamic>('list', {'requireAuth': requireAuth}) ?? const <dynamic>[];
    return [for (final e in raw) SavedLogin.fromMap(e as Map<dynamic, dynamic>)];
  }

  static Future<void> delete({required String host, required String user}) => _c.invokeMethod('delete', {'host': host, 'user': user});
  static Future<void> clear() => _c.invokeMethod('clear');
}
