import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../data/models.dart';
import 'gdrive_auth.dart';
import 'music_source.dart';

/// Nguồn Google Drive cá nhân hoặc thư mục chia sẻ công khai (Drive API v3).
class GDriveSource implements MusicSource {
  GDriveSource(this._config, DriveAuth auth, DriveTokens tokens)
      : _auth = auth,
        _tokens = tokens,
        _apiKey = null;

  GDriveSource.publicApiKey(this._config, String apiKey)
      : _auth = null,
        _tokens = null,
        _apiKey = apiKey.trim();

  final SourceConfig _config;
  final DriveAuth? _auth;
  final DriveTokens? _tokens;
  final String? _apiKey;
  final http.Client _client = http.Client();
  Future<void>? _refreshing;

  bool get _isPublic => _apiKey != null && _apiKey.isNotEmpty;

  static const _api = 'https://www.googleapis.com/drive/v3';
  static const folderMime = 'application/vnd.google-apps.folder';

  Uri _withKey(Uri url) => _isPublic
      ? url.replace(queryParameters: {...url.queryParameters, 'key': _apiKey!})
      : url;

  static String _extractError(String body) {
    try {
      final j = jsonDecode(body);
      if (j is Map && j['error'] is Map && j['error']['message'] is String) {
        return j['error']['message'] as String;
      }
    } catch (_) {}
    return body;
  }

  @override
  SourceConfig get config => _config;

  @override
  bool get isConnected => true;

  @override
  Future<void> connect() {
    if (_isPublic) return Future.value();
    return _token();
  }

  @override
  Future<void> dispose() async => _client.close();

  @override
  List<(String, String)> get scanRoots =>
      [for (final f in _config.driveFolders) (f.id, f.name)];

  Future<String> _token() async {
    final tokens = _tokens!;
    final auth = _auth!;
    if (tokens.isExpired) {
      _refreshing ??= () async {
        try {
          await auth.refresh(tokens);
          await DriveAuth.saveTokens(_config.id, tokens);
        } finally {
          _refreshing = null;
        }
      }();
      await _refreshing;
    }
    return tokens.accessToken;
  }

  Future<http.Response> _get(Uri url, {Map<String, String>? headers}) async {
    final target = _withKey(url);
    for (var attempt = 0; attempt < 3; attempt++) {
      final res = await _client.get(target, headers: {
        if (!_isPublic) 'Authorization': 'Bearer ${await _token()}',
        ...?headers,
      });
      if (!_isPublic && res.statusCode == 401 && attempt == 0) {
        _tokens!.expiry = DateTime.fromMillisecondsSinceEpoch(0);
        continue;
      }
      if ((res.statusCode == 429 || res.statusCode >= 500) && attempt < 2) {
        await Future.delayed(Duration(milliseconds: 600 * (attempt + 1)));
        continue;
      }
      return res;
    }
    throw SourceException('Google Drive không phản hồi', isNetwork: true);
  }

  /// Liệt kê toàn bộ file/thư mục con của 1 folder (tự phân trang).
  Future<List<Map<String, dynamic>>> listRaw(String folderId,
      {bool foldersOnly = false, bool sharedWithMe = false}) async {
    final out = <Map<String, dynamic>>[];
    String? pageToken;
    final q = StringBuffer(sharedWithMe
        ? 'sharedWithMe and trashed=false'
        : "'$folderId' in parents and trashed=false");
    if (foldersOnly) q.write(" and mimeType='$folderMime'");
    do {
      final url = Uri.parse('$_api/files').replace(queryParameters: {
        'q': q.toString(),
        'pageSize': '1000',
        'fields':
            'nextPageToken,files(id,name,mimeType,size,modifiedTime,shortcutDetails)',
        'orderBy': 'folder,name',
        'supportsAllDrives': 'true',
        'includeItemsFromAllDrives': 'true',
        if (pageToken != null) 'pageToken': pageToken,
      });
      final res = await _get(url);
      if (res.statusCode != 200) {
        throw SourceException(
            'Lỗi Drive (${res.statusCode}): ${_extractError(res.body)}',
            isAuth: res.statusCode == 401 || res.statusCode == 403);
      }
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      out.addAll((j['files'] as List).cast<Map<String, dynamic>>());
      pageToken = j['nextPageToken'] as String?;
    } while (pageToken != null);
    return out;
  }

  @override
  Future<List<RemoteEntry>> list(String ref) async {
    final files = await listRaw(ref);
    return [
      for (final f in files)
        if (!(f['name'] as String).startsWith('.')) _entry(f)
    ];
  }

  RemoteEntry _entry(Map<String, dynamic> f) {
    var id = f['id'] as String;
    var mime = f['mimeType'] as String? ?? '';
    // Shortcut -> trỏ tới file/thư mục gốc
    final sc = f['shortcutDetails'] as Map<String, dynamic>?;
    if (mime == 'application/vnd.google-apps.shortcut' && sc != null) {
      id = sc['targetId'] as String;
      mime = sc['targetMimeType'] as String? ?? '';
    }
    return RemoteEntry(
      ref: id,
      name: f['name'] as String,
      isDir: mime == folderMime,
      size: int.tryParse(f['size']?.toString() ?? '') ?? 0,
      modified: DateTime.tryParse(f['modifiedTime'] as String? ?? ''),
    );
  }

  Uri _media(String id) => Uri.parse('$_api/files/$id')
      .replace(queryParameters: {'alt': 'media', 'supportsAllDrives': 'true'});

  @override
  Future<Uint8List> readRange(String ref, int offset, int length) async {
    final res = await _get(_media(ref),
        headers: {'Range': 'bytes=$offset-${offset + length - 1}'});
    if (res.statusCode == 206 || res.statusCode == 200) {
      final b = res.bodyBytes;
      if (res.statusCode == 200 && (offset > 0 || b.length > length)) {
        final end = math.min(offset + length, b.length);
        return Uint8List.sublistView(b, math.min(offset, b.length), end);
      }
      return b;
    }
    if (res.statusCode == 416) return Uint8List(0);
    throw SourceException('Lỗi đọc Drive (${res.statusCode})');
  }

  @override
  Stream<List<int>> openRead(String ref, int start, int endInclusive) async* {
    final target = _withKey(_media(ref));
    for (var attempt = 0; attempt < 2; attempt++) {
      final req = http.Request('GET', target)
        ..headers['Range'] = 'bytes=$start-$endInclusive';
      if (!_isPublic) {
        req.headers['Authorization'] = 'Bearer ${await _token()}';
      }
      final res = await _client.send(req);
      if (!_isPublic && res.statusCode == 401 && attempt == 0) {
        await res.stream.drain<void>();
        _tokens!.expiry = DateTime.fromMillisecondsSinceEpoch(0);
        continue;
      }
      if (res.statusCode != 206 && res.statusCode != 200) {
        await res.stream.drain<void>();
        throw SourceException('Lỗi stream Drive (${res.statusCode})',
            isNetwork: true);
      }
      yield* res.stream;
      return;
    }
  }

  @override
  Future<Uint8List?> readSibling(String parentRef, String name) async {
    if (parentRef.isEmpty) return null;
    final escaped = name.replaceAll('\\', '\\\\').replaceAll("'", "\\'");
    final url = Uri.parse('$_api/files').replace(queryParameters: {
      'q': "'$parentRef' in parents and name='$escaped' and trashed=false",
      'fields': 'files(id,size)',
      'pageSize': '1',
      'supportsAllDrives': 'true',
      'includeItemsFromAllDrives': 'true',
    });
    final res = await _get(url);
    if (res.statusCode != 200) return null;
    final files = (jsonDecode(res.body) as Map<String, dynamic>)['files'] as List;
    if (files.isEmpty) return null;
    final id = (files.first as Map<String, dynamic>)['id'] as String;
    final r = await _get(_media(id));
    return r.statusCode == 200 ? r.bodyBytes : null;
  }
}
