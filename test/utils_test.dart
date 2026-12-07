import 'package:flutter_test/flutter_test.dart';
import 'package:music_app/core/utils.dart';

void main() {
  test('normalizeSearch bỏ dấu tiếng Việt và viết thường', () {
    expect(normalizeSearch('Sơn Tùng M-TP - Lạc Trôi'),
        'son tung m-tp - lac troi');
    expect(normalizeSearch('Đêm Nay Anh Mơ Về Em'), 'dem nay anh mo ve em');
    // Dấu tổ hợp (NFD)
    expect(normalizeSearch('Ho\u0300a Bi\u0300nh'), 'hoa binh');
  });

  test('formatDuration định dạng ngắn và dài', () {
    expect(formatDuration(const Duration(seconds: 65)), '1:05');
    expect(
        formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03');
    expect(
        formatDuration(const Duration(hours: 2, minutes: 15), long: true),
        '2 giờ 15 phút');
  });

  test('isAudioFile nhận diện đúng định dạng nhạc', () {
    expect(isAudioFile('track.FLAC'), isTrue);
    expect(isAudioFile('song.mp3'), isTrue);
    expect(isAudioFile('master.dsf'), isTrue);
    expect(isAudioFile('cover.jpg'), isFalse);
    expect(isAudioFile('lyrics.lrc'), isFalse);
  });
}
