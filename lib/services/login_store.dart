import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/endpoint.dart';

/// A single, previously confirmed password login. Cookies are never persisted.
class SavedLogin {
  const SavedLogin({
    required this.endpoint,
    required this.username,
    required this.password,
    required this.account,
    required this.autoLogin,
  });

  final Endpoint endpoint;
  final String username;
  final String password;
  final String account;
  final bool autoLogin;

  SavedLogin withoutAutoLogin() => SavedLogin(
    endpoint: endpoint,
    username: username,
    password: password,
    account: account,
    autoLogin: false,
  );
}

class LoginStore {
  static const _key = 'lnu_elytra.login.v1';
  static const _storage = FlutterSecureStorage(
    // The distributed macOS build has no shared keychain entitlement.
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  // A logout or a rebuilt login page must not trigger another attempt.
  bool _startupPending = true;

  bool takeStartup() {
    final pending = _startupPending;
    _startupPending = false;
    return pending;
  }

  Future<SavedLogin?> read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final url = data['endpoint'] as String;
    final username = data['username'] as String;
    final password = data['password'] as String;
    final account = data['account'] as String;
    if (!Endpoint.isValidUrl(url) ||
        username.trim().isEmpty ||
        password.isEmpty ||
        account.trim().isEmpty) {
      throw const FormatException('Invalid saved login');
    }
    return SavedLogin(
      endpoint: kPresetEndpoints.firstWhere(
        (endpoint) => endpoint.url == url,
        orElse: () => Endpoint('自定义', url),
      ),
      username: username,
      password: password,
      account: account,
      autoLogin: data['autoLogin'] as bool,
    );
  }

  // Keep the endpoint and credentials together, even if a write fails.
  Future<void> save(SavedLogin login) => _storage.write(
    key: _key,
    value: jsonEncode({
      'endpoint': login.endpoint.url,
      'username': login.username,
      'password': login.password,
      'account': login.account,
      'autoLogin': login.autoLogin,
    }),
  );

  Future<void> clear() => _storage.delete(key: _key);
}
