import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/scanner/tag_reader.dart';
import 'package:music_app/services/lyrics_service.dart';

Uint8List _buildId3v23(List<(String id, List<int> payload)> frames) {
  final body = BytesBuilder();
  for (final (id, payload) in frames) {
    body.add(latin1.encode(id));
    final sz = payload.length;
    body.add([
      (sz >> 24) & 0xff,
      (sz >> 16) & 0xff,
      (sz >> 8) & 0xff,
      sz & 0xff,
    ]);
    body.add([0, 0]);
    body.add(payload);
  }
  final b = body.toBytes();
  final len = b.length;
  final hdr = [
    0x49, 0x44, 0x33, // ID3
    3, 0, // v2.3
    0, // flags
    (len >> 21) & 0x7f,
    (len >> 14) & 0x7f,
    (len >> 7) & 0x7f,
    len & 0x7f,
  ];
  return Uint8List.fromList([...hdr, ...b]);
}

List<int> _utf16LeFrame(String text) {
  final out = <int>[1, 0xFF, 0xFE]; // UTF-16 với BOM LE
  for (final u in text.codeUnits) {
    out.add(u & 0xff);
    out.add((u >> 8) & 0xff);
  }
  return out;
}

void main() {
  test('TagReader.parseId3Bytes đọc đúng tiêu đề tiếng Việt UTF-16 & UTF-8', () {
    final raw = _buildId3v23([
      ('TIT2', _utf16LeFrame('Nơi Này Có Anh')),
      ('TPE1', [3, ...utf8.encode('Sơn Tùng M-TP')]),
      ('TALB', [3, ...utf8.encode('m-tp M-TP')]),
      ('TRCK', [0, ...latin1.encode('3/12')]),
      ('TYER', [0, ...latin1.encode('2017')]),
      ('TCON', [0, ...latin1.encode('(13)')]),
    ]);

    final info = TagInfo();
    TagReader.parseId3Bytes(raw, info);
    expect(info.title, 'Nơi Này Có Anh');
    expect(info.artist, 'Sơn Tùng M-TP');
    expect(info.album, 'm-tp M-TP');
    expect(info.trackNo, 3);
    expect(info.year, 2017);
    expect(info.genre, 'Pop');
  });

  test('LyricsService.parse hỗ trợ LRC nhiều timestamp và sắp xếp thời gian', () {
    const lrc = '''
[ar:Ca sĩ]
[00:20.00]Câu thứ hai
[00:10.50][00:30.00]Điệp khúc
''';
    final parsed = LyricsService.parse(lrc);
    expect(parsed.isSynced, isTrue);
    expect(parsed.lines.length, 3);
    expect(parsed.lines[0].text, 'Điệp khúc');
    expect(parsed.lines[1].text, 'Câu thứ hai');
    expect(parsed.lines[2].text, 'Điệp khúc');
    expect(parsed.indexAt(const Duration(seconds: 21)), 1);
  });
}
