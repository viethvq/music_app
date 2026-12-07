import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Lưu mật khẩu NAS, token Google... vào kho bảo mật của hệ điều hành
/// (Windows Credential Manager / Android Keystore).
class SecureStore {
  SecureStore._();
  static final instance = SecureStore._();

  final _s = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  Future<String?> read(String key) async {
    try {
      return await _s.read(key: key);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String key, String? value) async {
    if (value == null) {
      await _s.delete(key: key);
    } else {
      await _s.write(key: key, value: value);
    }
  }

  Future<void> delete(String key) => _s.delete(key: key);

  static String smbPasswordKey(String sourceId) => 'smb_pw_$sourceId';
  static String driveTokenKey(String sourceId) => 'gdrive_tok_$sourceId';
  static String driveApiKey(String sourceId) => 'gdrive_apikey_$sourceId';
  static const driveClientIdKey = 'gdrive_client_id';
  static const driveClientSecretKey = 'gdrive_client_secret';
}
