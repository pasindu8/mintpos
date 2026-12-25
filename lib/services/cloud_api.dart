import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class CloudApiException implements Exception {
  final int statusCode;
  final String message;

  const CloudApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class CloudApi {
  CloudApi._();

  static const String baseUrl = String.fromEnvironment(
    'CLOUD_API_BASE_URL',
    defaultValue: 'https://shop-pos-cloud-api.dulshanlabs.workers.dev',
  );
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _tokenKey = 'shop_pos_cloud_access_token';

  static bool get isConfigured => baseUrl.trim().isNotEmpty;

  static Future<Map<String, dynamic>> register({
    required String username,
    required String password,
  }) => _request(
    '/auth/register',
    method: 'POST',
    body: {'username': username, 'password': password},
  );

  static Future<Map<String, dynamic>> login({
    required String username,
    required String password,
  }) => _request(
    '/auth/login',
    method: 'POST',
    body: {'username': username, 'password': password},
  );

  static Future<List<Map<String, dynamic>>> listBackups() async {
    final response = await _request(
      '/backups',
      method: 'GET',
      authenticated: true,
    );
    return (response['backups'] as List<dynamic>).cast<Map<String, dynamic>>();
  }

  static Future<void> createBackupMetadata({
    required String id,
    required String driveFileId,
    required int sizeBytes,
    required String sha256,
  }) async {
    await _request(
      '/backups',
      method: 'POST',
      authenticated: true,
      body: {
        'id': id,
        'driveFileId': driveFileId,
        'sizeBytes': sizeBytes,
        'sha256': sha256,
      },
    );
  }

  static Future<void> deleteBackupMetadata(String id) async {
    await _request('/backups/$id', method: 'DELETE', authenticated: true);
  }

  static Future<void> saveToken(String token) =>
      _storage.write(key: _tokenKey, value: token);

  static Future<String?> readToken() => _storage.read(key: _tokenKey);

  static Future<Map<String, dynamic>> _request(
    String path, {
    required String method,
    bool authenticated = false,
    Map<String, Object?>? body,
  }) async {
    if (!isConfigured) {
      throw StateError(
        'Cloud API is not configured. Set CLOUD_API_BASE_URL at build time.',
      );
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse('${baseUrl.replaceFirst(RegExp(r'/+$'), '')}$path');
      final request = await client.openUrl(method, uri);
      request.headers.contentType = ContentType.json;
      if (authenticated) {
        final token = await readToken();
        if (token == null || token.isEmpty) {
          throw StateError('Cloud session is missing. Sign in again.');
        }
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (body != null) request.write(jsonEncode(body));
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      final responseBody = await utf8.decoder.bind(response).join();
      Map<String, dynamic> decoded = {};
      if (responseBody.isNotEmpty) {
        final value = jsonDecode(responseBody);
        if (value is Map<String, dynamic>) decoded = value;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw CloudApiException(
          response.statusCode,
          decoded['error'] as String? ?? 'Cloud request failed.',
        );
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }
}
