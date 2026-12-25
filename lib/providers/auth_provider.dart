import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../services/db_helper.dart';
import '../services/cloud_api.dart';

const _passwordIterations = 120000;

String _derivePasswordHash(Map<String, String> input) {
  final password = utf8.encode(input['password']!);
  final salt = base64Url.decode(input['salt']!);
  final hmac = Hmac(sha256, password);
  final blockInput = [...salt, 0, 0, 0, 1];
  var u = hmac.convert(blockInput).bytes;
  final result = List<int>.from(u);
  for (var iteration = 1; iteration < _passwordIterations; iteration++) {
    u = hmac.convert(u).bytes;
    for (var i = 0; i < result.length; i++) {
      result[i] ^= u[i];
    }
  }
  return base64UrlEncode(result);
}

class AuthProvider extends ChangeNotifier {
  bool isLoading = true;
  bool needsRegistration = false;
  bool isAuthenticated = false;
  String? error;

  Future<void> initialize() async {
    try {
      final user = await DBHelper.getAuthUser();
      needsRegistration = user == null;
      isAuthenticated = user != null && await DBHelper.hasActiveSession();
    } catch (exception) {
      error = 'Could not load local account: $exception';
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> register({
    required String ownerName,
    required String username,
    required String password,
  }) async {
    final trimmedOwner = ownerName.trim();
    final trimmedUsername = username.trim().toLowerCase();
    if (trimmedOwner.isEmpty || trimmedUsername.isEmpty) {
      throw ArgumentError('Owner name and username are required.');
    }
    if (password.length < 8) {
      throw ArgumentError('Password must be at least 8 characters.');
    }
    if (!CloudApi.isConfigured) {
      throw StateError(
        'Online registration is required. Configure CLOUD_API_BASE_URL and restart the app.',
      );
    }
    final cloudAccount = await CloudApi.register(
      username: trimmedUsername,
      password: password,
    );
    final salt = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    final saltText = base64UrlEncode(salt);
    final passwordHash = await compute(_derivePasswordHash, {
      'password': password,
      'salt': saltText,
    });
    await DBHelper.createAuthUser(
      ownerName: trimmedOwner,
      username: trimmedUsername,
      salt: saltText,
      passwordHash: passwordHash,
      cloudUserId: cloudAccount['userId'] as String,
    );
    await CloudApi.saveToken(cloudAccount['token'] as String);
    needsRegistration = false;
    isAuthenticated = true;
    error = null;
    notifyListeners();
  }

  Future<void> login({
    required String username,
    required String password,
  }) async {
    final normalizedUsername = username.trim().toLowerCase();
    Map<String, dynamic>? cloudAccount;
    if (CloudApi.isConfigured) {
      try {
        cloudAccount = await CloudApi.login(
          username: normalizedUsername,
          password: password,
        );
      } on SocketException {
        // Existing local account sessions remain available while offline.
      } on TimeoutException {
        // Existing local account sessions remain available while offline.
      }
    }
    var user = await DBHelper.getAuthUser();
    if (cloudAccount != null && user == null) {
      final salt = List<int>.generate(16, (_) => Random.secure().nextInt(256));
      final saltText = base64UrlEncode(salt);
      final passwordHash = await compute(_derivePasswordHash, {
        'password': password,
        'salt': saltText,
      });
      await DBHelper.createAuthUser(
        ownerName: normalizedUsername,
        username: normalizedUsername,
        salt: saltText,
        passwordHash: passwordHash,
        cloudUserId: cloudAccount['userId'] as String,
      );
      user = await DBHelper.getAuthUser();
    }
    if (user == null || normalizedUsername != user['username']) {
      throw StateError('Username or password is incorrect.');
    }
    final passwordHash = await compute(_derivePasswordHash, {
      'password': password,
      'salt': user['password_salt'] as String,
    });
    if (!_constantTimeEquals(passwordHash, user['password_hash'] as String)) {
      throw StateError('Username or password is incorrect.');
    }
    if (cloudAccount != null) {
      await DBHelper.setCloudUserId(cloudAccount['userId'] as String);
      await CloudApi.saveToken(cloudAccount['token'] as String);
    }
    await DBHelper.setSessionActive(true);
    isAuthenticated = true;
    error = null;
    notifyListeners();
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var i = 0; i < a.length; i++) {
      difference |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return difference == 0;
  }
}
