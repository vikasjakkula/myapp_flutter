import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_user.dart';
import 'auth_exception.dart';

/// Persists accounts locally and keeps a simple session.
/// Swap this class for API calls when you connect a backend.
class AuthService {
  static const _usersKey = 'auth_registered_users_v1';
  static const _sessionKey = 'auth_session_user_v1';

  String _hashPassword(String password) {
    return sha256.convert(utf8.encode(password)).toString();
  }

  Map<String, String> _readUserStore(SharedPreferences p) {
    final raw = p.getString(_usersKey);
    if (raw == null || raw.isEmpty) return {};
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return {};
    return Map<String, String>.from(
      decoded.map((k, v) => MapEntry(k.toString(), v.toString())),
    );
  }

  Future<void> _writeUserStore(
    SharedPreferences p,
    Map<String, String> users,
  ) async {
    await p.setString(_usersKey, jsonEncode(users));
  }

  bool _isValidEmail(String email) {
    final trimmed = email.trim();
    if (trimmed.isEmpty) return false;
    return RegExp(r'^[^@]+@[^@]+\.[^@]+$').hasMatch(trimmed);
  }

  Future<AppUser?> getCurrentUser() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_sessionKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return AppUser.fromJson(map);
    } catch (_) {
      await p.remove(_sessionKey);
      return null;
    }
  }

  Future<AppUser> signUp({
    required String email,
    required String password,
  }) async {
    final e = email.trim().toLowerCase();
    if (!_isValidEmail(e)) {
      throw AuthException('Enter a valid email address.');
    }
    if (password.length < 8) {
      throw AuthException('Password must be at least 8 characters.');
    }

    final p = await SharedPreferences.getInstance();
    final users = _readUserStore(p);
    if (users.containsKey(e)) {
      throw AuthException('An account already exists for this email.');
    }
    users[e] = _hashPassword(password);
    await _writeUserStore(p, users);

    final user = AppUser(id: e, email: e);
    await p.setString(_sessionKey, jsonEncode(user.toJson()));
    return user;
  }

  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    final e = email.trim().toLowerCase();
    if (!_isValidEmail(e)) {
      throw AuthException('Enter a valid email address.');
    }

    final p = await SharedPreferences.getInstance();
    final users = _readUserStore(p);
    final stored = users[e];
    if (stored == null || stored != _hashPassword(password)) {
      throw AuthException('Incorrect email or password.');
    }

    final user = AppUser(id: e, email: e);
    await p.setString(_sessionKey, jsonEncode(user.toJson()));
    return user;
  }

  Future<void> signOut() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_sessionKey);
  }
}
