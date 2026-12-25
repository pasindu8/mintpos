import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

import 'cloud_api.dart';
import 'db_helper.dart';

class BackupService {
  BackupService._();

  static const _scope = drive.DriveApi.driveAppdataScope;
  static Future<void>? _signInInitialization;

  static Future<(drive.DriveApi, http.Client)> _openDrive() async {
    if (!CloudApi.isConfigured) {
      throw StateError('Cloud API must be configured before backup is used.');
    }
    _signInInitialization ??= GoogleSignIn.instance.initialize(
      clientId:
          const String.fromEnvironment(
            'GOOGLE_SIGN_IN_CLIENT_ID',
            defaultValue: '',
          ).isEmpty
          ? null
          : const String.fromEnvironment('GOOGLE_SIGN_IN_CLIENT_ID'),
      serverClientId:
          const String.fromEnvironment(
            'GOOGLE_SIGN_IN_SERVER_CLIENT_ID',
            defaultValue: '136702856321-rujn2tqcd887q9u3o4vt4pvkbbeds81f.apps.googleusercontent.com',
          ).isEmpty
          ? null
          : const String.fromEnvironment(
              'GOOGLE_SIGN_IN_SERVER_CLIENT_ID',
              defaultValue: '136702856321-rujn2tqcd887q9u3o4vt4pvkbbeds81f.apps.googleusercontent.com',
            ),
    );
    await _signInInitialization;
    final user = await GoogleSignIn.instance.authenticate();
    final authorization = await user.authorizationClient.authorizeScopes([
      _scope,
    ]);
    final client = authorization.authClient(scopes: [_scope]);
    return (drive.DriveApi(client), client);
  }

  static Future<List<Map<String, dynamic>>> listBackups() =>
      CloudApi.listBackups();

  static Future<void> createBackup(String password) async {
    final bytes = await DBHelper.createPortableBackup(password);
    final digest = sha256.convert(bytes).toString();
    final id = _newId();
    final (api, client) = await _openDrive();
    String? driveFileId;
    try {
      final uploaded = await api.files.create(
        drive.File(
          name: 'shop-pos-backup-$id.db',
          parents: const ['appDataFolder'],
          mimeType: 'application/octet-stream',
          appProperties: {'backupId': id, 'sha256': digest},
        ),
        uploadMedia: drive.Media(
          Stream<List<int>>.value(bytes),
          bytes.length,
          contentType: 'application/octet-stream',
        ),
        $fields: 'id',
      );
      driveFileId = uploaded.id;
      if (driveFileId == null) {
        throw StateError('Google Drive did not return a file ID.');
      }
      await CloudApi.createBackupMetadata(
        id: id,
        driveFileId: driveFileId,
        sizeBytes: bytes.length,
        sha256: digest,
      );
    } catch (_) {
      if (driveFileId != null) {
        await api.files.delete(driveFileId);
      }
      rethrow;
    } finally {
      client.close();
    }
  }

  static Future<void> restoreBackup(
    Map<String, dynamic> backup,
    String password,
  ) async {
    final (api, client) = await _openDrive();
    try {
      final driveFileId = backup['driveFileId'] as String;
      final media = await api.files.get(
        driveFileId,
        downloadOptions: drive.DownloadOptions.fullMedia,
      );
      if (media is! drive.Media) {
        throw StateError('Google Drive returned an invalid backup file.');
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in media.stream) {
        builder.add(chunk);
        if (builder.length > 512 * 1024 * 1024) {
          throw StateError('Backup file is larger than 512 MB.');
        }
      }
      final bytes = builder.takeBytes();
      final expectedHash = backup['sha256'] as String;
      if (sha256.convert(bytes).toString() != expectedHash) {
        throw StateError('Backup checksum verification failed.');
      }
      await DBHelper.restorePortableBackup(bytes, password: password);
    } finally {
      client.close();
    }
  }

  static Future<void> deleteBackup(Map<String, dynamic> backup) async {
    final (api, client) = await _openDrive();
    try {
      await api.files.delete(backup['driveFileId'] as String);
      await CloudApi.deleteBackupMetadata(backup['id'] as String);
    } finally {
      client.close();
    }
  }

  static String _newId() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0'));
    final value = hex.join();
    return '${value.substring(0, 8)}-${value.substring(8, 12)}-'
        '${value.substring(12, 16)}-${value.substring(16, 20)}-'
        '${value.substring(20)}';
  }
}
