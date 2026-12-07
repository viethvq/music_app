import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Hàm đọc 1 đoạn byte của file từ xa.
typedef ReadFn = Future<Uint8List> Function(int offset, int length);

class TagInfo {
  String title = '';
  String artist = '';
  String album = '';
  String albumArtist = '';
  String genre = '';
  int? year;
  int? trackNo;
  int? discNo;
  int durationMs = 0;
  int sampleRate = 0;
  int bitrate = 0; // kbps
  int channels = 0;
  int bitsPerSample = 0;
  String codec = '';
  Uint8List? picture;
  int pictureType = -1;
  String? lyrics;
  double? trackGain;

  void setPicture(Uint8List data, int type) {
    if (data.isEmpty) return;
    // Ưu tiên ảnh "Front cover" (type 3)
    if (picture == null || (type == 3 && pictureType != 3)) {
      picture = data;
      pictureType = type;
    }
  }
}

/// Đọc metadata (ID3v1/v2, FLAC, Vorbis/Opus, MP4/M4A, WAV, DSF) chỉ bằng
/// vài lần đọc theo khoảng byte - không tải toàn bộ file.
class TagReader {
  static const _maxBlock = 16 * 1024 * 1024;

  static Future<TagInfo> read(ReadFn readFn, int fileSize, String ext) async {
    final r = _Reader(readFn, fileSize);
    final t = TagInfo();
    final e = ext.toLowerCase();
    try {
      switch (e) {
        case 'mp3':
        case 'mp2':
          await _mp3(r, t);
        case 'flac':
          await _flac(r, t);
        case 'ogg':
        case 'oga':
        case 'opus':
          await _ogg(r, t);
        case 'm4a':
        case 'mp4':
        case 'aac':
        case 'alac':
          final head = await r.read(0, 12);
          if (head.length >= 8 && _fourcc(head, 4) == 'ftyp') {
            await _mp4(r, t);
          } else {
            await _mp3(r, t); // ADTS AAC có thể có ID3
            t.codec = 'aac';
          }
        case 'wav':
          await _wav(r, t);
        case 'dsf':
          await _dsf(r, t);
        default:
          // ape, wv, wma, aiff...: thử ID3v2 ở đầu file
          await _id3v2(r, t);
          t.codec = e;
      }
    } catch (_) {
      // Tag hỏng: bỏ qua, dùng tên file.
    }
    if (t.codec.isEmpty) t.codec = e;
    return t;
  }

  // ====================================================================
  // ID3
  // ====================================================================
  static Future<int> _id3v2(_Reader r, TagInfo t) async {
    final h = await r.read(0, 10);
    if (h.length < 10 || h[0] != 0x49 || h[1] != 0x44 || h[2] != 0x33) {
      return 0;
    }
    final size = _synchsafe(h, 6);
    final footer = (h[5] & 0x10) != 0 ? 10 : 0;
    final data = await r.read(0, math.min(10 + size, _maxBlock));
    parseId3Bytes(data, t);
    return 10 + size + footer;
  }

  /// Parse 1 khối ID3v2 trong bộ nhớ (bắt đầu bằng "ID3").
  static void parseId3Bytes(Uint8List tag, TagInfo t) {
    if (tag.length < 10) return;
    final ver = tag[3];
    final flags = tag[5];
    final size = math.min(_synchsafe(tag, 6), tag.length - 10);
    var data = Uint8List.sublistView(tag, 10, 10 + size);
    if ((flags & 0x80) != 0 && ver < 4) data = _unsync(data);
    var pos = 0;
    if ((flags & 0x40) != 0 && data.length > 4) {
      pos = ver == 3 ? 4 + _u32be(data, 0) : _synchsafe(data, 0);
    }
    final hdr = ver == 2 ? 6 : 10;
    while (pos + hdr <= data.length) {
      if (data[pos] == 0) break;
      final String id;
      int fsize;
      var fflags = 0;
      if (ver == 2) {
        id = latin1.decode(data.sublist(pos, pos + 3));
        fsize = (data[pos + 3] << 16) | (data[pos + 4] << 8) | data[pos + 5];
      } else {
        id = latin1.decode(data.sublist(pos, pos + 4));
        fsize = ver == 4 ? _synchsafe(data, pos + 4) : _u32be(data, pos + 4);
        fflags = (data[pos + 8] << 8) | data[pos + 9];
      }
      if (fsize <= 0 || pos + hdr + fsize > data.length) break;
      var body = Uint8List.sublistView(data, pos + hdr, pos + hdr + fsize);
      if (ver == 4) {
        if ((fflags & 0x0001) != 0 && body.length > 4) {
          body = Uint8List.sublistView(body, 4);
        }
        if ((fflags & 0x0002) != 0) body = _unsync(body);
      }
      if ((fflags & (ver == 4 ? 0x0008 : 0x0080)) == 0) {
        _id3Frame(id, body, t);
      }
      pos += hdr + fsize;
    }
  }

  static void _id3Frame(String id, Uint8List b, TagInfo t) {
    if (b.isEmpty) return;
    String text() => _id3Text(Uint8List.sublistView(b, 1), b[0]);
    switch (id) {
      case 'TIT2':
      case 'TT2':
        t.title = text();
      case 'TPE1':
      case 'TP1':
        t.artist = text();
      case 'TALB':
      case 'TAL':
        t.album = text();
      case 'TPE2':
      case 'TP2':
        t.albumArtist = text();
      case 'TCON':
      case 'TCO':
        t.genre = _genre(text());
      case 'TYER':
      case 'TYE':
      case 'TDRC':
      case 'TDOR':
        t.year ??= _year(text());
      case 'TRCK':
      case 'TRK':
        t.trackNo = _firstInt(text());
      case 'TPOS':
      case 'TPA':
        t.discNo = _firstInt(text());
      case 'TLEN':
        final ms = int.tryParse(text().trim());
        if (ms != null && ms > 0 && t.durationMs == 0) t.durationMs = ms;
      case 'TXXX':
      case 'TXX':
        final enc = b[0];
        final end = _findTerm(b, 1, enc);
        final desc = _id3Text(Uint8List.sublistView(b, 1, end), enc);
        final valStart = end + (enc == 1 || enc == 2 ? 2 : 1);
        if (valStart <= b.length &&
            desc.toUpperCase() == 'REPLAYGAIN_TRACK_GAIN') {
          t.trackGain =
              _gain(_id3Text(Uint8List.sublistView(b, valStart), enc));
        }
      case 'APIC':
        final enc = b[0];
        var p = 1;
        while (p < b.length && b[p] != 0) {
          p++;
        }
        p++; // mime
        if (p >= b.length) return;
        final type = b[p++];
        final dEnd = _findTerm(b, p, enc);
        p = dEnd + (enc == 1 || enc == 2 ? 2 : 1);
        if (p < b.length) t.setPicture(Uint8List.sublistView(b, p), type);
      case 'PIC':
        final enc = b[0];
        if (b.length < 6) return;
        final type = b[4];
        final dEnd = _findTerm(b, 5, enc);
        final p = dEnd + (enc == 1 || enc == 2 ? 2 : 1);
        if (p < b.length) t.setPicture(Uint8List.sublistView(b, p), type);
      case 'USLT':
      case 'ULT':
        final enc = b[0];
        if (b.length < 5) return;
        final dEnd = _findTerm(b, 4, enc);
        final p = dEnd + (enc == 1 || enc == 2 ? 2 : 1);
        if (p < b.length) {
          final l = _id3Text(Uint8List.sublistView(b, p), enc).trim();
          if (l.isNotEmpty) t.lyrics = l;
        }
    }
  }

  static int _findTerm(Uint8List b, int start, int enc) {
    if (enc == 1 || enc == 2) {
      for (var i = start; i + 1 < b.length; i += 2) {
        if (b[i] == 0 && b[i + 1] == 0) return i;
      }
    } else {
      for (var i = start; i < b.length; i++) {
        if (b[i] == 0) return i;
      }
    }
    return b.length;
  }

  static String _id3Text(Uint8List b, int enc) {
    String s;
    switch (enc) {
      case 1:
      case 2:
        s = _utf16(b, bigEndianDefault: enc == 2);
      case 3:
        s = utf8.decode(b, allowMalformed: true);
      default:
        s = _latin1OrUtf8(b);
    }
    // Nhiều giá trị ngăn cách bởi \0
    final parts = s.split('\u0000').map((e) => e.trim()).where((e) => e.isNotEmpty);
    return parts.join('; ');
  }

  static String _utf16(Uint8List b, {bool bigEndianDefault = false}) {
    var be = bigEndianDefault;
    final units = <int>[];
    var i = 0;
    while (i + 1 < b.length) {
      final u = be ? (b[i] << 8) | b[i + 1] : (b[i + 1] << 8) | b[i];
      i += 2;
      if (u == 0xFEFF) continue;
      if (u == 0xFFFE) {
        be = !be;
        continue;
      }
      units.add(u);
    }
    return String.fromCharCodes(units);
  }

  /// Tag latin1 nhưng thực chất chứa UTF-8 (rất hay gặp với nhạc Việt).
  static String _latin1OrUtf8(Uint8List b) {
    if (b.any((c) => c >= 0x80)) {
      try {
        return utf8.decode(b);
      } catch (_) {}
    }
    return latin1.decode(b, allowInvalid: true);
  }

  static Uint8List _unsync(Uint8List d) {
    final out = BytesBuilder(copy: false);
    for (var i = 0; i < d.length; i++) {
      out.addByte(d[i]);
      if (d[i] == 0xFF && i + 1 < d.length && d[i + 1] == 0x00) i++;
    }
    return out.toBytes();
  }

  static Future<void> _id3v1(_Reader r, TagInfo t) async {
    if (r.size < 128) return;
    final b = await r.read(r.size - 128, 128);
    if (b.length < 128 || b[0] != 0x54 || b[1] != 0x41 || b[2] != 0x47) return;
    String f(int s, int l) {
      var e = s;
      while (e < s + l && b[e] != 0) {
        e++;
      }
      return _latin1OrUtf8(Uint8List.sublistView(b, s, e)).trim();
    }

    if (t.title.isEmpty) t.title = f(3, 30);
    if (t.artist.isEmpty) t.artist = f(33, 30);
    if (t.album.isEmpty) t.album = f(63, 30);
    t.year ??= int.tryParse(f(93, 4));
    if (b[125] == 0 && b[126] != 0) t.trackNo ??= b[126];
    if (t.genre.isEmpty && b[127] < _genres.length) t.genre = _genres[b[127]];
  }

  // ====================================================================
  // MP3
  // ====================================================================
  static const _br1 = [
    [0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448],
    [0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384],
    [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],
  ];
  static const _br2 = [
    [0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256],
    [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],
    [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],
  ];

  static Future<void> _mp3(_Reader r, TagInfo t) async {
    final start = await _id3v2(r, t);
    if (t.title.isEmpty || t.artist.isEmpty) await _id3v1(r, t);
    t.codec = 'mp3';
    final buf = await r.read(start, 64 * 1024);
    for (var i = 0; i + 4 <= buf.length; i++) {
      if (buf[i] != 0xFF || (buf[i + 1] & 0xE0) != 0xE0) continue;
      final b1 = buf[i + 1], b2 = buf[i + 2], b3 = buf[i + 3];
      final ver = (b1 >> 3) & 3; // 0=2.5, 2=2, 3=1
      final layer = (b1 >> 1) & 3; // 1=L3, 2=L2, 3=L1
      final bri = b2 >> 4;
      final sri = (b2 >> 2) & 3;
      if (ver == 1 || layer == 0 || bri == 0 || bri == 15 || sri == 3) continue;
      final mpeg1 = ver == 3;
      final li = 3 - layer; // 0=L1,1=L2,2=L3
      final bitrate = (mpeg1 ? _br1 : _br2)[li][bri];
      final sr = [
        [11025, 12000, 8000],
        [0, 0, 0],
        [22050, 24000, 16000],
        [44100, 48000, 32000],
      ][ver][sri];
      final mono = (b3 >> 6) == 3;
      final spf = li == 0 ? 384 : (li == 1 || mpeg1 ? 1152 : 576);
      t.sampleRate = sr;
      t.channels = mono ? 1 : 2;
      final audioBytes = r.size - start - i;
      // Xing/Info/VBRI header
      final xo = i + (mpeg1 ? (mono ? 21 : 36) : (mono ? 13 : 21));
      int? frames;
      if (xo + 12 <= buf.length) {
        final tag = _fourcc(buf, xo);
        if (tag == 'Xing' || tag == 'Info') {
          final fl = _u32be(buf, xo + 4);
          if ((fl & 1) != 0) frames = _u32be(buf, xo + 8);
        }
      }
      if (frames == null && i + 36 + 18 <= buf.length) {
        if (_fourcc(buf, i + 36) == 'VBRI') frames = _u32be(buf, i + 36 + 14);
      }
      if (frames != null && frames > 0 && sr > 0) {
        final ms = frames * spf * 1000 ~/ sr;
        if (ms > 0) {
          t.durationMs = ms;
          t.bitrate = (audioBytes * 8 / ms).round();
        }
      } else if (bitrate > 0) {
        t.bitrate = bitrate;
        if (t.durationMs == 0) t.durationMs = audioBytes * 8 ~/ bitrate;
      }
      break;
    }
  }

  // ====================================================================
  // FLAC
  // ====================================================================
  static Future<void> _flac(_Reader r, TagInfo t) async {
    t.codec = 'flac';
    var pos = await _id3v2(r, t);
    final magic = await r.read(pos, 4);
    if (_fourcc(magic, 0) != 'fLaC') return;
    pos += 4;
    for (var n = 0; n < 128 && pos + 4 <= r.size; n++) {
      final h = await r.read(pos, 4);
      if (h.length < 4) break;
      final last = (h[0] & 0x80) != 0;
      final type = h[0] & 0x7F;
      final len = (h[1] << 16) | (h[2] << 8) | h[3];
      pos += 4;
      if (type == 0 && len >= 18) {
        final si = await r.read(pos, 18);
        final sr = (si[10] << 12) | (si[11] << 4) | (si[12] >> 4);
        t.sampleRate = sr;
        t.channels = ((si[12] >> 1) & 7) + 1;
        t.bitsPerSample = (((si[12] & 1) << 4) | (si[13] >> 4)) + 1;
        final total = ((si[13] & 0x0F) * 0x100000000) + _u32be(si, 14);
        if (sr > 0) t.durationMs = total * 1000 ~/ sr;
      } else if (type == 4) {
        _vorbisComment(await r.read(pos, math.min(len, _maxBlock)), 0, t);
      } else if (type == 6 && len < _maxBlock) {
        if (t.pictureType != 3) _flacPicture(await r.read(pos, len), t);
      }
      pos += len;
      if (last) break;
    }
    if (t.durationMs > 0) {
      t.bitrate = ((r.size - pos) * 8 / t.durationMs).round();
    }
  }

  static void _flacPicture(Uint8List b, TagInfo t) {
    if (b.length < 32) return;
    var p = 0;
    final type = _u32be(b, p);
    p += 4;
    final mimeLen = _u32be(b, p);
    p += 4 + mimeLen;
    if (p + 4 > b.length) return;
    final descLen = _u32be(b, p);
    p += 4 + descLen + 16;
    if (p + 4 > b.length) return;
    final dataLen = _u32be(b, p);
    p += 4;
    if (p + dataLen > b.length) return;
    t.setPicture(Uint8List.sublistView(b, p, p + dataLen), type);
  }

  static void _vorbisComment(Uint8List b, int off, TagInfo t) {
    var p = off;
    if (p + 8 > b.length) return;
    final vendor = _u32le(b, p);
    p += 4 + vendor;
    if (p + 4 > b.length) return;
    final count = _u32le(b, p);
    p += 4;
    final artists = <String>[];
    for (var i = 0; i < count && p + 4 <= b.length; i++) {
      final len = _u32le(b, p);
      p += 4;
      if (p + len > b.length) break;
      final s = utf8.decode(Uint8List.sublistView(b, p, p + len),
          allowMalformed: true);
      p += len;
      final eq = s.indexOf('=');
      if (eq <= 0) continue;
      final k = s.substring(0, eq).toUpperCase();
      final v = s.substring(eq + 1).trim();
      switch (k) {
        case 'TITLE':
          t.title = v;
        case 'ARTIST':
          artists.add(v);
        case 'ALBUM':
          t.album = v;
        case 'ALBUMARTIST':
        case 'ALBUM ARTIST':
        case 'ALBUM_ARTIST':
          t.albumArtist = v;
        case 'GENRE':
          t.genre = t.genre.isEmpty ? v : t.genre;
        case 'DATE':
        case 'YEAR':
        case 'ORIGINALDATE':
          t.year ??= _year(v);
        case 'TRACKNUMBER':
          t.trackNo = _firstInt(v);
        case 'DISCNUMBER':
          t.discNo = _firstInt(v);
        case 'LYRICS':
        case 'UNSYNCEDLYRICS':
          if (v.isNotEmpty) t.lyrics = v;
        case 'REPLAYGAIN_TRACK_GAIN':
          t.trackGain = _gain(v);
        case 'METADATA_BLOCK_PICTURE':
          try {
            _flacPicture(base64.decode(v), t);
          } catch (_) {}
        case 'COVERART':
          try {
            t.setPicture(base64.decode(v), 3);
          } catch (_) {}
      }
    }
    if (artists.isNotEmpty) t.artist = artists.join(', ');
  }

  // ====================================================================
  // OGG Vorbis / Opus
  // ====================================================================
  static Future<void> _ogg(_Reader r, TagInfo t) async {
    var buf = await r.read(0, math.min(r.size, 512 * 1024));
    var packets = _oggPackets(buf, 2);
    if (packets.length < 2 && buf.length < r.size) {
      buf = await r.read(0, math.min(r.size, _maxBlock));
      packets = _oggPackets(buf, 2);
    }
    if (packets.isEmpty) return;
    final id = packets[0];
    var preskip = 0;
    var opus = false;
    if (id.length >= 19 && _str(id, 0, 8) == 'OpusHead') {
      opus = true;
      t.codec = 'opus';
      t.channels = id[9];
      preskip = id[10] | (id[11] << 8);
      t.sampleRate = 48000;
    } else if (id.length >= 28 && id[0] == 1 && _str(id, 1, 6) == 'vorbis') {
      t.codec = 'vorbis';
      t.channels = id[11];
      t.sampleRate = _u32le(id, 12);
      final nominal = _u32le(id, 20);
      if (nominal > 0 && nominal < 0x7fffffff) t.bitrate = nominal ~/ 1000;
    } else if (id.length > 5 && id[0] == 0x7F && _str(id, 1, 4) == 'FLAC') {
      t.codec = 'flac';
    }
    if (packets.length > 1) {
      final c = packets[1];
      if (opus && _str(c, 0, 8) == 'OpusTags') {
        _vorbisComment(c, 8, t);
      } else if (c.length > 7 && c[0] == 3 && _str(c, 1, 6) == 'vorbis') {
        _vorbisComment(c, 7, t);
      }
    }
    // Thời lượng: granule position của trang cuối
    final tailLen = math.min(r.size, 64 * 1024);
    final tail = await r.read(r.size - tailLen, tailLen);
    for (var i = tail.length - 27; i >= 0; i--) {
      if (tail[i] == 0x4F &&
          tail[i + 1] == 0x67 &&
          tail[i + 2] == 0x67 &&
          tail[i + 3] == 0x53) {
        final g = _u32le(tail, i + 6) + _u32le(tail, i + 10) * 0x100000000;
        final sr = t.sampleRate;
        if (sr > 0 && g > 0) {
          t.durationMs = ((g - (opus ? preskip : 0)) * 1000) ~/ sr;
        }
        break;
      }
    }
    if (t.bitrate == 0 && t.durationMs > 0) {
      t.bitrate = (r.size * 8 / t.durationMs).round();
    }
  }

  static List<Uint8List> _oggPackets(Uint8List b, int want) {
    final packets = <Uint8List>[];
    var cur = BytesBuilder(copy: false);
    var p = 0;
    while (p + 27 <= b.length && packets.length < want) {
      if (_fourcc(b, p) != 'OggS') break;
      final nseg = b[p + 26];
      if (p + 27 + nseg > b.length) break;
      var dataPos = p + 27 + nseg;
      for (var s = 0; s < nseg; s++) {
        final lace = b[p + 27 + s];
        if (dataPos + lace > b.length) return packets;
        cur.add(Uint8List.sublistView(b, dataPos, dataPos + lace));
        dataPos += lace;
        if (lace < 255) {
          packets.add(cur.toBytes());
          cur = BytesBuilder(copy: false);
          if (packets.length >= want) return packets;
        }
      }
      p = dataPos;
    }
    return packets;
  }

  // ====================================================================
  // MP4 / M4A
  // ====================================================================
  static Future<void> _mp4(_Reader r, TagInfo t) async {
    t.codec = 'aac';
    var pos = 0;
    Uint8List? moov;
    for (var n = 0; n < 1000 && pos + 8 <= r.size; n++) {
      final h = await r.read(pos, 16);
      if (h.length < 8) break;
      var sz = _u32be(h, 0);
      final type = _fourcc(h, 4);
      var hdr = 8;
      if (sz == 1 && h.length >= 16) {
        sz = _u32be(h, 8) * 0x100000000 + _u32be(h, 12);
        hdr = 16;
      } else if (sz == 0) {
        sz = r.size - pos;
      }
      if (sz < hdr) break;
      if (type == 'moov') {
        moov = await r.read(pos + hdr, math.min(sz - hdr, 32 * 1024 * 1024));
        break;
      }
      pos += sz;
    }
    if (moov == null) return;
    _mp4Atoms(moov, 0, moov.length, t, '');
    if (t.durationMs > 0 && t.bitrate == 0) {
      t.bitrate = (r.size * 8 / t.durationMs).round();
    }
  }

  static const _containers = {
    'trak', 'mdia', 'minf', 'stbl', 'udta', 'ilst', 'moov',
  };

  static void _mp4Atoms(Uint8List b, int start, int end, TagInfo t, String parent) {
    var p = start;
    while (p + 8 <= end) {
      var sz = _u32be(b, p);
      final type = latin1.decode(b.sublist(p + 4, p + 8));
      var hdr = 8;
      if (sz == 1 && p + 16 <= end) {
        sz = _u32be(b, p + 8) * 0x100000000 + _u32be(b, p + 12);
        hdr = 16;
      } else if (sz == 0) {
        sz = end - p;
      }
      if (sz < hdr || p + sz > end) break;
      final s = p + hdr, e = p + sz;
      if (_containers.contains(type)) {
        _mp4Atoms(b, s, e, t, type);
      } else if (type == 'meta') {
        _mp4Atoms(b, s + 4, e, t, type); // full box
      } else if (type == 'mvhd') {
        final v = b[s];
        if (v == 1 && s + 32 <= e) {
          final ts = _u32be(b, s + 20);
          final dur = _u32be(b, s + 24) * 0x100000000 + _u32be(b, s + 28);
          if (ts > 0) t.durationMs = dur * 1000 ~/ ts;
        } else if (s + 20 <= e) {
          final ts = _u32be(b, s + 12);
          final dur = _u32be(b, s + 16);
          if (ts > 0) t.durationMs = dur * 1000 ~/ ts;
        }
      } else if (type == 'stsd' && s + 16 <= e) {
        final entry = s + 8;
        final fmt = _fourcc(b, entry + 4);
        if (fmt == 'alac') t.codec = 'alac';
        if (fmt == 'mp4a') t.codec = 'aac';
        if (entry + 36 <= e) {
          t.channels = (b[entry + 24] << 8) | b[entry + 25];
          final bits = (b[entry + 26] << 8) | b[entry + 27];
          t.sampleRate = _u32be(b, entry + 32) >> 16;
          if (fmt == 'alac') t.bitsPerSample = bits;
        }
      } else if (parent == 'ilst') {
        _mp4Item(type, b, s, e, t);
      }
      p += sz;
    }
  }

  static void _mp4Item(String key, Uint8List b, int s, int e, TagInfo t) {
    // Tìm atom 'data' con
    var p = s;
    String? freeName;
    while (p + 8 <= e) {
      final sz = _u32be(b, p);
      if (sz < 8 || p + sz > e) break;
      final type = _fourcc(b, p + 4);
      if (type == 'name' && p + 12 <= p + sz) {
        freeName = utf8.decode(b.sublist(p + 12, p + sz), allowMalformed: true);
      }
      if (type == 'data' && p + 16 <= p + sz) {
        final payload = Uint8List.sublistView(b, p + 16, p + sz);
        String str() => utf8.decode(payload, allowMalformed: true).trim();
        switch (key) {
          case '\u00a9nam':
            t.title = str();
          case '\u00a9ART':
            t.artist = str();
          case '\u00a9alb':
            t.album = str();
          case 'aART':
            t.albumArtist = str();
          case '\u00a9gen':
            t.genre = str();
          case 'gnre':
            if (payload.length >= 2) {
              final g = ((payload[0] << 8) | payload[1]) - 1;
              if (g >= 0 && g < _genres.length) t.genre = _genres[g];
            }
          case '\u00a9day':
            t.year ??= _year(str());
          case 'trkn':
            if (payload.length >= 4) t.trackNo = (payload[2] << 8) | payload[3];
          case 'disk':
            if (payload.length >= 4) t.discNo = (payload[2] << 8) | payload[3];
          case 'covr':
            t.setPicture(Uint8List.fromList(payload), 3);
          case '\u00a9lyr':
            final l = str();
            if (l.isNotEmpty) t.lyrics = l;
          case '----':
            if (freeName?.toLowerCase() == 'replaygain_track_gain') {
              t.trackGain = _gain(str());
            }
        }
        return;
      }
      p += sz;
    }
  }

  // ====================================================================
  // WAV / DSF
  // ====================================================================
  static Future<void> _wav(_Reader r, TagInfo t) async {
    t.codec = 'wav';
    final h = await r.read(0, 12);
    if (_fourcc(h, 0) != 'RIFF' || _fourcc(h, 8) != 'WAVE') return;
    var pos = 12;
    var byteRate = 0;
    for (var n = 0; n < 64 && pos + 8 <= r.size; n++) {
      final ch = await r.read(pos, 8);
      if (ch.length < 8) break;
      final id = _fourcc(ch, 0);
      final len = _u32le(ch, 4);
      final body = pos + 8;
      if (id == 'fmt ') {
        final f = await r.read(body, math.min(len, 40));
        if (f.length >= 16) {
          t.channels = f[2] | (f[3] << 8);
          t.sampleRate = _u32le(f, 4);
          byteRate = _u32le(f, 8);
          t.bitsPerSample = f[14] | (f[15] << 8);
          t.bitrate = byteRate * 8 ~/ 1000;
        }
      } else if (id == 'data') {
        if (byteRate > 0) t.durationMs = len * 1000 ~/ byteRate;
      } else if (id == 'LIST' && len < 1024 * 1024) {
        final l = await r.read(body, len);
        if (l.length >= 4 && _fourcc(l, 0) == 'INFO') {
          var p = 4;
          while (p + 8 <= l.length) {
            final sid = _fourcc(l, p);
            final sl = _u32le(l, p + 4);
            if (p + 8 + sl > l.length) break;
            var se = p + 8 + sl;
            while (se > p + 8 && l[se - 1] == 0) {
              se--;
            }
            final v = _latin1OrUtf8(Uint8List.sublistView(l, p + 8, se)).trim();
            switch (sid) {
              case 'INAM':
                t.title = v;
              case 'IART':
                t.artist = v;
              case 'IPRD':
                t.album = v;
              case 'IGNR':
                t.genre = v;
              case 'ICRD':
                t.year ??= _year(v);
              case 'ITRK':
                t.trackNo = _firstInt(v);
            }
            p += 8 + sl + (sl & 1);
          }
        }
      } else if ((id == 'id3 ' || id == 'ID3 ') && len < _maxBlock) {
        parseId3Bytes(await r.read(body, len), t);
      }
      pos = body + len + (len & 1);
    }
  }

  static Future<void> _dsf(_Reader r, TagInfo t) async {
    t.codec = 'dsd';
    final h = await r.read(0, 92);
    if (h.length < 80 || _fourcc(h, 0) != 'DSD ') return;
    final metaPtr = _u32le(h, 20) + _u32le(h, 24) * 0x100000000;
    if (_fourcc(h, 28) == 'fmt ') {
      t.channels = _u32le(h, 52);
      t.sampleRate = _u32le(h, 56);
      t.bitsPerSample = 1;
      final count = _u32le(h, 64) + _u32le(h, 68) * 0x100000000;
      if (t.sampleRate > 0) t.durationMs = count * 1000 ~/ t.sampleRate;
      if (t.durationMs > 0) t.bitrate = (r.size * 8 / t.durationMs).round();
    }
    if (metaPtr > 0 && metaPtr < r.size) {
      final head = await r.read(metaPtr, 10);
      if (head.length == 10 && _str(head, 0, 3) == 'ID3') {
        final size = _synchsafe(head, 6);
        parseId3Bytes(await r.read(metaPtr, math.min(size + 10, _maxBlock)), t);
      }
    }
  }

  // ====================================================================
  // helpers
  // ====================================================================
  static int _synchsafe(Uint8List b, int o) =>
      ((b[o] & 0x7f) << 21) |
      ((b[o + 1] & 0x7f) << 14) |
      ((b[o + 2] & 0x7f) << 7) |
      (b[o + 3] & 0x7f);
  static int _u32be(Uint8List b, int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
  static int _u32le(Uint8List b, int o) =>
      b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);
  static String _fourcc(Uint8List b, int o) =>
      o + 4 <= b.length ? latin1.decode(b.sublist(o, o + 4)) : '';
  static String _str(Uint8List b, int o, int l) =>
      o + l <= b.length ? latin1.decode(b.sublist(o, o + l)) : '';

  static int? _firstInt(String s) =>
      int.tryParse(RegExp(r'\d+').firstMatch(s)?.group(0) ?? '');
  static int? _year(String s) {
    final m = RegExp(r'(1[89]\d\d|20\d\d)').firstMatch(s);
    return m == null ? null : int.parse(m.group(0)!);
  }

  static double? _gain(String s) =>
      double.tryParse(RegExp(r'-?\+?\d+(\.\d+)?').firstMatch(s)?.group(0) ?? '');

  static String _genre(String g) {
    final m = RegExp(r'^\(?(\d+)\)?$').firstMatch(g.trim());
    if (m != null) {
      final i = int.parse(m.group(1)!);
      if (i < _genres.length) return _genres[i];
    }
    return g.replaceAll(RegExp(r'^\(\d+\)'), '').trim();
  }

  static const _genres = [
    'Blues', 'Classic Rock', 'Country', 'Dance', 'Disco', 'Funk', 'Grunge',
    'Hip-Hop', 'Jazz', 'Metal', 'New Age', 'Oldies', 'Other', 'Pop', 'R&B',
    'Rap', 'Reggae', 'Rock', 'Techno', 'Industrial', 'Alternative', 'Ska',
    'Death Metal', 'Pranks', 'Soundtrack', 'Euro-Techno', 'Ambient',
    'Trip-Hop', 'Vocal', 'Jazz+Funk', 'Fusion', 'Trance', 'Classical',
    'Instrumental', 'Acid', 'House', 'Game', 'Sound Clip', 'Gospel', 'Noise',
    'AlternRock', 'Bass', 'Soul', 'Punk', 'Space', 'Meditative',
    'Instrumental Pop', 'Instrumental Rock', 'Ethnic', 'Gothic', 'Darkwave',
    'Techno-Industrial', 'Electronic', 'Pop-Folk', 'Eurodance', 'Dream',
    'Southern Rock', 'Comedy', 'Cult', 'Gangsta', 'Top 40', 'Christian Rap',
    'Pop/Funk', 'Jungle', 'Native American', 'Cabaret', 'New Wave',
    'Psychadelic', 'Rave', 'Showtunes', 'Trailer', 'Lo-Fi', 'Tribal',
    'Acid Punk', 'Acid Jazz', 'Polka', 'Retro', 'Musical', 'Rock & Roll',
    'Hard Rock',
  ];
}

/// Bộ đọc có cache khối đầu file (giảm số lần gọi mạng).
class _Reader {
  _Reader(this._read, this.size);
  final ReadFn _read;
  final int size;
  Uint8List? _head;
  static const _headSize = 256 * 1024;

  Future<Uint8List> read(int off, int len) async {
    if (off < 0 || off >= size || len <= 0) return Uint8List(0);
    len = math.min(len, size - off);
    _head ??= await _read(0, math.min(_headSize, size));
    final h = _head!;
    if (off + len <= h.length) return Uint8List.sublistView(h, off, off + len);
    return _read(off, len);
  }
}
