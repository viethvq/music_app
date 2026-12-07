import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../services/secure_store.dart';

/// Token OAuth của Google Drive.
class DriveTokens {
  DriveTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.expiry,
  });
  String accessToken;
  final String refreshToken;
  DateTime expiry;

  bool get isExpired =>
      DateTime.now().isAfter(expiry.subtract(const Duration(seconds: 90)));

  Map<String, dynamic> toJson() => {
        'access': accessToken,
        'refresh': refreshToken,
        'expiry': expiry.toIso8601String(),
      };

  factory DriveTokens.fromJson(Map<String, dynamic> j) => DriveTokens(
        accessToken: j['access'] as String,
        refreshToken: j['refresh'] as String,
        expiry: DateTime.parse(j['expiry'] as String),
      );
}

class DriveClientCredentials {
  const DriveClientCredentials(this.clientId, this.clientSecret);
  final String clientId;
  final String clientSecret;
  bool get isValid => clientId.isNotEmpty;

  static const _builtInId = String.fromEnvironment('GDRIVE_CLIENT_ID');
  static const _builtInSecret = String.fromEnvironment('GDRIVE_CLIENT_SECRET');

  static bool get hasBuiltIn => _builtInId.trim().isNotEmpty;
  static DriveClientCredentials get builtIn =>
      DriveClientCredentials(_builtInId.trim(), _builtInSecret.trim());

  /// Ưu tiên giá trị người dùng tuỳ chỉnh trong app (nếu có), sau đó tới --dart-define nhúng sẵn.
  static Future<DriveClientCredentials> load() async {
    final custom = await loadCustom();
    if (custom != null) return custom;
    return builtIn;
  }

  static Future<DriveClientCredentials?> loadCustom() async {
    final storedId =
        (await SecureStore.instance.read(SecureStore.driveClientIdKey) ?? '')
            .trim();
    if (storedId.isEmpty) return null;
    final storedSecret = (await SecureStore.instance
                .read(SecureStore.driveClientSecretKey) ??
            '')
        .trim();
    return DriveClientCredentials(storedId, storedSecret);
  }

  static Future<void> save(String id, String secret) async {
    final cleanId = id.trim();
    final cleanSecret = secret.trim();
    if (cleanId.isEmpty ||
        (hasBuiltIn &&
            cleanId == builtIn.clientId &&
            cleanSecret == builtIn.clientSecret)) {
      await clearCustom();
      return;
    }
    await SecureStore.instance.write(SecureStore.driveClientIdKey, cleanId);
    await SecureStore.instance
        .write(SecureStore.driveClientSecretKey, cleanSecret);
  }

  static Future<void> clearCustom() async {
    await SecureStore.instance.delete(SecureStore.driveClientIdKey);
    await SecureStore.instance.delete(SecureStore.driveClientSecretKey);
  }
}

/// OAuth 2.0 cho tài khoản Google cá nhân - luồng "Installed app" dùng
/// loopback (http://127.0.0.1:port) + PKCE. Chạy được trên Windows và Android
/// với cùng 1 OAuth Client loại "Desktop app".
class DriveAuth {
  DriveAuth(this.creds);
  final DriveClientCredentials creds;

  static const scopes = [
    'https://www.googleapis.com/auth/drive.readonly',
    'openid',
    'email',
  ];

  static const _authEndpoint = 'https://accounts.google.com/o/oauth2/v2/auth';
  static const _tokenEndpoint = 'https://oauth2.googleapis.com/token';

  /// Mở trình duyệt cho người dùng đăng nhập, chờ Google redirect về loopback.
  Future<DriveTokens> signIn() async {
    if (!creds.isValid) {
      throw StateError('Chưa cấu hình Google OAuth Client ID');
    }
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirect = 'http://127.0.0.1:${server.port}';
    final verifier = _randomString(64);
    final challenge = base64Url
        .encode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');
    final state = _randomString(24);

    final url = Uri.parse(_authEndpoint).replace(queryParameters: {
      'client_id': creds.clientId,
      'redirect_uri': redirect,
      'response_type': 'code',
      'scope': scopes.join(' '),
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'state': state,
      'access_type': 'offline',
      'prompt': 'consent',
    });

    try {
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw StateError('Không mở được trình duyệt');
      }
      String? code;
      await for (final req in server.timeout(const Duration(minutes: 5))) {
        final q = req.uri.queryParameters;
        if (q['state'] != state) {
          req.response
            ..statusCode = 400
            ..close();
          continue;
        }
        final ok = q['code'] != null;
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.html
          ..write(_resultPage(ok, q['error']));
        await req.response.close();
        if (!ok) throw StateError('Đăng nhập bị huỷ: ${q['error']}');
        code = q['code'];
        break;
      }
      if (code == null) throw StateError('Không nhận được mã xác thực');

      final res = await http.post(Uri.parse(_tokenEndpoint), body: {
        'code': code,
        'client_id': creds.clientId,
        if (creds.clientSecret.isNotEmpty) 'client_secret': creds.clientSecret,
        'redirect_uri': redirect,
        'grant_type': 'authorization_code',
        'code_verifier': verifier,
      });
      if (res.statusCode != 200) {
        throw StateError('Đổi mã thất bại: ${res.body}');
      }
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final refresh = j['refresh_token'] as String?;
      if (refresh == null) {
        throw StateError('Google không trả refresh_token, hãy thử lại.');
      }
      return DriveTokens(
        accessToken: j['access_token'] as String,
        refreshToken: refresh,
        expiry: DateTime.now()
            .add(Duration(seconds: (j['expires_in'] as num).toInt())),
      );
    } on TimeoutException {
      throw StateError('Hết thời gian chờ đăng nhập (5 phút)');
    } finally {
      await server.close(force: true);
    }
  }

  Future<void> refresh(DriveTokens t) async {
    final res = await http.post(Uri.parse(_tokenEndpoint), body: {
      'client_id': creds.clientId,
      if (creds.clientSecret.isNotEmpty) 'client_secret': creds.clientSecret,
      'refresh_token': t.refreshToken,
      'grant_type': 'refresh_token',
    });
    if (res.statusCode != 200) {
      throw DriveAuthExpired(res.body);
    }
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    t.accessToken = j['access_token'] as String;
    t.expiry =
        DateTime.now().add(Duration(seconds: (j['expires_in'] as num).toInt()));
  }

  static Future<DriveTokens?> loadTokens(String sourceId) async {
    final s =
        await SecureStore.instance.read(SecureStore.driveTokenKey(sourceId));
    if (s == null) return null;
    try {
      return DriveTokens.fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveTokens(String sourceId, DriveTokens t) =>
      SecureStore.instance
          .write(SecureStore.driveTokenKey(sourceId), jsonEncode(t.toJson()));

  static Future<String> fetchEmail(String accessToken) async {
    final res = await http.get(
      Uri.parse(
          'https://www.googleapis.com/drive/v3/about?fields=user(emailAddress)'),
      headers: {'Authorization': 'Bearer $accessToken'},
    );
    if (res.statusCode != 200) return '';
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    return (j['user'] as Map?)?['emailAddress'] as String? ?? '';
  }

  static String _randomString(int len) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final r = Random.secure();
    return List.generate(len, (_) => chars[r.nextInt(chars.length)]).join();
  }

  static String _resultPage(bool ok, String? error) => '''
<!doctype html><html><head><meta charset="utf-8"><title>ViệtHVQ Music</title>
<style>body{font-family:Segoe UI,Roboto,sans-serif;background:#0f0f14;color:#eee;
display:flex;align-items:center;justify-content:center;height:100vh;margin:0}
.c{text-align:center}h1{font-weight:600}</style></head><body><div class="c">
<h1>${ok ? '✅ Đăng nhập thành công' : '❌ Đăng nhập thất bại'}</h1>
<p>${ok ? 'Bạn có thể đóng tab này và quay lại ViệtHVQ Music.' : (error ?? '')}</p>
</div></body></html>''';
}

class DriveAuthExpired implements Exception {
  DriveAuthExpired(this.detail);
  final String detail;
  @override
  String toString() =>
      'Phiên đăng nhập Google đã hết hạn, vui lòng đăng nhập lại.';
}

/// Một kho Google Drive công khai mặc định (API Key chỉ đọc).
class BuiltInPublicDriveEntry {
  const BuiltInPublicDriveEntry({
    required this.id,
    required this.name,
    required this.folderId,
    required this.apiKey,
  });

  final String id;
  final String name;
  final String folderId;
  final String apiKey;
}

/// Danh sách kho Google Drive công khai nhúng sẵn khi build (API Key chỉ đọc).
class BuiltInPublicDrive {
  static const sourceIdPrefix = 'builtin_gdrive_public';
  static const _sourcesB64 = String.fromEnvironment('GDRIVE_PUBLIC_SOURCES_B64');
  static const _catalogUrlEnv = String.fromEnvironment('GDRIVE_CATALOG_URL');
  static const defaultCatalogUrl =
      'https://raw.githubusercontent.com/viethvq/music_app/main/catalog/catalog.json.gz';
  static const _legacyApiKey = String.fromEnvironment('GDRIVE_PUBLIC_API_KEY');
  static const _legacyFolderId =
      String.fromEnvironment('GDRIVE_PUBLIC_FOLDER_ID');
  static const _legacyName = String.fromEnvironment('GDRIVE_PUBLIC_NAME');

  static List<BuiltInPublicDriveEntry>? _cached;

  static List<BuiltInPublicDriveEntry> get entries => _cached ??= _loadAll();

  static bool get isConfigured => entries.isNotEmpty;

  static String get defaultApiKey =>
      entries.isEmpty ? '' : entries.first.apiKey;

  static String get catalogUrl {
    final custom = _catalogUrlEnv.trim();
    if (custom.isNotEmpty) return custom;
    return isConfigured ? defaultCatalogUrl : '';
  }

  static String get coversBaseUrl {
    final url = catalogUrl;
    if (url.isEmpty) return '';
    return Uri.parse(url).resolve('covers/').toString();
  }

  static BuiltInPublicDriveEntry? byId(String id) {
    for (final e in entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  static List<BuiltInPublicDriveEntry> _loadAll() {
    if (_sourcesB64.trim().isNotEmpty) {
      final parsed = parseBase64(_sourcesB64);
      if (parsed.isNotEmpty) return parsed;
    }
    final key = _legacyApiKey.trim();
    final folder = _legacyFolderId.trim();
    if (key.isNotEmpty && folder.isNotEmpty) {
      final n = _legacyName.trim();
      return [
        BuiltInPublicDriveEntry(
          id: sourceIdPrefix,
          name: n.isEmpty ? 'Kho nhạc ViệtHVQ' : n,
          folderId: folder,
          apiKey: key,
        ),
      ];
    }
    return const [];
  }

  static List<BuiltInPublicDriveEntry> parseBase64(String b64) {
    try {
      final raw = utf8.decode(base64Decode(b64.trim()));
      final decoded = jsonDecode(raw);
      final list = decoded is List
          ? decoded
          : (decoded is Map && decoded['sources'] is List)
              ? decoded['sources'] as List
              : const [];
      final out = <BuiltInPublicDriveEntry>[];
      for (var i = 0; i < list.length; i++) {
        final item = list[i];
        if (item is! Map) continue;
        final folderId = (item['folder_id'] ?? '').toString().trim();
        final apiKey = (item['api_key'] ?? '').toString().trim();
        if (folderId.isEmpty || apiKey.isEmpty) continue;
        final rawId = (item['id'] ?? '').toString().trim();
        final id = rawId.isNotEmpty
            ? rawId
            : (i == 0 ? sourceIdPrefix : '${sourceIdPrefix}_${i + 1}');
        final rawName = (item['name'] ?? '').toString().trim();
        final name = rawName.isNotEmpty
            ? rawName
            : (list.length == 1
                ? 'Kho nhạc ViệtHVQ'
                : 'Kho nhạc ViệtHVQ ${i + 1}');
        out.add(BuiltInPublicDriveEntry(
          id: id,
          name: name,
          folderId: folderId,
          apiKey: apiKey,
        ));
      }
      return List.unmodifiable(out);
    } catch (_) {
      return const [];
    }
  }
}
