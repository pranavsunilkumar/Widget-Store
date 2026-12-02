import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../data/api_client.dart';
import '../data/api_exception.dart';
import '../models/user_profile.dart';
import 'auth_service.dart';

/// Loads and saves the signed-in user's profile. The last good copy is cached
/// on the device so the profile screen still opens when the server is down.
class ProfileService {
  static const _cacheKey = 'profile_cache';
  final _storage = const FlutterSecureStorage();

  Future<UserProfile?> cached() async {
    try {
      final raw = await _storage.read(key: _cacheKey);
      if (raw == null) return null;
      return UserProfile.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return null; // A corrupt cache is not worth surfacing.
    }
  }

  Future<void> clearCache() => _storage.delete(key: _cacheKey);

  /// Throws [ApiException].
  Future<UserProfile> fetch() => _call((c) => c.get('/api/me'));

  /// Throws [ApiException].
  Future<UserProfile> save(UserProfile profile) => _call((c) => c.put('/api/me', body: profile.toUpdateJson()));

  Future<UserProfile> _call(Future<http.Response> Function(ApiClient) request) async {
    final token = await AuthService().getToken();
    if (token == null) throw const ApiException('Not signed in', statusCode: 401);
    final client = ApiClient(authToken: token);
    try {
      final response = await request(client);
      if (response.statusCode != 200) throw ApiException.fromResponse(response);
      final profile = UserProfile.fromJson(Map<String, dynamic>.from(jsonDecode(response.body) as Map));
      await _storage.write(key: _cacheKey, value: jsonEncode(profile.toCacheJson()));
      return profile;
    } catch (e) {
      throw ApiException.network(e);
    } finally {
      client.dispose();
    }
  }
}
