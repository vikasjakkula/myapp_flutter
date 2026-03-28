import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../services/auth_exception.dart';
import '../services/auth_service.dart';

class AuthController extends ChangeNotifier {
  AuthController(this._authService) {
    _bootstrap();
  }

  final AuthService _authService;

  AppUser? _user;
  bool _initializing = true;
  bool _busy = false;
  String? _error;

  AppUser? get user => _user;
  bool get isInitializing => _initializing;
  bool get isBusy => _busy;
  String? get error => _error;

  bool get isAuthenticated => _user != null;

  Future<void> _bootstrap() async {
    try {
      _user = await _authService.getCurrentUser();
    } finally {
      _initializing = false;
      notifyListeners();
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  Future<bool> signIn(String email, String password) async {
    _error = null;
    _busy = true;
    notifyListeners();
    try {
      _user = await _authService.signIn(email: email, password: password);
      return true;
    } on AuthException catch (e) {
      _error = e.message;
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<bool> signUp(String email, String password) async {
    _error = null;
    _busy = true;
    notifyListeners();
    try {
      _user = await _authService.signUp(email: email, password: password);
      return true;
    } on AuthException catch (e) {
      _error = e.message;
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    await _authService.signOut();
    _user = null;
    notifyListeners();
  }
}
