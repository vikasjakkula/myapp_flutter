import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_user.dart';

class AuthResult {
  const AuthResult.success() : success = true, message = null;
  const AuthResult.failure(this.message) : success = false;

  final bool success;
  final String? message;
}

/// Local-first auth: users and session persist in [SharedPreferences].
/// Passwords are stored as SHA-256(password + salt) with a random salt per user.
class AuthService extends ChangeNotifier {
  static const _keyUsers = 'auth_users_v1';
  static const _keySessionEmail = 'auth_session_email_v1';
  static const _prefsTimeout = Duration(seconds: 20);

  AppUser? _currentUser;
  Map<String, Map<String, dynamic>> _users = {};

  AppUser? get currentUser => _currentUser;
  bool get isAuthenticated => _currentUser != null;

  Future<SharedPreferences> _openPrefs() {
    return SharedPreferences.getInstance().timeout(
      _prefsTimeout,
      onTimeout: () {
        throw TimeoutException(
          'SharedPreferences did not respond',
          _prefsTimeout,
        );
      },
    );
  }

  void _decodeUsersFromRaw(String? raw) {
    if (raw == null || raw.isEmpty) {
      _users = {};
      return;
    }
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    _users = decoded.map(
      (k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map)),
    );
  }

  Future<void> loadSession() async {
    try {
      final prefs = await _openPrefs();
      _decodeUsersFromRaw(prefs.getString(_keyUsers));
      final email = prefs.getString(_keySessionEmail);
      if (email != null && _users.containsKey(email.toLowerCase())) {
        final row = _users[email.toLowerCase()]!;
        _currentUser = AppUser(
          email: email.toLowerCase(),
          displayName: row['displayName'] as String,
        );
      } else {
        _currentUser = null;
        if (email != null) await prefs.remove(_keySessionEmail);
      }
    } on TimeoutException {
      _currentUser = null;
      _users = {};
      debugPrint('AuthService.loadSession: SharedPreferences timed out');
    } catch (e, st) {
      _currentUser = null;
      debugPrint('AuthService.loadSession: $e\n$st');
    }
    notifyListeners();
  }

  /// Ensures [_users] matches disk (fixes hot restart / stale memory before login).
  Future<AuthResult?> _hydrateUsersOrError() async {
    try {
      final prefs = await _openPrefs();
      _decodeUsersFromRaw(prefs.getString(_keyUsers));
      return null;
    } on TimeoutException {
      return const AuthResult.failure(
        'Storage is not responding. Restart the app or check disk space.',
      );
    } catch (e) {
      debugPrint('AuthService._hydrateUsersOrError: $e');
      return const AuthResult.failure('Could not read saved accounts.');
    }
  }

  Future<AuthResult> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final hydrateError = await _hydrateUsersOrError();
    if (hydrateError != null) return hydrateError;

    final trimmedName = name.trim();
    final normalizedEmail = email.trim().toLowerCase();
    if (trimmedName.isEmpty) {
      return const AuthResult.failure('Please enter your name.');
    }
    if (!_isValidEmail(normalizedEmail)) {
      return const AuthResult.failure('Enter a valid email address.');
    }
    final pwError = _validatePassword(password);
    if (pwError != null) return AuthResult.failure(pwError);
    if (_users.containsKey(normalizedEmail)) {
      return const AuthResult.failure('An account with this email already exists.');
    }

    final salt = _randomSalt();
    final hash = _hashPassword(password, salt);
    _users[normalizedEmail] = {
      'displayName': trimmedName,
      'passwordHash': hash,
      'salt': salt,
    };

    try {
      final prefs = await _openPrefs();
      await prefs.setString(_keyUsers, jsonEncode(_users)).timeout(_prefsTimeout);
      await prefs.setString(_keySessionEmail, normalizedEmail).timeout(_prefsTimeout);
    } on TimeoutException {
      _users.remove(normalizedEmail);
      return const AuthResult.failure(
        'Could not save your account. Storage timed out — try again.',
      );
    } catch (e) {
      _users.remove(normalizedEmail);
      debugPrint('AuthService.register persist: $e');
      return const AuthResult.failure('Could not save your account.');
    }

    _currentUser = AppUser(email: normalizedEmail, displayName: trimmedName);
    notifyListeners();
    return const AuthResult.success();
  }

  Future<AuthResult> login({
    required String email,
    required String password,
  }) async {
    final hydrateError = await _hydrateUsersOrError();
    if (hydrateError != null) return hydrateError;

    final normalizedEmail = email.trim().toLowerCase();
    if (!_isValidEmail(normalizedEmail)) {
      return const AuthResult.failure('Enter a valid email address.');
    }
    final row = _users[normalizedEmail];
    if (row == null) {
      return const AuthResult.failure('No account found for this email.');
    }
    final salt = row['salt'] as String?;
    final storedHash = row['passwordHash'] as String?;
    if (salt == null || storedHash == null) {
      return const AuthResult.failure('This account data is damaged. Register again.');
    }
    if (_hashPassword(password, salt) != storedHash) {
      return const AuthResult.failure('Incorrect password.');
    }

    try {
      final prefs = await _openPrefs();
      await prefs.setString(_keySessionEmail, normalizedEmail).timeout(_prefsTimeout);
    } on TimeoutException {
      return const AuthResult.failure(
        'Could not save session. Storage timed out — try again.',
      );
    } catch (e) {
      debugPrint('AuthService.login session: $e');
      return const AuthResult.failure('Could not save session.');
    }

    final displayName = row['displayName'] as String?;
    if (displayName == null || displayName.isEmpty) {
      return const AuthResult.failure('This account data is damaged. Register again.');
    }
    _currentUser = AppUser(
      email: normalizedEmail,
      displayName: displayName,
    );
    notifyListeners();
    return const AuthResult.success();
  }

  Future<void> logout() async {
    try {
      final prefs = await _openPrefs();
      await prefs.remove(_keySessionEmail);
    } on TimeoutException {
      debugPrint('AuthService.logout: timeout');
    } catch (e) {
      debugPrint('AuthService.logout: $e');
    }
    _currentUser = null;
    notifyListeners();
  }

  static bool _isValidEmail(String value) {
    return RegExp(r'^[\w.+-]+@[\w.-]+\.[a-zA-Z]{2,}$').hasMatch(value);
  }

  static String? _validatePassword(String password) {
    if (password.length < 8) {
      return 'Password must be at least 8 characters.';
    }
    if (!RegExp(r'[A-Za-z]').hasMatch(password)) {
      return 'Password must include at least one letter.';
    }
    if (!RegExp(r'[0-9]').hasMatch(password)) {
      return 'Password must include at least one number.';
    }
    return null;
  }

  static String _randomSalt() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return base64UrlEncode(bytes);
  }

  static String _hashPassword(String password, String salt) {
    final bytes = utf8.encode('$password$salt');
    return sha256.convert(bytes).toString();
  }
}

final authService = AuthService();
