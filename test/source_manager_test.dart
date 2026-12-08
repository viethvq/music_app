import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/data/library_repository.dart';
import 'package:music_app/data/models.dart';
import 'package:music_app/sources/gdrive_auth.dart';
import 'package:music_app/sources/gdrive_source.dart';
import 'package:music_app/sources/music_source.dart';
import 'package:music_app/sources/source_manager.dart';

class _FakeRepo implements LibraryRepository {
  @override
  List<SourceConfig> loadSources() => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('SourceManager.get không bị deadlock với whenComplete', () async {
    final manager = SourceManager(_FakeRepo());
    await expectLater(
      manager.get('missing').timeout(const Duration(seconds: 2)),
      throwsA(isA<SourceException>()),
    );
    await expectLater(
      manager.get('missing').timeout(const Duration(seconds: 2)),
      throwsA(isA<SourceException>()),
    );
  });

  test('BuiltInPublicDrive.parseBase64 giải mã đúng nhiều kho tiếng Việt', () {
    final payload = jsonEncode([
      {
        'id': 'builtin_gdrive_public',
        'name': 'Kho nhạc ViệtHVQ 1',
        'folder_id': 'folder_1',
        'api_key': 'key_1',
      },
      {
        'id': 'builtin_gdrive_public_2',
        'name': 'Kho nhạc ViệtHVQ 2',
        'folder_id': 'folder_2',
        'api_key': 'key_2',
      },
    ]);
    final b64 = base64Encode(utf8.encode(payload));
    final entries = BuiltInPublicDrive.parseBase64(b64);

    expect(entries.length, 2);
    expect(entries[0].id, 'builtin_gdrive_public');
    expect(entries[0].name, 'Kho nhạc ViệtHVQ 1');
    expect(entries[0].folderId, 'folder_1');
    expect(entries[0].apiKey, 'key_1');
    expect(entries[1].id, 'builtin_gdrive_public_2');
    expect(entries[1].name, 'Kho nhạc ViệtHVQ 2');
    expect(entries[1].folderId, 'folder_2');
    expect(entries[1].apiKey, 'key_2');

    expect(
      SourceConfig(
        id: 'builtin_gdrive_public',
        type: SourceType.gdrive,
        name: '1',
      ).isBuiltInPublicDrive,
      isTrue,
    );
    expect(
      SourceConfig(
        id: 'builtin_gdrive_public_2',
        type: SourceType.gdrive,
        name: '2',
      ).isBuiltInPublicDrive,
      isTrue,
    );
    expect(
      SourceConfig(
        id: 'custom_source',
        type: SourceType.gdrive,
        name: 'C',
      ).isBuiltInPublicDrive,
      isFalse,
    );
  });

  test('GDriveSource.extractFolderId tách đúng ID từ URL và chuỗi thuần', () {
    expect(
      GDriveSource.extractFolderId(
          'https://drive.google.com/drive/folders/1AbCdEfGhIjKlMnOpQrStUvWxYz12345?usp=sharing'),
      '1AbCdEfGhIjKlMnOpQrStUvWxYz12345',
    );
    expect(
      GDriveSource.extractFolderId(
          'https://drive.google.com/drive/u/0/folders/1-ZyXwVuTsRqPoNmLkJiHgFeDcBa9876'),
      '1-ZyXwVuTsRqPoNmLkJiHgFeDcBa9876',
    );
    expect(
      GDriveSource.extractFolderId(
          'https://drive.google.com/open?id=1-ZyXwVuTsRqPoNmLkJiHgFeDcBa9876'),
      '1-ZyXwVuTsRqPoNmLkJiHgFeDcBa9876',
    );
    expect(
      GDriveSource.extractFolderId('  1AbCdEfGhIjKlMnOpQrStUvWxYz12345  '),
      '1AbCdEfGhIjKlMnOpQrStUvWxYz12345',
    );
    expect(GDriveSource.extractFolderId('https://example.com/abc'), '');
  });

  test('GDriveSource.sanitizeError che API key trong thông báo lỗi', () {
    const raw =
        'ClientException: Failed host lookup, uri=https://www.googleapis.com/drive/v3/files?q=abc&key=SECRET_KEY_12345';
    final clean = GDriveSource.sanitizeError(raw);
    expect(clean.contains('SECRET_KEY_12345'), isFalse);
    expect(clean, contains('key=***'));
  });
}
