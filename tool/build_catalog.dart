import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:music_app/core/utils.dart';
import 'package:music_app/scanner/tag_reader.dart';

const _driveApi = 'https://www.googleapis.com/drive/v3';
const _folderMime = 'application/vnd.google-apps.folder';
const _shortcutMime = 'application/vnd.google-apps.shortcut';

class _SourceSpec {
  _SourceSpec({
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

class _DriveFileJob {
  _DriveFileJob({
    required this.ref,
    required this.parentRef,
    required this.folderDisplay,
    required this.fileName,
    required this.size,
    required this.mtime,
  });
  final String ref;
  final String parentRef;
  final String folderDisplay;
  final String fileName;
  final int size;
  final int mtime;
}

Future<void> main(List<String> args) async {
  var configPath = 'packaging/gdrive_public.json';
  var outPath = 'catalog/catalog.json.gz';

  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--config' && i + 1 < args.length) {
      configPath = args[++i];
    } else if (args[i] == '--out' && i + 1 < args.length) {
      outPath = args[++i];
    }
  }

  final specs = _loadSpecs(configPath);
  if (specs.isEmpty) {
    stderr.writeln('Không tìm thấy cấu hình nguồn Drive nào.');
    exitCode = 1;
    return;
  }

  final outFile = File(outPath);
  final prevBySource = <String, Map<String, Map<String, dynamic>>>{};
  Map<String, dynamic>? prevRootSources;

  if (await outFile.exists()) {
    try {
      final raw = utf8.decode(gzip.decode(await outFile.readAsBytes()));
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> &&
          decoded['sources'] is Map<String, dynamic>) {
        final sMap = decoded['sources'] as Map<String, dynamic>;
        prevRootSources = sMap;
        for (final entry in sMap.entries) {
          final items = entry.value;
          if (items is! List) continue;
          final map = <String, Map<String, dynamic>>{};
          for (final item in items) {
            if (item is Map) {
              final m = item.cast<String, dynamic>();
              final ref = (m['r'] as String?) ?? '';
              if (ref.isNotEmpty) map[ref] = m;
            }
          }
          prevBySource[entry.key] = map;
        }
      }
    } catch (e) {
      stderr.writeln('Cảnh báo: không đọc được catalog cũ ($e), sẽ quét lại.');
    }
  }

  final client = http.Client();
  final newSources = <String, List<Map<String, dynamic>>>{};
  var totalTracks = 0;
  var totalReused = 0;
  var totalScanned = 0;

  try {
    for (final spec in specs) {
      stdout.writeln('Đang duyệt kho ${spec.id} (${spec.name})...');
      final jobs = await _listAllAudio(client, spec.folderId, spec.apiKey);
      final cached = prevBySource[spec.id] ?? const {};

      final records = <Map<String, dynamic>>[];
      final toRead = <_DriveFileJob>[];

      for (final job in jobs) {
        final old = cached[job.ref];
        if (old != null &&
            (old['s'] as num?)?.toInt() == job.size &&
            (old['m'] as num?)?.toInt() == job.mtime &&
            (old['m'] as num?)?.toInt() != 0) {
          final updated = Map<String, dynamic>.from(old);
          updated['p'] = job.parentRef;
          if (job.folderDisplay.isNotEmpty) {
            updated['f'] = job.folderDisplay;
          } else {
            updated.remove('f');
          }
          updated['n'] = job.fileName;
          records.add(updated);
          totalReused++;
        } else {
          toRead.add(job);
        }
      }

      if (toRead.isNotEmpty) {
        stdout.writeln(
            '  Đọc tag ${toRead.length} bài mới/thay đổi (tái sử dụng ${records.length} bài)...');
        var cursor = 0;
        final workers = math.min(8, toRead.length);
        Future<void> worker() async {
          while (true) {
            final idx = cursor++;
            if (idx >= toRead.length) return;
            final job = toRead[idx];
            final rec = await _readTrackRecord(client, spec.apiKey, job);
            records.add(rec);
            totalScanned++;
          }
        }

        await Future.wait(List.generate(workers, (_) => worker()));
      } else {
        stdout.writeln('  Không có bài mới (tái sử dụng ${records.length} bài).');
      }

      records.sort((a, b) {
        final fa = (a['f'] as String?) ?? '';
        final fb = (b['f'] as String?) ?? '';
        final fc = fa.compareTo(fb);
        if (fc != 0) return fc;
        final na = (a['n'] as String?) ?? '';
        final nb = (b['n'] as String?) ?? '';
        final nc = na.compareTo(nb);
        if (nc != 0) return nc;
        return ((a['r'] as String?) ?? '').compareTo((b['r'] as String?) ?? '');
      });

      newSources[spec.id] = records;
      totalTracks += records.length;
    }
  } finally {
    client.close();
  }

  if (prevRootSources != null &&
      jsonEncode(prevRootSources) == jsonEncode(newSources)) {
    stdout.writeln(
        'Catalog unchanged ($totalTracks tracks across ${specs.length} sources).');
    return;
  }

  final payload = jsonEncode({
    'version': 1,
    'generatedAt': DateTime.now().toUtc().toIso8601String(),
    'sources': newSources,
  });
  final gz = gzip.encode(utf8.encode(payload));
  if (!await outFile.parent.exists()) {
    await outFile.parent.create(recursive: true);
  }
  await outFile.writeAsBytes(gz, flush: true);
  final kb = (gz.length / 1024).toStringAsFixed(1);
  stdout.writeln(
      'Đã ghi $outPath ($kb KB): $totalTracks bài ($totalReused tái sử dụng, $totalScanned quét mới).');
}

List<_SourceSpec> _loadSpecs(String configPath) {
  String rawJson = '';
  final file = File(configPath);
  if (file.existsSync()) {
    rawJson = file.readAsStringSync();
  } else {
    rawJson = (Platform.environment['GDRIVE_PUBLIC_JSON'] ?? '').trim();
  }
  if (rawJson.trim().isEmpty) return const [];

  final decoded = jsonDecode(rawJson);
  final list = decoded is List
      ? decoded
      : (decoded is Map && decoded['sources'] is List)
          ? decoded['sources'] as List
          : (decoded is Map ? [decoded] : const []);

  final specs = <_SourceSpec>[];
  for (var i = 0; i < list.length; i++) {
    final item = list[i];
    if (item is! Map) continue;
    final folderId = (item['folder_id'] ?? '').toString().trim();
    final apiKey = (item['api_key'] ?? '').toString().trim();
    if (folderId.isEmpty || apiKey.isEmpty) continue;
    final rawId = (item['id'] ?? '').toString().trim();
    final id = rawId.isNotEmpty
        ? rawId
        : (i == 0
            ? 'builtin_gdrive_public'
            : 'builtin_gdrive_public_${i + 1}');
    final rawName = (item['name'] ?? '').toString().trim();
    final name = rawName.isNotEmpty ? rawName : 'Kho nhạc ${i + 1}';
    specs.add(_SourceSpec(
      id: id,
      name: name,
      folderId: folderId,
      apiKey: apiKey,
    ));
  }
  return specs;
}

Future<List<_DriveFileJob>> _listAllAudio(
    http.Client client, String rootFolderId, String apiKey) async {
  final queue = Queue<(String ref, String display)>()..add((rootFolderId, ''));
  final visited = <String>{};
  final jobs = <_DriveFileJob>[];
  var inFlight = 0;
  final done = <void>[];

  Future<void> worker() async {
    while (true) {
      if (queue.isEmpty) {
        if (inFlight == 0) return;
        await Future<void>.delayed(const Duration(milliseconds: 25));
        continue;
      }
      final (dirRef, display) = queue.removeFirst();
      if (!visited.add(dirRef)) continue;
      inFlight++;
      try {
        final entries = await _listFolder(client, dirRef, apiKey);
        for (final f in entries) {
          var id = f['id'] as String? ?? '';
          var mime = f['mimeType'] as String? ?? '';
          final name = f['name'] as String? ?? '';
          if (id.isEmpty || name.isEmpty || name.startsWith('.')) continue;

          final sc = f['shortcutDetails'] as Map<String, dynamic>?;
          if (mime == _shortcutMime && sc != null) {
            id = sc['targetId'] as String? ?? id;
            mime = sc['targetMimeType'] as String? ?? mime;
          }

          if (mime == _folderMime) {
            final child = display.isEmpty ? name : '$display/$name';
            queue.add((id, child));
          } else if (isAudioFile(name)) {
            final size = int.tryParse(f['size']?.toString() ?? '') ?? 0;
            final mtime = DateTime.tryParse(f['modifiedTime'] as String? ?? '')
                    ?.millisecondsSinceEpoch ??
                0;
            jobs.add(_DriveFileJob(
              ref: id,
              parentRef: dirRef,
              folderDisplay: display,
              fileName: name,
              size: size,
              mtime: mtime,
            ));
          }
        }
      } catch (e) {
        if (dirRef == rootFolderId) rethrow;
        stderr.writeln('Cảnh báo lỗi thư mục $display: $e');
      } finally {
        inFlight--;
      }
    }
  }

  done.length = 0;
  await Future.wait(List.generate(6, (_) => worker()));
  return jobs;
}

Future<List<Map<String, dynamic>>> _listFolder(
    http.Client client, String folderId, String apiKey) async {
  final out = <Map<String, dynamic>>[];
  String? pageToken;
  do {
    final uri = Uri.parse('$_driveApi/files').replace(queryParameters: {
      'q': "'$folderId' in parents and trashed=false",
      'pageSize': '1000',
      'fields':
          'nextPageToken,files(id,name,mimeType,size,modifiedTime,shortcutDetails)',
      'orderBy': 'folder,name',
      'supportsAllDrives': 'true',
      'includeItemsFromAllDrives': 'true',
      'key': apiKey,
      if (pageToken != null) 'pageToken': pageToken,
    });
    final res = await _getWithRetry(client, uri);
    if (res.statusCode != 200) {
      throw StateError('Drive API HTTP ${res.statusCode}');
    }
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    out.addAll((j['files'] as List).cast<Map<String, dynamic>>());
    pageToken = j['nextPageToken'] as String?;
  } while (pageToken != null);
  return out;
}

Future<http.Response> _getWithRetry(http.Client client, Uri uri,
    {Map<String, String>? headers}) async {
  for (var attempt = 0; attempt < 4; attempt++) {
    final res = await client
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 25));
    if ((res.statusCode == 429 || res.statusCode >= 500) && attempt < 3) {
      await Future<void>.delayed(Duration(milliseconds: 700 * (attempt + 1)));
      continue;
    }
    return res;
  }
  throw StateError('Drive API không phản hồi');
}

Future<Map<String, dynamic>> _readTrackRecord(
    http.Client client, String apiKey, _DriveFileJob job) async {
  final dot = job.fileName.lastIndexOf('.');
  final ext = dot >= 0 ? job.fileName.substring(dot + 1).toLowerCase() : '';
  final fallback = _parseFilename(job.fileName, job.folderDisplay);

  var title = fallback.title;
  var artist = fallback.artist;
  var album = fallback.album;
  var albumArtist = '';
  var genre = '';
  int? year;
  int? trackNo = fallback.trackNo;
  int? discNo;
  var durationMs = 0;
  var codec = '';
  var bitrate = 0;
  var sampleRate = 0;
  var bits = 0;
  double? trackGain;

  try {
    final tag = await TagReader.read(
      (offset, length) => _readRange(client, job.ref, apiKey, offset, length),
      job.size,
      ext,
    );
    if (tag.title.isNotEmpty) title = tag.title;
    if (tag.artist.isNotEmpty) artist = tag.artist;
    if (tag.album.isNotEmpty) album = tag.album;
    albumArtist = tag.albumArtist;
    genre = tag.genre;
    year = tag.year;
    if (tag.trackNo != null) trackNo = tag.trackNo;
    discNo = tag.discNo;
    durationMs = tag.durationMs;
    codec = tag.codec;
    bitrate = tag.bitrate;
    sampleRate = tag.sampleRate;
    bits = tag.bitsPerSample;
    trackGain = tag.trackGain;
  } catch (_) {
    // Dùng metadata suy ra từ tên file/thư mục nếu đọc tag lỗi
  }

  return {
    'r': job.ref,
    if (job.parentRef.isNotEmpty) 'p': job.parentRef,
    if (job.folderDisplay.isNotEmpty) 'f': job.folderDisplay,
    'n': job.fileName,
    's': job.size,
    'm': job.mtime,
    't': title,
    if (artist.isNotEmpty) 'a': artist,
    if (album.isNotEmpty) 'al': album,
    if (albumArtist.isNotEmpty) 'aa': albumArtist,
    if (genre.isNotEmpty) 'g': genre,
    if (year != null) 'y': year,
    if (trackNo != null) 'tn': trackNo,
    if (discNo != null) 'dn': discNo,
    if (durationMs > 0) 'd': durationMs,
    if (codec.isNotEmpty) 'c': codec,
    if (bitrate > 0) 'br': bitrate,
    if (sampleRate > 0) 'sr': sampleRate,
    if (bits > 0) 'bi': bits,
    if (trackGain != null) 'tg': trackGain,
  };
}

Future<Uint8List> _readRange(http.Client client, String fileId, String apiKey,
    int offset, int length) async {
  if (length <= 0) return Uint8List(0);
  final uri = Uri.parse('$_driveApi/files/$fileId').replace(queryParameters: {
    'alt': 'media',
    'supportsAllDrives': 'true',
    'key': apiKey,
  });
  final res = await _getWithRetry(client, uri,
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
  throw StateError('Read range HTTP ${res.statusCode}');
}

({String title, String artist, String album, int? trackNo}) _parseFilename(
    String fileName, String folder) {
  final dot = fileName.lastIndexOf('.');
  var stem = (dot > 0 ? fileName.substring(0, dot) : fileName).trim();
  int? trackNo;

  final numMatch = RegExp(r'^(\d{1,3})\s*[-._)]\s*(.+)$').firstMatch(stem);
  if (numMatch != null) {
    trackNo = int.tryParse(numMatch.group(1)!);
    stem = numMatch.group(2)!.trim();
  }

  var artist = '';
  var title = stem;
  final dash = stem.indexOf(' - ');
  if (dash > 0) {
    artist = stem.substring(0, dash).trim();
    title = stem.substring(dash + 3).trim();
  }

  var album = '';
  if (folder.isNotEmpty) {
    final parts = folder.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.isNotEmpty) {
      var last = parts.last;
      if (RegExp(r'^(cd|disc|disk)\s*\d+$', caseSensitive: false)
              .hasMatch(last) &&
          parts.length >= 2) {
        last = parts[parts.length - 2];
      }
      album = last;
    }
  }

  return (title: title, artist: artist, album: album, trackNo: trackNo);
}
