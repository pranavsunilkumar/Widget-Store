import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/api_client.dart';
import '../data/api_exception.dart';

/// Owns the login session: the JWT and the "continue without an account" flag.
class AuthService {
  final _storage = const FlutterSecureStorage();
  static const String _tokenKey = 'jwt_access_token';
  static const String _guestKey = 'guest_mode';

  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  Future<String?> getToken() => _storage.read(key: _tokenKey);

  Future<void> saveToken(String token) async {
    await _storage.write(key: _tokenKey, value: token);
    await _storage.delete(key: _guestKey);
  }

  /// True when the user chose to use the app without an account.
  Future<bool> isGuest() async => await _storage.read(key: _guestKey) == 'true';

  Future<void> continueAsGuest() => _storage.write(key: _guestKey, value: 'true');

  /// Clears the session. Callers are responsible for local data and caches.
  Future<void> logout() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _guestKey);
  }

  /// Returns null on success, otherwise a message to show the user.
  Future<String?> login(String email, String password) =>
      _authenticate('/api/auth/login', {'email': email, 'password': password});

  /// Returns null on success, otherwise a message to show the user.
  Future<String?> register(String name, String email, String password) =>
      _authenticate('/api/auth/register', {'name': name, 'email': email, 'password': password});

  Future<String?> _authenticate(String path, Map<String, Object?> body) async {
    final client = ApiClient();
    try {
      final response = await client.post(path, body: body);
      if (response.statusCode != 200 && response.statusCode != 201) {
        return ApiException.fromResponse(response).message;
      }
      final token = (jsonDecode(response.body) as Map)['access_token'] as String;
      await saveToken(token);
      return null;
    } catch (e) {
      return ApiException.network(e).message;
    } finally {
      client.dispose();
    }
  }
}
