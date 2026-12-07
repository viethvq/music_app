import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/data/library_repository.dart';
import 'package:music_app/services/catalog_service.dart';

void main() {
  test('CatalogService.encodeGzip và parseGzip bảo toàn tiếng Việt và metadata',
      () {
    final track = TrackWrite(
      sourceId: 'builtin_gdrive_public',
      ref: 'file_id_1',
      parentRef: 'folder_id_1',
      folder: 'Mỹ Tâm/Tâm 9',
      fileName: '01 - Đừng Hỏi Em.flac',
      size: 26337851,
      mtime: 1700000000000,
      title: 'Đừng Hỏi Em',
      artist: 'Mỹ Tâm',
      album: 'Tâm 9',
      albumArtist: 'Mỹ Tâm',
      genre: 'V-Pop',
      year: 2017,
      trackNo: 1,
      discNo: 1,
      durationMs: 261000,
      codec: 'FLAC',
      bitrate: 812,
      sampleRate: 44100,
      bits: 16,
      coverKey: '0123456789abcdef0123456789abcdef01234567',
      trackGain: -3.25,
    );

    final gz = CatalogService.encodeGzip({
      'builtin_gdrive_public': [track],
      'builtin_gdrive_public_2': const [],
    });

    final parsed = CatalogService.parseGzip(gz);
    expect(parsed.keys,
        containsAll(['builtin_gdrive_public', 'builtin_gdrive_public_2']));
    expect(parsed['builtin_gdrive_public_2'], isEmpty);

    final items = parsed['builtin_gdrive_public']!;
    expect(items.length, 1);
    final got = items.first;
    expect(got.ref, 'file_id_1');
    expect(got.parentRef, 'folder_id_1');
    expect(got.folder, 'Mỹ Tâm/Tâm 9');
    expect(got.fileName, '01 - Đừng Hỏi Em.flac');
    expect(got.title, 'Đừng Hỏi Em');
    expect(got.artist, 'Mỹ Tâm');
    expect(got.album, 'Tâm 9');
    expect(got.year, 2017);
    expect(got.trackNo, 1);
    expect(got.durationMs, 261000);
    expect(got.codec, 'FLAC');
    expect(got.bitrate, 812);
    expect(got.sampleRate, 44100);
    expect(got.bits, 16);
    expect(got.coverKey, '0123456789abcdef0123456789abcdef01234567');
    expect(got.trackGain, -3.25);
  });
}
