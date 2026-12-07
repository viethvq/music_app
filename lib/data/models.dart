import 'dart:convert';

enum SourceType { smb, gdrive }

/// Phiên bản SMB cho phép. App chỉ hỗ trợ SMB2 trở lên.
enum SmbVersionPref { auto, smb3Only, smb2Only }

/// Cấu hình một nguồn nhạc (NAS hoặc Google Drive).
/// Mật khẩu / token KHÔNG lưu ở đây mà lưu trong secure storage.
class SourceConfig {
  SourceConfig({
    required this.id,
    required this.type,
    required this.name,
    this.host = '',
    this.port = 445,
    this.share = '',
    this.rootPath = '',
    this.username = '',
    this.domain = '',
    this.requireEncryption = false,
    this.versionPref = SmbVersionPref.auto,
    this.driveFolders = const [],
    this.accountEmail = '',
    this.drivePublicApi = false,
    this.enabled = true,
    this.lastScan,
  });

  final String id;
  final SourceType type;
  String name;

  // ---- SMB ----
  /// IP, hostname nội bộ hoặc domain public (vd: abc.name.vn).
  String host;

  /// Cổng SMB. Mặc định 445; khi public qua internet thường dùng cổng khác
  /// (NAT port-forward ra 445) vì nhiều nhà mạng chặn 445.
  int port;
  String share;
  String rootPath;
  String username;
  String domain;
  bool requireEncryption;
  SmbVersionPref versionPref;

  // ---- Google Drive ----
  List<DriveFolderRef> driveFolders;
  String accountEmail;
  bool drivePublicApi;

  bool enabled;
  DateTime? lastScan;

  static const builtInPublicDriveId = 'builtin_gdrive_public';
  bool get isBuiltInPublicDrive =>
      id == builtInPublicDriveId || id.startsWith('${builtInPublicDriveId}_');
  bool get isPublicDrive => isBuiltInPublicDrive || drivePublicApi;

  bool get isSmb => type == SourceType.smb;
  bool get isDrive => type == SourceType.gdrive;

  /// Chuỗi host truyền cho libsmb2: "host" hoặc "host:port" (IPv6 -> "[::1]:port").
  String get smbHostString {
    var h = host.trim();
    if (h.contains(':') && !h.startsWith('[')) h = '[$h]';
    return port == 445 ? h : '$h:$port';
  }

  String get subtitle {
    if (isSmb) {
      final p = port == 445 ? '' : ':$port';
      final root = rootPath.isEmpty ? '' : '/$rootPath';
      return 'smb://$host$p/$share$root';
    }
    if (isBuiltInPublicDrive) {
      return 'Kho nhạc mặc định (Google Drive · không cần đăng nhập)';
    }
    if (drivePublicApi) {
      final fid = driveFolders.isEmpty ? '' : driveFolders.first.id;
      return fid.isEmpty
          ? 'Google Drive công khai'
          : 'Google Drive công khai · $fid';
    }
    final n = driveFolders.length;
    return '${accountEmail.isEmpty ? 'Google Drive' : accountEmail} · $n thư mục';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'name': name,
        'host': host,
        'port': port,
        'share': share,
        'rootPath': rootPath,
        'username': username,
        'domain': domain,
        'requireEncryption': requireEncryption,
        'versionPref': versionPref.name,
        'driveFolders': driveFolders.map((e) => e.toJson()).toList(),
        'accountEmail': accountEmail,
        'drivePublicApi': drivePublicApi,
        'enabled': enabled,
        'lastScan': lastScan?.toIso8601String(),
      };

  factory SourceConfig.fromJson(Map<String, dynamic> j) => SourceConfig(
        id: j['id'] as String,
        type: SourceType.values.byName(j['type'] as String),
        name: j['name'] as String? ?? '',
        host: j['host'] as String? ?? '',
        port: (j['port'] as num?)?.toInt() ?? 445,
        share: j['share'] as String? ?? '',
        rootPath: j['rootPath'] as String? ?? '',
        username: j['username'] as String? ?? '',
        domain: j['domain'] as String? ?? '',
        requireEncryption: j['requireEncryption'] as bool? ?? false,
        versionPref: SmbVersionPref.values.asNameMap()[j['versionPref']] ??
            SmbVersionPref.auto,
        driveFolders: ((j['driveFolders'] as List?) ?? const [])
            .map((e) => DriveFolderRef.fromJson(e as Map<String, dynamic>))
            .toList(),
        accountEmail: j['accountEmail'] as String? ?? '',
        drivePublicApi: j['drivePublicApi'] as bool? ?? false,
        enabled: j['enabled'] as bool? ?? true,
        lastScan: j['lastScan'] == null
            ? null
            : DateTime.tryParse(j['lastScan'] as String),
      );

  String encode() => jsonEncode(toJson());
}

class DriveFolderRef {
  const DriveFolderRef({required this.id, required this.name});
  final String id;
  final String name;
  Map<String, dynamic> toJson() => {'id': id, 'name': name};
  factory DriveFolderRef.fromJson(Map<String, dynamic> j) =>
      DriveFolderRef(id: j['id'] as String, name: j['name'] as String);
}

class Track {
  Track({
    required this.id,
    required this.sourceId,
    required this.ref,
    required this.parentRef,
    required this.folder,
    required this.fileName,
    required this.size,
    required this.modified,
    required this.title,
    required this.artist,
    required this.album,
    required this.albumArtist,
    required this.genre,
    this.year,
    this.trackNo,
    this.discNo,
    this.durationMs = 0,
    this.codec = '',
    this.bitrate = 0,
    this.sampleRate = 0,
    this.bitsPerSample = 0,
    this.coverKey,
    this.hasLyrics = false,
    this.playCount = 0,
    this.lastPlayed,
    this.favorite = false,
    this.offlinePath,
    this.trackGain,
    required this.addedAt,
  });

  final int id;
  final String sourceId;

  /// Định danh file trong nguồn: SMB = đường dẫn tương đối trong share,
  /// Drive = file id.
  final String ref;

  /// Định danh thư mục cha (SMB = path, Drive = folder id).
  final String parentRef;

  /// Đường dẫn hiển thị của thư mục (vd: "Pop/Adele - 25").
  final String folder;
  final String fileName;
  final int size;
  final DateTime modified;
  final String title;
  final String artist;
  final String album;
  final String albumArtist;
  final String genre;
  final int? year;
  final int? trackNo;
  final int? discNo;
  final int durationMs;
  final String codec;
  final int bitrate;
  final int sampleRate;
  final int bitsPerSample;
  final String? coverKey;
  final bool hasLyrics;
  final int playCount;
  final DateTime? lastPlayed;
  bool favorite;
  String? offlinePath;
  final double? trackGain;
  final DateTime addedAt;

  String get extension {
    final i = fileName.lastIndexOf('.');
    return i < 0 ? '' : fileName.substring(i + 1).toLowerCase();
  }

  String get displayArtist => artist.isEmpty ? 'Không rõ nghệ sĩ' : artist;
  String get displayAlbum => album.isEmpty ? 'Không rõ album' : album;
  String get effectiveAlbumArtist =>
      albumArtist.isNotEmpty ? albumArtist : artist;
  Duration get duration => Duration(milliseconds: durationMs);

  bool get isLossless =>
      const {'flac', 'alac', 'wav', 'aiff', 'aif', 'ape', 'wv', 'dsf', 'dff'}
          .contains(codec.toLowerCase());

  String get qualityLabel {
    final parts = <String>[];
    if (codec.isNotEmpty) parts.add(codec.toUpperCase());
    if (bitsPerSample > 0 && sampleRate > 0) {
      parts.add('$bitsPerSample-bit / ${(sampleRate / 1000).toStringAsFixed(sampleRate % 1000 == 0 ? 0 : 1)} kHz');
    } else if (sampleRate > 0) {
      parts.add('${(sampleRate / 1000).toStringAsFixed(1)} kHz');
    }
    if (bitrate > 0) parts.add('$bitrate kbps');
    return parts.join(' · ');
  }

  factory Track.fromRow(Map<String, Object?> r) => Track(
        id: r['id'] as int,
        sourceId: r['source_id'] as String,
        ref: r['ref'] as String,
        parentRef: r['parent_ref'] as String? ?? '',
        folder: r['folder'] as String? ?? '',
        fileName: r['file_name'] as String? ?? '',
        size: r['size'] as int? ?? 0,
        modified: DateTime.fromMillisecondsSinceEpoch(r['mtime'] as int? ?? 0),
        title: r['title'] as String? ?? '',
        artist: r['artist'] as String? ?? '',
        album: r['album'] as String? ?? '',
        albumArtist: r['album_artist'] as String? ?? '',
        genre: r['genre'] as String? ?? '',
        year: r['year'] as int?,
        trackNo: r['track_no'] as int?,
        discNo: r['disc_no'] as int?,
        durationMs: r['duration_ms'] as int? ?? 0,
        codec: r['codec'] as String? ?? '',
        bitrate: r['bitrate'] as int? ?? 0,
        sampleRate: r['sample_rate'] as int? ?? 0,
        bitsPerSample: r['bits'] as int? ?? 0,
        coverKey: r['cover_key'] as String?,
        hasLyrics: (r['lyrics'] as String?)?.isNotEmpty ?? false,
        playCount: r['play_count'] as int? ?? 0,
        lastPlayed: r['last_played'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(r['last_played'] as int),
        favorite: (r['favorite'] as int? ?? 0) == 1,
        offlinePath: r['offline_path'] as String?,
        trackGain: (r['track_gain'] as num?)?.toDouble(),
        addedAt:
            DateTime.fromMillisecondsSinceEpoch(r['added_at'] as int? ?? 0),
      );
}

class Album {
  Album({
    required this.key,
    required this.name,
    required this.artist,
    this.year,
    this.coverKey,
    required this.trackCount,
    required this.durationMs,
  });
  final String key;
  final String name;
  final String artist;
  final int? year;
  final String? coverKey;
  final int trackCount;
  final int durationMs;
  String get displayName => name.isEmpty ? 'Không rõ album' : name;
  String get displayArtist => artist.isEmpty ? 'Không rõ nghệ sĩ' : artist;
}

class Artist {
  Artist({
    required this.name,
    required this.albumCount,
    required this.trackCount,
    this.coverKey,
  });
  final String name;
  final int albumCount;
  final int trackCount;
  final String? coverKey;
  String get displayName => name.isEmpty ? 'Không rõ nghệ sĩ' : name;
}

class Genre {
  Genre({required this.name, required this.trackCount, this.coverKey});
  final String name;
  final int trackCount;
  final String? coverKey;
}

class PlaylistInfo {
  PlaylistInfo({
    required this.id,
    required this.name,
    required this.trackCount,
    required this.createdAt,
    this.coverKey,
  });
  final int id;
  final String name;
  final int trackCount;
  final DateTime createdAt;
  final String? coverKey;
}

class FolderNode {
  FolderNode({
    required this.sourceId,
    required this.path,
    required this.name,
    required this.trackCount,
  });
  final String sourceId;
  final String path;
  final String name;
  final int trackCount;
}

enum TrackSort { title, artist, album, recentlyAdded, mostPlayed, duration }
